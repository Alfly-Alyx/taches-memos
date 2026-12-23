import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/state/app_state.dart';
import 'package:taches_memos/storage/storage_backend.dart';
import 'package:taches_memos/sync/account.dart';
import 'package:taches_memos/sync/crypto.dart';
import 'package:taches_memos/sync/sync_controller.dart';

import 'helpers.dart';

AccountConfig local(String dir) =>
    AccountConfig(type: ConnectorType.localFolder, localDir: dir);

Future<Directory> tempDir() async {
  final d = await Directory.systemTemp.createTemp('espace');
  addTearDown(() => d.delete(recursive: true));
  return d;
}

void main() {
  test('PC crée l\'espace, le téléphone le rejoint et reçoit tout', () async {
    final dir = await tempDir();
    final (pc, pcSync) = await newApp();
    await pc.addItem(ItemKind.task, 'Tâche du PC');
    expect(
      await pcSync.connect(local(dir.path), const AccountSecrets()),
      isTrue,
    );
    expect(pcSync.status, SyncStatus.idle);
    expect(pcSync.lastReport!.sent, 1);
    expect(File('${dir.path}/espace.json').existsSync(), isTrue);

    final (phone, phoneSync) = await newApp();
    await phone.addItem(ItemKind.memo, 'Mémo du téléphone');
    expect(
      await phoneSync.connect(local(dir.path), const AccountSecrets()),
      isFalse,
    );
    expect(phone.openTasks.single.title, 'Tâche du PC');

    await pcSync.syncNow();
    expect(pc.memos.single.title, 'Mémo du téléphone');
  });

  test('pseudos : chaque personne a son espace sur le même serveur', () async {
    final dir = await tempDir();
    AccountConfig as(String pseudo) => AccountConfig(
      type: ConnectorType.localFolder,
      localDir: dir.path,
      pseudo: pseudo,
    );
    final (lea, leaSync) = await newApp();
    await lea.addItem(ItemKind.task, 'Tâche de Léa');
    expect(await leaSync.connect(as('Léa'), const AccountSecrets()), isTrue);
    final (paul, paulSync) = await newApp();
    await paul.addItem(ItemKind.task, 'Tâche de Paul');
    expect(await paulSync.connect(as('Paul'), const AccountSecrets()), isTrue);
    expect(leaSync.config!.spaceId, isNot(paulSync.config!.spaceId));

    // Deuxième appareil de Léa : il retrouve ses données, pas celles de Paul.
    final (lea2, lea2Sync) = await newApp();
    expect(await lea2Sync.connect(as('LÉA'), const AccountSecrets()), isFalse);
    expect(lea2.openTasks.map((t) => t.title), ['Tâche de Léa']);
    await paulSync.syncNow();
    expect(paul.openTasks.map((t) => t.title), ['Tâche de Paul']);

    expect(File('${dir.path}/personnes/lea/espace.json').existsSync(), isTrue);
    expect(File('${dir.path}/personnes/paul/espace.json').existsSync(), isTrue);
    expect(File('${dir.path}/espace.json').existsSync(), isFalse);
  });

  test('pseudo sans lettre ni chiffre : refusé', () async {
    final dir = await tempDir();
    final (_, c) = await newApp();
    await expectLater(
      c.connect(
        AccountConfig(
          type: ConnectorType.localFolder,
          localDir: dir.path,
          pseudo: '…',
        ),
        const AccountSecrets(),
      ),
      throwsA(isA<StorageException>()),
    );
    expect(c.config, isNull);
  });

  test('secret d\'accès : stable, propre à chaque moyen de connexion', () {
    final sftp = AccountConfig(type: ConnectorType.sftp, host: 'h');
    final key = AccountConfig(
      type: ConnectorType.sftp,
      host: 'h',
      auth: SftpAuth.privateKey,
    );
    expect(
      accessSecret(sftp, const AccountSecrets(password: 'a')),
      accessSecret(sftp, const AccountSecrets(password: 'a')),
    );
    expect(
      accessSecret(sftp, const AccountSecrets(password: 'a')),
      isNot(accessSecret(sftp, const AccountSecrets(password: 'b'))),
    );
    expect(
      accessSecret(key, const AccountSecrets(privateKey: 'K\r\nL\r\n')),
      accessSecret(key, const AccountSecrets(privateKey: 'K\nL')),
    );
  });

  test('dossier inexistant : erreur lisible', () async {
    final (_, c) = await newApp();
    await expectLater(
      c.connect(local('/dossier/qui/n/existe/pas'), const AccountSecrets()),
      throwsA(predicate((e) => e.toString().contains('n\'existe pas'))),
    );
  });

  test('le compte est retrouvé au redémarrage, puis déconnecté', () async {
    final dir = await tempDir();
    final db = await newDb();
    final secrets = MemorySecretStore();
    // Simule un lancement de l'application sur la même base et les mêmes
    // secrets qu'au lancement précédent.
    Future<SyncController> start() async {
      final state = AppState(db);
      await state.load();
      final c = SyncController(
        db: db,
        state: state,
        secrets: secrets,
        autoSync: false,
        kdfParams: () => KdfParams.fastForTests(salt: randomBytes(16)),
      );
      await c.init();
      return c;
    }

    final first = await start();
    expect(first.isConfigured, isFalse);
    await first.connect(
      local(dir.path),
      const AccountSecrets(password: 'secret'),
    );
    expect(secrets.values.keys, containsAll(['space_key', 'sftp_password']));

    final second = await start();
    expect(second.isConfigured, isTrue);
    expect(second.config!.localDir, dir.path);
    await second.syncNow();
    expect(second.status, SyncStatus.idle);

    await second.disconnect();
    expect(second.isConfigured, isFalse);
    expect(secrets.values, isEmpty);
    final third = await start();
    expect(third.isConfigured, isFalse);
  });

  test('rejoindre un autre espace renvoie toutes les données', () async {
    final dir1 = await tempDir();
    final dir2 = await tempDir();
    final (state, c) = await newApp();
    await state.addItem(ItemKind.task, 'T');
    await c.connect(local(dir1.path), const AccountSecrets());
    await c.disconnect();
    await c.connect(local(dir2.path), const AccountSecrets());
    expect(c.lastReport!.sent, 1);
  });

  test('erreur pendant la synchronisation : état « erreur »', () async {
    final dir = await tempDir();
    final (state, c) = await newApp();
    await c.connect(local(dir.path), const AccountSecrets());
    await dir.delete(recursive: true);
    await File(dir.path).writeAsString('pas un dossier');
    addTearDown(() async {
      await File(dir.path).delete();
      await dir.create();
    });
    await state.addItem(ItemKind.task, 'T');
    await c.syncNow();
    expect(c.status, SyncStatus.error);
    expect(c.lastError, isNotNull);
  });

  test('fermeture juste après une coche : envoyée avant de quitter', () async {
    final dir = await tempDir();
    final (pc, pcSync) = await newApp();
    final t = await pc.addItem(ItemKind.task, 'Vaisselle');
    await pcSync.connect(local(dir.path), const AccountSecrets());
    final (phone, phoneSync) = await newApp();
    await phoneSync.connect(local(dir.path), const AccountSecrets());
    expect(phone.openTasks.single.title, 'Vaisselle');

    // Coche puis fermeture avant la synchro prévue après la modification.
    await pc.toggleDone(pc.itemById(t.id)!);
    await pcSync.flushBeforeExit();
    await phoneSync.syncNow();
    expect(phone.itemById(t.id)!.done, isTrue);
    expect(phone.openTasks, isEmpty);
  });

  test('fermeture sans rien à envoyer : aucune synchro', () async {
    final dir = await tempDir();
    final (pc, pcSync) = await newApp();
    await pc.addItem(ItemKind.task, 'T');
    await pcSync.connect(local(dir.path), const AccountSecrets());
    final before = pcSync.lastSync;
    await pcSync.flushBeforeExit();
    expect(pcSync.lastSync, before);
  });
}
