import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

/// Modèle d'IA de l'application : le même sur tous les appareils.
class ModelSpec {
  const ModelSpec({
    required this.label,
    required this.repo,
    required this.file,
    required this.approxBytes,
  });

  final String label;

  /// Dépôt Hugging Face et nom du fichier GGUF.
  final String repo;
  final String file;

  /// Taille annoncée avant de connaître la taille exacte.
  final int approxBytes;

  /// Qwen2.5 3B Instruct, quantifié Q4_K_M : environ 2 Go, 2,3 Go de
  /// mémoire en marche. Prévu pour un PC de 8 Go sans carte graphique.
  static const qwen3b = ModelSpec(
    label: 'Qwen2.5 3B Instruct (Q4_K_M)',
    repo: 'Qwen/Qwen2.5-3B-Instruct-GGUF',
    file: 'qwen2.5-3b-instruct-q4_k_m.gguf',
    approxBytes: 2104932768,
  );
}

enum ModelStatus {
  /// Pas encore téléchargé.
  absent,
  downloading,

  /// Téléchargement interrompu (par l'utilisateur ou faute de réseau) ;
  /// il reprendra là où il s'est arrêté.
  paused,
  verifying,
  ready,
  failed,
}

/// Téléchargement du modèle au premier lancement, avec progression.
///
/// Le fichier vient directement de Hugging Face (aucun compte). Il est
/// écrit à côté sous le nom `.part`, peut reprendre après une coupure, et
/// n'est mis en place qu'une fois son empreinte SHA-256 vérifiée par
/// rapport à celle publiée par Hugging Face.
class ModelManager extends ChangeNotifier {
  ModelManager({
    required this.directory,
    this.spec = ModelSpec.qwen3b,
    Uri? hub,
    @visibleForTesting HttpClient Function()? httpClient,
  }) : hub = hub ?? Uri.parse('https://huggingface.co'),
       _newClient = httpClient ?? HttpClient.new;

  /// Dossier des modèles de l'application.
  final Directory directory;
  final ModelSpec spec;
  final Uri hub;
  final HttpClient Function() _newClient;

  ModelStatus status = ModelStatus.absent;
  int received = 0;
  int? total;
  String? error;

  HttpClient? _client;
  bool _stop = false;
  Future<void>? _running;

  String get path => p.join(directory.path, spec.file);
  String get _partPath => '$path.part';

  bool get isReady => status == ModelStatus.ready;
  bool get isBusy =>
      status == ModelStatus.downloading || status == ModelStatus.verifying;

  int get expectedBytes => total ?? spec.approxBytes;
  double get progress =>
      expectedBytes <= 0 ? 0 : (received / expectedBytes).clamp(0, 1);

  /// État d'après les fichiers présents.
  Future<void> init() async {
    if (await File(path).exists()) {
      status = ModelStatus.ready;
      received = total = await File(path).length();
    } else if (await File(_partPath).exists()) {
      status = ModelStatus.paused;
      received = await File(_partPath).length();
    } else {
      status = ModelStatus.absent;
      received = 0;
    }
    notifyListeners();
  }

  /// Lance ou reprend le téléchargement. Sans effet s'il est déjà en cours
  /// ou terminé.
  Future<void> download() {
    if (isReady) return Future.value();
    return _running ??= _download().whenComplete(() => _running = null);
  }

  /// Met le téléchargement en pause (il pourra reprendre).
  void pause() {
    if (status != ModelStatus.downloading) return;
    _stop = true;
    _client?.close(force: true);
  }

  /// Supprime le modèle et tout téléchargement partiel.
  Future<void> delete() async {
    pause();
    try {
      await _running;
    } catch (_) {}
    for (final f in [path, _partPath]) {
      final file = File(f);
      if (await file.exists()) await file.delete();
    }
    status = ModelStatus.absent;
    received = 0;
    error = null;
    notifyListeners();
  }

