import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/state/app_state.dart';
import 'package:taches_memos/sync/account.dart';
import 'package:taches_memos/sync/crypto.dart';
import 'package:taches_memos/sync/space.dart';
import 'package:taches_memos/sync/sync_controller.dart';

import 'helpers.dart';

const pass = 'phrase secrète commune';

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
      await pcSync.connect(local(dir.path), const AccountSecrets(), pass),
      isTrue,
    );
    expect(pcSync.status, SyncStatus.idle);
    expect(pcSync.lastReport!.sent, 1);
    expect(File('${dir.path}/espace.json').existsSync(), isTrue);

    final (phone, phoneSync) = await newApp();
    await phone.addItem(ItemKind.memo, 'Mémo du téléphone');
    expect(
      await phoneSync.connect(local(dir.path), const AccountSecrets(), pass),
      isFalse,
    );
    expect(phone.openTasks.single.title, 'Tâche du PC');

    await pcSync.syncNow();
    expect(pc.memos.single.title, 'Mémo du téléphone');
  });

  test('mauvaise phrase secrète : refus, rien n\'est enregistré', () async {
    final dir = await tempDir();
    final (_, a) = await newApp();
    await a.connect(local(dir.path), const AccountSecrets(), pass);
    final (_, b) = await newApp();
    await expectLater(
      b.connect(local(dir.path), const AccountSecrets(), 'autre phrase'),
      throwsA(isA<SpaceException>()),
    );
    expect(b.config, isNull);
    expect(b.status, SyncStatus.notConfigured);
  });

  test('dossier inexistant : erreur lisible', () async {
    final (_, c) = await newApp();
    await expectLater(
      c.connect(
        local('/dossier/qui/n/existe/pas'),
        const AccountSecrets(),
        pass,
      ),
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
      pass,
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
    await c.connect(local(dir1.path), const AccountSecrets(), pass);
    await c.disconnect();
    await c.connect(local(dir2.path), const AccountSecrets(), pass);
    expect(c.lastReport!.sent, 1);
  });

  test('erreur pendant la synchronisation : état « erreur »', () async {
    final dir = await tempDir();
    final (state, c) = await newApp();
    await c.connect(local(dir.path), const AccountSecrets(), pass);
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
}
