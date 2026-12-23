import 'dart:async';

import 'package:taches_memos/l10n/tr.dart';

import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../data/database.dart';
import '../diag/usage_journal.dart';
import '../energy/energy_monitor.dart';
import '../energy/energy_policy.dart';
import '../services/task_service.dart';
import '../state/app_state.dart';
import '../storage/ftps_backend.dart';
import '../storage/google_drive_backend.dart';
import '../storage/local_folder_backend.dart';
import '../storage/oauth.dart';
import '../storage/onedrive_backend.dart';
import '../storage/sftp_backend.dart';
import '../storage/storage_backend.dart';
import '../storage/subfolder_backend.dart';
import '../storage/webdav_backend.dart';
import 'account.dart';
import 'crypto.dart';
import 'space.dart';
import 'supports.dart';
import 'sync_engine.dart';

enum SyncStatus { notConfigured, idle, syncing, error }

/// Pilote la synchronisation : compte, déclenchements automatiques, état
/// affiché à l'écran.
///
/// La synchronisation se lance au démarrage, au retour au premier plan,
/// quelques secondes après une modification, à la demande, et
/// périodiquement au premier plan. L'intervalle périodique s'allonge quand
/// rien ne change et sur batterie faible (voir [EnergyPolicy]). En passant
/// en arrière-plan, l'application envoie ses modifications puis s'arrête.
class SyncController extends ChangeNotifier {
  SyncController({
    required this.db,
    required this.state,
    required this.secrets,
    this.autoSync = true,
    EnergyMonitor? energy,
    @visibleForTesting KdfParams Function()? kdfParams,
  }) : energy =
           energy ?? EnergyMonitor.fixed(const EnergyState(charging: true)),
       _kdfParams = kdfParams ?? KdfParams.generate {
    this.energy.addListener(_onEnergyChange);
    supports = SupportManager(
      db: db,
      state: state,
      secrets: secrets,
      buildBackend: _buildBackend,
      closeBackend: _closeBackend,
      hasPrimary: () => config != null,
      newKdfParams: _kdfParams,
    );
  }

  final AppDatabase db;
  final AppState state;
  final SecretStore secrets;
  final bool autoSync;
  final EnergyMonitor energy;
  final KdfParams Function() _kdfParams;

  /// Supports connectés en plus du stockage principal (services de tâches,
  /// autres stockages), et mode combiné ou cloné.
  late final SupportManager supports;

  static const _accountKey = 'account';
  static const _secretPassword = 'sftp_password';
  static const _secretPrivateKey = 'sftp_private_key';
  static const _secretKeyPassphrase = 'sftp_key_passphrase';
  static const _secretSpaceKey = 'space_key';
  static const _secretRefreshToken = 'oauth_refresh_token';

  AccountConfig? config;
  SyncStatus status = SyncStatus.notConfigured;
  String? lastError;
  DateTime? lastSync;
  SyncReport? lastReport;

  StorageBackend? _backend;
  SyncEngine? _engine;
  Timer? _periodic;
  Timer? _debounce;
  bool _running = false;
  bool _again = false;

  /// Synchronisation en cours (terminée avec les reprises enchaînées).
  Completer<void>? _current;
  bool _reloading = false;

  /// Modification locale faite pendant une synchronisation : elle n'est
  /// peut-être pas partie, une autre synchronisation suivra.
  bool _changedWhileRunning = false;
  bool _wasForeground = true;

  /// Synchronisations périodiques consécutives sans aucun changement.
  int quietRuns = 0;

  EnergyPolicy get _policy => energy.policy;

  @visibleForTesting
  bool get changeSyncPending => _debounce?.isActive ?? false;

  bool get isConfigured =>
      (config != null && _engine != null) || supports.supports.isNotEmpty;

  /// Charge le compte enregistré et lance une première synchronisation.
  Future<void> init() async {
    await OAuthProviders.load(db.getMeta, secrets.read);
    await _initPrimary();
    await supports.init();
    if (!isConfigured) return;
    _listen();
    if (status == SyncStatus.notConfigured) status = SyncStatus.idle;
    lastSync ??= supports.supports
        .map((s) => s.lastSync)
        .whereType<DateTime>()
        .firstOrNull;
    notifyListeners();
    _scheduleNext();
    if (autoSync) unawaited(syncNow());
  }

