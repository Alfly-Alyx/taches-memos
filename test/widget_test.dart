import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/state/app_state.dart';
import 'package:taches_memos/ui/app.dart';

import 'helpers.dart';

Future<AppState> pumpApp(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await initializeDateFormatting('fr_FR');
  final (state, sync) = (await tester.runAsync(newApp))!;
  await tester.pumpWidget(TachesMemosApp(state: state, sync: sync));
  await tester.pumpAndSettle();
  return state;
}

Future<void> addVia(WidgetTester tester, ItemKind kind, String text) async {
  await tester.enterText(find.byKey(ValueKey('add-${kind.name}')), text);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('téléphone : onglets Tâches / Mémos et création liée', (
    tester,
  ) async {
    final state = await pumpApp(tester, const Size(400, 800));

    expect(find.text('Tâches (0)'), findsOneWidget);
    expect(find.text('Mémos (0)'), findsOneWidget);
    expect(find.text('Masquer les mémos'), findsNothing);

    await addVia(tester, ItemKind.task, 'Appeler le garage');
    expect(find.text('Appeler le garage'), findsOneWidget);
    expect(find.text('Tâches (1)'), findsOneWidget);

    // Menu ⋮ → « Créer un mémo lié »
    await tester.tap(find.byTooltip('Actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Créer un mémo lié'));
    await tester.pumpAndSettle();
    expect(find.text('Mémos (1)'), findsOneWidget);
    expect(find.textContaining('1\u00a0lien'), findsOneWidget);

    // Glissement horizontal vers l'onglet Mémos.
    await tester.fling(find.byType(TabBarView), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('add-memo')), findsOneWidget);
    expect(state.memos.single.title, 'Appeler le garage');

    // « Transformer en tâche » depuis le mémo.
    await tester.tap(find.byTooltip('Actions').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Transformer en tâche'));
    await tester.pumpAndSettle();
    expect(find.text('Mémos (0)'), findsOneWidget);
    expect(find.text('Tâches (2)'), findsOneWidget);
  });

  testWidgets('PC : trois colonnes et lien par glisser-déposer', (
    tester,
  ) async {
    final state = await pumpApp(tester, const Size(1400, 900));

    expect(find.text('Nouvelle liste'), findsOneWidget);
    expect(find.text('Ajouter une tâche'), findsOneWidget);
    expect(find.text('Mémos'), findsOneWidget);

    await addVia(tester, ItemKind.task, 'Préparer la réunion');
    await addVia(tester, ItemKind.memo, 'Notes de la réunion');

    final memo = find.text('Notes de la réunion');
    final task = find.text('Préparer la réunion');
    final gesture = await tester.startGesture(tester.getCenter(memo));
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.moveTo(tester.getCenter(task));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    final t = state.openTasks.single;
    expect(state.linkedItems(t).single.title, 'Notes de la réunion');

    // Masquer la colonne des mémos.
    await tester.tap(find.byTooltip('Masquer les mémos'));
    await tester.pumpAndSettle();
    expect(find.text('Notes de la réunion'), findsNothing);
  });

  testWidgets('détail : échéance, importance et lien affichés', (tester) async {
    final state = await pumpApp(tester, const Size(400, 900));
    await addVia(tester, ItemKind.task, 'Déclarer les impôts');
    final t = state.openTasks.single;
    await tester.runAsync(
      () => state.updateItem(t, (i) {
        i.importance = Importance.high;
        i.estimateMinutes = 60;
      }),
    );
    await tester.pumpAndSettle();
    expect(find.text('Importance haute'), findsOneWidget);
    expect(find.text('1\u00a0h'), findsOneWidget);

    await tester.tap(find.text('Déclarer les impôts'));
    await tester.pumpAndSettle();
    expect(find.text('Dépend de (0)'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Mémos liés (0)'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Mémos liés (0)'), findsOneWidget);
    expect(find.text('Haute'), findsOneWidget);
  });
}
