import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:taches_memos/ai/ai_controller.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/ui/app.dart';

import 'ai_test.dart' show FakeEngine;
import 'helpers.dart';

void main() {
  testWidgets('détail : suggestions de l\'IA, reformulation', (tester) async {
    tester.view.physicalSize = const Size(420, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await initializeDateFormatting('fr_FR');
    final engine = FakeEngine([
      {
        'echeance': null,
        'importance': 'haute',
        'duree_minutes': 45,
        'depend_de': [],
        'analyse': 'Tâche courte mais importante.',
      },
      {'titre': 'Appeler le plombier'},
    ]);
    final (state, sync) = (await tester.runAsync(newApp))!;
    final ai = AiController(
      db: sync.db,
      state: state,
      backgroundEnabled: false,
      engineFactory: (_) => engine,
    );
    await tester.runAsync(
      () => ai.configure(const AiConfig(mode: AiMode.embedded), check: false),
    );
    await tester.runAsync(() => state.addItem(ItemKind.task, 'plombier'));
    await tester.pumpWidget(TachesMemosApp(state: state, sync: sync, ai: ai));
    await tester.pumpAndSettle();

    await tester.tap(find.text('plombier'));
    await tester.pumpAndSettle();
    expect(find.text('Suggestions de l\'IA'), findsOneWidget);
    await tester.tap(find.text('Proposer'));
    await tester.pumpAndSettle();
    expect(find.text('Tâche courte mais importante.'), findsOneWidget);
    expect(find.text('Importance haute'), findsOneWidget);
    await tester.tap(find.text('Tout appliquer'));
    await tester.pumpAndSettle();
    final t = state.openTasks.single;
    expect(t.importance, Importance.high);
    expect(t.estimateMinutes, 45);

    await tester.tap(find.byTooltip('Actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reformuler (IA)'));
    await tester.pumpAndSettle();
    expect(find.text('Appeler le plombier'), findsOneWidget);
    await tester.tap(find.text('Remplacer'));
    await tester.pumpAndSettle();
    expect(t.title, 'Appeler le plombier');
    ai.dispose(); // annule la minuterie de déchargement du modèle
  });
}