  Future<void> _initPrimary() async {
    final raw = await db.getMeta(_accountKey);
    final keyB64 = await secrets.read(_secretSpaceKey);
    if (raw != null && keyB64 != null) {
      config = AccountConfig.decode(raw);
      final StorageBackend backend;
      try {
        backend = await _buildBackend(config!, await _readSecrets());
      } on StorageException catch (e) {
        status = SyncStatus.error;
        lastError = e.message;
        notifyListeners();
        return;
      }
      _attach(backend, SpaceCipher.fromKeyBytes(base64Decode(keyB64)));
      final last = int.tryParse(await db.getMeta('sync_last_success') ?? '');
      if (last != null) lastSync = DateTime.fromMillisecondsSinceEpoch(last);
      status = SyncStatus.idle;
      notifyListeners();
    }
  }

  Future<AccountSecrets> _readSecrets() async => AccountSecrets(
    password: await secrets.read(_secretPassword),
    privateKey: await secrets.read(_secretPrivateKey),
    keyPassphrase: await secrets.read(_secretKeyPassphrase),
    refreshToken: await secrets.read(_secretRefreshToken),
  );

  OAuthSession _oauth(
    OAuthProvider p,
    AccountSecrets s,
    Future<void> Function(String)? save,
  ) {
    final token = s.refreshToken;
    if (token == null || token.isEmpty) {
      throw StorageException(
        tr('Connectez d\'abord le compte {name} (bouton « Se connecter »).', {
          'name': p.name,
        }),
      );
    }
    return OAuthSession(
      p,
      token,
      onRefreshTokenChanged:
          save ?? (t) => secrets.write(_secretRefreshToken, t),
    );
  }

  static Future<void> _closeBackend(StorageBackend? b) async {
    switch (b) {
      case SubfolderBackend b:
        await _closeBackend(b.inner);
      case SftpBackend b:
        await b.close();
      case WebDavBackend b:
        b.close();
      case FtpsBackend b:
        await b.close();
      case OneDriveBackend b:
        b.close();
      case GoogleDriveBackend b:
        b.close();
    }
  }

  Future<StorageBackend> _buildBackend(
    AccountConfig c,
    AccountSecrets s, {
    void Function(String)? onNewHostKey,
    Future<void> Function(String)? saveRefreshToken,
  }) async {
    final base = await _buildBaseBackend(
      c,
      s,
      onNewHostKey: onNewHostKey,
      saveRefreshToken: saveRefreshToken,
    );
    // Avec un pseudo, l'espace de la personne est dans son sous-dossier.
    return c.pseudo.trim().isEmpty
        ? base
        : SubfolderBackend(base, pseudoSpaceFolder(c.pseudo));
  }

  Future<StorageBackend> _buildBaseBackend(
    AccountConfig c,
    AccountSecrets s, {
    void Function(String)? onNewHostKey,
    Future<void> Function(String)? saveRefreshToken,
  }) async {
    return switch (c.type) {
      ConnectorType.sftp => SftpBackend(
        SftpSettings(
          host: c.host,
          port: c.port,
          username: c.username,
          remoteDir: c.remoteDir,
          password: c.auth == SftpAuth.password ? s.password : null,
          privateKeyPem: c.auth == SftpAuth.privateKey ? s.privateKey : null,
          privateKeyPassphrase: c.auth == SftpAuth.privateKey
              ? s.keyPassphrase
              : null,
          hostKeyFingerprint: c.hostKeyFingerprint,
        ),
        onNewHostKey: onNewHostKey,
      ),
      ConnectorType.ftps => FtpsBackend(
        FtpsSettings(
          host: c.host,
          port: c.port,
          username: c.username,
          password: s.password ?? '',
          remoteDir: c.remoteDir,
          implicitTls: c.implicitTls,
          trustedCertificate: c.hostKeyFingerprint,
        ),
      ),
      ConnectorType.localFolder => LocalFolderBackend(c.localDir),
      ConnectorType.nextcloud || ConnectorType.webdav => WebDavBackend(
        WebDavSettings(
          serverUrl: c.serverUrl,
          username: c.username,
          password: s.password ?? '',
          remoteDir: c.remoteDir,
          nextcloud: c.type == ConnectorType.nextcloud,
          trustedCertificate: c.hostKeyFingerprint,
        ),
      ),
      ConnectorType.oneDrive => OneDriveBackend(
        _oauth(OAuthProviders.oneDrive, s, saveRefreshToken),
        remoteDir: c.remoteDir,
      ),
      ConnectorType.googleDrive => GoogleDriveBackend(
        _oauth(OAuthProviders.googleDrive, s, saveRefreshToken),
        remoteDir: c.remoteDir,
      ),
    };
  }

