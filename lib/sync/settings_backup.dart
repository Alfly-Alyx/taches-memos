import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:taches_memos/l10n/tr.dart';

import '../data/database.dart';
import 'account.dart';
import 'crypto.dart';

/// Réglages de l'appareil dans un fichier, pour les retrouver après une
/// désinstallation (passage de la version GitHub à celle de Google Play, ou
/// l'inverse).
///
/// Contient l'apparence, les réglages de l'IA et les comptes de
/// synchronisation avec leurs mots de passe : le fichier est entièrement
/// chiffré avec un mot de passe choisi par l'utilisateur. Les tâches et
/// mémos n'y sont pas : ils reviennent par la synchronisation.
class SettingsBackup {
  SettingsBackup(this.db, this.secrets);

  final AppDatabase db;
  final SecretStore secrets;

  static const fileName = 'taches-memos-reglages.tmr';
  static const minPassword = 8;
  static const _format = 'taches-memos-reglages';

  /// Lié au contenu chiffré : ne pas changer.
  static const _path = 'reglages';

  static const _settings = [
    'ui_accent',
    'ai_config',
    'account',
    'sync_space_id',
    'supports',
    'support_mode',
    'support_default',
    'support_alone_chosen',
    'oauth_microsoft_id',
    'oauth_google_id',
  ];

  static const _secrets = [
    'sftp_password',
    'sftp_private_key',
    'sftp_key_passphrase',
    'space_key',
    'oauth_refresh_token',
    'oauth_google_secret',
  ];

  static const _supportSecrets = [
    'secret',
    'space',
    'password',
    'private_key',
    'passphrase',
    'refresh_token',
  ];

  Future<Uint8List> export(
    String password, {
    @visibleForTesting KdfParams? kdf,
  }) async {
    final settings = <String, String>{};
    for (final k in _settings) {
      final v = await db.getMeta(k);
      if (v != null) settings[k] = v;
    }
    final ai = settings['ai_config'];
    if (ai != null) {
      // Modèle choisi à la main : son emplacement ne vaut que pour cette
      // installation.
      settings['ai_config'] = jsonEncode(
        (jsonDecode(ai) as Map<String, dynamic>)..remove('model_path'),
      );
    }
    final supports = settings['supports'];
    final names = [
      ..._secrets,
      if (supports != null)
        for (final j in jsonDecode(supports) as List)
          for (final n in _supportSecrets) 'support:${(j as Map)['key']}:$n',
    ];
    final values = <String, String>{};
    for (final n in names) {
      final v = await secrets.read(n);
      if (v != null) values[n] = v;
    }
    final params = kdf ?? KdfParams.generate();
    final cipher = await SpaceCipher.derive(password, params);
    final data = await cipher.encryptJson({
      'reglages': settings,
      'secrets': values,
    }, path: _path);
    return utf8.encode(
      jsonEncode({
        'format': _format,
        'version': 1,
        'cle': params.toJson(),
        'donnees': base64Encode(data),
      }),
    );
  }

  /// Enregistre ici les réglages de [file]. Rien n'est changé si le fichier
  /// ou le mot de passe est refusé ([SettingsBackupException]). À appeler
  /// sur un appareil sans compte de synchronisation, puis relire les
  /// réglages.
  Future<void> restore(List<int> file, String password) async {
    final Map<String, String> settings, values;
    try {
      final j = jsonDecode(utf8.decode(file)) as Map<String, dynamic>;
      if (j['format'] != _format || j['version'] != 1) {
        throw const FormatException();
      }
      final cipher = await SpaceCipher.derive(
        password,
        KdfParams.fromJson(j['cle'] as Map<String, dynamic>),
      );
      final clear = await cipher.decryptJson(
        base64Decode(j['donnees'] as String),
        path: _path,
      ) as Map<String, dynamic>;
      settings = Map<String, String>.from(clear['reglages'] as Map);
      values = Map<String, String>.from(clear['secrets'] as Map);
    } on DecryptionException {
      throw SettingsBackupException(
        tr('Mot de passe incorrect, ou fichier abîmé.'),
      );
    } catch (_) {
      throw SettingsBackupException(
        tr('Ce fichier n\'est pas une sauvegarde des réglages.'),
      );
    }
    // Les secrets d'abord : un compte sans ses secrets ne s'ouvrirait pas.
    for (final e in values.entries) {
      final known =
          _secrets.contains(e.key) ||
          (e.key.startsWith('support:') &&
              _supportSecrets.contains(e.key.split(':').last));
      if (known) await secrets.write(e.key, e.value);
    }
    // Autre espace que celui déjà connu ici : tout est à envoyer.
    final space = settings['sync_space_id'];
    if (space != null && await db.getMeta('sync_space_id') != space) {
      await db.resetSyncState();
    }
    for (final k in _settings) {
      final v = settings[k];
      if (v != null) await db.setMeta(k, v);
    }
  }
}

class SettingsBackupException implements Exception {
  SettingsBackupException(this.message);
  final String message;

  @override
  String toString() => message;
}
