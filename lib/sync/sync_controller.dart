import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../data/database.dart';
import '../state/app_state.dart';
import '../storage/local_folder_backend.dart';
import '../storage/sftp_backend.dart';
import '../storage/storage_backend.dart';
import 'account.dart';
import 'crypto.dart';
import 'space.dart';
import 'sync_engine.dart';

enum SyncStatus { notConfigured, idle, syncing, error }

/// Pilote la synchronisation : compte, déclenchements automatiques, état
/// affiché à l'écran.
///
/// La synchronisation se lance au démarrage, toutes les 5 minutes, quelques
/// secondes après une modification, et à la demande.
class SyncController extends ChangeNotifier {
  SyncController({
    required this.db,
    required this.state,
    required this.secrets,
    this.autoSync = true,
    this.changeDelay = const Duration(seconds: 10),
    this.period = const Duration(minutes: 5),
    @visibleForTesting KdfParams Function()? kdfParams,
  }) : _kdfParams = kdfParams ?? KdfParams.generate;

  final AppDatabase db;
  final AppState state;
  final SecretStore secrets;
  final bool autoSync;
  final Duration changeDelay;
  final Duration period;
  final KdfParams Function() _kdfParams;

  static const _accountKey = 'account';
  static const _secretPassword = 'sftp_password';
  static const _secretPrivateKey = 'sftp_private_key';
  static const _secretKeyPassphrase = 'sftp_key_passphrase';
  static const _secretSpaceKey = 'space_key';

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

  bool get isConfigured => config != null && _engine != null;

  /// Charge le compte enregistré et lance une première synchronisation.
  Future<void> init() async {
    final raw = await db.getMeta(_accountKey);
    final keyB64 = await secrets.read(_secretSpaceKey);
    if (raw != null && keyB64 != null) {
      config = AccountConfig.decode(raw);
      final backend = await _buildBackend(config!, await _readSecrets());
      _attach(backend, SpaceCipher.fromKeyBytes(base64Decode(keyB64)));
      final last = int.tryParse(await db.getMeta('sync_last_success') ?? '');
      if (last != null) lastSync = DateTime.fromMillisecondsSinceEpoch(last);
      status = SyncStatus.idle;
      notifyListeners();
      if (autoSync) unawaited(syncNow());
    }
  }

  Future<AccountSecrets> _readSecrets() async => AccountSecrets(
    password: await secrets.read(_secretPassword),
    privateKey: await secrets.read(_secretPrivateKey),
    keyPassphrase: await secrets.read(_secretKeyPassphrase),
  );

  Future<StorageBackend> _buildBackend(
    AccountConfig c,
    AccountSecrets s, {
    void Function(String)? onNewHostKey,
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
      ConnectorType.localFolder => LocalFolderBackend(c.localDir),
      _ => throw StorageException(
        '${c.type.label} n\'est pas encore disponible.',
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
    state.removeListener(_onLocalChange);
    state.addListener(_onLocalChange);
    _periodic?.cancel();
    if (autoSync) {
      _periodic = Timer.periodic(period, (_) => syncNow());
    }
  }

  /// Connecte cet appareil à un espace : le crée si le dossier distant est
  /// vide, sinon le rejoint après vérification de la phrase secrète.
  ///
  /// Renvoie `true` si l'espace a été créé. Lève une exception au message
  /// lisible en cas d'échec.
  Future<bool> connect(
    AccountConfig c,
    AccountSecrets s,
    String passphrase,
  ) async {
    if (!c.type.available) {
      throw StorageException('${c.type.label} n\'est pas encore disponible.');
    }
    String? fingerprint;
    final backend = await _buildBackend(
      c,
      s,
      onNewHostKey: (fp) => fingerprint = fp,
    );
    try {
      await backend.checkConnection();
      final space = await openOrCreateSpace(
        backend,
        passphrase,
        newParams: _kdfParams,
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
      final attached = await _buildBackend(saved, s);
      if (backend is SftpBackend) await backend.close();
      _attach(attached, space.cipher);
      status = SyncStatus.idle;
      lastError = null;
      notifyListeners();
      await syncNow();
      return space.created;
    } catch (_) {
      if (backend is SftpBackend) await backend.close();
      rethrow;
    }
  }

  /// Déconnecte cet appareil de l'espace. Les données locales sont gardées ;
  /// les fichiers distants ne sont pas touchés.
  Future<void> disconnect() async {
    await _close();
    config = null;
    status = SyncStatus.notConfigured;
    lastError = null;
    lastReport = null;
    lastSync = null;
    await db.setMeta(_accountKey, null);
    for (final k in [
      _secretPassword,
      _secretPrivateKey,
      _secretKeyPassphrase,
      _secretSpaceKey,
    ]) {
      await secrets.write(k, null);
    }
    notifyListeners();
  }

  Future<void> _close() async {
    _periodic?.cancel();
    _debounce?.cancel();
    state.removeListener(_onLocalChange);
    final b = _backend;
    if (b is SftpBackend) await b.close();
    _backend = null;
    _engine = null;
  }

  void _onLocalChange() {
    if (_running || !autoSync || !isConfigured) return;
    _debounce?.cancel();
    _debounce = Timer(changeDelay, syncNow);
  }

  /// Lance une synchronisation. Si une synchronisation est déjà en cours,
  /// une autre est enchaînée juste après.
  Future<void> syncNow() async {
    final engine = _engine;
    if (engine == null) return;
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    _debounce?.cancel();
    status = SyncStatus.syncing;
    notifyListeners();
    try {
      do {
        _again = false;
        lastReport = await engine.run();
        await state.reload();
      } while (_again);
      lastSync = DateTime.now();
      lastError = null;
      status = SyncStatus.idle;
    } catch (e) {
      lastError = _describe(e);
      status = SyncStatus.error;
    } finally {
      _running = false;
      notifyListeners();
    }
  }

  static String _describe(Object e) => switch (e) {
    StorageException(:final message) => message,
    SpaceException(:final message) => message,
    DecryptionException(:final message) => message,
    _ => 'Erreur inattendue : $e',
  };

  @override
  void dispose() {
    unawaited(_close());
    super.dispose();
  }
}
