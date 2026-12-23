import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:taches_memos/model/models.dart';

import 'widget_test.dart' show pumpApp, addVia;

void main() {
  for (final nav in [0.0, 48.0]) {
    testWidgets('téléphone : « Tâche supprimée » au-dessus du champ '
        '(barre de navigation $nav)', (tester) async {
      tester.view.padding = FakeViewPadding(bottom: nav);
      tester.view.viewPadding = FakeViewPadding(bottom: nav);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);
      await pumpApp(tester, const Size(412, 915));
      await addVia(tester, ItemKind.task, 'Payer la cantine');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();

      await tester.longPress(find.text('Payer la cantine'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('selection-bar')),
          matching: find.text('Supprimer'),
        ),
      );
      await tester.pumpAndSettle();

      final snack = find.byType(SnackBar);
      expect(snack, findsOneWidget);
      final field = find
          .ancestor(
            of: find.byKey(const ValueKey('add-task')),
            matching: find.byType(AnimatedContainer),
          )
          .first;
      final box = find
          .descendant(of: snack, matching: find.byType(Material))
          .first;
      expect(
        tester.getRect(box).bottom,
        lessThanOrEqualTo(tester.getRect(field).top),
        reason: 'le message ne doit pas cacher le champ',
      );
      expect(find.text('Annuler'), findsOneWidget);
      // Fermeture automatique (10 s au plus) : pas de minuterie en suspens.
      await tester.pump(const Duration(seconds: 11));
      await tester.pumpAndSettle();
    });
  }
}
