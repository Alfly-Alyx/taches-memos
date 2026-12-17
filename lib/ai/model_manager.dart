import 'dart:async';

import 'package:taches_memos/l10n/tr.dart';

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../diag/usage_journal.dart';
import 'device_support.dart';
import '../energy/foreground_work.dart';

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

  /// Modèle de l'application : Qwen3.5 4B, quantifié Q4_K_M (2,7 Go,
  /// licence Apache-2.0). Choisi le 05/12/2026 après comparaison sur le PC
  /// cible (Latitude E5490) et un Pixel 8 : meilleure compréhension du
  /// contexte (dépendances, urgence, dates) parmi les modèles qui tiennent
  /// dans 8 Go (4,6 Go de mémoire au maximum sur PC, 3,3 Go sur Android).
  static const qwen35_4b = ModelSpec(
    label: 'Qwen3.5 4B (Q4_K_M)',
    repo: 'unsloth/Qwen3.5-4B-GGUF',
    file: 'Qwen3.5-4B-Q4_K_M.gguf',
    approxBytes: 2741000000,
  );

  /// Ancien modèle (jusqu'au 05/12/2026), gardé pour les mesures :
  /// Qwen2.5 3B Instruct, Q4_K_M, environ 2,1 Go. Licence « Qwen Research »
  /// (usage non commercial).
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

  /// L'appareil ne peut pas faire tourner l'IA (32 bits, processeur trop
  /// ancien, mémoire insuffisante) : rien n'est téléchargé, [error] dit
  /// pourquoi.
  unsupported,
}

/// Téléchargement du modèle au premier lancement, avec progression.
///
/// Le fichier vient directement de Hugging Face (aucun compte). Il est
/// découpé en morceaux téléchargés par plusieurs connexions à la fois :
/// Hugging Face limite le débit d'une connexion seule (parfois à quelques
/// dizaines de Ko/s), pas celui de plusieurs. Chaque morceau est écrit à sa
/// place dans le fichier `.part` ; la liste des morceaux terminés est dans
/// `.part.json`, pour reprendre après une coupure. Un morceau interrompu ou
/// trop lent est recommencé en entier sur une nouvelle connexion. Le
/// fichier n'est mis en place qu'une fois son empreinte SHA-256 vérifiée
/// par rapport à celle publiée par Hugging Face.
class ModelManager extends ChangeNotifier {
  ModelManager({
    required this.directory,
    this.spec = ModelSpec.qwen35_4b,
    Uri? hub,
    @visibleForTesting HttpClient Function()? httpClient,
    @visibleForTesting this.pieceSize = 16 << 20,
    @visibleForTesting this.connections = 6,
    @visibleForTesting this.slowAfter = const Duration(seconds: 30),
    @visibleForTesting this.idleTimeout = const Duration(seconds: 30),
  }) : hub = hub ?? Uri.parse('https://huggingface.co'),
       _newClient = httpClient ?? HttpClient.new;

  /// Taille d'un morceau (16 Mo) et nombre de connexions simultanées.
  final int pieceSize;
  final int connections;

  /// Un morceau en cours depuis plus de [slowAfter] et quatre fois plus
  /// lent que la moyenne des connexions est recommencé sur une nouvelle
  /// connexion (Hugging Face bride parfois une connexion isolée). Un
  /// réseau lent dans son ensemble n'est pas concerné. [idleTimeout] : durée
  /// sans aucun octet reçu avant de recommencer.
  final Duration slowAfter;
  final Duration idleTimeout;

  /// Essais par morceau avant de mettre le téléchargement en pause.
  static const _maxTries = 6;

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
  String get _statePath => '$path.part.json';

  bool get isReady => status == ModelStatus.ready;
  bool get isBusy =>
      status == ModelStatus.downloading || status == ModelStatus.verifying;

  int get expectedBytes => total ?? spec.approxBytes;
  double get progress =>
      expectedBytes <= 0 ? 0 : (received / expectedBytes).clamp(0, 1);