  Future<void> _download() async {
    _stop = false;
    error = null;
    status = ModelStatus.downloading;
    notifyListeners();
    final client = _client = _newClient()
      ..connectionTimeout = const Duration(seconds: 20)
      ..idleTimeout = const Duration(seconds: 30)
      ..userAgent = 'taches-memos';
    IOSink? sink;
    try {
      await directory.create(recursive: true);
      final (size, sha) = await _fileInfo(client);
      total = size;
      final part = File(_partPath);
      var start = await part.exists() ? await part.length() : 0;
      if (start > size) {
        await part.delete();
        start = 0;
      }
      received = start;
      notifyListeners();

      if (start < size) {
        final res = await _get(
          client,
          hub.resolve('/${spec.repo}/resolve/main/${spec.file}'),
          range: start > 0 ? start : null,
        );
        if (start > 0 && res.statusCode != HttpStatus.partialContent) {
          // Le serveur repart du début : on aussi.
          start = 0;
          received = 0;
        }
        sink = part.openWrite(
          mode: start > 0 ? FileMode.append : FileMode.write,
        );
        var lastNotify = DateTime.now();
        await for (final chunk in res.timeout(const Duration(seconds: 60))) {
          if (_stop) break;
          sink.add(chunk);
          received += chunk.length;
          final now = DateTime.now();
          if (now.difference(lastNotify).inMilliseconds > 250) {
            lastNotify = now;
            notifyListeners();
          }
        }
        await sink.flush();
        await sink.close();
        sink = null;
      }
      if (_stop || received < size) {
        status = ModelStatus.paused;
        if (!_stop) {
          error = 'Connexion interrompue : le téléchargement reprendra.';
        }
        notifyListeners();
        return;
      }

      status = ModelStatus.verifying;
      notifyListeners();
      final digest = await sha256.bind(part.openRead()).first;
      if (sha != null && digest.toString() != sha) {
        await part.delete();
        received = 0;
        throw const _Failure(
          'Fichier reçu altéré (empreinte différente) : il a été supprimé. '
          'Réessayez.',
        );
      }
      await part.rename(path);
      status = ModelStatus.ready;
      notifyListeners();
    } on _Failure catch (e) {
      _fail(e.message);
    } catch (e) {
      if (_stop) {
        status = ModelStatus.paused;
        notifyListeners();
      } else {
        _fail(_explain(e));
      }
    } finally {
      try {
        await sink?.close();
      } catch (_) {}
      client.close(force: true);
      _client = null;
    }
  }

  void _fail(String message) {
    status = File(_partPath).existsSync()
        ? ModelStatus.paused
        : ModelStatus.failed;
    error = message;
    notifyListeners();
  }

  static String _explain(Object e) {
    if (e is SocketException || e is HandshakeException) {
      return 'Pas de connexion à Internet : le téléchargement reprendra.';
    }
    if (e is TimeoutException) {
      return 'Connexion trop lente ou coupée : le téléchargement reprendra.';
    }
    if (e is FileSystemException) {
      return 'Écriture impossible (espace disque insuffisant ?) : '
          '${e.osError?.message ?? e.message}';
    }
    return '$e';
  }

  /// Taille et empreinte SHA-256 publiées par Hugging Face.
  /// (Empreinte nulle si Hugging Face ne la publie pas : seule la taille
  /// est alors vérifiée.)
  Future<(int, String?)> _fileInfo(HttpClient client) async {
    final res = await _get(
      client,
      hub.resolve('/api/models/${spec.repo}/tree/main'),
    );
    final body = await res.transform(utf8.decoder).join();
    for (final f in jsonDecode(body) as List) {
      final m = f as Map<String, dynamic>;
      if (m['path'] == spec.file) {
        final lfs = m['lfs'] as Map<String, dynamic>?;
        final size = (lfs?['size'] ?? m['size']) as int;
        return (size, lfs?['oid'] as String?);
      }
    }
    throw const _Failure('Modèle introuvable sur Hugging Face.');
  }

  /// GET qui suit les redirections (le fichier est servi par un réseau de
  /// distribution) en gardant la demande de reprise.
  Future<HttpClientResponse> _get(
    HttpClient client,
    Uri url, {
    int? range,
  }) async {
    var u = url;
    for (var i = 0; i < 6; i++) {
      final req = await client.getUrl(u);
      req.followRedirects = false;
      if (range != null) {
        req.headers.set(HttpHeaders.rangeHeader, 'bytes=$range-');
      }
      final res = await req.close();
      if (res.isRedirect) {
        final loc = res.headers.value(HttpHeaders.locationHeader);
        await res.drain<void>();
        if (loc == null) break;
        u = u.resolve(loc);
        continue;
      }
      if (res.statusCode != HttpStatus.ok &&
          res.statusCode != HttpStatus.partialContent) {
        await res.drain<void>();
        throw _Failure('Téléchargement refusé (code ${res.statusCode}).');
      }
      return res;
    }
    throw const _Failure('Trop de redirections.');
  }
}

class _Failure implements Exception {
  const _Failure(this.message);
  final String message;
}
