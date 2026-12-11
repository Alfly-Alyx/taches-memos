import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/storage/storage_backend.dart';
import 'package:taches_memos/storage/tls_trust.dart';
import 'package:taches_memos/storage/webdav_backend.dart';
import 'package:taches_memos/sync/account.dart';

import 'helpers.dart';
import 'storage_test.dart' show contract;

/// WebDAV quelconque (NAS, hébergeur…). Tests sur un vrai serveur ignorés
/// sans variables, par exemple wsgidav en https avec un certificat
/// auto-signé :
///   WEBDAV_GENERIC_URL=https://127.0.0.1:8443/webdav/ WEBDAV_GENERIC_USER=…
///   WEBDAV_GENERIC_PASSWORD=… WEBDAV_GENERIC_CERT=AB:CD:… (SHA-256)
///   flutter test test/webdav_generic_test.dart
void main() {
  test('adresse utilisée telle quelle, sans chemin Nextcloud', () {
    WebDavSettings s(String url) => WebDavSettings(
      serverUrl: url,
      username: 'jo',
      password: 'x',
      nextcloud: false,
    );
    expect(
      s('https://nas.local/webdav').davBase.toString(),
      'https://nas.local/webdav/',
    );
    expect(s('nas.local:5006').davBase.toString(), 'https://nas.local:5006/');
    expect(
      s('http://192.168.1.10/dav/jo/').davBase.toString(),
      'http://192.168.1.10/dav/jo/',
    );
  });

  test('nom affiché', () {
    expect(
      WebDavBackend(
        const WebDavSettings(
          serverUrl: 'https://a.b/',
          username: 'u',
          password: 'p',
          nextcloud: false,
        ),
      ).displayName,
      'WebDAV',
    );
    expect(
      AccountConfig(
        type: ConnectorType.webdav,
        serverUrl: 'https://nas.local/webdav/',
        username: 'jo',
        remoteDir: 'taches',
      ).summary,
      'WebDAV · jo@nas.local/taches',
    );
  });

  final env = Platform.environment;
  final url = env['WEBDAV_GENERIC_URL'];
  if (url == null) {
    test('WebDAV réel', () {}, skip: 'WEBDAV_GENERIC_URL non défini');
    return;
  }
  final cert = env['WEBDAV_GENERIC_CERT'];
  var n = 0;
  WebDavBackend create({
    String? password,
    String? trusted,
    bool trust = true,
  }) => WebDavBackend(
    WebDavSettings(
      serverUrl: url,
      username: env['WEBDAV_GENERIC_USER'] ?? '',
      password: password ?? env['WEBDAV_GENERIC_PASSWORD'] ?? '',
      remoteDir:
          'essais/${DateTime.now().microsecondsSinceEpoch}-${n++}/espace',
      nextcloud: false,
      trustedCertificate: trust ? (trusted ?? cert) : null,
    ),
  );

  contract('WebDavBackend (serveur quelconque)', () async => create());

  if (cert != null) {
    test('certificat auto-signé non accepté : empreinte proposée', () async {
      await expectLater(
        create(trust: false).checkConnection(),
        throwsA(
          isA<UntrustedCertificateException>().having(
            (e) => e.fingerprint,
            'fingerprint',
            cert,
          ),
        ),
      );
    });

    test('certificat différent de celui accepté : refus', () async {
      await expectLater(
        create(trusted: 'AA:BB').checkConnection(),
        throwsA(
          isA<StorageException>().having(
            (e) => e.message,
            'message',
            contains('a changé'),
          ),
        ),
      );
    });
  }

  test('mot de passe refusé : message sans Nextcloud', () async {
    await expectLater(
      create(password: 'mauvais').checkConnection(),
      throwsA(
        isA<StorageException>().having(
          (e) => e.message,
          'message',
          allOf(contains('mot de passe'), isNot(contains('Nextcloud'))),
        ),
      ),
    );
  });

  test('WebDAV : deux appareils synchronisés par le contrôleur', () async {
    final config = AccountConfig(
      type: ConnectorType.webdav,
      serverUrl: url,
      username: env['WEBDAV_GENERIC_USER'] ?? '',
      remoteDir: 'essais/controleur-${DateTime.now().microsecondsSinceEpoch}',
      hostKeyFingerprint: cert,
      pseudo: 'Alyx',
    );
    final secrets = AccountSecrets(password: env['WEBDAV_GENERIC_PASSWORD']);
    final (pc, pcSync) = await newApp();
    await pc.addItem(ItemKind.task, 'Tâche du PC');
    expect(await pcSync.connect(config, secrets), isTrue);
    expect(pcSync.lastError, isNull);
    expect(pcSync.config!.summary, startsWith('Alyx · WebDAV · '));
    final (phone, phoneSync) = await newApp();
    expect(await phoneSync.connect(config, secrets), isFalse);
    expect(phone.openTasks.single.title, 'Tâche du PC');
    await pcSync.disconnect();
    await phoneSync.disconnect();
  });
}
