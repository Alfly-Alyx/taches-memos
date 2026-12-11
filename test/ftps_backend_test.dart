import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/storage/ftps_backend.dart';
import 'package:taches_memos/storage/storage_backend.dart';
import 'package:taches_memos/storage/tls_trust.dart';
import 'package:taches_memos/sync/account.dart';

import 'helpers.dart';
import 'storage_test.dart' show contract;

/// Tests sur un vrai serveur FTPS (ignorés sans variables), par exemple
/// pyftpdlib (TLS_FTPHandler) avec un certificat auto-signé :
///   FTPS_TEST_HOST=127.0.0.1 FTPS_TEST_PORT=2121 FTPS_TEST_USER=alice
///   FTPS_TEST_PASSWORD=… FTPS_TEST_CERT=AB:CD:… (empreinte SHA-256)
///   [FTPS_TEST_IMPLICIT_PORT=9990] [FTPS_TEST_REUSE_PORT=2221]
///   flutter test test/ftps_backend_test.dart
/// FTPS_TEST_REUSE_PORT : même serveur, mais qui exige la reprise de session
/// TLS (vsftpd avec require_ssl_reuse=YES).
void main() {
  group('analyse des listes', () {
    test('MLSD', () {
      final e = parseMlsd(
        'type=cdir;modify=20261211103000; .\r\n'
        'type=pdir;modify=20261211103000; ..\r\n'
        'type=file;size=12;modify=20261211103005; a b.bin\r\n'
        'type=dir;modify=20261211103000; journaux\r\n'
        'Type=File;Size=3;Modify=20261211103005.123; c.bin\r\n',
      );
      expect(e.map((x) => (x.name, x.isDir, x.size)), [
        ('a b.bin', false, 12),
        ('journaux', true, 0),
        ('c.bin', false, 3),
      ]);
      expect(e.first.modified, DateTime.utc(2026, 12, 11, 10, 30, 5));
    });

    test('LIST (format Unix)', () {
      final e = parseList(
        'drwxr-xr-x   2 alice users     4096 Dec 11 10:30 journaux\r\n'
        '-rw-r--r--   1 alice users       12 Dec 11 10:30 a b.bin\r\n'
        'lrwxrwxrwx   1 alice users        5 Jan  2  2025 lien -> cible\r\n'
        'total 12\r\n',
      );
      expect(e.map((x) => (x.name, x.isDir, x.size)), [
        ('journaux', true, 4096),
        ('a b.bin', false, 12),
        ('lien', false, 5),
      ]);
    });
  });

  test('serveur injoignable : message clair', () async {
    final b = FtpsBackend(
      const FtpsSettings(
        host: '127.0.0.1',
        port: 1,
        username: 'a',
        password: 'b',
      ),
    );
    await expectLater(
      b.checkConnection(),
      throwsA(
        isA<StorageException>().having(
          (e) => e.message,
          'message',
          contains('injoignable'),
        ),
      ),
    );
  });

  final env = Platform.environment;
  final host = env['FTPS_TEST_HOST'];
  if (host == null) {
    test('FTPS réel', () {}, skip: 'FTPS_TEST_HOST non défini');
    return;
  }
  final port = int.parse(env['FTPS_TEST_PORT'] ?? '21');
  final implicitPort = int.tryParse(env['FTPS_TEST_IMPLICIT_PORT'] ?? '');
  final cert = env['FTPS_TEST_CERT'];
  var n = 0;
  FtpsBackend create({
    String? password,
    bool implicit = false,
    String? trusted,
    bool trust = true,
  }) => FtpsBackend(
    FtpsSettings(
      host: host,
      port: implicit ? implicitPort! : port,
      username: env['FTPS_TEST_USER'] ?? '',
      password: password ?? env['FTPS_TEST_PASSWORD'] ?? '',
      remoteDir:
          'essais/${DateTime.now().microsecondsSinceEpoch}-${n++}/espace',
      implicitTls: implicit,
      trustedCertificate: trust ? (trusted ?? cert) : null,
    ),
  );

  contract('FtpsBackend explicite', () async => create());
  if (implicitPort != null) {
    contract('FtpsBackend implicite', () async => create(implicit: true));
  }

  test('fichier plus gros qu\'un paquet réseau, octets quelconques', () async {
    final b = create();
    final data = Uint8List.fromList(
      List.generate(300000, (i) => (i * 7919) & 0xff),
    );
    await b.write('gros.bin', data);
    expect(await b.read('gros.bin'), data);
    await b.close();
  });

  test('connexion coupée par le serveur : reconnexion transparente', () async {
    final b = create();
    await b.write('a.bin', Uint8List.fromList([1, 2, 3]));
    await b.debugDropConnection();
    expect(await b.read('a.bin'), [1, 2, 3]);
    await b.close();
  });

  test('certificat auto-signé non accepté : empreinte proposée', () async {
    await expectLater(
      create(trust: false).checkConnection(),
      throwsA(
        isA<UntrustedCertificateException>()
            .having((e) => e.host, 'host', host)
            .having((e) => e.fingerprint, 'fingerprint', cert ?? isNotEmpty),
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

  final reusePort = int.tryParse(env['FTPS_TEST_REUSE_PORT'] ?? '');
  if (reusePort != null) {
    test('reprise de session TLS exigée : message clair', () async {
      final b = FtpsBackend(
        FtpsSettings(
          host: host,
          port: reusePort,
          username: env['FTPS_TEST_USER'] ?? '',
          password: env['FTPS_TEST_PASSWORD'] ?? '',
          remoteDir: 'essais/reprise-${DateTime.now().microsecondsSinceEpoch}',
          trustedCertificate: cert,
        ),
      );
      await expectLater(
        b.checkConnection(),
        throwsA(
          isA<StorageException>().having(
            (e) => e.message,
            'message',
            contains('reprise de la session TLS'),
          ),
        ),
      );
      await b.close();
    });
  }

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

  test('FTPS : deux appareils synchronisés par le contrôleur', () async {
    final config = AccountConfig(
      type: ConnectorType.ftps,
      host: host,
      port: port,
      username: env['FTPS_TEST_USER'] ?? '',
      remoteDir: 'essais/controleur-${DateTime.now().microsecondsSinceEpoch}',
      hostKeyFingerprint: cert,
      pseudo: 'Alyx',
    );
    final secrets = AccountSecrets(password: env['FTPS_TEST_PASSWORD']);
    final (pc, pcSync) = await newApp();
    await pc.addItem(ItemKind.task, 'Tâche du PC');
    expect(await pcSync.connect(config, secrets), isTrue);
    expect(pcSync.config!.summary, startsWith('Alyx · FTPS · '));
    expect(pcSync.config!.hostKeyFingerprint, cert);
    expect(pcSync.lastError, isNull);
    final (phone, phoneSync) = await newApp();
    expect(await phoneSync.connect(config, secrets), isFalse);
    expect(phone.openTasks.single.title, 'Tâche du PC');
    await pcSync.disconnect();
    await phoneSync.disconnect();
  });
}
