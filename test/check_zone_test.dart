import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:taches_memos/model/models.dart';

import 'widget_test.dart' show pumpApp, addVia;

void main() {
  for (final size in const [Size(400, 900), Size(1350, 900)]) {
    testWidgets('zone de clic du rond agrandie (${size.width.toInt()} px)', (
      tester,
    ) async {
      final state = await pumpApp(tester, size);
      await addVia(tester, ItemKind.task, 'Rendre les livres');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      final t = state.openTasks.single;
      final zone = find.byKey(ValueKey('check-zone-${t.id}'));
      final r = tester.getRect(zone);
      // Toute la marge gauche, sur toute la hauteur de la ligne.
      expect(r.width, greaterThanOrEqualTo(54));
      expect(r.height, greaterThanOrEqualTo(40));
      // Coin bas gauche, loin du rond : la tâche est cochée, sans ouvrir
      // son détail.
      await tester.tapAt(r.bottomLeft + const Offset(4, -4));
      await tester.pumpAndSettle();
      expect(state.openTasks, isEmpty);
      expect(find.byKey(const ValueKey('detail-pills')), findsNothing);
    });
  }

  testWidgets('étape : toucher sa ligne la coche, sans ouvrir la tâche', (
    tester,
  ) async {
    final state = await pumpApp(tester, const Size(400, 900));
    await addVia(tester, ItemKind.task, 'Préparer le voyage');
    FocusManager.instance.primaryFocus?.unfocus();
    final t = state.openTasks.single;
    await tester.runAsync(() => state.addSteps(t, ['Réserver le train']));
    await tester.pumpAndSettle();
    final s = state.openTasks.single.steps.single;
    final row = find.byKey(ValueKey('step-row-${s.id}'));
    expect(tester.getSize(row).height, greaterThanOrEqualTo(28));
    // Au bout du texte, loin du rond.
    await tester.tapAt(tester.getRect(row).centerRight - const Offset(10, 0));
    await tester.pumpAndSettle();
    expect(state.openTasks.single.steps.single.done, isTrue);
    expect(find.byKey(const ValueKey('detail-pills')), findsNothing);
  });
}
