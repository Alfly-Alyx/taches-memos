import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Types de stockage. Seuls ceux marqués [available] sont utilisables pour
/// l'instant ; les autres sont prévus (voir docs/ARCHITECTURE.md).
enum ConnectorType {
  sftp('SFTP', available: true),
  localFolder('Dossier local', available: true),
  nextcloud('Nextcloud (WebDAV)'),
  googleDrive('Google Drive', experimental: true),
  oneDrive('OneDrive', experimental: true);

  const ConnectorType(
    this.label, {
    this.available = false,
    this.experimental = false,
  });

  final String label;
  final bool available;

  /// Connecteurs en statut « test ».
  final bool experimental;
}

enum SftpAuth { password, privateKey }

/// Paramètres non secrets d'un compte (un espace de données), enregistrés
/// dans la base locale. Les secrets sont dans un [SecretStore].
class AccountConfig {
  AccountConfig({
    required this.type,
    this.host = '',
    this.port = 22,
    this.username = '',
    this.auth = SftpAuth.password,
    this.remoteDir = 'taches-memos',
    this.localDir = '',
    this.hostKeyFingerprint,
    this.spaceId,
  });

  final ConnectorType type;
  final String host;
  final int port;
  final String username;
  final SftpAuth auth;
  final String remoteDir;
  final String localDir;
  final String? hostKeyFingerprint;
  final String? spaceId;

  /// Description courte, par exemple « SFTP · utilisateur@hôte:dossier ».
  String get summary => switch (type) {
    ConnectorType.sftp => 'SFTP · $username@$host:$remoteDir',
    ConnectorType.localFolder => 'Dossier local · $localDir',
    _ => type.label,
  };

  AccountConfig copyWith({String? hostKeyFingerprint, String? spaceId}) =>
      AccountConfig(
        type: type,
        host: host,
        port: port,
        username: username,
        auth: auth,
        remoteDir: remoteDir,
        localDir: localDir,
        hostKeyFingerprint: hostKeyFingerprint ?? this.hostKeyFingerprint,
        spaceId: spaceId ?? this.spaceId,
      );

  Map<String, Object?> toJson() => {
    'type': type.name,
    'host': host,
    'port': port,
    'username': username,
    'auth': auth.name,
    'remote_dir': remoteDir,
    'local_dir': localDir,
    'host_key_fingerprint': hostKeyFingerprint,
    'space_id': spaceId,
  };

  factory AccountConfig.fromJson(Map<String, dynamic> j) => AccountConfig(
    type: ConnectorType.values.byName(j['type'] as String),
    host: j['host'] as String? ?? '',
    port: j['port'] as int? ?? 22,
    username: j['username'] as String? ?? '',
    auth: SftpAuth.values.byName(j['auth'] as String? ?? 'password'),
    remoteDir: j['remote_dir'] as String? ?? '',
    localDir: j['local_dir'] as String? ?? '',
    hostKeyFingerprint: j['host_key_fingerprint'] as String?,
    spaceId: j['space_id'] as String?,
  );

  String encode() => jsonEncode(toJson());

  static AccountConfig decode(String s) =>
      AccountConfig.fromJson(jsonDecode(s) as Map<String, dynamic>);
}

/// Secrets d'un compte (mot de passe SFTP, clé privée, clé de chiffrement).
class AccountSecrets {
  const AccountSecrets({this.password, this.privateKey, this.keyPassphrase});

  final String? password;
  final String? privateKey;
  final String? keyPassphrase;
}

/// Stockage des secrets, hors de la base de données.
abstract class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String? value);
}

/// Stockage sécurisé du système : Keystore sur Android, protection des
/// données Windows (DPAPI) sur PC.
class SecureSecretStore implements SecretStore {
  final _storage = const FlutterSecureStorage();

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String? value) => value == null
      ? _storage.delete(key: key)
      : _storage.write(key: key, value: value);
}

/// Secrets en mémoire, pour les tests.
class MemorySecretStore implements SecretStore {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String? value) async {
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }
}
