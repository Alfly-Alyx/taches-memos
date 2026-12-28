import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:taches_memos/ai/ai_controller.dart';
import 'package:taches_memos/ai/ai_engine.dart';
import 'package:taches_memos/ai/assistant.dart';
import 'package:taches_memos/energy/energy_monitor.dart';
import 'package:taches_memos/energy/energy_policy.dart';
import 'package:taches_memos/energy/foreground_work.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/storage/memory_backend.dart';
import 'package:taches_memos/ui/format.dart';

import 'ai_test.dart' show FakeEngine;
import 'sync_test.dart' show Device;

void main() {
  _holdTests();
  test(
    'le PC calcule les suggestions des tâches créées sur le téléphone',
    () async {
      final backend = MemoryBackend();
      final pc = await Device.create(backend);
      final phone = await Device.create(backend);

      final engine = FakeEngine([
        {
          'echeance': null,
          'importance': 'haute',
          'duree_minutes': 20,
          'depend_de': <int>[],
          'analyse': 'Rendez-vous à caler vite.',
        },
      ]);
      final pcAi = AiController(
        db: pc.db,
        state: pc.state,
        energy: EnergyMonitor.fixed(const EnergyState(charging: true)),
        engineFactory: (_) => engine,
      );
      addTearDown(pcAi.dispose);
      await pcAi.configure(const AiConfig(mode: AiMode.embedded), check: false);

      // Téléphone sans modèle.
      final phoneAi = AiController(db: phone.db, state: phone.state);
      addTearDown(phoneAi.dispose);
      await phoneAi.init();
      expect(phoneAi.hasModel, isFalse);

      final t = await phone.state.addItem(ItemKind.task, 'Appeler le dentiste');
      await phone.sync();
      await pc.sync();
      await Future<void>.delayed(const Duration(seconds: 6));
      expect(engine.prompts, hasLength(1));
      // L'IA remplit elle-même les champs vides (priorisation seule).
      expect(pc.state.itemById(t.id)!.importance, Importance.high);
      expect(pc.state.itemById(t.id)!.estimateMinutes, 20);
      expect(pcAi.suggestionFor(t.id), isNull, reason: 'rien à accepter');

      await pc.sync();
      await phone.sync();
      final onPhone = phone.state.itemById(t.id)!;
      expect(onPhone.importance, Importance.high, reason: 'synchronisé');
      expect(onPhone.estimateMinutes, 20);
      expect(phoneAi.suggestionFor(t.id), isNull);

      // Pas de nouvelle analyse de la même tâche.
      await Future<void>.delayed(const Duration(seconds: 6));
      expect(engine.prompts, hasLength(1));
    },
    timeout: const Timeout(Duration(seconds: 40)),
  );

  test(
    'les tâches créées avant la mise en service sont aussi analysées',
    () async {
      final pc = await Device.create(MemoryBackend());
      final old = await pc.state.addItem(ItemKind.task, 'Ancienne tâche');
      final engine = FakeEngine([
        {
          'echeance': null,
          'importance': 'basse',
          'duree_minutes': 15,
          'depend_de': <int>[],
          'analyse': 'Rien ne presse.',
        },
      ]);
      final ai = AiController(
        db: pc.db,
        state: pc.state,
        engineFactory: (_) => engine,
      );
      addTearDown(ai.dispose);
      await ai.init();
      await ai.configure(const AiConfig(mode: AiMode.embedded), check: false);
      await pc.state.addItem(ItemKind.memo, 'Un mémo');
      await Future<void>.delayed(const Duration(seconds: 6));
      expect(engine.prompts, hasLength(1), reason: 'la tâche, pas le mémo');
      expect(pc.state.itemById(old.id)!.importance, Importance.low);
      expect(pc.state.itemById(old.id)!.estimateMinutes, 15);
    },
    timeout: const Timeout(Duration(seconds: 20)),
  );

  test('une suggestion en attente (version 0.1.0) est appliquée seule, '
      'sans recalcul', () async {
    final pc = await Device.create(MemoryBackend());
    final t = await pc.state.addItem(ItemKind.task, 'Tester Androlink');
    final before = await pc.state.addItem(ItemKind.task, 'Installer Androlink');
    final engine = FakeEngine([]);
    final ai = AiController(
      db: pc.db,
      state: pc.state,
      energy: EnergyMonitor.fixed(const EnergyState(batteryLevel: 30)),
      engineFactory: (_) => engine,
    );
    addTearDown(ai.dispose);
    await ai.init();
    await ai.storeSuggestion(
      t.id,
      TaskSuggestion(
        importance: Importance.normal,
        estimateMinutes: 45,
        dependsOn: [before.id],
      ),
    );
    expect(ai.suggestionFor(t.id), isNotNull);
    await ai.configure(const AiConfig(mode: AiMode.embedded), check: false);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(pc.state.itemById(t.id)!.importance, Importance.normal);
    expect(pc.state.itemById(t.id)!.estimateMinutes, 45);
    expect(pc.state.wouldCreateCycle(before, t), isTrue, reason: 'posée');
    expect(ai.suggestionFor(t.id), isNull);
    expect(engine.prompts, isEmpty);
  });

  test('tâches déjà vues par une ancienne version : analysées à nouveau, '
      'une seule fois', () async {
    final pc = await Device.create(MemoryBackend());
    final t = await pc.state.addItem(ItemKind.task, 'Achat croquettes');
    // 0.1.0 : analysée, rien retenu (enregistrement vide).
    await pc.state.saveSuggestion(t.id, null);
    expect(pc.state.hasSuggestionRecord(t.id), isTrue);
    expect(pc.state.analyzedByAi(t.id), isFalse);
    final engine = FakeEngine([
      {
        'echeance': '2026-12-12',
        'importance': 'normale',
        'duree_minutes': 20,
        'depend_de': <int>[],
        'analyse': 'x',
      },
    ]);
    final ai = AiController(
      db: pc.db,
      state: pc.state,
      engineFactory: (_) => engine,
    );
    addTearDown(ai.dispose);
    await ai.init();
    await ai.configure(const AiConfig(mode: AiMode.embedded), check: false);
    await Future<void>.delayed(const Duration(seconds: 6));
    expect(engine.prompts, hasLength(1));
    expect(pc.state.itemById(t.id)!.estimateMinutes, 20);
    expect(pc.state.analyzedByAi(t.id), isTrue);
  }, timeout: const Timeout(Duration(seconds: 20)));

  test(
    'iPhone : appli quittée, le calcul s\'arrête et reprend au retour',
    () async {
      final pc = await Device.create(MemoryBackend());
      final t = await pc.state.addItem(ItemKind.task, 'Appeler le garage');
      final reponse = {
        'echeance': null,
        'importance': 'haute',
        'duree_minutes': 10,
        'depend_de': <int>[],
        'analyse': 'x',
      };
      final engine = _StoppableEngine([reponse]);
      final energy = EnergyMonitor.fixed(const EnergyState(charging: true));
      final ai = AiController(
        db: pc.db,
        state: pc.state,
        energy: energy,
        foregroundOnly: true,
        engineFactory: (_) => engine,
      );
      addTearDown(ai.dispose);
      await ai.init();
      await ai.configure(const AiConfig(mode: AiMode.embedded), check: false);
      await Future<void>.delayed(const Duration(milliseconds: 5500));
      expect(engine.calls, 1);

      energy.debugSet(const EnergyState(foreground: false, charging: true));
      ai.suspend();
      await Future<void>.delayed(const Duration(milliseconds: 5500));
      expect(engine.calls, 1, reason: 'rien en arrière-plan');
      expect(pc.state.analyzedByAi(t.id), isFalse);
      expect(ai.lastError, isNull, reason: 'ce n\'est pas une panne');

      engine.blocked = false;
      energy.debugSet(const EnergyState(charging: true));
      await Future<void>.delayed(const Duration(milliseconds: 5500));
      expect(engine.calls, 2);
      expect(pc.state.itemById(t.id)!.importance, Importance.high);
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  test('quitter l\'appli pendant une suggestion de fond : le calcul se '
      'termine, puis le modèle est déchargé', () async {
    final pc = await Device.create(MemoryBackend());
    final t = await pc.state.addItem(ItemKind.task, 'Secret santa');
    // Date à venir : une échéance passée n'est plus proposée (le test
    // échouait à partir du 19/12/2026 avec une date écrite en dur).
    final n = DateTime.now();
    final due = toIsoDate(DateTime(n.year, n.month, n.day + 7));
    final engine = FakeEngine([
      {
        'echeance': due,
        'importance': 'normale',
        'duree_minutes': 30,
        'depend_de': <int>[],
        'analyse': 'x',
      },
    ])..gate = Completer<void>();
    final energy = EnergyMonitor.fixed(const EnergyState(batteryLevel: 28));
    final ai = AiController(
      db: pc.db,
      state: pc.state,
      energy: energy,
      engineFactory: (_) => engine,
    );
    addTearDown(ai.dispose);
    await ai.init();
    await ai.configure(const AiConfig(mode: AiMode.embedded), check: false);
    await Future<void>.delayed(const Duration(seconds: 6));
    expect(engine.prompts, hasLength(1), reason: 'calcul lancé');
    energy.debugSet(const EnergyState(foreground: false, batteryLevel: 28));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(engine.unloads, 0, reason: 'pas de déchargement en plein calcul');
    engine.gate!.complete();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(pc.state.itemById(t.id)!.dueDate, due);
    expect(engine.unloads, 1, reason: 'déchargé une fois fini');
  }, timeout: const Timeout(Duration(seconds: 20)));

  test('en charge, appli derrière une autre (Maps) : modèle déchargé dès la '
      'fin du calcul', () async {
    final pc = await Device.create(MemoryBackend());
    final t = await pc.state.addItem(ItemKind.task, 'achat pelle');
    final engine = FakeEngine([
      {
        'echeance': '2026-12-22',
        'importance': 'normale',
        'duree_minutes': 45,
        'depend_de': <int>[],
        'analyse': 'x',
      },
    ])..gate = Completer<void>();
    final energy = EnergyMonitor.fixed(
      const EnergyState(batteryLevel: 76, charging: true),
    );
    final ai = AiController(
      db: pc.db,
      state: pc.state,
      energy: energy,
      clock: () => DateTime(2026, 12, 11),
      engineFactory: (_) => engine,
    );
    addTearDown(ai.dispose);
    await ai.init();
    await ai.configure(const AiConfig(mode: AiMode.embedded), check: false);
    await Future<void>.delayed(const Duration(seconds: 6));
    expect(engine.prompts, hasLength(1), reason: 'calcul lancé');
    energy.debugSet(
      const EnergyState(foreground: false, batteryLevel: 76, charging: true),
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(engine.unloads, 0, reason: 'pas de déchargement en plein calcul');
    engine.gate!.complete();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(pc.state.itemById(t.id)!.dueDate, '2026-12-22');
    expect(
      engine.unloads,
      1,
      reason: 'déchargé tout de suite, pas 15 min plus tard',
    );
  }, timeout: const Timeout(Duration(seconds: 20)));
}

void _holdTests() {
  group('service au premier plan (Android)', () {
    final calls = <String>[];
    setUp(() {
      calls.clear();
      ForegroundWork.reset();
      ForegroundWork.enabledOverride = true;
      ForegroundWork.linger = const Duration(milliseconds: 50);
      ForegroundWork.handler = (m, r) async => calls.add('$m $r');
    });
    tearDown(ForegroundWork.reset);

    test('lancé dès que des tâches attendent, appli visible, et gardé '
        'jusqu\'à la fin de la file, même appli quittée', () async {
      final pc = await Device.create(MemoryBackend());
      final engine = FakeEngine([
        {
          'analyse': 'x',
          'echeance': null,
          'importance': 'normale',
          'duree_minutes': 20,
          'depend_de': <int>[],
        },
      ])..gate = Completer<void>();
      final energy = EnergyMonitor.fixed(const EnergyState(batteryLevel: 60));
      final ai = AiController(
        db: pc.db,
        state: pc.state,
        energy: energy,
        engineFactory: (_) => engine,
      );
      addTearDown(ai.dispose);
      await ai.init();
      await ai.configure(const AiConfig(mode: AiMode.embedded), check: false);
      final t = await pc.state.addItem(ItemKind.task, 'Achat croquettes');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(calls, ['debut ia'], reason: 'lancé tout de suite, appli visible');

      // L'utilisateur quitte l'appli avant le début du calcul.
      energy.debugSet(const EnergyState(foreground: false, batteryLevel: 60));
      await Future<void>.delayed(const Duration(seconds: 6));
      expect(engine.prompts, hasLength(1), reason: 'calcul lancé');
      expect(calls, ['debut ia'], reason: 'toujours actif');

      engine.gate!.complete();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(pc.state.itemById(t.id)!.estimateMinutes, 20);
      expect(calls, ['debut ia', 'fin ia'], reason: 'file vide : arrêté');
    }, timeout: const Timeout(Duration(seconds: 20)));

    Future<(Device, AiController, EnergyMonitor, FakeEngine)> play() async {
      final pc = await Device.create(MemoryBackend());
      // Reste d'un lancement précédent : personne ne le demande.
      await pc.state.addItem(ItemKind.task, 'Ancienne tâche');
      pc.state.addedHere.clear();
      final engine = FakeEngine([
        for (var i = 0; i < 3; i++)
          {
            'analyse': 'x',
            'echeance': null,
            'importance': 'normale',
            'duree_minutes': 20,
            'depend_de': <int>[],
          },
      ])..gate = Completer<void>();
      final energy = EnergyMonitor.fixed(const EnergyState(batteryLevel: 60));
      final ai = AiController(
        db: pc.db,
        state: pc.state,
        energy: energy,
        userStartedOnly: true,
        engineFactory: (_) => engine,
      );
      addTearDown(ai.dispose);
      await ai.init();
      await ai.configure(const AiConfig(mode: AiMode.embedded), check: false);
      return (pc, ai, energy, engine);
    }

    const away = EnergyState(foreground: false, batteryLevel: 60);

    test('version Google Play : service pour la tâche ajoutée par '
        'l\'utilisateur, pas pour les autres', () async {
      final (pc, _, energy, engine) = await play();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(calls, isEmpty, reason: 'ancienne tâche : pas de service');

      final t = await pc.state.addItem(ItemKind.task, 'Achat croquettes');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(calls, ['debut ia']);
      energy.debugSet(away);
      await Future<void>.delayed(const Duration(seconds: 6));
      engine.gate!.complete();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(pc.state.itemById(t.id)!.estimateMinutes, 20);
      expect(calls, ['debut ia', 'fin ia']);
      expect(engine.prompts, hasLength(1), reason: 'ancienne tâche en attente');

      // Appli rouverte : l'ancienne tâche est analysée, sans service.
      energy.debugSet(const EnergyState(batteryLevel: 60));
      await Future<void>.delayed(const Duration(seconds: 6));
      expect(engine.prompts, hasLength(2));
      expect(calls, ['debut ia', 'fin ia']);
    }, timeout: const Timeout(Duration(seconds: 30)));

    test('version Google Play : « Arrêter » vaut jusqu\'au prochain '
        'ajout', () async {
      final (pc, _, energy, engine) = await play();
      await pc.state.addItem(ItemKind.task, 'Achat croquettes');
      energy.debugSet(away);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(calls, ['debut ia']);
      ForegroundWork.stoppedByUser();
      expect(engine.unloads, greaterThan(0), reason: 'calcul interrompu');
      energy.debugSet(const EnergyState(batteryLevel: 60));
      await Future<void>.delayed(const Duration(seconds: 6));
      expect(engine.prompts, isEmpty, reason: 'rien ne repart seul');
      expect(calls, ['debut ia']);

      await pc.state.addItem(ItemKind.task, 'Rdv dentiste');
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(calls, ['debut ia', 'debut ia'], reason: 'service relancé');
      await Future<void>.delayed(const Duration(seconds: 6));
      expect(engine.prompts, hasLength(1));
    }, timeout: const Timeout(Duration(seconds: 30)));

    test('tâche ajoutée pendant la recherche de listes : analysée juste '
        'après, sans attendre', () async {
      final pc = await Device.create(MemoryBackend());
      for (final n in ['pain', 'lait', 'piles']) {
        final t = await pc.state.addItem(
          ItemKind.task,
          n,
          dueDate: '2026-12-30',
        );
        await pc.state.updateItem(t, (i) {
          i.importance = Importance.normal;
          i.estimateMinutes = 10;
        });
      }
      final recherche = Completer<void>();
      final engine = FakeEngine([
        {'listes': <Object>[]},
        {
          'analyse': 'x',
          'echeance': null,
          'importance': 'normale',
          'duree_minutes': 20,
          'depend_de': <int>[],
        },
      ])..gate = recherche;
      final ai = AiController(
        db: pc.db,
        state: pc.state,
        energy: EnergyMonitor.fixed(const EnergyState(batteryLevel: 60)),
        userStartedOnly: true,
        engineFactory: (_) => engine,
      );
      addTearDown(ai.dispose);
      await ai.init();
      await ai.configure(const AiConfig(mode: AiMode.embedded), check: false);
      await Future<void>.delayed(const Duration(seconds: 6));
      expect(engine.prompts, hasLength(1), reason: 'recherche en cours');
      final t = await pc.state.addItem(ItemKind.task, 'Achat croquettes');
      await Future<void>.delayed(const Duration(seconds: 1));
      engine.gate = null;
      recherche.complete();
      await Future<void>.delayed(const Duration(seconds: 6));
      expect(pc.state.itemById(t.id)!.estimateMinutes, 20);
    }, timeout: const Timeout(Duration(seconds: 30)));

    test('pas de service quand l\'IA de fond n\'est pas permise', () async {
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
      await pc.state.addItem(ItemKind.task, 'Achat croquettes');
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(calls, isEmpty);
    });
  });
}

/// Moteur dont le calcul en cours échoue quand le modèle est déchargé.
class _StoppableEngine extends FakeEngine {
  _StoppableEngine(super.replies);

  bool blocked = true;
  int calls = 0;
  Completer<String>? _pending;

  @override
  Future<String> complete({
    required String system,
    required String user,
    Map<String, Object?>? jsonSchema,
    int maxTokens = 512,
    double temperature = 0.2,
  }) {
    calls++;
    if (blocked) return (_pending = Completer<String>()).future;
    return super.complete(
      system: system,
      user: user,
      jsonSchema: jsonSchema,
      maxTokens: maxTokens,
      temperature: temperature,
    );
  }

  @override
  Future<void> unload() async {
    _pending?.completeError(AiException('Calcul interrompu'));
    _pending = null;
  }
}