  /// État d'après les fichiers présents.
  Future<void> init() async {
    final unsupported = DeviceSupport.aiUnsupportedReason();
    if (unsupported != null) {
      status = ModelStatus.unsupported;
      error = unsupported;
      received = 0;
      notifyListeners();
      return;
    }
    if (await File(path).exists()) {
      status = ModelStatus.ready;
      received = total = await File(path).length();
      // Restes d'une version précédente ou des mesures de modèles (dossier
      // « banc ») : jusqu'à plusieurs Go (3,1 Go de trop vus sur un Pixel 8).
      await _removeOtherModels();
      try {
        final banc = Directory(p.join(directory.path, 'banc'));
        if (await banc.exists()) await banc.delete(recursive: true);
      } catch (_) {}
    } else if (await File(_partPath).exists()) {
      status = ModelStatus.paused;
      final st = await _readState();
      if (st != null) {
        total = st.size;
        received = st.doneBytes();
      } else {
        received = await File(_partPath).length();
      }
    } else {
      status = ModelStatus.absent;
      received = 0;
    }
    notifyListeners();
  }

  /// Lance ou reprend le téléchargement. Sans effet s'il est déjà en cours
  /// ou terminé.
  Future<void> download() {
    if (isReady || status == ModelStatus.unsupported) return Future.value();
    if (_running == null) {
      final sw = Stopwatch()..start();
      final from = received;
      UsageJournal.log('modele_debut', {'deja_octets': from});
      _running = ForegroundWork.run(ForegroundWork.download, _download)
          .whenComplete(() {
            _running = null;
            final s = sw.elapsed.inMilliseconds;
            UsageJournal.log('modele_fin', {
              'etat': status.name,
              'octets': received - from,
              'duree_ms': s,
              if (s > 0) 'ko_par_s': (received - from) ~/ s,
              if (error != null) 'erreur': error,
            });
          });
    }
    return _running!;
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
    for (final f in [path, _partPath, _statePath]) {
      final file = File(f);
      if (await file.exists()) await file.delete();
    }
    // Consigne gardée par le moteur d'un chargement à l'autre.
    final consigne = Directory(p.join(directory.path, 'consigne'));
    try {
      if (await consigne.exists()) await consigne.delete(recursive: true);
    } catch (_) {}
    status = ModelStatus.absent;
    received = 0;
    error = null;
    notifyListeners();
  }

  Future<_PartState?> _readState() async {
    final f = File(_statePath);
    if (!await f.exists()) return null;
    try {
      return _PartState.fromJson(
        jsonDecode(await f.readAsString()) as Map<String, dynamic>,
      );
    } catch (_) {
      return null;
    }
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
    try {
      await directory.create(recursive: true);
      final (size, sha) = await _fileInfo(client);
      total = size;
      final part = File(_partPath);
      final pieces = (size + pieceSize - 1) ~/ pieceSize;

      // Morceaux déjà reçus : d'après .part.json, ou, pour un .part écrit
      // d'un seul tenant (ancienne version), d'après sa longueur.
      var state = await _readState();
      if (state != null &&
          (state.size != size ||
              state.sha != sha ||
              state.piece != pieceSize ||
              !await part.exists())) {
        state = null;
      }
      if (state == null) {
        final done = <int>{};
        if (await part.exists()) {
          final len = await part.length();
          if (len <= size) {
            for (var i = 0; i < pieces; i++) {
              if ((i + 1) * pieceSize <= len || len == size) done.add(i);
            }
          } else {
            await part.delete();
          }
        }
        state = _PartState(size: size, sha: sha, piece: pieceSize, done: done);
        await _saveState(state);
      }
      final st = state;
      received = st.doneBytes();
      notifyListeners();

      final todo = [
        for (var i = 0; i < pieces; i++)
          if (!st.done.contains(i)) i,
      ];
      if (todo.isNotEmpty) {
        await _fetchPieces(client, part, st, todo);
      }
      if (_stop || st.done.length < pieces) {
        status = ModelStatus.paused;
        notifyListeners();
        return;
      }

      status = ModelStatus.verifying;
      received = size;
      notifyListeners();
      final digest = await sha256.bind(part.openRead()).first;
      if ((sha != null && digest.toString() != sha) ||
          await part.length() != size) {
        await part.delete();
        await File(_statePath).delete();
        received = 0;
        throw _Failure(
          tr(
            'Fichier reçu altéré (empreinte différente) : il a été supprimé. Réessayez.',
          ),
        );
      }
      await part.rename(path);
      await File(_statePath).delete();
      await _removeOtherModels();
      status = ModelStatus.ready;
      error = null;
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
      client.close(force: true);
      _client = null;
    }
  }

