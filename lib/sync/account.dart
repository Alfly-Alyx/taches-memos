import 'dart:convert';

import 'package:taches_memos/l10n/tr.dart';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../storage/oauth.dart';

/// Types de stockage.
enum ConnectorType {
  sftp('SFTP'),
  localFolder('Dossier local'),
  nextcloud('Nextcloud (WebDAV)'),
  googleDrive('Google Drive', experimental: true),
  oneDrive('OneDrive', experimental: true);

  const ConnectorType(this._label, {this.experimental = false});

  final String _label;
  String get label => tr(_label);

  /// Connecteurs en statut « test ».
  final bool experimental;

  /// Google Drive et OneDrive demandent un identifiant d'application,
  /// fourni à la compilation (voir README) : sans lui, ils sont grisés.
  bool get available => switch (this) {
    googleDrive => OAuthProviders.googleDrive.isConfigured,
    oneDrive => OAuthProviders.oneDrive.isConfigured,
    _ => true,
  };

  bool get usesOAuth => this == googleDrive || this == oneDrive;

  /// Proposé dans l'écran Compte : seulement les stockages distants. Les
  /// données sont déjà enregistrées sur l'appareil ; le dossier local ne
  /// sert qu'aux tests automatiques. Google Drive n'est plus proposé (décision
  /// du 10/12/2026) : le code reste, mais le choix est masqué.
  bool get offered => this != localFolder && this != googleDrive;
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
    this.serverUrl = '',
    this.hostKeyFingerprint,
    this.spaceId,
    this.pseudo = '',
  });

  final ConnectorType type;

  /// Pseudo de la personne : plusieurs personnes (une famille) peuvent
  /// partager le même serveur, chacune avec son espace dans
  /// `personnes/<pseudo>/`. Vide : espace à la racine du dossier.
  final String pseudo;
  final String host;
  final int port;
  final String username;
  final SftpAuth auth;
  final String remoteDir;
  final String localDir;

  /// Adresse du serveur Nextcloud / WebDAV.
  final String serverUrl;
  final String? hostKeyFingerprint;
  final String? spaceId;

  /// Description courte, par exemple « Alyx · SFTP · utilisateur@hôte:dossier ».
  String get summary =>
      pseudo.isEmpty ? _storageSummary : '$pseudo · $_storageSummary';

  String get _storageSummary => switch (type) {
    ConnectorType.sftp => 'SFTP · $username@$host:$remoteDir',
    ConnectorType.localFolder => tr('Dossier local · {localDir}', {
      'localDir': localDir,
    }),
    ConnectorType.nextcloud => tr('Nextcloud · {username}@{v}/{remoteDir}', {
      'username': username,
      'v':
          Uri.tryParse(
            serverUrl.contains('://') ? serverUrl : 'https://$serverUrl',
          )?.host ??
          serverUrl,
      'remoteDir': remoteDir,
    }),
    ConnectorType.googleDrive => tr('Google Drive · {remoteDir}', {
      'remoteDir': remoteDir,
    }),
    ConnectorType.oneDrive => 'OneDrive · Applications/…/$remoteDir',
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
        serverUrl: serverUrl,
        hostKeyFingerprint: hostKeyFingerprint ?? this.hostKeyFingerprint,
        spaceId: spaceId ?? this.spaceId,
        pseudo: pseudo,
      );

  Map<String, Object?> toJson() => {
    'type': type.name,
    'host': host,
    'port': port,
    'username': username,
    'auth': auth.name,
    'remote_dir': remoteDir,
    'local_dir': localDir,
    'server_url': serverUrl,
    'host_key_fingerprint': hostKeyFingerprint,
    'space_id': spaceId,
    'pseudo': pseudo,
  };

  factory AccountConfig.fromJson(Map<String, dynamic> j) => AccountConfig(
    type: ConnectorType.values.byName(j['type'] as String),
    host: j['host'] as String? ?? '',
    port: j['port'] as int? ?? 22,
    username: j['username'] as String? ?? '',
    auth: SftpAuth.values.byName(j['auth'] as String? ?? 'password'),
    remoteDir: j['remote_dir'] as String? ?? '',
    localDir: j['local_dir'] as String? ?? '',
    serverUrl: j['server_url'] as String? ?? '',
    hostKeyFingerprint: j['host_key_fingerprint'] as String?,
    spaceId: j['space_id'] as String?,
    pseudo: j['pseudo'] as String? ?? '',
  );

  String encode() => jsonEncode(toJson());

  static AccountConfig decode(String s) =>
      AccountConfig.fromJson(jsonDecode(s) as Map<String, dynamic>);
}

/// Secrets d'un compte : mot de passe (SFTP, Nextcloud), clé privée SFTP,
/// jeton durable (Google Drive, OneDrive).
class AccountSecrets {
  const AccountSecrets({
    this.password,
    this.privateKey,
    this.keyPassphrase,
    this.refreshToken,
  });

  final String? password;
  final String? privateKey;
  final String? keyPassphrase;
  final String? refreshToken;
}

/// Secret d'accès au serveur qui verrouille la clé de l'espace : le même
/// sur chaque appareil qui utilise le même accès, sans rien saisir de plus.
///
/// Google Drive, OneDrive et le dossier local n'ont pas de secret commun à
/// tous les appareils : la clé n'y est protégée que par l'accès au compte.
String accessSecret(AccountConfig c, AccountSecrets s) => switch (c.type) {
  ConnectorType.sftp =>
    c.auth == SftpAuth.privateKey
        ? 'sftp-cle\n${(s.privateKey ?? '').replaceAll('\r\n', '\n').trim()}'
        : 'sftp-mdp\n${s.password ?? ''}',
  ConnectorType.nextcloud => 'nextcloud\n${s.password ?? ''}',
  ConnectorType.googleDrive ||
  ConnectorType.oneDrive ||
  ConnectorType.localFolder => 'sans-secret\n${c.type.name}',
};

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
