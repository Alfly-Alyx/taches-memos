import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/state/app_state.dart';
import 'package:taches_memos/ui/format.dart';

import 'helpers.dart';
import 'widget_test.dart' show pumpApp, addVia;

void main() {
  pcPlanned();
  test(
    'périodes : en retard, aujourd\'hui, demain, cette semaine, plus tard',
    () {
      // Mercredi 16/12/2026.
      final now = DateTime(2026, 12, 16, 10);
      PlannedPeriod at(String d) => AppState.plannedPeriod(d, now);
      expect(at('2026-12-15'), PlannedPeriod.overdue);
      expect(at('2026-12-16'), PlannedPeriod.today);
      expect(at('2026-12-17'), PlannedPeriod.tomorrow);
      expect(at('2026-12-18'), PlannedPeriod.thisWeek);
      expect(at('2026-12-20'), PlannedPeriod.thisWeek); // dimanche
      expect(at('2026-12-21'), PlannedPeriod.later); // lundi suivant
      // Samedi : demain est dimanche, rien n'est « cette semaine » après.
      final sat = DateTime(2026, 12, 19);
      expect(AppState.plannedPeriod('2026-12-20', sat), PlannedPeriod.tomorrow);
      expect(AppState.plannedPeriod('2026-12-21', sat), PlannedPeriod.later);
    },
  );

  test('Planifié : tâches datées de toutes les listes, par date', () async {
    final state = await newState();
    final l = await state.createList('Maison');
    final a = await state.addItem(ItemKind.task, 'Sans date');
    final b = await state.addItem(ItemKind.task, 'Plus tard');
    await state.updateItem(b, (i) => i.dueDate = '2099-01-02');
    state.selectList(null);
    final c = await state.addItem(ItemKind.task, 'Bientôt');
    await state.updateItem(c, (i) => i.dueDate = '2099-01-01');
    expect(b.listId, l.id);

    state.selectPlanned();
    expect(state.selectedListName, 'Planifié');
    expect(state.openTasks.map((t) => t.title), ['Bientôt', 'Plus tard']);
    expect(state.plannedCount, 2);
    expect(state.openTasks, isNot(contains(a)));

    state.selectList(l.id);
    expect(state.planned, isFalse);
  });

  testWidgets('téléphone : Planifié dans le menu, titres de période, '
      'nouvelle tâche pour aujourd\'hui', (tester) async {
    final state = await pumpApp(tester, const Size(400, 800));
    await addVia(tester, ItemKind.task, 'Sans date');
    await addVia(tester, ItemKind.task, 'Payer la cantine');
    final t = state.openTasks.firstWhere((t) => t.title == 'Payer la cantine');
    final n = DateTime.now();
    await tester.runAsync(
      () => state.updateItem(
        t,
        (i) => i.dueDate = toIsoDate(DateTime(n.year, n.month, n.day - 2)),
      ),
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Ouvrir le menu de navigation'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-planned')));
    await tester.pumpAndSettle();

    expect(find.text('Planifié'), findsWidgets);
    expect(find.text('Sans date'), findsNothing);
    expect(find.text('Payer la cantine'), findsOneWidget);
    expect(find.byKey(const ValueKey('planned-overdue')), findsOneWidget);

    await addVia(tester, ItemKind.task, 'Arroser');
    await tester.pumpAndSettle();
    final added = state.openTasks.firstWhere((t) => t.title == 'Arroser');
    expect(added.dueDate, toIsoDate(DateTime(n.year, n.month, n.day)));
    expect(find.byKey(const ValueKey('planned-today')), findsOneWidget);

    // Filtre : une seule période à la fois, ou toutes.
    await pickPeriod(tester, 'overdue');
    expect(find.text('Payer la cantine'), findsOneWidget);
    expect(find.text('Arroser'), findsNothing);
    await pickPeriod(tester, 'today');
    expect(find.text('Payer la cantine'), findsNothing);
    expect(find.text('Arroser'), findsOneWidget);
    await pickPeriod(tester, 'tomorrow');
    expect(find.text('Arroser'), findsNothing);
    // Une tâche ajoutée (pour aujourd'hui) reste visible : retour à
    // « Toutes ».
    await addVia(tester, ItemKind.task, 'Rappeler');
    expect(state.plannedFilter, isNull);
    expect(find.text('Rappeler'), findsOneWidget);
    await pickPeriod(tester, 'later');
    await pickPeriod(tester, 'all');
    expect(find.text('Payer la cantine'), findsOneWidget);
    expect(find.text('Arroser'), findsOneWidget);
  });
}

Future<void> pickPeriod(WidgetTester tester, String key) async {
  final chip = find.byKey(ValueKey('planned-filter-$key'));
  await tester.ensureVisible(chip);
  await tester.pumpAndSettle();
  await tester.tap(chip);
  await tester.pumpAndSettle();
}

void pcPlanned() {
  testWidgets('PC : Planifié dans le volet', (tester) async {
    await pumpApp(tester, const Size(1400, 900));
    await tester.tap(find.byKey(const ValueKey('nav-planned')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Planifié'), findsWidgets);
  });
}
