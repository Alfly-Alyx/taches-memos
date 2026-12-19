import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:taches_memos/model/models.dart';

import 'widget_test.dart' show pumpApp;

void main() {
  for (final kind in ItemKind.values) {
    testWidgets(
      'téléphone : valider un(e) ${kind.name} garde le clavier ouvert',
      (tester) async {
        final state = await pumpApp(tester, const Size(400, 800));
        if (kind == ItemKind.memo) {
          await tester.fling(
            find.byType(TabBarView),
            const Offset(-300, 0),
            1000,
          );
          await tester.pumpAndSettle();
        }
        final field = find.byKey(ValueKey('add-${kind.name}'));
        await tester.tap(field);
        await tester.pumpAndSettle();
        final editable = tester.state<EditableTextState>(
          find.descendant(of: field, matching: find.byType(EditableText)),
        );
        final focus = editable.widget.focusNode;
        expect(focus.hasFocus, isTrue);

        var lost = 0;
        void listener() {
          if (!focus.hasFocus) lost++;
        }

        focus.addListener(listener);
        tester.testTextInput.log.clear();
        await tester.enterText(field, 'Acheter du pain');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        focus.removeListener(listener);

        expect(
          (kind == ItemKind.memo ? state.memos : state.openTasks).map(
            (i) => i.title,
          ),
          contains('Acheter du pain'),
        );
        expect(lost, 0, reason: 'le champ ne doit pas perdre le focus');
        expect(
          tester.testTextInput.log.map((c) => c.method),
          isNot(contains('TextInput.hide')),
          reason: 'le clavier ne doit pas se fermer',
        );
        expect(focus.hasFocus, isTrue);
      },
    );
  }
}
