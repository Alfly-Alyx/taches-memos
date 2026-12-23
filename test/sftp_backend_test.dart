// Tests du connecteur SFTP contre un vrai serveur.
//
// Ignorés si la variable SFTP_TEST_HOST n'est pas définie. Variables :
//   SFTP_TEST_HOST, SFTP_TEST_PORT, SFTP_TEST_USER, SFTP_TEST_PASSWORD,
//   SFTP_TEST_KEY_FILE (clé privée facultative, au format OpenSSH/PEM),
//   SFTP_TEST_ROOT (dossier inscriptible où créer les dossiers de test).
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/storage/sftp_backend.dart';
import 'package:taches_memos/storage/storage_backend.dart';

import 'storage_test.dart' show contract;
import 'sync_test.dart' show Device;

final env = Platform.environment;
final host = env['SFTP_TEST_HOST'];

SftpSettings settings(
  String dir, {
  bool useKey = false,
  String? password,
  String? fingerprint,
}) => SftpSettings(
  host: host!,
  port: int.parse(env['SFTP_TEST_PORT'] ?? '22'),
  username: env['SFTP_TEST_USER']!,
  remoteDir: dir,
  password: useKey ? null : (password ?? env['SFTP_TEST_PASSWORD']),
  privateKeyPem: useKey
      ? File(env['SFTP_TEST_KEY_FILE']!).readAsStringSync()
      : null,
  hostKeyFingerprint: fingerprint,
);

String uniqueDir() {
  final root = env['SFTP_TEST_ROOT'];
  final name = 'tm-test-${Random().nextInt(1 << 32)}/espace';
  return root == null ? name : '$root/$name';
}

void main() {
  final skip = host == null ? 'SFTP_TEST_HOST non défini' : null;

  group('SFTP', skip: skip, () {
    contract('SftpBackend (mot de passe)', () async {
      final b = SftpBackend(settings(uniqueDir()));
      addTearDown(b.close);
      return b;
    });

    test('authentification par clé', () async {
      final b = SftpBackend(settings(uniqueDir(), useKey: true));
      addTearDown(b.close);
      await b.checkConnection();
    }, skip: env['SFTP_TEST_KEY_FILE'] == null ? 'pas de clé' : null);

    test('mauvais mot de passe : message clair', () async {
      final b = SftpBackend(settings(uniqueDir(), password: 'faux'));
      addTearDown(b.close);
      await expectLater(
        b.checkConnection(),
        throwsA(
          isA<StorageException>().having(
            (e) => e.message,
            'message',
            contains('refusés'),
          ),
        ),
      );
    });

    test('empreinte du serveur mémorisée puis vérifiée', () async {
      String? seen;
      final first = SftpBackend(
        settings(uniqueDir()),
        onNewHostKey: (fp) => seen = fp,
      );
      await first.checkConnection();
      await first.close();
      expect(seen, isNotNull);

      final ok = SftpBackend(settings(uniqueDir(), fingerprint: seen));
      await ok.checkConnection();
      await ok.close();

      final bad = SftpBackend(
        settings(
          uniqueDir(),
          fingerprint: 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
        ),
      );
      await expectLater(
        bad.checkConnection(),
        throwsA(
          isA<StorageException>().having(
            (e) => e.message,
            'message',
            contains('identité du serveur'),
          ),
        ),
      );
      await bad.close();
    });

    test('synchronisation de bout en bout entre deux appareils', () async {
      final dir = uniqueDir();
      final backendA = SftpBackend(settings(dir));
      final backendB = SftpBackend(settings(dir));
      addTearDown(backendA.close);
      addTearDown(backendB.close);
      final a = await Device.create(backendA);
      final b = await Device.create(backendB);
      final t = await a.state.addItem(ItemKind.task, 'Via SFTP');
      await a.sync();
      await b.sync();
      expect(b.state.itemById(t.id)?.title, 'Via SFTP');
    });

    test('connexion fermée par le serveur : reconnexion sans erreur', () async {
      final b = SftpBackend(settings(uniqueDir()));
      addTearDown(b.close);
      await b.write('a/1.bin', Uint8List.fromList([1, 2, 3]));
      // Canal fermé pendant l'inactivité (« SFTP channel closed »).
      b.simulateServerClosedChannel();
      expect((await b.list('a')).map((f) => f.path), ['a/1.bin']);
      b.simulateServerClosedChannel();
      await b.write('a/2.bin', Uint8List.fromList([4]));
      expect(await b.read('a/2.bin'), [4]);
    });
  });
}
