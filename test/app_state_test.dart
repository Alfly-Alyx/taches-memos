import 'package:flutter_test/flutter_test.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/state/app_state.dart';

import 'helpers.dart';

void main() {
  test('ajoute tâches et mémos dans la liste sélectionnée', () async {
    final s = await newState();
    final courses = await s.createList('Courses');
    expect(s.selectedListId, courses.id);
    await s.addItem(ItemKind.task, ' Acheter du pain ');
    await s.addItem(ItemKind.memo, 'Marques préférées');
    expect(s.openTasks.single.title, 'Acheter du pain');
    expect(s.openTasks.single.listId, courses.id);
    expect(s.memos.single.title, 'Marques préférées');

    s.selectList(null);
    expect(s.openTasks, hasLength(1), reason: '« Tout » montre tout');
  });

  test('cocher une tâche la range dans les terminées', () async {
    final s = await newState();
    final t = await s.addItem(ItemKind.task, 'Tâche');
    await s.toggleDone(t);
    expect(s.openTasks, isEmpty);
    expect(s.completedTasks.single.id, t.id);
    expect(t.completedAt, isNotNull);
    await s.toggleDone(t);
    expect(s.openTasks.single.id, t.id);
    expect(t.completedAt, isNull);
  });

  test('liens plusieurs-à-plusieurs, sans doublon', () async {
    final s = await newState();
    final t1 = await s.addItem(ItemKind.task, 'T1');
    final t2 = await s.addItem(ItemKind.task, 'T2');
    final m1 = await s.addItem(ItemKind.memo, 'M1');
    final m2 = await s.addItem(ItemKind.memo, 'M2');
    await s.link(t1, m1);
    await s.link(m1, t1); // même lien dans l'autre sens
    await s.link(t1, m2);
    await s.link(t2, m1);
    expect(s.linkedItems(t1).map((i) => i.title), ['M1', 'M2']);
    expect(s.linkedItems(m1).map((i) => i.title), ['T1', 'T2']);

    await s.unlink(m2, t1);
    expect(s.linkedItems(t1).map((i) => i.title), ['M1']);
    expect(s.linkCandidates(t1, ''), [m2]);

    await s.link(t1, m2); // recréation après suppression
    expect(s.linkCount(t1), 2);
  });

  test('« Transformer » change la nature et garde liens et texte', () async {
    final s = await newState();
    final memo = await s.addItem(ItemKind.memo, 'Idée', body: 'Détails');
    final task = await s.addItem(ItemKind.task, 'Autre');
    await s.link(memo, task);

    await s.transform(memo);
    expect(memo.kind, ItemKind.task);
    expect(memo.body, 'Détails');
    expect(s.memos, isEmpty);
    expect(s.openTasks.map((i) => i.id), contains(memo.id));
    expect(s.linkCount(memo), 1);
  });

  test('« Créer lié » garde l\'original et crée l\'autre nature', () async {
    final s = await newState();
    final memo = await s.addItem(
      ItemKind.memo,
      'Réunion',
      body: 'Ordre du jour',
    );
    final task = await s.createLinked(memo);
    expect(task.kind, ItemKind.task);
    expect(task.title, 'Réunion');
    expect(task.body, 'Ordre du jour');
    expect(s.memos.single.id, memo.id);
    expect(s.linkedItems(memo).single.id, task.id);
  });

  test(
    'supprimer un élément retire ses liens, pas les éléments liés',
    () async {
      final s = await newState();
      final t = await s.addItem(ItemKind.task, 'T');
      final m = await s.addItem(ItemKind.memo, 'M');
      await s.link(t, m);
      await s.deleteItem(t);
      expect(s.itemById(t.id), isNull);
      expect(s.itemById(m.id), isNotNull);
      expect(s.linkCount(m), 0);
    },
  );

  test('supprimer une liste supprime son contenu', () async {
    final s = await newState();
    final l = await s.createList('Travail');
    final t = await s.addItem(ItemKind.task, 'T');
    await s.deleteList(l.id);
    expect(s.lists, isEmpty);
    expect(s.selectedListId, isNull);
    expect(s.itemById(t.id), isNull);
  });

  test('chaque écriture porte la date et l\'appareil auteur', () async {
    var now = DateTime(2026, 1, 1, 10);
    final s = await newState(clock: () => now);
    final t = await s.addItem(ItemKind.task, 'T');
    expect(t.updatedBy, s.deviceId);
    now = DateTime(2026, 1, 1, 11);
    await s.updateItem(t, (i) => i.title = 'T2');
    expect(t.updatedAt, now.millisecondsSinceEpoch);
  });

  test('tri par priorité : en retard et important d\'abord', () async {
    final now = DateTime(2026, 3, 10);
    final s = await newState(clock: () => now);
    final a = await s.addItem(ItemKind.task, 'Sans rien');
    final b = await s.addItem(ItemKind.task, 'Importante');
    final c = await s.addItem(ItemKind.task, 'En retard');
    await s.updateItem(b, (i) => i.importance = Importance.high);
    await s.updateItem(c, (i) => i.dueDate = '2026-03-08');
    expect(s.openTasks.map((i) => i.title), [
      'En retard',
      'Importante',
      'Sans rien',
    ]);
    s.setTaskSort(TaskSort.manual);
    expect(s.openTasks.first.id, a.id);
  });
}
