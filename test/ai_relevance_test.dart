import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:taches_memos/ai/ai_controller.dart';
import 'package:taches_memos/ai/assistant.dart';
import 'package:taches_memos/ai/web_lookup.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/state/app_state.dart';

import 'ai_test.dart' show FakeEngine;
import 'helpers.dart';

final lundi = DateTime(2026, 12, 7);

Map<String, Object?> rep(
  String genre,
  String due, {
  String imp = 'normale',
  int min = 30,
  String? pas,
}) => {
  'analyse': 'À faire.',
  'genre': genre,
  'echeance': due,
  'importance': imp,
  'duree_minutes': min,
  'depend_de': <int>[],
  'premier_pas': pas,
};

Item memoire(String id, String titre, {String? due}) => Item(
  id: id,
  kind: ItemKind.task,
  title: titre,
  dueDate: due,
  createdAt: 0,
  updatedAt: 0,
  updatedBy: 't',
);

Future<(AppState, AiController, FakeEngine)> appli(
  List<Object> reponses, {
  DateTime Function()? clock,
}) async {
  final (state, sync) = await newApp(clock: clock);
  final e = FakeEngine(reponses);
  final ai = AiController(
    db: sync.db,
    state: state,
    clock: clock,
    engineFactory: (_) => e,
  );
  addTearDown(ai.dispose);
  await ai.configure(const AiConfig(mode: AiMode.embedded), check: false);
  return (state, ai, e);
}

