import 'package:flutter/services.dart';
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

/// Appui long sur un élément, puis menu ⋮ de la barre de sélection.
Future<void> openMoreMenu(WidgetTester tester, String title) async {
  await tester.longPress(find.text(title).last);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('selection-more')));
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

    // Appui long, puis ⋮ de la barre → « Créer un mémo lié »
    await openMoreMenu(tester, 'Appeler le garage');
    await tester.tap(find.text('Créer un mémo lié'));
    await tester.pumpAndSettle();
    expect(find.text('Mémos (1)'), findsOneWidget);
    expect(find.textContaining('1 lien'), findsOneWidget);

    // Glissement horizontal vers l'onglet Mémos.
    await tester.fling(find.byType(TabBarView), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('add-memo')), findsOneWidget);
    expect(state.memos.single.title, 'Appeler le garage');

    // « Transformer en tâche » depuis le mémo.
    await openMoreMenu(tester, 'Appeler le garage');
    await tester.tap(find.text('Transformer en tâche'));
    await tester.pumpAndSettle();
    expect(find.text('Mémos (0)'), findsOneWidget);
    expect(find.text('Tâches (2)'), findsOneWidget);
  });

  testWidgets('téléphone : glisser vers la droite ouvre le menu', (
    tester,
  ) async {
    await pumpApp(tester, const Size(400, 800));
    final drawer = find.byType(Drawer);
    expect(drawer, findsNothing);
    // Depuis Mémos, le geste revient d'abord aux tâches.
    await tester.fling(find.byType(TabBarView), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('add-memo')), findsOneWidget);
    await tester.drag(find.byType(TabBarView), const Offset(300, 0));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('add-task')), findsOneWidget);
    expect(drawer, findsNothing);
    // Sur Tâches, au milieu de l'écran : le menu s'ouvre.
    await tester.drag(find.byType(TabBarView), const Offset(200, 0));
    await tester.pumpAndSettle();
    expect(drawer, findsOneWidget);
    Navigator.of(tester.element(drawer)).pop();
    await tester.pumpAndSettle();
    expect(drawer, findsNothing);
    // Depuis la bande du bord gauche (le menu suit le doigt).
    await tester.dragFrom(const Offset(30, 400), const Offset(250, 0));
    await tester.pumpAndSettle();
    expect(drawer, findsOneWidget);
  });

  testWidgets('PC : Tâches / Mémos dans le volet, réglages et import dans '
      'Paramètres', (tester) async {
    await pumpApp(tester, const Size(1400, 900));

    expect(find.text('Nouvelle liste'), findsOneWidget);
    expect(find.text('Paramètres'), findsOneWidget);
    expect(find.text('Importer'), findsNothing);
    expect(find.text('Compte et synchronisation'), findsNothing);
    await addVia(tester, ItemKind.task, 'Préparer la réunion');
    expect(find.byKey(const ValueKey('add-memo')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('nav-memo')));
    await tester.pumpAndSettle();
    expect(find.text('Préparer la réunion'), findsNothing);
    await addVia(tester, ItemKind.memo, 'Notes de la réunion');
    expect(find.text('Notes de la réunion'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('nav-task')));
    await tester.pumpAndSettle();
    expect(find.text('Préparer la réunion'), findsOneWidget);
    expect(find.text('Notes de la réunion'), findsNothing);

    // Ctrl+2 : mémos.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.text('Notes de la réunion'), findsOneWidget);

    await tester.tap(find.text('Paramètres'));
    await tester.pumpAndSettle();
    expect(find.text('Compte et synchronisation'), findsOneWidget);
    expect(find.text('IA intégrée'), findsOneWidget);
    expect(find.text('Importer'), findsOneWidget);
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
    // Pastilles en haut : importance haute (en rouge) et durée.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('detail-pills')),
        matching: find.text('Importance haute'),
      ),
      findsOneWidget,
    );
    expect(find.text('+ Échéance'), findsOneWidget);
    expect(find.text('Terminer la tâche'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('+ Attend une autre tâche'),
      200,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey('detail-scroll')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('+ Lier un mémo'), findsOneWidget);
  });
}
