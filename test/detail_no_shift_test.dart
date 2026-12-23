import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:taches_memos/model/models.dart';

import 'widget_test.dart' show pumpApp, addVia;

void main() {
  testWidgets('PC : ouvrir le détail d\'une tâche ne fait pas descendre la '
      'liste', (tester) async {
    await pumpApp(tester, const Size(1350, 900));
    await addVia(tester, ItemKind.task, 'Payer la cantine');
    await addVia(tester, ItemKind.task, 'Appeler le garage');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    final before = tester.getTopLeft(find.text('Appeler le garage')).dy;
    await tester.tap(find.text('Payer la cantine'));
    await tester.pumpAndSettle();
    expect(find.byType(VerticalDivider), findsWidgets);
    final after = tester.getTopLeft(find.text('Appeler le garage').first).dy;
    expect(after, closeTo(before, 1));
  });
}
