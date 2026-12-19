import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/ui/format.dart';

import 'widget_test.dart' show pumpApp, addVia;

void main() {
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