  void _attach(StorageBackend backend, SpaceCipher cipher) {
    _backend = backend;
    _engine = SyncEngine(
      backend: backend,
      db: db,
      cipher: cipher,
      deviceId: state.deviceId,
    );
    _listen();
    _scheduleNext();
  }

  void _listen() {
    state.removeListener(_onLocalChange);
    state.addListener(_onLocalChange);
    _seenRevision = state.userRevision;
  }

  /// Dernière modification de l'utilisateur prise en compte.
  int _seenRevision = 0;

  /// Programme la prochaine synchronisation périodique selon l'état
  /// énergétique et l'activité récente.
  void _scheduleNext() {
    _periodic?.cancel();
    if (!autoSync || !isConfigured) return;
    if (!_policy.periodicSyncAllowed(energy.state)) return;
    _periodic = Timer(_policy.nextSyncDelay(energy.state, quietRuns), syncNow);
  }

  void _onEnergyChange() {
    final fg = energy.state.foreground;
    if (fg != _wasForeground) {
      _wasForeground = fg;
      if (autoSync && isConfigured) {
        // Passage en arrière-plan : on envoie ce qui reste, puis plus rien.
        // Retour au premier plan : on récupère les nouveautés.
        unawaited(syncNow());
      }
    }
    _scheduleNext();
  }

  /// Connecte cet appareil à un espace : le crée si le dossier distant est
  /// vide, sinon le rejoint. La clé de chiffrement est retrouvée grâce à
  /// l'accès au serveur ([accessSecret]) : rien d'autre à saisir.
  ///
  /// Renvoie `true` si l'espace a été créé. Lève une exception au message
  /// lisible en cas d'échec.
  Future<bool> connect(AccountConfig c, AccountSecrets s) async {
    if (!c.type.available) {
      throw StorageException(
        tr('{label} n\'est pas encore disponible.', {'label': c.type.label}),
      );
    }
    if (c.pseudo.trim().isNotEmpty && pseudoFolderName(c.pseudo).isEmpty) {
      throw StorageException(
        tr('Le pseudo doit contenir au moins une lettre ou un chiffre.'),
      );
    }
    String? fingerprint;
    // Le jeton durable est enregistré tout de suite : le fournisseur peut le
    // remplacer dès la première requête (rotation), et la nouvelle valeur
    // est alors enregistrée à sa place.
    if (c.type.usesOAuth) {
      await secrets.write(_secretRefreshToken, s.refreshToken);
    }
    final backend = await _buildBackend(
      c,
      s,
      onNewHostKey: (fp) => fingerprint = fp,
    );
    try {
      await backend.checkConnection();
      // Clé déjà connue de cet appareil (changement de mot de passe) : elle
      // est reverrouillée avec le nouvel accès si besoin.
      final known = await secrets.read(_secretSpaceKey);
      final space = await openOrCreateSpace(
        backend,
        accessSecret(c, s),
        newParams: _kdfParams,
        knownKey: known == null ? null : base64Decode(known),
        knownSpaceId: known == null ? null : await db.getMeta('sync_space_id'),
      );
      final saved = c.copyWith(
        hostKeyFingerprint: fingerprint,
        spaceId: space.descriptor.spaceId,
      );

      // Nouvel espace (ou autre espace qu'avant) : tout doit être envoyé.
      if (await db.getMeta('sync_space_id') != space.descriptor.spaceId) {
        await db.resetSyncState();
        await db.setMeta('sync_space_id', space.descriptor.spaceId);
      }
      await db.setMeta(_accountKey, saved.encode());
      await secrets.write(_secretPassword, s.password);
      await secrets.write(_secretPrivateKey, s.privateKey);
      await secrets.write(_secretKeyPassphrase, s.keyPassphrase);
      await secrets.write(
        _secretSpaceKey,
        base64Encode(await space.cipher.keyBytes()),
      );

      await _close();
      config = saved;
      // Recrée le connecteur avec l'empreinte mémorisée.
      final attached = await _buildBackend(saved, await _readSecrets());
      await _closeBackend(backend);
      _attach(attached, space.cipher);
      await supports.primaryChanged();
      status = SyncStatus.idle;
      lastError = null;
      notifyListeners();
      await syncNow();
      return space.created;
    } catch (_) {
      await _closeBackend(backend);
      rethrow;
    }
  }

