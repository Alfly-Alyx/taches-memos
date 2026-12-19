import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/ui/format.dart';

import 'widget_test.dart' show pumpApp, addVia;

void main() {
  bottomSafeArea();
  testWidgets('téléphone : appui long sur une tâche = menu rapide', (
    tester,
  ) async {
    final state = await pumpApp(tester, const Size(400, 800));
    await addVia(tester, ItemKind.task, 'Appeler le garage');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();

    await tester.longPress(find.text('Appeler le garage'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);

    await tester.tap(find.text('Haute'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Demain'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('30\u00a0min'));
    await tester.pumpAndSettle();
    final task = state.openTasks.single;
    expect(task.importance, Importance.high);
    final now = DateTime.now();
    expect(task.dueDate, toIsoDate(DateTime(now.year, now.month, now.day + 1)));
    expect(task.estimateMinutes, 30);
    // Le panneau reste ouvert pour enchaîner les réglages.
    expect(find.byType(BottomSheet), findsOneWidget);

    // « Sélectionner » commence la sélection multiple (ancien appui long).
    await tester.tap(find.text('Sélectionner'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('1 sélectionné'), findsOneWidget);
  });

  testWidgets('PC : clic droit sur une tâche = menu rapide', (tester) async {
    final state = await pumpApp(tester, const Size(1400, 900));
    await addVia(tester, ItemKind.task, 'Payer la cantine');

    final center = tester.getCenter(find.text('Payer la cantine').first);
    final gesture = await tester.startGesture(
      center,
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await gesture.up();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Haute').last);
    await tester.pumpAndSettle();
    expect(state.openTasks.single.importance, Importance.high);

    await tester.tap(find.text('Marquer comme faite').last);
    await tester.pumpAndSettle();
    expect(state.openTasks, isEmpty);
  });
}

void bottomSafeArea() {
  testWidgets('téléphone : le menu rapide reste au-dessus de la barre de '
      'navigation', (tester) async {
    tester.view.padding = const FakeViewPadding(bottom: 63);
    tester.view.viewPadding = const FakeViewPadding(bottom: 63);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);
    await pumpApp(tester, const Size(1080 / 2.6, 2400 / 2.6));
    await addVia(tester, ItemKind.task, 'Payer la cantine');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Payer la cantine'));
    await tester.pumpAndSettle();
    final delete = find.text('Supprimer');
    await tester.scrollUntilVisible(
      delete,
      100,
      scrollable: find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.drag(find.byType(BottomSheet), const Offset(0, -2000));
    await tester.pumpAndSettle();
    final screen =
        tester.view.physicalSize.height / tester.view.devicePixelRatio;
    expect(tester.getBottomLeft(delete).dy, lessThanOrEqualTo(screen - 63));
  });
}
