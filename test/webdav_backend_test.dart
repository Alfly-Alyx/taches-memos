import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/storage/storage_backend.dart';
import 'package:taches_memos/sync/account.dart';
import 'package:taches_memos/storage/webdav_backend.dart';

import 'helpers.dart';
import 'storage_test.dart' show contract;

/// Tests sur un vrai serveur WebDAV (ignorés sans variables), par exemple
/// wsgidav ou Nextcloud :
///   WEBDAV_TEST_URL=http://127.0.0.1:8090 WEBDAV_TEST_USER=alice
///   WEBDAV_TEST_PASSWORD=… flutter test test/webdav_backend_test.dart
void main() {
  test('adresse WebDAV déduite de l\'adresse Nextcloud', () {
    WebDavSettings s(String url) =>
        WebDavSettings(serverUrl: url, username: 'jo b', password: 'x');
    expect(
      s('cloud.exemple.fr').davBase.toString(),
      'https://cloud.exemple.fr/remote.php/dav/files/jo%20b/',
    );
    expect(
      s('https://exemple.fr/nextcloud/').davBase.toString(),
      'https://exemple.fr/nextcloud/remote.php/dav/files/jo%20b/',
    );
    expect(
      s('https://exemple.fr/remote.php/dav/files/autre').davBase.toString(),
      'https://exemple.fr/remote.php/dav/files/autre/',
    );
  });

  final env = Platform.environment;
  final url = env['WEBDAV_TEST_URL'];
  if (url == null) {
    test('WebDAV réel', () {}, skip: 'WEBDAV_TEST_URL non défini');
    return;
  }
  var n = 0;
  WebDavBackend create({String? password}) => WebDavBackend(
    WebDavSettings(
      serverUrl: url,
      username: env['WEBDAV_TEST_USER'] ?? '',
      password: password ?? env['WEBDAV_TEST_PASSWORD'] ?? '',
      remoteDir:
          'essais/${DateTime.now().microsecondsSinceEpoch}-${n++}/espace',
    ),
  );

  contract('WebDavBackend', () async => create());

  test('mot de passe refusé : message clair', () async {
    await expectLater(
      create(password: 'mauvais').checkConnection(),
      throwsA(
        isA<StorageException>().having(
          (e) => e.message,
          'message',
          contains('mot de passe'),
        ),
      ),
    );
  });

  test('serveur injoignable : message clair', () async {
    final b = WebDavBackend(
      const WebDavSettings(
        serverUrl: 'http://127.0.0.1:1',
        username: 'a',
        password: 'b',
      ),
    );
    await expectLater(b.checkConnection(), throwsA(isA<StorageException>()));
  });

  test('Nextcloud : deux appareils synchronisés par le contrôleur', () async {
    final config = AccountConfig(
      type: ConnectorType.nextcloud,
      serverUrl: url,
      username: env['WEBDAV_TEST_USER'] ?? '',
      remoteDir: 'essais/controleur-${DateTime.now().microsecondsSinceEpoch}',
    );
    final secrets = AccountSecrets(password: env['WEBDAV_TEST_PASSWORD']);
    final (pc, pcSync) = await newApp();
    await pc.addItem(ItemKind.task, 'Tâche du PC');
    expect(await pcSync.connect(config, secrets, 'phrase commune'), isTrue);
    expect(pcSync.config!.summary, startsWith('Nextcloud · '));
    final (phone, phoneSync) = await newApp();
    expect(await phoneSync.connect(config, secrets, 'phrase commune'), isFalse);
    expect(phone.openTasks.single.title, 'Tâche du PC');
  });
}
