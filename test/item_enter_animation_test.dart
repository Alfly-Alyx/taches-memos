import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:taches_memos/ui/item_tile.dart';

import 'widget_test.dart' show pumpApp;

void main() {
  testWidgets('valider une tâche : la ligne arrive avec une courte animation, '
      'puis plus rien ne tourne', (tester) async {
    await pumpApp(tester, const Size(400, 800));
    final field = find.byKey(const ValueKey('add-task'));
    await tester.enterText(field, 'Arroser les plantes');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    final tile = find.ancestor(
      of: find.text('Arroser les plantes'),
      matching: find.byType(ItemTile),
    );
    final size = find.descendant(
      of: tile,
      matching: find.byType(SizeTransition),
    );
    expect(size, findsOneWidget, reason: 'animation en cours');
    final f = tester.widget<SizeTransition>(size).sizeFactor.value;
    expect(f, greaterThan(0));
    expect(f, lessThan(1));

    await tester.pumpAndSettle();
    expect(
      find.descendant(of: tile, matching: find.byType(SizeTransition)),
      findsNothing,
      reason: 'animation libérée une fois finie',
    );
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('animations désactivées dans le système : pas d\'animation', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pumpApp(tester, const Size(400, 800));
    await tester.enterText(find.byKey(const ValueKey('add-task')), 'Lire');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.pump();
    final tile = find.ancestor(
      of: find.text('Lire'),
      matching: find.byType(ItemTile),
    );
    // Pas de mouvement, mais la teinte d'accent s'efface quand même.
    expect(
      find.descendant(of: tile, matching: find.byType(SizeTransition)),
      findsNothing,
    );
    expect(
      find.descendant(of: tile, matching: find.byType(AnimatedBuilder)),
      findsWidgets,
    );
    await tester.pumpAndSettle();
  });
}