  /// Change le mot de passe (ou la clé privée) d'accès au serveur, par
  /// exemple après un changement chez l'hébergeur. La clé de l'espace est
  /// reverrouillée avec le nouvel accès, sans perte de données.
  Future<void> updateSecrets(AccountSecrets s) async {
    final c = config;
    if (c == null) throw StorageException(tr('Aucun compte connecté.'));
    await connect(c, s);
  }

  /// Déconnecte cet appareil de l'espace. Les données locales sont gardées ;
  /// les fichiers distants ne sont pas touchés.
  Future<void> disconnect() async {
    await _close();
    config = null;
    await supports.primaryChanged();
    status = supports.supports.isEmpty
        ? SyncStatus.notConfigured
        : SyncStatus.idle;
    lastError = null;
    lastReport = null;
    lastSync = null;
    await db.setMeta(_accountKey, null);
    for (final k in [
      _secretPassword,
      _secretPrivateKey,
      _secretKeyPassphrase,
      _secretSpaceKey,
      _secretRefreshToken,
    ]) {
      await secrets.write(k, null);
    }
    if (isConfigured) {
      _listen();
      _scheduleNext();
    }
    notifyListeners();
  }

  // ------------------------------------------------- Autres supports

  /// Après un changement des supports ou de leur mode : enregistré, l'écran
  /// est mis à jour et une synchronisation démarre.
  Future<void> supportsChanged({bool sync = true}) async {
    if (isConfigured) {
      _listen();
      if (status == SyncStatus.notConfigured) status = SyncStatus.idle;
    } else {
      _periodic?.cancel();
      _debounce?.cancel();
      state.removeListener(_onLocalChange);
      status = SyncStatus.notConfigured;
      lastError = null;
    }
    notifyListeners();
    if (sync) await syncNow();
  }

  /// Connecte un stockage de fichiers : le principal s'il n'y en a pas,
  /// un stockage supplémentaire sinon. Renvoie `true` si l'espace a été
  /// créé (stockage principal).
  Future<bool> addStorage(AccountConfig c, AccountSecrets s) async {
    if (config == null) return connect(c, s);
    await _idle();
    await supports.addStorage(c, s);
    await supportsChanged();
    return false;
  }

  Future<void> addService(
    ServiceType type,
    String secret, {
    String serverUrl = '',
    String username = '',
    String? trustedCertificate,
  }) async {
    await _idle();
    await supports.addService(
      type,
      secret,
      serverUrl: serverUrl,
      username: username,
      trustedCertificate: trustedCertificate,
    );
    await supportsChanged();
  }

  Future<void> removeSupport(Support s) async {
    await _idle();
    await supports.remove(s);
    await supportsChanged(sync: false);
  }

  Future<void> setSyncMode(SyncMode m) async {
    await _idle();
    await supports.setMode(m);
    await supportsChanged();
  }

