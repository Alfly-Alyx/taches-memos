import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/state/app_state.dart';

import 'helpers.dart';
import 'widget_test.dart' show pumpApp;

void main() {
  test(
    'filtre : mot-clé sans accents ni majuscules, niveaux combinés',
    () async {
      final s = await newState();
      final a = await s.addItem(ItemKind.task, 'Réparer la porte du garage');
      final b = await s.addItem(ItemKind.task, 'Appeler le GARAGE Dupont');
      final c = await s.addItem(
        ItemKind.task,
        'Acheter du pain',
        body: 'Garage fermé',
      );
      await s.addItem(ItemKind.memo, 'Code du garage');
      await s.updateItem(a, (i) => i.importance = Importance.high);
      await s.updateItem(b, (i) => i.importance = Importance.low);

      expect(AppState.foldText('  Été  ŒUVRE '), 'ete oeuvre');
      expect(s.filterActive, isFalse);
      expect(s.shownOpenTasks, hasLength(3));

      s.setFilterText('garage');
      expect(
        s.shownOpenTasks.map((i) => i.id),
        containsAll([a.id, b.id, c.id]),
      );
      s.setFilterText('reparer GARAGE');
      expect(s.shownOpenTasks.single, a, reason: 'tous les mots, sans accents');
      expect(s.shownMemos, isEmpty);
      s.setFilterText('code');
      expect(s.shownMemos.single.title, 'Code du garage');

      s.setFilterText('garage');
      s.toggleFilterImportance(Importance.high);
      s.toggleFilterImportance(Importance.none);
      expect(s.shownOpenTasks.map((i) => i.id), unorderedEquals([a.id, c.id]));
      expect(
        s.shownMemos,
        hasLength(1),
        reason: 'les mémos n\'ont pas d\'importance',
      );

      s.toggleFilterImportance(Importance.none);
      await s.toggleDone(a);
      expect(s.shownOpenTasks, isEmpty);
      expect(s.shownCompletedTasks.single, a);
      expect(
        s.openTasks,
        hasLength(2),
        reason: 'le filtre ne touche que l\'affichage',
      );

      s.clearFilter();
      expect(s.filterActive, isFalse);
      expect(s.shownOpenTasks, hasLength(2));
    },
  );

  testWidgets('PC : barre de filtre, résultats et effacement', (tester) async {
    final state = await pumpApp(tester, const Size(1400, 900));
    await tester.runAsync(() async {
      final t = await state.addItem(ItemKind.task, 'Préparer la réunion');
      await state.updateItem(t, (i) => i.importance = Importance.high);
      await state.addItem(ItemKind.task, 'Arroser les plantes');
    });
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('filter-text')),
      'reunion',
    );
    await tester.pumpAndSettle();
    expect(find.text('Préparer la réunion'), findsOneWidget);
    expect(find.text('Arroser les plantes'), findsNothing);
    expect(find.textContaining('1 résultat'), findsOneWidget);

    await tester.tap(find.text('Tout afficher'));
    await tester.pumpAndSettle();
    expect(find.text('Arroser les plantes'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('filter-low')));
    await tester.pumpAndSettle();
    expect(find.text('Aucun résultat'), findsOneWidget);
    await tester.tap(find.text('Effacer le filtre'));
    await tester.pumpAndSettle();
    expect(find.text('Préparer la réunion'), findsOneWidget);
  });

  testWidgets('téléphone : loupe pour ouvrir le filtre', (tester) async {
    final state = await pumpApp(tester, const Size(400, 800));
    await tester.runAsync(
      () => state.addItem(ItemKind.task, 'Acheter du pain'),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('filter-text')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('filter-toggle')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('filter-text')), 'lait');
    await tester.pumpAndSettle();
    expect(find.text('Acheter du pain'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('filter-toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('filter-text')), findsNothing);
    expect(find.text('Acheter du pain'), findsOneWidget);
  });
}
