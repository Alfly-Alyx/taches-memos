import 'dart:async';

import 'package:taches_memos/l10n/tr.dart';

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../energy/foreground_work.dart';
import 'version.dart';
import '../diag/usage_journal.dart';

/// Publication plus récente trouvée sur GitHub.
class AvailableUpdate {
  AvailableUpdate({
    required this.version,
    required this.tag,
    required this.name,
    required this.assetName,
    required this.assetUrl,
    required this.size,
    this.sha256,
    this.notesUrl,
  });

  final String version;
  final String tag;
  final String name;
  final String assetName;
  final Uri assetUrl;
  final int size;
  final String? sha256;
  final Uri? notesUrl;
}

enum UpdateStatus {
  idle,
  checking,
  upToDate,
  available,
  downloading,

  /// Fichier téléchargé et vérifié : prêt à installer.
  ready,
  installing,
  failed,
}

/// Mises à jour de l'application depuis les publications (releases) du
/// dépôt GitHub, sur Windows et Android.
///
/// L'appli lit la liste des publications (sans compte) : sur Windows au
/// lancement puis toutes les 12 heures ; sur Android quand elle est
/// affichée, au plus une fois par heure. Si une version plus récente existe :
/// - Windows : l'installateur est téléchargé en arrière-plan et vérifié
///   (empreinte SHA-256 publiée avec la version), puis l'appli propose
///   « Redémarrer et installer » (installation silencieuse, puis l'appli se
///   relance).
/// - Android : l'appli propose « Mettre à jour » ; le fichier est téléchargé
///   et vérifié, puis Android demande la confirmation habituelle.
class UpdateController extends ChangeNotifier {
  UpdateController({
    required this.directory,
    this.currentVersion = appVersion,
    Uri? api,
    String? platform,
    @visibleForTesting HttpClient Function()? httpClient,
    @visibleForTesting this.installerOverride,
    @visibleForTesting DateTime Function()? clock,
  }) : api = api ?? Uri.parse('https://api.github.com'),
       platform = platform ?? Platform.operatingSystem,
       _newClient = httpClient ?? HttpClient.new,
       _now = clock ?? DateTime.now;

  /// Dossier des fichiers téléchargés.
  final Directory directory;
  final String currentVersion;
  final Uri api;
  final String platform;
  final HttpClient Function() _newClient;
  final DateTime Function() _now;

  /// Remplace l'installation réelle (tests).
  final Future<void> Function(String path)? installerOverride;

  static const _channel = MethodChannel('fr.alyx.taches_memos/mise_a_jour');
  static const checkEvery = Duration(hours: 12);

  /// Android : au plus une recherche par heure, et seulement quand l'appli
  /// est affichée (demande, 11/12/2026).
  static const visibleCheckEvery = Duration(hours: 1);

  /// Liste des versions introuvable (dépôt passé en privé le 12/12/2026) :
  /// on réessaie une fois par jour seulement.
  static const unavailableCheckEvery = Duration(hours: 24);
  static const _visibleTick = Duration(minutes: 5);

  UpdateStatus status = UpdateStatus.idle;
  AvailableUpdate? update;
  int received = 0;
  String? error;
  DateTime? lastCheck;

  /// La liste des versions répond « introuvable » (404) : dépôt privé ou
  /// supprimé. Ce n'est pas une panne ; l'appli le dit sans alerte.
  bool unavailable = false;
  Timer? _timer;
  DateTime? _lastAttempt;
  bool _visible = true;
  bool _started = false;

  /// Android : recherche quand l'appli est affichée, au plus une fois par
  /// heure. Windows : au lancement puis toutes les 12 heures.
  bool get checksWhenVisible => platform == 'android';

  bool get supported => platform == 'windows' || platform == 'android';

  /// Téléchargement automatique dès qu'une version est trouvée (Windows).
  bool get autoDownload => platform == 'windows';

  double get progress {
    final u = update;
    if (u == null || u.size <= 0) return 0;
    return (received / u.size).clamp(0, 1);
  }

  /// Vérifie après [delay], puis toutes les 12 heures (Windows) ou, sur
  /// Android, à chaque retour au premier plan et pendant que l'appli est
  /// affichée, au plus une fois par heure.
  void start({Duration delay = const Duration(seconds: 15)}) {
    if (!supported) return;
    _timer?.cancel();
    _timer = Timer(delay, () async {
      _started = true;
      if (checksWhenVisible) {
        _timer = Timer.periodic(_visibleTick, (_) => checkIfDue());
        await checkIfDue();
      } else {
        _timer = Timer.periodic(checkEvery, (_) => check());
        await check();
      }
    });
  }

