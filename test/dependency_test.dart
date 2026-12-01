import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:taches_memos/data/database.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/state/app_state.dart';
import 'package:taches_memos/storage/memory_backend.dart';

import 'helpers.dart';
import 'sync_test.dart' show Device;

void main() {
  test('dépendances : blocage, tri, cycles refusés', () async {
    final s = await newState();
    final a = await s.addItem(ItemKind.task, 'A : commander les pièces');
    final b = await s.addItem(ItemKind.task, 'B : réparer');
    final c = await s.addItem(ItemKind.task, 'C : facturer');
    final memo = await s.addItem(ItemKind.memo, 'Mémo');
    await s.updateItem(b, (i) => i.importance = Importance.high);

    expect(await s.addDependency(b, a), isTrue);
    expect(await s.addDependency(c, b), isTrue);
    expect(await s.addDependency(a, c), isFalse, reason: 'cycle A→C→B→A');
    expect(await s.addDependency(a, a), isFalse);
    expect(await s.addDependency(a, memo), isFalse);

    expect(s.isBlocked(b), isTrue);
    expect(s.dependenciesOf(c).single.id, b.id);
    expect(s.dependentsOf(a).single.id, b.id);
    // B est importante mais bloquée : A passe devant.
    expect(s.openTasks.map((t) => t.title).first, startsWith('A'));
    expect(s.dependencyCandidates(a, '').map((t) => t.id), isEmpty);

    await s.toggleDone(a);
    expect(s.isBlocked(b), isFalse);
    expect(s.openTasks.first.id, b.id);

    await s.removeDependency(c, b);
    expect(s.dependenciesOf(c), isEmpty);
    await s.deleteItem(a);
    expect(s.dependenciesOf(b), isEmpty);
  });

  test('les dépendances se synchronisent', () async {
    final backend = MemoryBackend();
    final d1 = await Device.create(backend);
    final d2 = await Device.create(backend);
    final a = await d1.state.addItem(ItemKind.task, 'A');
    final b = await d1.state.addItem(ItemKind.task, 'B');
    await d1.state.addDependency(b, a);
    await d1.sync();
    await d2.sync();
    final b2 = d2.state.itemById(b.id)!;
    expect(d2.state.dependenciesOf(b2).single.title, 'A');
  });

  test('migration d\'une base version 2 vers 3', () async {
    sqfliteFfiInit();
    final dir = await Directory.systemTemp.createTemp('migration');
    addTearDown(() => dir.delete(recursive: true));
    final path = p.join(dir.path, 'v2.db');
    // Base telle que créée par la version 2 (sans table deps).
    final old = await databaseFactoryFfiNoIsolate.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 2,
        onCreate: (db, _) async {
          await db.execute(
            'CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
          );
          for (final t in ['lists', 'links']) {
            await db.execute(
              t == 'lists'
                  ? 'CREATE TABLE lists (id TEXT PRIMARY KEY, name TEXT NOT NULL, position INTEGER NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, updated_by TEXT NOT NULL, deleted INTEGER NOT NULL DEFAULT 0, dirty INTEGER NOT NULL DEFAULT 1)'
                  : 'CREATE TABLE links (id TEXT PRIMARY KEY, a_id TEXT NOT NULL, b_id TEXT NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, updated_by TEXT NOT NULL, deleted INTEGER NOT NULL DEFAULT 0, dirty INTEGER NOT NULL DEFAULT 1)',
            );
          }
          await db.execute(
            "CREATE TABLE items (id TEXT PRIMARY KEY, kind TEXT NOT NULL, list_id TEXT, title TEXT NOT NULL, body TEXT NOT NULL DEFAULT '', done INTEGER NOT NULL DEFAULT 0, due_date TEXT, importance INTEGER NOT NULL DEFAULT 0, estimate_minutes INTEGER, position INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, updated_by TEXT NOT NULL, completed_at INTEGER, deleted INTEGER NOT NULL DEFAULT 0, dirty INTEGER NOT NULL DEFAULT 1)",
          );
          await db.insert('items', {
            'id': 'x',
            'kind': 'task',
            'title': 'Ancienne',
            'created_at': 1,
            'updated_at': 1,
            'updated_by': 'd',
          });
        },
      ),
    );
    await old.close();

    final db = await AppDatabase.open(databaseFactoryFfiNoIsolate, path);
    final s = AppState(db);
    await s.load();
    final t = s.itemById('x')!;
    final n = await s.addItem(ItemKind.task, 'Nouvelle');
    expect(await s.addDependency(n, t), isTrue);
    await db.close();
  });
}
