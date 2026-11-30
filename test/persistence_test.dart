import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:taches_memos/data/database.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/state/app_state.dart';

void main() {
  test(
    'les données et l\'identifiant d\'appareil survivent à la réouverture',
    () async {
      sqfliteFfiInit();
      final dir = await Directory.systemTemp.createTemp('taches');
      final path = p.join(dir.path, 'test.db');

      final db1 = await AppDatabase.open(databaseFactoryFfiNoIsolate, path);
      final s1 = AppState(db1);
      await s1.load();
      await s1.createList('Maison');
      final t = await s1.addItem(ItemKind.task, 'Réparer');
      final m = await s1.addItem(ItemKind.memo, 'Notice');
      await s1.link(t, m);
      await s1.updateItem(t, (i) {
        i.dueDate = '2026-12-24';
        i.importance = Importance.high;
        i.estimateMinutes = 90;
      });
      final device = s1.deviceId;
      await db1.close();

      final db2 = await AppDatabase.open(databaseFactoryFfiNoIsolate, path);
      final s2 = AppState(db2);
      await s2.load();
      expect(s2.deviceId, device);
      expect(s2.lists.single.name, 'Maison');
      final t2 = s2.itemById(t.id)!;
      expect(t2.dueDate, '2026-12-24');
      expect(t2.importance, Importance.high);
      expect(t2.estimateMinutes, 90);
      expect(s2.linkedItems(t2).single.title, 'Notice');
      await db2.close();
      await dir.delete(recursive: true);
    },
  );
}