  /// L'appli est affichée ([visible]) ou passe en arrière-plan.
  void setVisible(bool visible) {
    _visible = visible;
    if (visible && _started && checksWhenVisible) checkIfDue();
  }

  /// Android : cherche si l'appli est affichée et si la dernière recherche
  /// date d'au moins une heure (réussie ou non).
  Future<void> checkIfDue() async {
    if (!supported || !_visible) return;
    final last = _lastAttempt;
    final every = unavailable ? unavailableCheckEvery : visibleCheckEvery;
    if (last != null && _now().difference(last) < every) return;
    await check();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String get _assetSuffix => platform == 'windows'
      ? '-windows-installation.exe'
      : 'taches-memos-android.apk';

  /// Cherche une version plus récente. Sans réseau, rien ne change.
  Future<void> check() async {
    if (!supported) return;
    if (status == UpdateStatus.downloading ||
        status == UpdateStatus.ready ||
        status == UpdateStatus.installing) {
      return;
    }
    _lastAttempt = _now();
    status = UpdateStatus.checking;
    error = null;
    notifyListeners();
    final client = _newClient();
    try {
      final found = await _latest(client);
      lastCheck = _now();
      unavailable = false;
      if (found == null) {
        update = null;
        status = UpdateStatus.upToDate;
        UsageJournal.log('maj', {'resultat': 'a_jour'});
        notifyListeners();
        return;
      }
      update = found;
      status = UpdateStatus.available;
      UsageJournal.log('maj', {
        'resultat': 'disponible',
        'nouvelle': found.version,
      });
      notifyListeners();
      if (autoDownload) await download();
    } catch (e) {
      if (e is _HttpStatus && e.code == HttpStatus.notFound) {
        // Liste des versions introuvable : dépôt privé (choix,
        // 12/12/2026). Pas une erreur de l'appareil.
        unavailable = true;
        UsageJournal.log('maj', {'resultat': 'indisponible', 'code': e.code});
        status = update == null ? UpdateStatus.idle : UpdateStatus.available;
        error = tr('mises à jour non publiées');
        notifyListeners();
        return;
      }
      // Pas de réseau ou GitHub indisponible : nouvel essai plus tard.
      final cause = e.toString();
      UsageJournal.log('maj', {
        'resultat': 'echec',
        'erreur': e.runtimeType.toString(),
        'detail': cause.length > 300 ? cause.substring(0, 300) : cause,
      });
      status = update == null ? UpdateStatus.idle : UpdateStatus.available;
      error = tr('Recherche impossible : {e}', {'e': e});
      notifyListeners();
    } finally {
      client.close(force: true);
    }
  }

  Future<AvailableUpdate?> _latest(HttpClient client) async {
    final body = await _getText(
      client,
      api.resolve('/repos/$updateRepository/releases?per_page=20'),
    );
    AvailableUpdate? best;
    for (final r in jsonDecode(body) as List) {
      final m = r as Map<String, dynamic>;
      if (m['draft'] == true) continue;
      final tag = m['tag_name'] as String? ?? '';
      final v = parseVersion(tag);
      if (v == null || !isNewer(tag, currentVersion)) continue;
      if (best != null && !isNewer(tag, best.version)) continue;
      Map<String, dynamic>? asset;
      String? sums;
      for (final a in (m['assets'] as List? ?? const [])) {
        final am = a as Map<String, dynamic>;
        final name = am['name'] as String? ?? '';
        if (name.endsWith(_assetSuffix)) asset = am;
        if (name == 'SHA256SUMS.txt') {
          sums = am['browser_download_url'] as String?;
        }
      }
      if (asset == null) continue;
      String? sha;
      if (sums != null) {
        final text = await _getText(client, Uri.parse(sums));
        for (final line in const LineSplitter().convert(text)) {
          final parts = line.trim().split(RegExp(r'\s+\*?'));
          if (parts.length == 2 && parts[1] == asset['name']) {
            sha = parts[0].toLowerCase();
          }
        }
      }
      best = AvailableUpdate(
        version: v.join('.'),
        tag: tag,
        name: (m['name'] as String?)?.trim().isNotEmpty == true
            ? m['name'] as String
            : tag,
        assetName: asset['name'] as String,
        assetUrl: Uri.parse(asset['browser_download_url'] as String),
        size: (asset['size'] as num?)?.toInt() ?? 0,
        sha256: sha,
        notesUrl: m['html_url'] == null
            ? null
            : Uri.parse(m['html_url'] as String),
      );
    }
    return best;
  }

  String _path(AvailableUpdate u) => p.join(directory.path, u.assetName);

  /// Télécharge et vérifie le fichier de la nouvelle version.
  Future<void> download() async {
    final u = update;
    if (u == null || status == UpdateStatus.downloading) return;
    status = UpdateStatus.downloading;
    received = 0;
    error = null;
    notifyListeners();
    final client = _newClient();
    try {
      await ForegroundWork.run(ForegroundWork.download, () async {
        await directory.create(recursive: true);
        // Fichiers d'une version précédente : inutiles.
        await for (final f in directory.list()) {
          if (f is File && p.basename(f.path) != u.assetName) {
            try {
              await f.delete();
            } catch (_) {}
          }
        }
        final file = File(_path(u));
        if (await file.exists() && await _verified(file, u)) {
          received = u.size;
          return;
        }
        final res = await _get(client, u.assetUrl);
        final sink = file.openWrite();
        var last = DateTime.now();
        await for (final chunk in res.timeout(const Duration(seconds: 60))) {
          sink.add(chunk);
          received += chunk.length;
          if (DateTime.now().difference(last).inMilliseconds > 250) {
            last = DateTime.now();
            notifyListeners();
          }
        }
        await sink.close();
        if (!await _verified(file, u)) {
          await file.delete();
          throw _UpdateFailure(
            tr(
              'Fichier reçu altéré (empreinte différente) : il a été supprimé.',
            ),
          );
        }
      });
      status = UpdateStatus.ready;
      notifyListeners();
    } catch (e) {
      status = UpdateStatus.failed;
      error = e is _UpdateFailure
          ? e.message
          : tr('Téléchargement de la mise à jour impossible : {e}', {'e': e});
      notifyListeners();
    } finally {
      client.close(force: true);
    }
  }

  Future<bool> _verified(File f, AvailableUpdate u) async {
    if (u.size > 0 && await f.length() != u.size) return false;
    final sha = u.sha256;
    if (sha == null) return true;
    final digest = await sha256.bind(f.openRead()).first;
    return digest.toString() == sha;
  }

  /// Installe la version téléchargée. Sous Windows, l'appli se ferme et
  /// l'installateur la relance une fois fini.
  Future<void> install() async {
    final u = update;
    if (u == null) return;
    if (status != UpdateStatus.ready) {
      await download();
      if (status != UpdateStatus.ready) return;
    }
    status = UpdateStatus.installing;
    notifyListeners();
    try {
      final path = _path(u);
      final custom = installerOverride;
      if (custom != null) {
        await custom(path);
      } else if (platform == 'windows') {
        await Process.start(path, const [
          '/SILENT',
          '/SP-',
          '/SUPPRESSMSGBOXES',
          '/NORESTART',
          '/CLOSEAPPLICATIONS',
        ], mode: ProcessStartMode.detached);
        exit(0);
      } else {
        await _channel.invokeMethod<void>('installer', {'chemin': path});
        // Android affiche sa confirmation ; l'appli redémarre ensuite.
        status = UpdateStatus.ready;
        notifyListeners();
      }
    } catch (e) {
      status = UpdateStatus.failed;
      error = tr('Installation impossible : {e}', {'e': e});
      notifyListeners();
    }
  }

  Future<String> _getText(HttpClient client, Uri url) async {
    final res = await _get(client, url);
    return res.transform(utf8.decoder).join();
  }

  Future<HttpClientResponse> _get(HttpClient client, Uri url) async {
    var u = url;
    for (var i = 0; i < 6; i++) {
      final req = await client.getUrl(u).timeout(const Duration(seconds: 30));
      req.followRedirects = false;
      req.headers.set(HttpHeaders.userAgentHeader, 'taches-memos-mise-a-jour');
      req.headers.set(HttpHeaders.acceptHeader, '*/*');
      final res = await req.close().timeout(const Duration(seconds: 30));
      if (res.isRedirect) {
        final loc = res.headers.value(HttpHeaders.locationHeader);
        await res.drain<void>();
        if (loc == null) break;
        u = u.resolve(loc);
        continue;
      }
      if (res.statusCode != HttpStatus.ok) {
        await res.drain<void>();
        throw _HttpStatus(res.statusCode);
      }
      return res;
    }
    throw HttpException(tr('trop de redirections'));
  }
}

/// Réponse HTTP autre que 200.
class _HttpStatus implements Exception {
  const _HttpStatus(this.code);
  final int code;

  @override
  String toString() => 'HttpException: code $code';
}

class _UpdateFailure implements Exception {
  const _UpdateFailure(this.message);
  final String message;
}
