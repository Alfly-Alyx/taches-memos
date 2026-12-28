import 'dart:convert';

import 'package:taches_memos/l10n/tr.dart';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../storage/oauth.dart';

/// Types de stockage.
enum ConnectorType {
  sftp('SFTP'),
  ftps('FTPS'),
  localFolder('Dossier local'),
  nextcloud('Nextcloud (WebDAV)'),
  webdav('WebDAV'),
  googleDrive('Google Drive', experimental: true),
  oneDrive('OneDrive', experimental: true);

  const ConnectorType(this._label, {this.experimental = false});

  final String _label;
  String get label => tr(_label);

  /// Connecteurs en statut « test ».
  final bool experimental;

  /// Google Drive et OneDrive demandent un identifiant d'application,
  /// fourni à la compilation ou saisi dans l'appli.
  bool get available => switch (this) {
    googleDrive => OAuthProviders.googleDrive.isConfigured,
    oneDrive => OAuthProviders.oneDrive.isConfigured,
    _ => true,
  };

  bool get usesOAuth => this == googleDrive || this == oneDrive;

  /// Proposé dans l'écran Compte : seulement les stockages distants. Les
  /// données sont déjà enregistrées sur l'appareil ; le dossier local ne
  /// sert qu'aux tests automatiques.
  bool get offered => this != localFolder;
}

enum SftpAuth { password, privateKey }

/// Paramètres non secrets d'un compte (un espace de données), enregistrés
/// dans la base locale. Les secrets sont dans un [SecretStore].
class AccountConfig {
  /// Dossier de l'appli sur le serveur, le même pour tous (non modifiable).
  static const appFolder = 'taches-memos';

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
    this.implicitTls = false,
  });

  final ConnectorType type;

  /// FTPS : TLS dès la connexion (« implicite », port 990 en général) au
  /// lieu de la commande AUTH TLS sur le port 21 (« explicite »).
  final bool implicitTls;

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

  /// Empreinte de la clé du serveur SFTP, ou du certificat TLS auto-signé
  /// accepté par l'utilisateur (FTPS, WebDAV, Nextcloud).
  final String? hostKeyFingerprint;
  final String? spaceId;

  /// Description courte, par exemple « Jo · SFTP · utilisateur@hôte:dossier ».
  String get summary =>
      pseudo.isEmpty ? _storageSummary : '$pseudo · $_storageSummary';

  String get _storageSummary => switch (type) {
    ConnectorType.sftp => 'SFTP · $username@$host:$remoteDir',
    ConnectorType.ftps => 'FTPS · $username@$host:$remoteDir',
    ConnectorType.webdav =>
      'WebDAV · $username@${_urlHost(serverUrl)}/$remoteDir',
    ConnectorType.localFolder => tr('Dossier local · {localDir}', {
      'localDir': localDir,
    }),
    ConnectorType.nextcloud => tr('Nextcloud · {username}@{v}/{remoteDir}', {
      'username': username,
      'v': _urlHost(serverUrl),
      'remoteDir': remoteDir,
    }),
    ConnectorType.googleDrive => tr('Google Drive · {remoteDir}', {
      'remoteDir': remoteDir,
    }),
    ConnectorType.oneDrive => 'OneDrive · Applications/…/$remoteDir',
  };

  static String _urlHost(String url) =>
      Uri.tryParse(url.contains('://') ? url : 'https://$url')?.host ?? url;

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
        implicitTls: implicitTls,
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
    if (implicitTls) 'implicit_tls': true,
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
    implicitTls: j['implicit_tls'] as bool? ?? false,
  );

  String encode() => jsonEncode(toJson());

  static AccountConfig decode(String s) =>
      AccountConfig.fromJson(jsonDecode(s) as Map<String, dynamic>);
}

/// Secrets d'un compte : mot de passe (SFTP, FTPS, WebDAV), clé privée SFTP,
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

/// Nom de serveur nettoyé de ce qu'on colle souvent avec : « https:// »
/// (ou sftp://, ftp://…), identifiant « user@ », chemin, « :port ».
/// L'adresse web net2ftp d'OVH devient le serveur FTP/SFTP du même cluster
/// (net2ftp.cluster010.hosting.ovh.net → ftp.cluster010.hosting.ovh.net).
String cleanServerHost(String input) {
  var h = input.trim();
  h = h.replaceFirst(RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://'), '');
  final slash = h.indexOf('/');
  if (slash >= 0) h = h.substring(0, slash);
  final at = h.lastIndexOf('@');
  if (at >= 0) h = h.substring(at + 1);
  h = h.replaceFirst(RegExp(r':\d*$'), '');
  h = h.replaceFirst(RegExp(r'\.+$'), '').toLowerCase();
  final ovh = RegExp(r'^net2ftp\.(cluster\d+\.hosting\.ovh\.net)$')
      .firstMatch(h);
  if (ovh != null) h = 'ftp.${ovh.group(1)}';
  return h;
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
  ConnectorType.webdav => 'webdav\n${s.password ?? ''}',
  ConnectorType.ftps => 'ftps\n${s.password ?? ''}',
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
/// données Windows (DPAPI) sur PC, trousseau sur macOS et iOS.
class SecureSecretStore implements SecretStore {
  // macOS : trousseau classique. L'autre exige un profil de signature Apple,
  // et l'appli ne s'ouvrirait que sur le Mac qui l'a compilée.
  final _storage = const FlutterSecureStorage(
    mOptions: MacOsOptions(usesDataProtectionKeychain: false),
  );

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
