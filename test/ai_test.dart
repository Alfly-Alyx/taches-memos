import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:taches_memos/ai/ai_controller.dart';
import 'package:taches_memos/ai/ai_engine.dart';
import 'package:taches_memos/ai/assistant.dart';
import 'package:taches_memos/energy/energy_monitor.dart';
import 'package:taches_memos/energy/energy_policy.dart';
import 'package:taches_memos/model/models.dart';

import 'helpers.dart';

/// Moteur factice : renvoie des réponses JSON préparées.
class FakeEngine implements AiEngine {
  FakeEngine(this.responses);

  final List<Object> responses;
  final prompts = <String>[];
  int unloads = 0;

  @override
  String get displayName => 'factice';

  @override
  Future<void> check() async {}

  @override
  Future<String> complete({
    required String system,
    required String user,
    Map<String, Object?>? jsonSchema,
    int maxTokens = 512,
    double temperature = 0.2,
  }) async {
    prompts.add(user);
    final r = responses.removeAt(0);
    return r is String ? r : jsonEncode(r);
  }

  @override
  Future<void> unload() async => unloads++;
}

final today = DateTime(2026, 12, 1);

void main() {
  test('PC 8 Go : texte long découpé, fils = cœurs physiques', () async {
    final lines = [for (var i = 0; i < 400; i++) '- Tâche numéro $i à faire'];
    final chunks = Assistant.splitForModel(lines.join('\n'));
    expect(chunks.length, greaterThan(1));
    for (final c in chunks) {
      expect(c.length, lessThanOrEqualTo(Assistant.detectChunkChars));
    }
    expect(chunks.join('\n'), lines.join('\n'), reason: 'rien de perdu');
    expect(Assistant.splitForModel('x' * 8000).length, 3);

    final engine = FakeEngine([
      for (final _ in chunks)
        {
          'elements': [
            {'type': 'tache', 'titre': 'Faire une chose'},
          ],
        },
    ]);
    final r = await Assistant(engine).detect(lines.join('\n'), today);
    expect(engine.prompts.length, chunks.length);
    expect(r.length, chunks.length);

    expect(ManagedLlamaEngine.defaultThreads(8), 4, reason: 'i5-8250U');
    expect(ManagedLlamaEngine.defaultThreads(4), 2, reason: 'i5-7300U');
    expect(ManagedLlamaEngine.defaultThreads(1), 1);
    expect(ManagedLlamaEngine(serverPath: '', modelPath: '').contextSize, 4096);
  });

  group('assistant', () {
    test('suggestion validée : date, bornes, dépendances connues', () async {
      final s = await newState();
      final a = await s.addItem(ItemKind.task, 'Commander les pièces');
      final b = await s.addItem(ItemKind.task, 'Réparer la porte');
      final engine = FakeEngine([
        {
          'echeance': '2026-12-10',
          'importance': 'haute',
          'duree_minutes': 90,
          'depend_de': [1, 7],
          'raison': 'Il faut les pièces avant.',
        },
      ]);
      final r = await Assistant(engine).suggest(b, s.openTasks, today);
      expect(engine.prompts.single, contains('mardi 2026-12-01'));
      expect(engine.prompts.single, contains('1. Commander les pièces'));
      expect(r.byAi, isTrue);
      expect(r.dueDate, '2026-12-10');
      expect(r.importance, Importance.high);
      expect(r.estimateMinutes, 90);
      expect(r.dependsOn, [a.id], reason: '7 est hors liste');
    });

    test('réponse aberrante : champs rejetés', () async {
      final s = await newState();
      final t = await s.addItem(ItemKind.task, 'Tâche');
      final r = await Assistant(
        FakeEngine([
          {
            'echeance': '2031-02-30',
            'importance': 'inconnue',
            'duree_minutes': 100000,
            'depend_de': [],
            'raison': '',
          },
        ]),
      ).suggest(t, [], today);
      expect(r.dueDate, isNull);
      expect(r.importance, isNull);
      expect(r.estimateMinutes, isNull);
    });

    test('les indices écrits dans le titre l\'emportent', () async {
      final s = await newState();
      final t = await s.addItem(
        ItemKind.task,
        'Payer la facture demain (15 min)',
      );
      final r = await Assistant(
        FakeEngine([
          {
            'echeance': '2026-12-20',
            'importance': 'normale',
            'duree_minutes': 60,
            'depend_de': [],
            'raison': 'x',
          },
        ]),
      ).suggest(t, [], today);
      expect(r.dueDate, '2026-12-02');
      expect(r.estimateMinutes, 15);
    });

    test('sans modèle : règles seulement', () async {
      final s = await newState();
      final t = await s.addItem(
        ItemKind.task,
        'Rappeler Marc vendredi (urgent)',
      );
      final r = await Assistant(null).suggest(t, [], today);
      expect(r.byAi, isFalse);
      expect(r.dueDate, '2026-12-04');
      expect(r.importance, Importance.high);
      expect(() => Assistant(null).rephrase(t), throwsA(isA<AiException>()));
    });

    test('détection, reformulation, découpage, fusion', () async {
      final s = await newState();
      final engine = FakeEngine([
        {
          'elements': [
            {
              'type': 'tache',
              'titre': 'Envoyer le devis',
              'texte': '',
              'echeance': '2026-12-04',
              'importance': 'haute',
              'liste': 'Travail',
            },
            {
              'type': 'memo',
              'titre': 'Code wifi',
              'texte': '1234',
              'echeance': null,
              'importance': 'aucune',
              'liste': null,
            },
          ],
        },
        '```json\n{"titre": "Envoyer le devis à Paul"}\n```',
        {
          'etapes': ['Ouvrir le modèle', 'Remplir les montants', 'Envoyer'],
        },
        {'titre': 'Préparer la réunion', 'texte': 'Ordre du jour et salle'},
      ]);
      final a = Assistant(engine);
      final found = await a.detect('blabla', today);
      expect(found.map((c) => c.kind), [ItemKind.task, ItemKind.memo]);
      expect(found.first.listName, 'Travail');
      expect(found.first.importance, Importance.high);

      final t = await s.addItem(ItemKind.task, 'devis paul');
      expect(await a.rephrase(t), 'Envoyer le devis à Paul');
      expect(await a.split(t), hasLength(3));
      final m = await a.merge(t, t);
      expect(m.title, 'Préparer la réunion');
    });

    test('réponse illisible : erreur claire', () async {
      final s = await newState();
      final t = await s.addItem(ItemKind.task, 'x');
      expect(
        () => Assistant(FakeEngine(['pas du json'])).rephrase(t),
        throwsA(isA<AiException>()),
      );
    });
  });

  group('état', () {
    test('scinder : étapes enchaînées, l\'originale attend la fin', () async {
      final s = await newState();
      final t = await s.addItem(ItemKind.task, 'Déménager');
      final steps = await s.splitTask(t, ['Cartons', 'Camion', 'Ménage']);
      expect(steps.map((i) => i.title), ['Cartons', 'Camion', 'Ménage']);
      expect(s.dependenciesOf(steps[1]).single.id, steps[0].id);
      expect(s.dependenciesOf(t).single.id, steps[2].id);
      expect(s.isBlocked(t), isTrue);
      expect(s.openTasks.first.title, 'Cartons');
    });

    test('fusionner : liens, dépendances et champs repris', () async {
      final s = await newState();
      final a = await s.addItem(ItemKind.task, 'A');
      final b = await s.addItem(ItemKind.task, 'B');
      final c = await s.addItem(ItemKind.task, 'C');
      final memo = await s.addItem(ItemKind.memo, 'M');
      await s.link(b, memo);
      await s.addDependency(c, b);
      await s.updateItem(a, (i) => i.estimateMinutes = 30);
      await s.updateItem(b, (i) {
        i.estimateMinutes = 15;
        i.importance = Importance.high;
        i.dueDate = '2026-12-05';
      });
      await s.mergeItems(a, b, title: 'A+B', body: 'texte');
      expect(s.itemById(b.id), isNull);
      expect(a.title, 'A+B');
      expect(a.estimateMinutes, 45);
      expect(a.importance, Importance.high);
      expect(a.dueDate, '2026-12-05');
      expect(s.linkedItems(a).single.id, memo.id);
      expect(s.dependenciesOf(c).single.id, a.id);
    });
  });

  group('contrôleur', () {
    test('suggestions de fond seulement si l\'énergie le permet', () async {
      final (state, _) = await newApp();
      final energy = EnergyMonitor.fixed(const EnergyState(batteryLevel: 25));
      final engine = FakeEngine([
        {
          'echeance': null,
          'importance': 'haute',
          'duree_minutes': 30,
          'depend_de': [],
          'raison': 'ok',
        },
      ]);
      final c = AiController(
        db: (await newDb()),
        state: state,
        energy: energy,
        engineFactory: (_) => engine,
      );
      addTearDown(c.dispose);
      await c.configure(const AiConfig(mode: AiMode.server), check: false);
      final t = await state.addItem(ItemKind.task, 'Nouvelle tâche');
      await Future<void>.delayed(const Duration(seconds: 6));
      expect(engine.prompts, isEmpty, reason: 'batterie à 25 %');

      energy.debugSet(const EnergyState(batteryLevel: 25, charging: true));
      await Future<void>.delayed(const Duration(seconds: 6));
      expect(engine.prompts, hasLength(1), reason: 'en charge');
      final sug = c.suggestionFor(t.id)!;
      expect(sug.importance, Importance.high);

      await c.applySuggestion(t, sug);
      expect(t.importance, Importance.high);
      expect(t.estimateMinutes, 30);
      expect(c.suggestionFor(t.id), isNull);
      expect(state.hasSuggestionRecord(t.id), isTrue);

      // Passage en arrière-plan sur batterie : modèle déchargé.
      energy.debugSet(const EnergyState(foreground: false, batteryLevel: 25));
      expect(engine.unloads, greaterThan(0));
    }, timeout: const Timeout(Duration(seconds: 30)));

    test('adresse en ligne refusée, réseau local accepté', () {
      expect(
        () => LocalServerEngine(Uri.parse('https://api.exemple.com')),
        throwsA(isA<AiException>()),
      );
      for (final ok in [
        'http://127.0.0.1:8080',
        'http://localhost:8080',
        'http://192.168.1.20:8080',
        'http://10.0.0.5:8080',
        'http://pc-bureau.local:8080',
      ]) {
        expect(isLocalAddress(Uri.parse(ok)), isTrue, reason: ok);
      }
      expect(isLocalAddress(Uri.parse('http://8.8.8.8')), isFalse);
      expect(isLocalAddress(Uri.parse('http://172.32.0.1')), isFalse);
    });
  });

  // Test d'intégration avec un vrai llama-server (ignoré sans variables) :
  //   LLAMA_TEST_SERVER=/chemin/llama-server LLAMA_TEST_MODEL=/chemin/modele.gguf
  final server = Platform.environment['LLAMA_TEST_SERVER'];
  final model = Platform.environment['LLAMA_TEST_MODEL'];
  test(
    'llama.cpp : démarrage, réponses JSON, arrêt',
    () async {
      final engine = ManagedLlamaEngine(
        serverPath: server!,
        modelPath: model!,
        threads: 2,
        contextSize: 2048,
      );
      addTearDown(engine.unload);
      final s = await newState();
      final t = await s.addItem(ItemKind.task, 'Préparer le budget');
      final a = Assistant(engine);
      // Le modèle de test produit du texte aléatoire : on vérifie seulement
      // que la chaîne complète fonctionne et que la sortie respecte le
      // schéma (donc se décode).
      final r = await a.suggest(t, s.openTasks, today);
      expect(r.byAi, isTrue);
      expect(engine.isRunning, isTrue);
      // Un titre vide est refusé par l'assistant (AiException) : avec des
      // poids aléatoires, les deux issues sont normales.
      try {
        expect(await a.rephrase(t), isNotEmpty);
      } on AiException catch (e) {
        expect(e.message, contains('titre'));
      }
      await engine.unload();
      expect(engine.isRunning, isFalse);
    },
    skip: server == null || model == null ? 'llama.cpp non configuré' : null,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
