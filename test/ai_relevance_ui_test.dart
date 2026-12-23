import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:taches_memos/ai/ai_controller.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/ui/ai_scope.dart';
import 'package:taches_memos/ui/ai_settings_page.dart';
import 'package:taches_memos/ui/app.dart';

import 'ai_test.dart' show FakeEngine;
import 'helpers.dart';

void main() {
  testWidgets('écrans : bandeau de liste et avertissement internet', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await initializeDateFormatting('fr_FR');
    final (state, sync) = (await tester.runAsync(newApp))!;
    final ai = AiController(
      db: sync.db,
      state: state,
      backgroundEnabled: false,
      engineFactory: (_) => FakeEngine([
        {
          'listes': [
            {
              'nom': 'Courses',
              'taches': [1, 2, 3],
            },
          ],
        },
      ]),
    );
    await tester.runAsync(() async {
      await ai.configure(const AiConfig(mode: AiMode.embedded), check: false);
      for (final t in ['pain', 'lait', 'piles']) {
        await state.addItem(ItemKind.task, t);
      }
      await ai.askLists();
    });
    await tester.pumpWidget(TachesMemosApp(state: state, sync: sync, ai: ai));
    await tester.pumpAndSettle();
    expect(find.text('L\'IA propose une liste : Courses'), findsOneWidget);
    await tester.tap(find.text('Voir et créer'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckboxListTile, 'piles'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Créer la liste'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    expect(state.openTaskCount(state.lists.single.id), 2);
    expect(find.byKey(const ValueKey('list-proposal')), findsNothing);

    await tester.pumpWidget(
      AiScope(
        controller: ai,
        child: const MaterialApp(home: AiSettingsPage()),
      ),
    );
    await tester.pumpAndSettle();
    final sw = find.byKey(const ValueKey('ai-web'));
    expect(tester.widget<SwitchListTile>(sw).value, isFalse);
    await tester.tap(sw);
    await tester.pumpAndSettle();
    expect(find.textContaining('Données exposées'), findsOneWidget);
    expect(find.textContaining('Consommation'), findsOneWidget);
    await tester.tap(find.text('Annuler'));
    await tester.pumpAndSettle();
    expect(ai.config.web, isFalse);
    await tester.tap(sw);
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Autoriser'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    expect(ai.config.web, isTrue);
    ai.dispose();
  });
}
