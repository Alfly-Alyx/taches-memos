import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:taches_memos/storage/google_drive_backend.dart';
import 'package:taches_memos/storage/oauth.dart';
import 'package:taches_memos/storage/onedrive_backend.dart';
import 'package:taches_memos/storage/storage_backend.dart';

import 'fake_cloud.dart';
import 'storage_test.dart' show contract;

late FakeCloud cloud;

OAuthProvider provider() => OAuthProvider(
  name: 'Essai',
  authorizationEndpoint: Uri.parse('https://connexion.exemple/autoriser'),
  tokenEndpoint: cloud.base.resolve('token'),
  clientId: 'client-test',
  scopes: const ['fichiers'],
);

OAuthSession session() => OAuthSession(provider(), cloud.refreshToken);

void main() {
  setUp(() async => cloud = await FakeCloud.start());
  tearDown(() => cloud.close());

  contract(
    'OneDriveBackend (simulé)',
    () async =>
        OneDriveBackend(session(), apiBase: cloud.base.resolve('v1.0/')),
  );

  contract(
    'GoogleDriveBackend (simulé)',
    () async => GoogleDriveBackend(session(), apiBase: cloud.base),
  );

  test('OneDrive : pagination, dossier d\'application, 429', () async {
    final b = OneDriveBackend(
      session(),
      remoteDir: 'mon espace',
      apiBase: cloud.base.resolve('v1.0/'),
    );
    for (var i = 0; i < 5; i++) {
      await b.write('journaux/d/$i.bin', Uint8List.fromList([i]));
    }
    expect(cloud.graph.keys, contains('mon espace/journaux/d/4.bin'));
    cloud.throttleOnce = true;
    final l = await b.list('journaux');
    expect(l.map((f) => f.path), [
      for (var i = 0; i < 5; i++) 'journaux/d/$i.bin',
    ]);
    expect((await b.read('journaux/d/3.bin'))!.single, 3);
  });

  test(
    'Google Drive : dossiers créés une fois, noms avec apostrophe',
    () async {
      final b = GoogleDriveBackend(session(), apiBase: cloud.base);
      await b.write("d'abord/a.bin", Uint8List.fromList([1]));
      await b.write("d'abord/b.bin", Uint8List.fromList([2]));
      await b.write("d'abord/a.bin", Uint8List.fromList([3]));
      expect(cloud.drivePaths(), [
        "taches-memos/d'abord/a.bin",
        "taches-memos/d'abord/b.bin",
      ]);
      final folders = cloud.drive.values.where((n) => n.data == null);
      expect(folders.length, 2, reason: 'taches-memos et d\'abord');
      // Un autre appareil retrouve les fichiers par leur nom.
      final other = GoogleDriveBackend(session(), apiBase: cloud.base);
      expect((await other.read("d'abord/a.bin"))!.single, 3);
      expect((await other.list('')).length, 2);
    },
  );

  test(
    'jeton : renouvelé, rotation enregistrée, nouvel essai sur 401',
    () async {
      String? saved;
      final s = OAuthSession(
        provider(),
        cloud.refreshToken,
        onRefreshTokenChanged: (t) async => saved = t,
      );
      final b = OneDriveBackend(s, apiBase: cloud.base.resolve('v1.0/'));
      await b.write('a.bin', Uint8List.fromList([1]));
      expect(cloud.tokenRequests, 1);
      expect(saved, cloud.refreshToken);
      // Jeton d'accès refusé par le serveur avant son expiration : un jeton
      // neuf est demandé et la requête est refaite.
      cloud.validToken = 'autre';
      expect((await b.read('a.bin'))!.single, 1);
      expect(cloud.tokenRequests, 2, reason: 'renouvelé après le 401');
      expect(saved, cloud.refreshToken, reason: 'nouvelle rotation');
    },
  );

  test('jeton durable refusé : message « reconnectez »', () async {
    final b = OneDriveBackend(
      OAuthSession(provider(), 'jeton-retiré'),
      apiBase: cloud.base.resolve('v1.0/'),
    );
    await expectLater(
      b.checkConnection(),
      throwsA(
        isA<StorageException>().having(
          (e) => e.message,
          'message',
          contains('reconnectez'),
        ),
      ),
    );
  });

  test('connexion par le navigateur (PKCE, port local)', () async {
    Uri? opened;
    final tokens = await authorizeInBrowser(
      provider(),
      openBrowser: (url) async {
        opened = url;
        final q = url.queryParameters;
        expect(q['code_challenge_method'], 'S256');
        expect(q['redirect_uri'], startsWith('http://127.0.0.1:'));
        // Le « navigateur » revient sur l'adresse locale avec le code.
        final back = Uri.parse(q['redirect_uri']!)
            .replace(queryParameters: {'code': 'code-ok', 'state': q['state']});
        Future(() async {
          final c = HttpClient();
          final r = await (await c.getUrl(back)).close();
          expect(await utf8.decodeStream(r), contains('Connexion réussie'));
          c.close();
        });
      },
    );
    expect(opened!.host, 'connexion.exemple');
    expect(tokens.refreshToken, cloud.refreshToken);
  });

  test('connexion : réponse avec un mauvais état refusée', () async {
    await expectLater(
      authorizeInBrowser(
        provider(),
        openBrowser: (url) async {
          final back = Uri.parse(url.queryParameters['redirect_uri']!)
              .replace(queryParameters: {'code': 'code-ok', 'state': 'faux'});
          Future(() async {
            final c = HttpClient();
            await (await c.getUrl(back)).close();
            c.close();
          });
        },
      ),
      throwsA(isA<StorageException>()),
    );
  });

  test('sans identifiant d\'application : message clair', () async {
    await expectLater(
      authorizeInBrowser(
        OAuthProvider(
          name: 'Microsoft',
          authorizationEndpoint: Uri.parse('https://x.exemple/a'),
          tokenEndpoint: Uri.parse('https://x.exemple/t'),
          clientId: '',
          scopes: const [],
        ),
        openBrowser: (_) async {},
      ),
      throwsA(
        isA<StorageException>().having(
          (e) => e.message,
          'message',
          contains('non configurée'),
        ),
      ),
    );
  });
}
