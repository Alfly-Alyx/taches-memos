import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/ui/item_tile.dart';

import 'widget_test.dart' show pumpApp;

void main() {
  for (final size in [const Size(400, 800), const Size(1400, 900)]) {
    testWidgets('valider ($size) : le texte part du champ et vole jusqu\'à '
        'sa ligne', (tester) async {
      await pumpApp(tester, size);
      final field = find.byKey(const ValueKey('add-task'));
      await tester.enterText(field, 'Arroser les plantes');
      final start = tester.getTopLeft(
        find.descendant(of: field, matching: find.byType(EditableText)),
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final flying = find.byKey(const ValueKey('flying-text'));
      expect(flying, findsOneWidget, reason: 'le texte quitte le champ');
      // Au départ, le texte est là où il était écrit.
      expect((tester.getTopLeft(flying) - start).distance, lessThan(4));
      final title = find.descendant(
        of: find.byType(ItemTile),
        matching: find.text('Arroser les plantes'),
      );
      final opacity = find.ancestor(of: title, matching: find.byType(Opacity));
      expect(tester.widget<Opacity>(opacity.first).opacity, 0);

      // À mi-chemin, il est entre le champ et la ligne.
      await tester.pump(const Duration(milliseconds: 650));
      final mid = tester.getTopLeft(flying);
      final end = tester.getTopLeft(title);
      expect((mid - start).distance, greaterThan(20));
      expect((mid - end).distance, greaterThan(4));

      // Arrivé : le texte volant disparaît, la ligne montre son titre.
      await tester.pump(const Duration(milliseconds: 600));
      expect(flying, findsNothing);
      await tester.pumpAndSettle();
      expect(find.text('Arroser les plantes'), findsOneWidget);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  }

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

  for (final size in [const Size(400, 800), const Size(1400, 900)]) {
    testWidgets('longue liste ($size) : la tâche ajoutée hors de l\'écran '
        'est amenée à la vue', (tester) async {
      final state = await pumpApp(tester, size);
      await tester.runAsync(() async {
        for (var i = 0; i < 30; i++) {
          await state.addItem(ItemKind.task, 'Existante $i');
        }
      });
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('add-task')),
        'Arroser les plantes',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      final tile = find.ancestor(
        of: find.text('Arroser les plantes'),
        matching: find.byType(ItemTile),
      );
      expect(tile, findsOneWidget);
      // Hors de l'écran au départ (en bas de la liste).
      expect(tester.getRect(tile).top, greaterThan(size.height - 60));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final r = tester.getRect(tile);
      expect(r.top, greaterThanOrEqualTo(0));
      expect(r.bottom, lessThanOrEqualTo(size.height + 1));
      // La teinte est encore là quand la ligne arrive à l'écran.
      expect(
        find.descendant(of: tile, matching: find.byType(AnimatedBuilder)),
        findsWidgets,
      );
      await tester.pumpAndSettle();
    });
  }
}
