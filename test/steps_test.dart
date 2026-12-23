import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:taches_memos/data/database.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/state/app_state.dart';
import 'package:taches_memos/storage/memory_backend.dart';

import 'helpers.dart';
import 'sync_test.dart' show Device;
import 'widget_test.dart' show pumpApp;

void main() {
  test('étapes : ajouter, cocher, renommer, déplacer, supprimer', () async {
    final s = await newState();
    final t = await s.addItem(ItemKind.task, 'Déménager');
    expect(await s.addStep(t, '   '), isNull);
    final a = (await s.addStep(t, 'Cartons'))!;
    await s.addSteps(t, ['Camion', ' ', 'Ménage']);
    expect(t.steps.map((x) => x.title), ['Cartons', 'Camion', 'Ménage']);

    await s.toggleStep(t, a.id);
    expect(t.stepsDone, 1);
    await s.renameStep(t, a.id, 'Faire les cartons');
    expect(t.steps.first.title, 'Faire les cartons');

    await s.moveStep(t, 0, 2);
    expect(t.steps.map((x) => x.title), [
      'Camion',
      'Ménage',
      'Faire les cartons',
    ]);
    await s.moveStep(t, 2, 0);
    expect(t.steps.first.title, 'Faire les cartons');

    await s.renameStep(t, a.id, '');
    expect(t.steps, hasLength(2), reason: 'titre vidé : étape supprimée');
    await s.removeStep(t, t.steps.first.id);
    expect(t.steps.single.title, 'Ménage');

    s.setFilterText('menage');
    expect(
      s.shownOpenTasks.single,
      t,
      reason: 'le filtre cherche aussi les étapes',
    );
  });

  test('étapes conservées à la réouverture (base mise à jour)', () async {
    sqfliteFfiInit();
    final dir = await Directory.systemTemp.createTemp('etapes');
    addTearDown(() => dir.delete(recursive: true));
    final path = p.join(dir.path, 't.db');
    final db1 = await AppDatabase.open(databaseFactoryFfiNoIsolate, path);
    final s1 = AppState(db1);
    await s1.load();
    final t = await s1.addItem(ItemKind.task, 'Préparer le voyage');
    await s1.addSteps(t, ['Passeport', 'Billets']);
    await s1.toggleStep(t, t.steps.last.id);
    await db1.close();

    final db2 = await AppDatabase.open(databaseFactoryFfiNoIsolate, path);
    final s2 = AppState(db2);
    await s2.load();
    final t2 = s2.itemById(t.id)!;
    expect(t2.steps.map((x) => x.title), ['Passeport', 'Billets']);
    expect(t2.steps.map((x) => x.done), [false, true]);
    await db2.close();
  });

  test('base existante (version 4) : colonne des étapes ajoutée', () async {
    sqfliteFfiInit();
    final dir = await Directory.systemTemp.createTemp('etapes-v4');
    addTearDown(() => dir.delete(recursive: true));
    final path = p.join(dir.path, 't.db');
    final db1 = await AppDatabase.open(databaseFactoryFfiNoIsolate, path);
    final s1 = AppState(db1);
    await s1.load();
    final t = await s1.addItem(ItemKind.task, 'Ancienne tâche');
    await db1.close();
    // Retour au schéma 4, comme sur un PC qui a l'ancienne version.
    final raw = await databaseFactoryFfiNoIsolate.openDatabase(path);
    await raw.execute('ALTER TABLE items DROP COLUMN steps');
    await raw.execute('ALTER TABLE items DROP COLUMN field_times');
    for (final t in ['refs', 'remote_state', 'sent_rows']) {
      await raw.execute('DROP TABLE $t');
    }
    await raw.setVersion(4);
    await raw.close();

    final db2 = await AppDatabase.open(databaseFactoryFfiNoIsolate, path);
    final s2 = AppState(db2);
    await s2.load();
    final t2 = s2.itemById(t.id)!;
    expect(t2.steps, isEmpty);
    await s2.addStep(t2, 'Nouvelle étape');
    await db2.close();
  });

  test('étapes synchronisées entre deux appareils', () async {
    final backend = MemoryBackend();
    final a = await Device.create(backend);
    final b = await Device.create(backend);
    final t = await a.state.addItem(ItemKind.task, 'Repeindre la chambre');
    await a.state.addSteps(t, ['Acheter la peinture', 'Protéger le sol']);
    await a.sync();
    await b.sync();
    final tb = b.state.itemById(t.id)!;
    expect(tb.steps.map((x) => x.title), [
      'Acheter la peinture',
      'Protéger le sol',
    ]);
    await b.state.toggleStep(tb, tb.steps.first.id);
    await b.sync();
    await a.sync();
    expect(a.state.itemById(t.id)!.stepsDone, 1);
  });

  testWidgets('PC : étapes dans le détail et avancement dans la liste', (
    tester,
  ) async {
    final state = await pumpApp(tester, const Size(1400, 900));
    await tester.runAsync(() => state.addItem(ItemKind.task, 'Déménager'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Déménager'));
    await tester.pumpAndSettle();
    expect(find.text('Étapes'), findsOneWidget);

    for (final step in ['Cartons', 'Camion']) {
      await tester.enterText(find.byKey(const ValueKey('add-step')), step);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }
    final t = state.openTasks.single;
    expect(t.steps.map((x) => x.title), ['Cartons', 'Camion']);
    expect(find.text('0/2'), findsOneWidget);

    await tester.tap(
      find
          .descendant(
            of: find.byKey(const ValueKey('steps')),
            matching: find.bySemanticsLabel('Marquer comme faite'),
          )
          .first,
    );
    await tester.pumpAndSettle();
    expect(t.stepsDone, 1);
    expect(find.text('1/2'), findsOneWidget);
    expect(find.text('1 sur 2'), findsOneWidget);
  });
}
