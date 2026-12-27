import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/sync/account.dart';
import 'package:taches_memos/sync/crypto.dart';
import 'package:taches_memos/sync/settings_backup.dart';

import 'helpers.dart';

void main() {
  final kdf = KdfParams.fastForTests(salt: randomBytes(16));

  test('réglages, comptes et mots de passe retrouvés ailleurs', () async {
    final db = await newDb();
    final secrets = MemorySecretStore();
    await db.setMeta('ui_accent', 'blue');
    await db.setMeta(
      'ai_config',
      jsonEncode({'mode': 'embedded', 'model_path': '/x.gguf', 'threads': 3}),
    );
    await db.setMeta('account', '{"type":"sftp","host":"h"}');
    await db.setMeta('sync_space_id', 'espace');
    await db.setMeta('supports', '[{"key":"todoist:1"}]');
    await db.setMeta('device_id', 'ancien');
    await secrets.write('sftp_password', 'secret-sftp');
    await secrets.write('space_key', 'cle');
    await secrets.write('support:todoist:1:secret', 'jeton');
    final file = await SettingsBackup(
      db,
      secrets,
    ).export('motdepasse', kdf: kdf);
    final text = utf8.decode(file);
    for (final s in ['secret-sftp', 'jeton', '"h"', 'espace']) {
      expect(text, isNot(contains(s)), reason: 'chiffré');
    }

    final db2 = await newDb();
    final secrets2 = MemorySecretStore();
    final avant = await db2.getMeta('device_id');
    await SettingsBackup(db2, secrets2).restore(file, 'motdepasse');
    expect(await db2.getMeta('ui_accent'), 'blue');
    expect(await db2.getMeta('account'), '{"type":"sftp","host":"h"}');
    expect(await db2.getMeta('sync_space_id'), 'espace');
    expect(await db2.getMeta('device_id'), avant, reason: 'nouvel appareil');
    expect(jsonDecode((await db2.getMeta('ai_config'))!), {
      'mode': 'embedded',
      'threads': 3,
    });
    expect(secrets2.values, secrets.values);
  });

  test('mauvais mot de passe ou autre fichier : rien ne change', () async {
    final db = await newDb();
    await db.setMeta('ui_accent', 'blue');
    final file = await SettingsBackup(
      db,
      MemorySecretStore(),
    ).export('motdepasse', kdf: kdf);
    final db2 = await newDb();
    final b = SettingsBackup(db2, MemorySecretStore());
    for (final (f, p) in [(file, 'autre'), (utf8.encode('{}'), 'x')]) {
      await expectLater(
        b.restore(f, p),
        throwsA(isA<SettingsBackupException>()),
      );
    }
    expect(await db2.getMeta('ui_accent'), isNull);
  });

  test('réinstallation : le compte repart seul et les tâches '
      'reviennent', () async {
    final dir = await Directory.systemTemp.createTemp('espace');
    addTearDown(() => dir.delete(recursive: true));
    final (old, oldSync) = await newApp();
    await old.addItem(ItemKind.task, 'Impôts');
    await oldSync.connect(
      AccountConfig(type: ConnectorType.localFolder, localDir: dir.path),
      const AccountSecrets(),
    );
    final file = await SettingsBackup(
      oldSync.db,
      oldSync.secrets,
    ).export('motdepasse', kdf: kdf);

    final (state, sync) = await newApp();
    await SettingsBackup(sync.db, sync.secrets).restore(file, 'motdepasse');
    await sync.init();
    expect(sync.isConfigured, isTrue);
    await sync.syncNow();
    expect(sync.lastError, isNull);
    expect(state.openTasks.single.title, 'Impôts');

    // Et dans l'autre sens, une tâche ajoutée ici repart bien.
    await state.addItem(ItemKind.task, 'Dentiste');
    await sync.syncNow();
    await oldSync.syncNow();
    expect(old.openTasks, hasLength(2));
  });
}