  /// Enregistre l'identifiant d'application saisi (Microsoft ou Google).
  Future<void> setAppId({
    required bool microsoft,
    required String id,
    String secret = '',
  }) => microsoft
      ? OAuthProviders.setMicrosoft(id, db.setMeta)
      : OAuthProviders.setGoogle(id, secret, db.setMeta, secrets.write);

  Future<void> setAloneChosen(bool value) async {
    await _idle();
    await supports.setAloneChosen(value);
    await supportsChanged();
  }

  Future<void> updateSupportSecrets(Support s, AccountSecrets access) async {
    await _idle();
    await supports.updateSecrets(s, access);
    await supportsChanged();
  }

  /// Support où restent les tâches qui ne vont dans aucun autre.
  String get mainStorageLabel =>
      config?.type.label ?? tr('Cet appareil seulement');

  Future<void> setDefaultSupport(String? key) async {
    await supports.setDefault(key);
    notifyListeners();
  }

  Future<void> setPreferredList(Support s, String? list) async {
    await _idle();
    await supports.setPreferredList(s, list);
    await supportsChanged();
  }

  /// Applique les suppressions en nombre laissées en attente.
  Future<void> confirmDeletions(Support s) async {
    s.allowMassDeletion = true;
    await syncNow();
  }

  /// Attend la fin de la synchronisation en cours.
  Future<void> _idle() async {
    while (_running) {
      await _current!.future;
    }
  }

  Future<void> _close() async {
    _periodic?.cancel();
    _debounce?.cancel();
    state.removeListener(_onLocalChange);
    await _closeBackend(_backend);
    _backend = null;
    _engine = null;
  }

  void _onLocalChange() {
    if (!autoSync || !isConfigured) return;
    // Modifié par la synchronisation elle-même : rien à envoyer.
    if (state.userRevision == _seenRevision) return;
    _seenRevision = state.userRevision;
    if (_running) {
      // La relecture de la base après la synchro notifie aussi : ce n'est
      // pas une modification de l'utilisateur.
      if (!_reloading) _changedWhileRunning = true;
      return;
    }
    _scheduleChange();
  }

  void _scheduleChange() {
    if (!autoSync || !isConfigured) return;
    _debounce?.cancel();
    _debounce = Timer(_policy.changeDelay(energy.state), syncNow);
  }

  /// Échange avec le stockage principal, s'il y en a un.
  Future<SyncReport?> _runPrimary() async {
    final engine = _engine;
    if (engine == null) return null;
    final report = lastReport = await engine.run();
    _reloading = true;
    try {
      await state.batch(state.reload);
    } finally {
      _reloading = false;
    }
    return report;
  }

