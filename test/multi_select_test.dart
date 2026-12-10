import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:taches_memos/model/models.dart';

import 'widget_test.dart' show pumpApp;

void main() {
  testWidgets('PC : Ctrl+clic, Maj+clic, Ctrl+A, supprimer puis annuler', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final state = await pumpApp(tester, const Size(1400, 900));
    for (final t in ['Un', 'Deux', 'Trois', 'Quatre']) {
      await tester.runAsync(() => state.addItem(ItemKind.task, t));
    }
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('selection-bar')), findsNothing);

    // Ctrl+clic sur la première, Maj+clic sur la troisième.
    final order = state.shownOpenTasks.map((i) => i.title).toList();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(find.text(order[0]));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.text('1 sélectionné'), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tap(find.text(order[2]));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(find.text('3 sélectionnés'), findsOneWidget);

    // Échap annule, Ctrl+A sélectionne tout.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('selection-bar')), findsNothing);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.text('4 sélectionnés'), findsOneWidget);

    // Terminer d'un coup.
    await tester.tap(find.text('Terminer'));
    await tester.pumpAndSettle();
    expect(state.shownOpenTasks, isEmpty);

    // Supprimer puis annuler.
    await tester.runAsync(
      () => state.setDone(state.completedTasks, false),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(find.text('Un'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    expect(find.text('1 élément supprimé'), findsOneWidget);
    expect(state.openTasks.where((t) => t.title == 'Un'), isEmpty);
    await tester.tap(find.text('Annuler'));
    await tester.pumpAndSettle();
    expect(state.openTasks.where((t) => t.title == 'Un'), hasLength(1));
    debugDefaultTargetPlatformOverride = null;
  });
}