void main() {
  group('échéance et importance', () {
    test('aucun délai au-delà de trois semaines', () {
      for (final f in Assistant.fourchettes.values) {
        if (f != null) expect(f.$2, lessThanOrEqualTo(21));
      }
    });

    test(
      'une démarche n\'est jamais basse, un rangement peut l\'être',
      () async {
        Future<TaskSuggestion> s(String genre) =>
            Assistant(FakeEngine([rep(genre, '2026-12-30', imp: 'basse')]))
                .suggest(memoire('a', 'papiers'), [], lundi);
        final d = await s('demarche');
        expect(d.importance, Importance.normal);
        expect(d.dueDate, '2026-12-13', reason: 'six jours au plus');
        expect((await s('rangement_loisir')).importance, Importance.low);
      },
    );

    test('tâche courte : dans les deux jours, sauf date écrite', () async {
      Future<TaskSuggestion> s(String genre, String titre) =>
          Assistant(FakeEngine([rep(genre, '2026-12-20', min: 10)]))
              .suggest(memoire('a', titre), [], lundi);
      final p = await Assistant(
        FakeEngine([rep('demarche', '2026-12-13', min: 20)]),
      ).suggest(memoire('p', 'payer facture'), [], lundi);
      expect(p.dueDate, '2026-12-09');
      final f = await s('demarche', 'payer facture');
      expect(f.dueDate, '2026-12-09');
      expect(f.reason, endsWith('Vite fait : dans les deux jours.'));
      expect(
        (await s('rangement_loisir', 'message forum')).dueDate,
        '2026-12-09',
      );
      expect((await s('date_donnee', 'payer le 20')).dueDate, '2026-12-20');
    });

    test('rendez-vous à prendre : pas lié à une tâche que seule l\'analyse '
        'cite', () async {
      final r =
          await Assistant(
            FakeEngine([
              {
                ...rep('prendre_rdv', '2026-12-09', min: 10),
                'analyse':
                    'Prendre rendez-vous. Elle dépend de « achat croquette ».',
                'depend_de': [1],
              },
            ]),
          ).suggest(memoire('a', 'rdv dentiste'), [
            memoire('b', 'achat croquette'),
          ], lundi);
      expect(r.dependsOn, isEmpty);
      expect(r.reason, isNot(contains('croquette')));
    });

    test('appel ramené à 15 min ; préparatifs avant l\'événement', () async {
      final a = await Assistant(
        FakeEngine([rep('visite', '2026-12-17', min: 150)]),
      ).suggest(memoire('a', 'appeler maman'), [], lundi);
      expect(a.estimateMinutes, 15);
      expect(a.dueDate, '2026-12-09');
      final e = await Assistant(
        FakeEngine([rep('evenement', '2026-12-19', min: 60)]),
      ).suggest(memoire('b', 'preparer anniversaire lucas le 19'), [], lundi);
      expect(e.dueDate, '2026-12-17');
    });

    test('repères de date : pas dans « 3d »', () {
      for (final t in ['le 15', '14h30', 'à 9 h', '12/03', '1er mars', '3j']) {
        expect(Assistant.hasDateCue(t), isTrue, reason: t);
      }
      for (final t in ['impression 3d', 'feuilles a4', 'écran 4K']) {
        expect(Assistant.hasDateCue(t), isFalse, reason: t);
      }
    });

    test('« date donnée » sans date dans le texte : dans la semaine', () async {
      final r = await Assistant(FakeEngine([rep('date_donnee', '2026-12-28')]))
          .suggest(memoire('a', 'impression 3d'), [], lundi);
      expect(r.dueDate, '2026-12-14');
      expect(r.reason, endsWith('Sans date écrite : dans la semaine.'));
    });

    test('jour plein : la date va au jour le moins chargé', () async {
      final autres = [
        for (var i = 0; i < 3; i++) memoire('o$i', 'x $i', due: '2026-12-11'),
        memoire('p', 'y', due: '2026-12-12'),
      ];
      final r = await Assistant(FakeEngine([rep('entretien', '2026-12-11')]))
          .suggest(memoire('a', 'nettoyer le four'), autres, lundi);
      expect(r.dueDate, '2026-12-13');
      // Date écrite par l'utilisateur : jamais déplacée.
      final f = await Assistant(FakeEngine([rep('date_donnee', '2026-12-11')]))
          .suggest(memoire('a', 'four avant vendredi'), autres, lundi);
      expect(f.dueDate, '2026-12-11');
    });

    test(
      'premier pas : gardé pour une vraie tâche, pas pour un geste',
      () async {
        Future<String?> pas(String genre, int min, String? p) async =>
            (await Assistant(
              FakeEngine([rep(genre, '2026-12-11', min: min, pas: p)]),
            ).suggest(memoire('a', 'trier les papiers'), [], lundi)).firstStep;
        expect(
          await pas('demarche', 60, 'sortir les papiers'),
          'Sortir les papiers',
        );
        expect(await pas('demarche', 10, 'sortir les papiers'), isNull);
        expect(await pas('courses', 60, 'faire une liste'), isNull);
        expect(await pas('demarche', 60, 'Trier les papiers'), isNull);
      },
    );
  });

  test('titre modifié pendant le calcul : analysé à nouveau', () async {
    final (state, _, e) = await appli([
      rep('entretien', '2026-12-13', min: 60),
      rep('geste_quotidien', '2026-12-08'),
    ], clock: () => lundi);
    e.gate = Completer<void>();
    final t = await state.addItem(ItemKind.task, 'faire');
    await Future<void>.delayed(const Duration(seconds: 6));
    await state.updateItem(t, (i) => i.title = 'faire une machine');
    e.gate!.complete();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(e.prompts, hasLength(2));
    expect(e.prompts.last, contains('faire une machine'));
    expect(t.dueDate, '2026-12-08');
  }, timeout: const Timeout(Duration(seconds: 20)));

  group('relance', () {
    test(
      'échéance de l\'IA dépassée : importance relevée, date gardée',
      () async {
        var now = DateTime(2026, 12, 7, 9);
        final (state, ai, _) = await appli([], clock: () => now);
        final t = await state.addItem(ItemKind.task, 'dossier');
        final s = TaskSuggestion(
          dueDate: '2026-12-10',
          importance: Importance.low,
          reason: 'Papiers.',
          genre: 'demarche',
          firstStep: 'Ouvrir le dossier',
          byAi: true,
        );
        await ai.autoApply(t.id, s);
        expect(state.aiNote(t.id)['premier_pas'], 'Ouvrir le dossier');
        Future<Importance> le(int jour) async {
          now = DateTime(2026, 12, jour, 9);
          state.setTaskSort(state.taskSort); // réveille le contrôleur
          await Future<void>.delayed(const Duration(milliseconds: 50));
          return t.importance;
        }

        expect(await le(10), Importance.low);
        expect(await le(11), Importance.normal);
        expect(ai.wasBoosted(t), isTrue);
        expect(await le(12), Importance.normal);
        expect(await le(17), Importance.high);
        expect(t.dueDate, '2026-12-10');
      },
    );

    test('choix de l\'utilisateur jamais touché', () async {
      var now = DateTime(2026, 12, 7, 9);
      final (state, ai, _) = await appli([], clock: () => now);
      final s = TaskSuggestion(
        dueDate: '2026-12-08',
        importance: Importance.low,
        reason: 'x',
        byAi: true,
      );
      final corrigee = await state.addItem(ItemKind.task, 'a');
      await ai.autoApply(corrigee.id, s);
      await state.updateItem(corrigee, (i) => i.dueDate = '2026-12-09');
      final datee = await state.addItem(
        ItemKind.task,
        'b',
        dueDate: '2026-12-08',
      );
      await ai.autoApply(datee.id, s);
      now = DateTime(2026, 12, 20);
      state.setTaskSort(state.taskSort);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(corrigee.importance, Importance.low);
      expect(datee.importance, Importance.low);
    });
  });

  test('l\'IA connaît les tâches de toutes les listes', () async {
    final state = await newState();
    await state.createList('A');
    await state.addItem(ItemKind.task, 'dans A');
    await state.createList('B');
    expect(state.openTasks, isEmpty);
    expect(state.allOpenTasks, hasLength(1));
  });

  group('listes', () {
    test('noms vides, refusés, trop petites : écartés ; répétitions comptées '
        'une fois', () async {
      final items = [
        memoire('1', 'acheter pain'),
        memoire('2', 'acheter pain'),
        memoire('3', 'acheter lait'),
        memoire('4', 'acheter piles'),
        memoire('5', 'rdv dentiste'),
      ];
      Future<List<ListProposal>> p(
        List<Object> l, {
        Set<String> refuses = const {},
      }) => Assistant(
        FakeEngine([
          {'listes': l},
        ]),
      ).proposeLists(items, [], refused: refuses);
      Map<String, Object> g(String n, List<int> t) => {'nom': n, 'taches': t};

      final r = await p([
        g('courses', [1, 2, 3, 99]),
        g('Santé', [4]),
        g('Divers', [1, 2, 3, 4]),
      ]);
      expect(r.single.name, 'Courses');
      expect(r.single.itemIds, ['1', '2', '3', '4']);
      expect(
        await p([
          g('Courses', [1, 2]),
        ]),
        isEmpty,
      );
      expect(
        await p(
          [
            g('COURSES', [1, 2, 3]),
          ],
          refuses: {'Courses'},
        ),
        isEmpty,
      );
    });

    test(
      'fond : proposée, acceptée ; refusée : plus jamais proposée',
      () async {
        final (state, ai, e) = await appli([
          for (var i = 0; i < 3; i++) rep('courses', '2026-12-09'),
          {
            'listes': [
              {
                'nom': 'Courses',
                'taches': [1, 2, 3],
              },
            ],
          },
          {
            'listes': [
              {
                'nom': 'Maison',
                'taches': [1, 2, 3],
              },
            ],
          },
        ], clock: () => lundi);
        for (final t in ['pain', 'lait', 'piles']) {
          await state.addItem(ItemKind.task, t);
        }
        await Future<void>.delayed(const Duration(seconds: 6));
        expect(e.prompts, hasLength(4));
        final p = ai.listProposals.single;
        expect(p.name, 'Courses');
        expect(state.lists, isEmpty, reason: 'rien sans accord');
        await ai.acceptList(p);
        expect(state.selectedListId, isNull, reason: 'la vue ne change pas');
        expect(state.openTaskCount(state.lists.single.id), 3);
        expect(ai.listProposals, isEmpty);

        for (final t in ['four', 'vitres', 'joint']) {
          await state.addItem(ItemKind.task, t);
        }
        expect(await ai.askLists(), 1);
        await ai.refuseList(ai.listProposals.single);
        expect(ai.listProposals, isEmpty);
        expect(state.aiRecord('ia-listes')['refusees'], ['Maison']);
      },
      timeout: const Timeout(Duration(seconds: 30)),
    );
  });

  group('internet', () {
    test('coupé par défaut, y compris pour d\'anciens réglages', () async {
      expect(const AiConfig().web, isFalse);
      expect(AiConfig.fromJson({'mode': 'embedded'}).web, isFalse);
      final (_, ai, _) = await appli([]);
      expect(ai.assistant.web, isNull);
      await ai.configure(ai.config.copyWith(web: true), check: false);
      expect(ai.assistant.web, isNotNull);
    });

    test('mots envoyés : ni personne, ni nombre, ni adresse', () {
      String? k(String t) => WebLookup.keywords(memoire('a', t));
      expect(k('renouveler passeport'), 'renouveler passeport');
      expect(k('appeler maman'), isNull);
      expect(k('sms a julie pour samedi'), isNull);
      expect(k('dossier Dupont 0612345678 a@b.fr'), 'dossier');
      expect(k('acheter 2 pneus'), 'pneus');
      expect(k('acheter'), isNull);
    });

    test(
      'réponse lue, mise en cache, donnée au modèle ; panne sans effet',
      () async {
        final recus = <Uri>[];
        final srv = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => srv.close(force: true));
        srv.listen((r) {
          recus.add(r.uri);
          r.response
            ..headers.contentType = ContentType.json
            ..write(
              jsonEncode({
                'query': {
                  'pages': [
                    {
                      'index': 1,
                      'title': 'Passeport',
                      'extract': 'Un document.',
                    },
                  ],
                },
              }),
            )
            ..close();
        });
        final web = WebLookup(
          base: Uri.parse('http://127.0.0.1:${srv.port}/w'),
        );
        final t = memoire('a', 'renouveler passeport')..body = 'secret';
        final e = FakeEngine([
          rep('demarche', '2026-12-11'),
          rep('demarche', '2026-12-11'),
        ]);
        final a = Assistant(e, web: web);
        await a.suggest(t, [], lundi);
        await a.suggest(t, [], lundi);
        expect(recus, hasLength(1));
        expect(recus.single.toString(), isNot(contains('secret')));
        expect(e.prompts.last, contains('Passeport : Un document.'));
        expect(e.systems.last, isNot(contains('Un document.')));
        await srv.close(force: true);
        expect(await web.lookup(memoire('b', 'changer pneus')), isNull);
      },
    );
  });
}
