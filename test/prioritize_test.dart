import 'package:flutter_test/flutter_test.dart';
import 'package:taches_memos/ai/ai_controller.dart';
import 'package:taches_memos/ai/assistant.dart';
import 'package:taches_memos/energy/energy_monitor.dart';
import 'package:taches_memos/energy/energy_policy.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/ui/format.dart' show toIsoDate;

import 'ai_test.dart' show FakeEngine;
import 'helpers.dart';

final _today = DateTime(2026, 12, 7);

void main() {
  test('planification de plusieurs tâches : classement, échéances, '
      'dépendances vers les autres tâches', () async {
    final s = await newState();
    final photos = await s.addItem(ItemKind.task, 'Trier les photos');
    final fuite = await s.addItem(
      ItemKind.task,
      'Appeler le plombier',
      body: 'Fuite sous l\'évier',
    );
    final porte = await s.addItem(ItemKind.task, 'Réparer la porte');
    final pieces = await s.addItem(ItemKind.task, 'Commander les pièces');
    await s.updateItem(pieces, (i) {
      i.dueDate = '2026-12-09';
      i.importance = Importance.normal;
    });
    final engine = FakeEngine([
      {
        'ordre': [2, 3, 1],
        // Réponses dans le désordre : retrouvées par leur numéro.
        'taches': [
          {
            'n': 2,
            'echeance': '2026-12-07',
            'importance': 'haute',
            'duree_minutes': 15,
            'depend_de': <int>[],
          },
          {
            'n': 1,
            'echeance': '2027-06-01', // à plus de 90 jours sans repère
            'importance': 'basse',
            'duree_minutes': 120,
            'depend_de': <int>[],
          },
          {
            'n': 3,
            'echeance': '2026-12-12',
            'importance': 'normale',
            'duree_minutes': 90,
            'depend_de': [4, 3], // 4 = « Commander les pièces » ; 3 = elle-même
          },
        ],
      },
    ]);
    final r = await Assistant(engine)
        .prioritize([photos, fuite, porte], s.openTasks, _today);
    expect(engine.prompts.single, contains('4. « Commander les pièces » '));
    expect(engine.prompts.single, contains('échéance 2026-12-09'));
    expect(engine.prompts.single, contains('note : Fuite sous l\'évier'));

    expect(r, hasLength(3));
    expect(r[0].dueDate, isNull, reason: 'date trop lointaine écartée');
    expect(r[0].importance, Importance.low);
    expect(r[0].estimateMinutes, 120);
    expect(r[1].dueDate, '2026-12-07');
    expect(r[1].importance, Importance.high);
    expect(r[1].reason, contains('1'));
    expect(r[2].dueDate, '2026-12-12');
    expect(r[2].dependsOn, [pieces.id]);
    expect(r.every((x) => x.byAi), isTrue);
  });

  test(
    'les champs déjà remplis et les indices du titre sont respectés',
    () async {
      final s = await newState();
      final a = await s.addItem(ItemKind.task, 'Rendre le dossier demain');
      final b = await s.addItem(ItemKind.task, 'Ranger le garage');
      await s.updateItem(b, (i) => i.importance = Importance.high);
      final engine = FakeEngine([
        {
          'ordre': [1, 2],
          'taches': [
            {
              'n': 1,
              'echeance': '2026-12-20',
              'importance': 'normale',
              'duree_minutes': 30,
              'depend_de': <int>[],
            },
            {
              'n': 2,
              'echeance': '2026-12-26',
              'importance': 'basse',
              'duree_minutes': 240,
              'depend_de': <int>[],
            },
          ],
        },
      ]);
      final r = await Assistant(engine).prioritize([a, b], s.openTasks, _today);
      expect(r[0].dueDate, '2026-12-08', reason: '« demain » l\'emporte');
      expect(r[1].importance, isNull, reason: 'déjà remplie');
      expect(r[1].dueDate, '2026-12-26');
    },
  );

  test('l\'IA de fond planifie ensemble les tâches en attente', () async {
    final (state, _) = await newApp();
    String d(int days) => toIsoDate(DateTime.now().add(Duration(days: days)));
    final engine = FakeEngine([
      {
        'ordre': [2, 1, 3],
        'taches': [
          for (final (n, due, imp) in [
            (1, d(4), 'normale'),
            (2, d(1), 'haute'),
            (3, d(29), 'basse'),
          ])
            {
              'n': n,
              'echeance': due,
              'importance': imp,
              'duree_minutes': 20,
              'depend_de': <int>[],
            },
        ],
      },
    ]);
    final c = AiController(
      db: await newDb(),
      state: state,
      energy: EnergyMonitor.fixed(const EnergyState(charging: true)),
      engineFactory: (_) => engine,
    );
    addTearDown(c.dispose);
    final t1 = await state.addItem(ItemKind.task, 'Achat croquettes');
    final t2 = await state.addItem(ItemKind.task, 'Secret santa');
    final t3 = await state.addItem(ItemKind.task, 'Mise à jour logiciels');
    await c.configure(const AiConfig(mode: AiMode.embedded), check: false);
    await Future<void>.delayed(const Duration(seconds: 6));
    expect(engine.prompts, hasLength(1), reason: 'une seule demande');
    expect(state.itemById(t1.id)!.dueDate, d(4));
    expect(state.itemById(t2.id)!.importance, Importance.high);
    expect(state.itemById(t3.id)!.dueDate, d(29));
    for (final t in [t1, t2, t3]) {
      expect(state.analyzedByAi(t.id), isTrue);
    }
  }, timeout: const Timeout(Duration(seconds: 20)));
}
