import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:taches_memos/ai/ai_controller.dart';
import 'package:taches_memos/ai/assistant.dart';
import 'package:taches_memos/energy/energy_monitor.dart';
import 'package:taches_memos/energy/energy_policy.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/storage/memory_backend.dart';
import 'package:taches_memos/ui/app.dart';

import 'ai_test.dart' show FakeEngine;
import 'helpers.dart';
import 'sync_test.dart' show Device;

Map<String, Object?> _answer(int minutes) => {
  'analyse': 'x',
  'echeance': null,
  'importance': 'normale',
  'duree_minutes': minutes,
  'depend_de': <int>[],
};

void main() {
  test('avancement de l\'analyse de fond : x sur y, puis plus rien', () async {
    final pc = await Device.create(MemoryBackend());
    final engine = FakeEngine([_answer(20), _answer(30)])
      ..gate = Completer<void>();
    final ai = AiController(
      db: pc.db,
      state: pc.state,
      energy: EnergyMonitor.fixed(const EnergyState(batteryLevel: 60)),
      engineFactory: (_) => engine,
    );
    addTearDown(ai.dispose);
    await ai.init();
    await ai.configure(const AiConfig(mode: AiMode.embedded), check: false);
    expect(ai.backgroundProgress, isNull, reason: 'rien en attente');

    var notified = 0;
    ai.addListener(() => notified++);
    await pc.state.addItem(ItemKind.task, 'rdv dentiste');
    await pc.state.addItem(ItemKind.task, 'achat croquette');
    var pr = ai.backgroundProgress!;
    expect((pr.done, pr.total, pr.paused, pr.stalled), (0, 2, false, false));
    expect(pr.eta, isNull, reason: 'pas encore de mesure');
    expect(notified, greaterThan(0), reason: 'l\'écran est prévenu');

    // Première tâche faite, la seconde en cours.
    await Future<void>.delayed(const Duration(seconds: 6));
    expect(engine.prompts, hasLength(1));
    final first = engine.gate!;
    engine.gate = Completer<void>();
    first.complete();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    pr = ai.backgroundProgress!;
    expect((pr.done, pr.total), (1, 2));
    expect(pr.eta, isNotNull, reason: 'durée mesurée sur la première');

    engine.gate!.complete();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(ai.backgroundProgress, isNull, reason: 'file vide');

    // Nouvelle série : le compteur repart de zéro.
    engine.responses.add(_answer(15));
    engine.gate = Completer<void>();
    await pc.state.addItem(ItemKind.task, 'achat pelle');
    pr = ai.backgroundProgress!;
    expect((pr.done, pr.total), (0, 1));
    engine.gate!.complete();
  }, timeout: const Timeout(Duration(seconds: 20)));

  test('en pause sous 20 % de batterie', () async {
    final pc = await Device.create(MemoryBackend());
    final ai = AiController(
      db: pc.db,
      state: pc.state,
      energy: EnergyMonitor.fixed(const EnergyState(batteryLevel: 15)),
      engineFactory: (_) => FakeEngine([]),
    );
    addTearDown(ai.dispose);
    await ai.init();
    await ai.configure(const AiConfig(mode: AiMode.embedded), check: false);
    await pc.state.addItem(ItemKind.task, 'revoir mamie');
    final pr = ai.backgroundProgress!;
    expect((pr.done, pr.total, pr.paused), (0, 1, true));
  });

  test('échec : signalé, nouvel essai plus tard', () async {
    final pc = await Device.create(MemoryBackend());
    final ai = AiController(
      db: pc.db,
      state: pc.state,
      energy: EnergyMonitor.fixed(const EnergyState(batteryLevel: 60)),
      engineFactory: (_) => FakeEngine(['pas du JSON']),
    );
    addTearDown(ai.dispose);
    await ai.init();
    await ai.configure(const AiConfig(mode: AiMode.embedded), check: false);
    await pc.state.addItem(ItemKind.task, 'aller au parc');
    await Future<void>.delayed(const Duration(seconds: 6));
    final pr = ai.backgroundProgress!;
    expect((pr.done, pr.total, pr.stalled), (0, 1, true));
  }, timeout: const Timeout(Duration(seconds: 20)));

  testWidgets('téléphone : la ligne d\'avancement s\'affiche au-dessus de '
      'la liste', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await initializeDateFormatting('fr_FR');
    final (state, sync) = (await tester.runAsync(newApp))!;
    final ai = AiController(
      db: sync.db,
      state: state,
      energy: EnergyMonitor.fixed(const EnergyState(batteryLevel: 15)),
      engineFactory: (_) => FakeEngine([]),
    );
    await tester.runAsync(
      () => ai.configure(const AiConfig(mode: AiMode.embedded), check: false),
    );
    await tester.pumpWidget(TachesMemosApp(state: state, sync: sync, ai: ai));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ai-progress')), findsNothing);

    await tester.runAsync(() => state.addItem(ItemKind.task, 'achat pelle'));
    await tester.pumpAndSettle();
    expect(
      find.text("Analyse par l'IA en pause : batterie sous 20 %"),
      findsOneWidget,
    );
    expect(find.text('1 tâche en attente'), findsOneWidget);
    final card = tester.getRect(find.byKey(const ValueKey('ai-progress')));
    expect(
      card.bottom,
      lessThanOrEqualTo(tester.getRect(find.text('achat pelle')).top),
      reason: 'au-dessus de la liste',
    );
    ai.dispose();
  });
}