  /// Lance une synchronisation. Si une synchronisation est déjà en cours,
  /// une autre est enchaînée juste après.
  Future<void> syncNow() async {
    if (!isConfigured) return;
    if (_running) {
      _again = true;
      return _current!.future;
    }
    _running = true;
    final current = _current = Completer<void>();
    _debounce?.cancel();
    status = SyncStatus.syncing;
    notifyListeners();
    final sw = Stopwatch()..start();
    try {
      _changedWhileRunning = false;
      Object? primaryError;
      StackTrace? primaryStack;
      SyncReport? r;
      var others = (0, 0);
      do {
        _again = false;
        primaryError = null;
        // Réservations d'abord : elles partent avec les tâches.
        await supports.claim();
        try {
          r = await _runPrimary() ?? r;
        } catch (e, st) {
          // Stockage principal injoignable : les autres supports sont
          // synchronisés quand même.
          primaryError = e;
          primaryStack = st;
        }
        if (supports.supports.isNotEmpty) {
          final done = await supports.sync();
          others = (others.$1 + done.$1, others.$2 + done.$2);
          notifyListeners();
          // Ce qui vient des autres supports va aussi au stockage principal.
          if (primaryError == null &&
              _engine != null &&
              await db.pendingCount() > 0) {
            await _runPrimary();
          }
        }
      } while (_again);
      if (primaryError != null) {
        Error.throwWithStackTrace(primaryError, primaryStack!);
      }
      // Modifié pendant la relecture, ou après la lecture des modifications
      // à envoyer : une nouvelle synchro est demandée.
      if (_engine != null && await db.pendingCount() > 0) {
        _changedWhileRunning = true;
      }
      final moved = (r?.sent ?? 0) + (r?.received ?? 0) + others.$1 + others.$2;
      quietRuns = moved == 0 ? quietRuns + 1 : 0;
      final failed = supports.supports.where((s) => s.lastError != null);
      if (r != null || failed.length < supports.supports.length) {
        lastSync = DateTime.now();
      }
      lastError = r?.needsUpdate ?? false
          ? tr(
              'Un autre appareil utilise une version plus récente de l\'appli. Mettez à jour Tâches et mémos sur cet appareil pour recevoir ses modifications. Le reste est synchronisé normalement.',
            )
          : r?.unreadable.isEmpty ?? true
          ? null
          : tr(
              '{n} fichier(s) de synchronisation illisible(s), réessayé(s) à chaque synchronisation. Le reste est synchronisé normalement.',
              {'n': r!.unreadable.length},
            );
      status = SyncStatus.idle;
      if (failed.isNotEmpty) {
        // Le détail est dans l'écran « Compte et synchronisation ».
        lastError ??= tr('{label} : {error}', {
          'label': failed.first.config.label,
          'error': failed.first.lastError,
        });
        status = SyncStatus.error;
      }
      if (r != null) {
        UsageJournal.log('synchro', {
          'ok': true,
          'duree_ms': sw.elapsedMilliseconds,
          'envoyes': r.sent,
          'recus': r.received,
          'fichiers_lus': r.filesRead,
          if (r.unreadable.isNotEmpty) 'illisibles': r.unreadable,
          if (r.needsUpdate) 'version_plus_recente': true,
          'stockage': config?.type.name,
        });
      }
    } catch (e) {
      lastError = describeSyncError(e);
      status = SyncStatus.error;
      UsageJournal.log('synchro', {
        'ok': false,
        'duree_ms': sw.elapsedMilliseconds,
        'erreur': lastError,
        'stockage': config?.type.name,
      });
    } finally {
      _running = false;
      _scheduleNext();
      if (_changedWhileRunning) {
        _changedWhileRunning = false;
        _scheduleChange();
      }
      notifyListeners();
      current.complete();
    }
  }

  /// À la fermeture de l'appli : envoie tout de suite ce qui n'est pas
  /// encore parti, en attendant au plus [limit].
  ///
  /// Sans cela, une tâche cochée juste avant de fermer la fenêtre restait
  /// sur cet appareil jusqu'au lancement suivant (PC, 22/12/2026 : quatre
  /// coches jamais envoyées, l'appli fermée avant la synchro prévue
  /// 10 secondes après la modification).
  Future<void> flushBeforeExit({
    Duration limit = const Duration(seconds: 8),
  }) async {
    if (!isConfigured) return;
    final sw = Stopwatch()..start();
    final waiting = _debounce?.isActive ?? false;
    // Sans stockage principal, seul le délai en cours dit s'il reste
    // quelque chose à envoyer.
    Future<int> left() async => _engine == null ? 0 : await db.pendingCount();
    final pending = await left();
    if (!waiting && !_running && pending == 0) return;
    _debounce?.cancel();
    var finished = true;
    try {
      // Une synchro déjà en cours a pu lire les modifications avant les
      // dernières : on enchaîne jusqu'à ce que tout soit parti.
      await () async {
        do {
          await syncNow();
        } while (status != SyncStatus.error && await left() > 0);
      }().timeout(limit);
    } on TimeoutException {
      finished = false;
    }
    UsageJournal.log('synchro_fermeture', {
      'a_envoyer': pending,
      'reste': await left(),
      'termine': finished,
      'duree_ms': sw.elapsedMilliseconds,
    });
    await UsageJournal.current?.flush();
  }

  @override
  void dispose() {
    energy.removeListener(_onEnergyChange);
    unawaited(_close());
    unawaited(supports.close());
    super.dispose();
  }
}