  Future<void> _saveState(_PartState st) async {
    final tmp = File('$_statePath.tmp');
    await tmp.writeAsString(jsonEncode(st.toJson()), flush: true);
    await tmp.rename(_statePath);
  }

  /// Télécharge les morceaux [todo] avec plusieurs connexions. S'arrête
  /// (sans lever d'erreur) quand un morceau a échoué trop de fois ; l'erreur
  /// est alors dans [error].
  Future<void> _fetchPieces(
    HttpClient client,
    File part,
    _PartState st,
    List<int> todo,
  ) async {
    final queue = List<int>.of(todo);
    final tries = <int, int>{};
    final inFlight = <int, int>{};
    Object? lastError;
    var giveUp = false;
    var save = Future<void>.value();
    var lastNotify = DateTime.now();
    final clock = Stopwatch()..start();
    var fetched = 0;

    // Morceau bridé : nettement plus lent que la moyenne par connexion.
    bool tooSlow(int n, Duration elapsed) {
      if (elapsed < slowAfter) return false;
      final total = clock.elapsedMicroseconds;
      if (total <= 0) return false;
      final perConnection = fetched / total / connections;
      return n / elapsed.inMicroseconds < perConnection / 4;
    }

    void progress() {
      received = st.doneBytes() + inFlight.values.fold(0, (a, b) => a + b);
      final now = DateTime.now();
      if (now.difference(lastNotify).inMilliseconds > 250) {
        lastNotify = now;
        notifyListeners();
      }
    }

    Future<void> worker() async {
      final raf = await part.open(mode: FileMode.append);
      try {
        while (!_stop && !giveUp && queue.isNotEmpty) {
          final i = queue.removeAt(0);
          final start = i * pieceSize;
          final end = (start + pieceSize < st.size
              ? start + pieceSize
              : st.size);
          inFlight[i] = 0;
          try {
            await _fetchPiece(client, raf, start, end, tooSlow, (n) {
              fetched += n - (inFlight[i] ?? 0);
              inFlight[i] = n;
              progress();
            });
            inFlight.remove(i);
            st.done.add(i);
            save = save.then((_) => _saveState(st));
            await save;
            progress();
          } catch (e) {
            inFlight.remove(i);
            if (_stop) break;
            lastError = e;
            final n = tries[i] = (tries[i] ?? 0) + 1;
            if (n >= _maxTries || e is _Failure || e is FileSystemException) {
              giveUp = true;
            } else {
              // Recommencé plus tard, sur une autre connexion.
              queue.add(i);
            }
          }
        }
      } finally {
        await raf.close();
      }
    }

    await Future.wait([
      for (var w = 0; w < connections && w < todo.length; w++) worker(),
    ]);
    await save;
    if (giveUp && lastError != null) {
      final e = lastError!;
      error = e is _Failure ? e.message : _explain(e);
    }
  }

  /// Télécharge les octets [start, end[ et les écrit à leur place.
  Future<void> _fetchPiece(
    HttpClient client,
    RandomAccessFile raf,
    int start,
    int end,
    bool Function(int received, Duration elapsed) tooSlow,
    void Function(int received) onProgress,
  ) async {
    final whole = start == 0 && end == total;
    final res = await _get(
      client,
      hub.resolve('/${spec.repo}/resolve/main/${spec.file}'),
      range: whole ? null : (start, end - 1),
    );
    if (!whole) {
      final cr = res.headers.value(HttpHeaders.contentRangeHeader) ?? '';
      if (res.statusCode != HttpStatus.partialContent ||
          !cr.startsWith('bytes $start-')) {
        await res.drain<void>();
        throw _Failure(
          tr('Le serveur ne permet pas le téléchargement par morceaux.'),
        );
      }
    }
    await raf.setPosition(start);
    var n = 0;
    final sw = Stopwatch()..start();
    // Une exception dans la boucle annule la réponse et ferme la connexion :
    // rien d'autre ne s'écrit ensuite dans ce morceau.
    await for (final chunk in res.timeout(idleTimeout)) {
      if (_stop) throw const _Stopped();
      if (tooSlow(n, sw.elapsed)) {
        throw TimeoutException(tr('Morceau trop lent.'));
      }
      if (n + chunk.length > end - start) {
        throw _Failure(tr('Réponse plus longue que prévu.'));
      }
      await raf.writeFrom(chunk);
      n += chunk.length;
      onProgress(n);
    }
    if (n != end - start) {
      throw TimeoutException(
        tr('Morceau incomplet ({n} sur {v}).', {'n': n, 'v': end - start}),
      );
    }
    await raf.flush();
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
      return tr('Pas de connexion à Internet : le téléchargement reprendra.');
    }
    if (e is HttpException) {
      return tr('Connexion interrompue : le téléchargement reprendra.');
    }
    if (e is TimeoutException) {
      return tr(
        'Connexion trop lente ou coupée : le téléchargement reprendra.',
      );
    }
    if (e is FileSystemException) {
      return tr('Écriture impossible (espace disque insuffisant ?) : {v}', {
        'v': e.osError?.message ?? e.message,
      });
    }
    return '$e';
  }

  /// Supprime les modèles d'une version précédente de l'appli (autres
  /// fichiers .gguf du dossier, et leurs téléchargements inachevés) une fois
  /// le nouveau en place : environ 2 Go libérés. Les sous-dossiers ne sont
  /// pas touchés.
  Future<void> _removeOtherModels() async {
    try {
      await for (final f in directory.list(followLinks: false)) {
        if (f is! File) continue;
        final name = p.basename(f.path);
        if (name == spec.file) continue;
        final lower = name.toLowerCase();
        if (lower.endsWith('.gguf') ||
            lower.endsWith('.gguf.part') ||
            lower.endsWith('.gguf.part.json')) {
          try {
            await f.delete();
          } catch (_) {}
        }
      }
    } catch (_) {}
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
    throw _Failure(tr('Modèle introuvable sur Hugging Face.'));
  }

  /// GET qui suit les redirections (le fichier est servi par un réseau de
  /// distribution) en gardant la demande de reprise.
  Future<HttpClientResponse> _get(
    HttpClient client,
    Uri url, {
    (int, int)? range,
  }) async {
    var u = url;
    for (var i = 0; i < 6; i++) {
      final req = await client.getUrl(u);
      req.followRedirects = false;
      if (range != null) {
        req.headers.set(
          HttpHeaders.rangeHeader,
          'bytes=${range.$1}-${range.$2}',
        );
      }
      final res = await req.close().timeout(idleTimeout);
      if (res.isRedirect) {
        final loc = res.headers.value(HttpHeaders.locationHeader);
        await res.drain<void>();
        if (loc == null) break;
        u = u.resolve(loc);
        continue;
      }
      if (res.statusCode == HttpStatus.tooManyRequests ||
          res.statusCode >= 500) {
        await res.drain<void>();
        // Passager : le morceau sera recommencé.
        throw HttpException(
          tr('Serveur indisponible (code {statusCode}).', {
            'statusCode': res.statusCode,
          }),
        );
      }
      if (res.statusCode != HttpStatus.ok &&
          res.statusCode != HttpStatus.partialContent) {
        await res.drain<void>();
        throw _Failure(
          tr('Téléchargement refusé (code {statusCode}).', {
            'statusCode': res.statusCode,
          }),
        );
      }
      return res;
    }
    throw _Failure(tr('Trop de redirections.'));
  }
}

class _Failure implements Exception {
  const _Failure(this.message);
  final String message;
}

class _Stopped implements Exception {
  const _Stopped();
}

/// Avancement d'un téléchargement par morceaux (fichier `.part.json`).
class _PartState {
  _PartState({
    required this.size,
    required this.sha,
    required this.piece,
    required this.done,
  });

  final int size;
  final String? sha;
  final int piece;
  final Set<int> done;

  int doneBytes() {
    var n = 0;
    for (final i in done) {
      final start = i * piece;
      n += (start + piece < size ? piece : size - start);
    }
    return n;
  }

  Map<String, Object?> toJson() => {
    'size': size,
    'sha256': sha,
    'piece': piece,
    'done': (done.toList()..sort()),
  };

  factory _PartState.fromJson(Map<String, dynamic> j) => _PartState(
    size: j['size'] as int,
    sha: j['sha256'] as String?,
    piece: j['piece'] as int,
    done: {for (final i in j['done'] as List) i as int},
  );
}
