import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:taches_memos/ai/ai_controller.dart';
import 'package:taches_memos/ai/ai_engine.dart';
import 'package:taches_memos/ai/assistant.dart';
import 'package:taches_memos/ai/embedded_engine.dart';
import 'package:taches_memos/energy/energy_monitor.dart';
import 'package:taches_memos/energy/energy_policy.dart';
import 'package:taches_memos/model/models.dart';

import 'helpers.dart';

/// Moteur factice : renvoie des réponses JSON préparées.
class FakeEngine implements AiEngine {
  FakeEngine(this.responses);

  final List<Object> responses;
  final prompts = <String>[];
  final systems = <String>[];
  int unloads = 0;

  /// Si défini, chaque réponse attend ce signal (calcul « en cours »).
  Completer<void>? gate;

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
    systems.add(system);
    if (gate != null) await gate!.future;
    final r = responses.removeAt(0);
    return r is String ? r : jsonEncode(r);
  }

  @override
  Future<void> unload() async => unloads++;
}

final today = DateTime(2026, 12, 1);

void main() {
  test('analyse coupée par le schéma : phrases complètes ou « … »', () {
    const a =
        'La tâche demande peu de temps. Rien ne presse, cela peut attendre. '
        'Il faut raisonnablement l\'avoir fait d';
    expect(completeSentences(a, a.length), endsWith('cela peut attendre.'));
    expect(completeSentences('Court.', 320), 'Court.');
    final b = List.filled(80, 'mot').join(' ');
    expect(completeSentences(b, b.length), endsWith('mot…'));
  });

  group('repères de dates', () {
    test(
      'chaque jour de la semaine une fois, semaine prochaine, fin du mois',
      () {
        final c = calendarText(DateTime(2026, 12, 7, 15, 30));
        expect(c, contains('Aujourd\'hui : lundi 2026-12-07.'));
        expect(c, contains('mardi 2026-12-08 (demain)'));
        expect(c, contains('mercredi 2026-12-09 (après-demain)'));
        expect(c, contains('jeudi 2026-12-10'));
        expect(c, contains('lundi 2026-12-14.'));
        expect(c, contains('du 2026-12-14 au 2026-12-20'));
        expect(c, contains('Fin du mois : 2026-12-31.'));
        expect(c, contains('Dans 1 semaine : 2026-12-14'));
        expect(c, contains('dans 2 semaines : 2026-12-21'));
        expect(c, contains('dans 6 semaines : 2027-01-18.'));
      },
    );

    test('fin de mois et d\'année', () {
      final c = calendarText(DateTime(2026, 12, 30));
      expect(c, contains('vendredi 2027-01-01'));
      expect(c, contains('du 2027-01-04 au 2027-01-10'));
      expect(c, contains('Fin du mois : 2026-12-31.'));
    });

    test('dimanche : la semaine prochaine commence demain', () {
      final c = calendarText(DateTime(2026, 12, 6));
      expect(c, contains('du 2026-12-07 au 2026-12-13'));
    });

    test('jours fériés des 6 prochaines semaines', () {
      final c = calendarText(DateTime(2026, 12, 11));
      expect(
        c,
        contains(
          'Jours fériés (magasins et services souvent fermés) : '
          '2026-12-25 (Noël), 2027-01-01 (jour de l\'an).',
        ),
      );
      expect(calendarText(DateTime(2026, 9, 1)), isNot(contains('fériés')));
    });

    test('jours fériés mobiles (Pâques)', () {
      String iso(DateTime d) => d.toIso8601String().substring(0, 10);
      final y2026 = {
        for (final e in publicHolidays(2026).entries) iso(e.key): e.value,
      };
      expect(y2026['2026-04-06'], 'lundi de Pâques');
      expect(y2026['2026-05-14'], 'Ascension');
      expect(y2026['2026-05-25'], 'lundi de Pentecôte');
      final y2027 = {
        for (final e in publicHolidays(2027).entries) iso(e.key): e.value,
      };
      expect(y2027['2027-03-29'], 'lundi de Pâques');
      expect(y2027['2027-05-06'], 'Ascension');
      expect(y2027['2027-05-17'], 'lundi de Pentecôte');
      expect(y2027.length, 11);
    });
  });

  test('PC 8 Go : texte long découpé, fils = cœurs physiques', () async {
    final lines = [for (var i = 0; i < 400; i++) '- Tâche numéro $i à faire'];
    final chunks = Assistant.splitForModel(lines.join('\n'));
    expect(chunks.length, greaterThan(1));
    for (final c in chunks) {
      expect(c.length, lessThanOrEqualTo(Assistant.detectChunkChars));
    }
    expect(chunks.join('\n'), lines.join('\n'), reason: 'rien de perdu');
    expect(Assistant.splitForModel('x' * 8000).length, 6);
    for (final c in chunks) {
      expect(
        c.split('\n').where((l) => l.trim().isNotEmpty).length,
        lessThanOrEqualTo(Assistant.detectChunkLines),
      );
    }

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

    expect(EmbeddedEngine.defaultThreads(8), 4, reason: 'i5-8250U');
    expect(EmbeddedEngine.defaultThreads(4), 2, reason: 'i5-7300U');
    expect(EmbeddedEngine.defaultThreads(1), 1);
    expect(EmbeddedEngine.defaultThreads(8, mobile: true), 4, reason: 'Pixel');
    expect(EmbeddedEngine(modelPath: '').contextSize, 4096);
  });

  group('assistant', () {
    test('indices : rdv déjà à prendre, « pour samedi »', () async {
      final s = await newState();
      final rdv = await s.addItem(ItemKind.task, 'rdv dentiste');
      final prendre = await s.addItem(
        ItemKind.task,
        'Prendre rendez-vous dentiste',
      );
      final sms = await s.addItem(
        ItemKind.task,
        'envoyer sms a julie pour samedi',
      );
      final lundi = DateTime(2026, 12, 7);
      expect(
        suggestionHints(rdv, [sms, prendre], lundi).single,
        allOf(contains('n° 2'), contains('ALLER')),
      );
      expect(suggestionHints(prendre, [rdv], lundi), isEmpty);
      expect(
        suggestionHints(sms, [rdv], lundi).single,
        allOf(contains('vendredi 2026-12-11'), isNot(contains('2026-12-12'))),
      );
      // Jour nommé dans la note, que les règles ne lisent pas.
      final pres = await s.addItem(
        ItemKind.task,
        'Préparer la présentation pour le client',
        body: 'Présentation vendredi à 14 h.',
      );
      expect(
        suggestionHints(pres, [], lundi).single,
        contains('« vendredi » = le vendredi 2026-12-11'),
      );
      final ambigu = await s.addItem(ItemKind.task, 'appeler lundi prochain');
      expect(suggestionHints(ambigu, [], lundi), isEmpty);
      final engine = FakeEngine([
        {
          'echeance': '2026-12-10',
          'importance': 'normale',
          'duree_minutes': 90,
          'depend_de': [1],
          'analyse': 'Y aller.',
        },
      ]);
      final r = await Assistant(engine).suggest(rdv, [rdv, prendre], lundi);
      expect(engine.prompts.single, contains('À savoir : La tâche n° 1'));
      expect(r.dependsOn, [prendre.id]);
      // Les règles lisent « samedi » comme le samedi lui-même : la date
      // retenue est ramenée à la veille, mais une date plus tôt est gardée.
      for (final (rendue, attendue) in [
        ('2026-12-12', '2026-12-11'),
        ('2026-12-09', '2026-12-09'),
      ]) {
        final e = FakeEngine([
          {
            'echeance': rendue,
            'importance': 'normale',
            'duree_minutes': 5,
            'depend_de': <int>[],
            'analyse': 'Prévenir Julie.',
          },
        ]);
        final p = await Assistant(e).suggest(sms, [sms], lundi);
        expect(p.dueDate, attendue);
      }
    });

    test('date ramenée dans la fourchette du genre', () async {
      final s = await newState();
      final four = await s.addItem(ItemKind.task, 'nettoyer le four');
      final sac = await s.addItem(ItemKind.task, 'trouver sac a dos');
      final caf = await s.addItem(ItemKind.task, 'dossier caf avant le 15');
      final lundi = DateTime(2026, 12, 7);
      Future<String?> date(
        Item t,
        String genre,
        String rendue,
        DateTime j,
      ) async {
        final e = FakeEngine([
          {
            'analyse': 'À faire.',
            'genre': genre,
            'echeance': rendue,
            'importance': 'normale',
            'duree_minutes': 30,
            'depend_de': <int>[],
          },
        ]);
        final r = await Assistant(e).suggest(t, [t], j);
        expect(r.genre, genre);
        return r.dueDate;
      }

      // Entretien : du 11 au 19/12 ; trop tôt → le 11, dans la fourchette
      // → inchangée.
      expect(await date(four, 'entretien', '2026-12-09', lundi), '2026-12-11');
      expect(await date(four, 'entretien', '2026-12-18', lundi), '2026-12-18');
      // Pas de fourchette pour un événement.
      expect(await date(four, 'evenement', '2026-12-09', lundi), '2026-12-09');
      // Repère de date dans le titre : la date n'est pas touchée.
      expect(await date(caf, 'demarche', '2026-12-09', lundi), '2026-12-09');
      // Borne un jour férié (Noël) : la veille.
      final vendredi = DateTime(2026, 12, 11);
      expect(
        await date(sac, 'achat_objet', '2027-01-05', vendredi),
        '2026-12-24',
      );
      // Noël dans la fourchette d'un achat : la veille.
      expect(
        await date(sac, 'achat_objet', '2026-12-25', vendredi),
        '2026-12-24',
      );
      // Mais pas pour un geste du quotidien.
      expect(
        await date(
          four,
          'geste_quotidien',
          '2026-12-25',
          DateTime(2026, 12, 24),
        ),
        '2026-12-25',
      );
    });

    test('explication : phrase du genre, sans date du modèle', () async {
      final s = await newState();
      final four = await s.addItem(ItemKind.task, 'nettoyer le four');
      final santa = await s.addItem(ItemKind.task, 'secret santa');
      final lundi = DateTime(2026, 12, 7);
      final e = FakeEngine([
        {
          'analyse': 'Nettoyer le four.',
          'genre': 'entretien',
          'echeance': '2026-12-09',
          'importance': 'normale',
          'duree_minutes': 60,
          'depend_de': <int>[],
        },
      ]);
      final r = await Assistant(e).suggest(four, [four], lundi);
      expect(r.dueDate, '2026-12-11');
      expect(r.reason, 'Nettoyer le four. ${Assistant.quand('entretien')}');
      expect(
        suggestionHints(santa, [], lundi).single,
        allOf(
          contains('Noël = le vendredi 2026-12-25'),
          contains('entre le 2026-12-18 et le 2026-12-22'),
        ),
      );
    });

    test('suggestion validée : date, bornes, dépendances connues', () async {
      final s = await newState();
      final a = await s.addItem(ItemKind.task, 'Commander les pièces');
      final b = await s.addItem(ItemKind.task, 'Réparer la porte au plus vite');
      final engine = FakeEngine([
        {
          'echeance': '2026-12-10',
          'importance': 'haute',
          'duree_minutes': 90,
          'depend_de': [1, 7],
          'analyse': 'Il faut les pièces avant.',
        },
      ]);
      final r = await Assistant(engine).suggest(b, s.openTasks, today);
      // Calendrier dans la consigne (commune aux tâches du jour, gardée
      // lue par le moteur), la tâche et la liste dans le message.
      expect(engine.systems.single, contains('mardi 2026-12-01'));
      expect(engine.prompts.single, isNot(contains('mardi 2026-12-01')));
      expect(engine.prompts.single, contains('1. Commander les pièces'));
      expect(r.byAi, isTrue);
      expect(r.dueDate, '2026-12-10');
      expect(r.importance, Importance.high);
      expect(r.estimateMinutes, 90);
      expect(r.dependsOn, [a.id], reason: '7 est hors liste');
    });

    test('dépendance gardée seulement si elle porte sur la même chose', () {
      Item t(String titre) => Item(
        id: titre,
        kind: ItemKind.task,
        title: titre,
        createdAt: 0,
        updatedAt: 0,
        updatedBy: 'test',
      );
      bool ok(String dep, String texte) =>
          Assistant.dependanceJustifiee(t(dep), texte);
      expect(
        ok(
          'Commander les pièces pour la porte du garage',
          'Réparer la porte du garage',
        ),
        isTrue,
      );
      expect(ok('prendre rdv dentiste', 'rdv dentiste'), isTrue);
      expect(
        ok(
          'acheter vis et chevilles',
          'monter l etagere du salon Installer une étagère avec des vis et '
              'des chevilles.',
        ),
        isTrue,
      );
      expect(
        ok(
          'Récupérer les chiffres de ventes auprès de Paul',
          'Préparer la présentation pour le client. Elle a besoin des '
              'chiffres de ventes.',
        ),
        isTrue,
      );
      // Bancs 134 et 138 : seul un verbe d'action était commun.
      expect(
        ok(
          'trouver sac a dos de randonnee',
          'changer ampoule salle de bain Remplacer une ampoule, ce qui '
              'implique de trouver l\'ampoule appropriée et de l\'acheter.',
        ),
        isFalse,
      );
      expect(
        ok(
          'trouver sac a dos de randonnee',
          'changer le joint de la douche Acheter le joint et le remplacer.',
        ),
        isFalse,
      );
      expect(
        ok('achat pelle', 'tondre la pelouse Utiliser la tondeuse.'),
        isFalse,
      );
    });

    test('analyse : les autres tâches et les consignes en sont retirées', () {
      Item t(String titre, {String note = ''}) => Item(
        id: titre,
        kind: ItemKind.task,
        title: titre,
        body: note,
        createdAt: 0,
        updatedAt: 0,
        updatedBy: 'test',
      );
      final autres = [t('revoir mamie'), t('preparation voyage espagne')];
      String n(String a, {bool deps = false, String note = ''}) =>
          Assistant.nettoyerAnalyse(
            a,
            t('x', note: note),
            autres,
            avecDependance: deps,
          );
      expect(
        n(
          'Cette tâche demande d\'appeler sa mère. Elle est liée à la tâche '
          'de revoir la grand-mère.',
        ),
        'Cette tâche demande d\'appeler sa mère.',
      );
      expect(
        n(
          'Réserver un hôtel en Espagne. Elle dépend de la tâche 2 '
          '(préparation voyage espagne) car elle concerne le même projet.',
          deps: true,
        ),
        'Réserver un hôtel en Espagne. Elle dépend de la tâche '
        '« preparation voyage espagne » car elle concerne le même projet.',
      );
      expect(
        n('Prendre rendez-vous. Elle ne dépend d\'aucune autre tâche.'),
        'Prendre rendez-vous.',
      );
      expect(
        n('Selon les consignes, il faut rendre les livres. Rien d\'autre.'),
        'Il faut rendre les livres. Rien d\'autre.',
      );
      expect(n('La note précise samedi.'), 'Le titre précise samedi.');
      expect(
        n('La note précise samedi.', note: 'Avant samedi'),
        'La note précise samedi.',
      );
    });

    test('échéance pas avant celle de la tâche dont elle dépend', () async {
      final s = await newState();
      final prendre = await s.addItem(ItemKind.task, 'prendre rdv veto');
      prendre.dueDate = '2026-12-12';
      final aller = await s.addItem(
        ItemKind.task,
        'emmener le chat chez le veto',
      );
      final engine = FakeEngine([
        {
          'analyse': 'Emmener le chat chez le vétérinaire.',
          'genre': 'courses',
          'echeance': '2026-12-09',
          'importance': 'normale',
          'duree_minutes': 90,
          'depend_de': [1],
        },
      ]);
      final r = await Assistant(engine)
          .suggest(aller, [prendre, aller], DateTime(2026, 12, 7));
      expect(r.dependsOn, [prendre.id]);
      expect(r.dueDate, '2026-12-12');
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
            'analyse': '',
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
            'analyse': 'x',
          },
        ]),
      ).suggest(t, [], today);
      expect(r.dueDate, '2026-12-02');
      expect(r.estimateMinutes, 15);
    });

    test('date sans repère dans le texte : choisie par l\'IA', () async {
      final s = await newState();
      final t = await s.addItem(ItemKind.task, 'Trier les photos de vacances');
      Future<TaskSuggestion> run(String due, String imp) => Assistant(
        FakeEngine([
          {
            'echeance': due,
            'importance': imp,
            'duree_minutes': 60,
            'depend_de': [],
            'analyse': 'x',
          },
        ]),
      ).suggest(t, [], today);
      expect((await run('2026-12-20', 'normale')).dueDate, '2026-12-20');
      // Trop lointaine pour prioriser : écartée.
      expect((await run('2027-06-01', 'basse')).dueDate, isNull);
      expect((await run('2026-12-01', 'haute')).dueDate, '2026-12-01');
      expect(Assistant.hasDateCue('Rendre le dossier lundi'), isTrue);
      expect(Assistant.hasDateCue('Payer avant le 10'), isTrue);
      expect(Assistant.hasDateCue('Ranger le grenier'), isFalse);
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
      // L'importance n'est plus devinée à l'import : l'IA la propose
      // ensuite tâche par tâche.
      expect(found.first.importance, Importance.none);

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
      final energy = EnergyMonitor.fixed(const EnergyState(batteryLevel: 15));
      final engine = FakeEngine([
        {
          'echeance': null,
          'importance': 'haute',
          'duree_minutes': 30,
          'depend_de': [],
          'analyse': 'ok',
        },
      ]);
      final c = AiController(
        db: (await newDb()),
        state: state,
        energy: energy,
        engineFactory: (_) => engine,
      );
      addTearDown(c.dispose);
      await c.configure(const AiConfig(mode: AiMode.embedded), check: false);
      final t = await state.addItem(ItemKind.task, 'Nouvelle tâche');
      await Future<void>.delayed(const Duration(seconds: 6));
      expect(engine.prompts, isEmpty, reason: 'batterie à 15 %');

      energy.debugSet(const EnergyState(batteryLevel: 15, charging: true));
      await Future<void>.delayed(const Duration(seconds: 6));
      expect(engine.prompts, hasLength(1), reason: 'en charge');
      // Champs vides remplis par l'IA elle-même.
      final done = state.itemById(t.id)!;
      expect(done.importance, Importance.high);
      expect(done.estimateMinutes, 30);
      expect(c.suggestionFor(t.id), isNull);
      expect(state.hasSuggestionRecord(t.id), isTrue);

      // Passage en arrière-plan sur batterie : modèle déchargé.
      energy.debugSet(const EnergyState(foreground: false, batteryLevel: 15));
      expect(engine.unloads, greaterThan(0));
    }, timeout: const Timeout(Duration(seconds: 30)));
  });

  // Test d'intégration avec le vrai moteur intégré (ignoré sans variables) :
  //   LLAMA_EMBARQUE_LIB=/chemin/libllama_embarque.so
  //   LLAMA_TEST_MODEL=/chemin/modele.gguf
  final lib = Platform.environment['LLAMA_EMBARQUE_LIB'];
  final model = Platform.environment['LLAMA_TEST_MODEL'];
  test(
    'IA intégrée : chargement, réponses JSON conformes, arrêt',
    () async {
      final engine = EmbeddedEngine(
        modelPath: model!,
        threads: 2,
        contextSize: 2048,
        libraryPath: lib,
      );
      addTearDown(engine.unload);
      final s = await newState();
      final t = await s.addItem(ItemKind.task, 'Préparer le budget');
      final a = Assistant(engine);
      // Le modèle de test produit du texte aléatoire : on vérifie que la
      // chaîne complète fonctionne et que chaque sortie respecte son
      // schéma (la grammaire GBNF générée est acceptée par llama.cpp).
      final r = await a.suggest(t, s.openTasks, today);
      expect(r.byAi, isTrue);
      expect(engine.isLoaded, isTrue);
      expect(engine.llamaVersion, isNotEmpty);
      expect(engine.lastStats!.generatedTokens, greaterThan(0));
      expect(engine.lastStats!.promptTokens, greaterThan(10));
      for (final call in <Future<Object?> Function()>[
        () => a.rephrase(t),
        () => a.split(t),
        () => a.detect('Acheter du pain demain. Appeler Paul.', today),
      ]) {
        // Avec des poids aléatoires, un titre vide est refusé par
        // l'assistant : les deux issues sont normales.
        try {
          await call();
        } on AiException catch (e) {
          expect(e.message, isNot(contains('Grammaire')));
        }
      }
      await engine.unload();
      expect(engine.isLoaded, isFalse);
      // Rechargement à la demande après déchargement.
      await engine.check();
      expect(engine.isLoaded, isTrue);
    },
    skip: lib == null || model == null ? 'moteur intégré non configuré' : null,
    timeout: const Timeout(Duration(minutes: 3)),
  );

  // « Arrêter » touché juste après l'ajout d'une tâche : le calcul qui
  // suivait le chargement allait jusqu'au bout (essai du 27/12/2026).
  test(
    'IA intégrée : arrêt demandé pendant le chargement du modèle',
    () async {
      final engine = EmbeddedEngine(
        modelPath: model!,
        threads: 2,
        contextSize: 2048,
        libraryPath: lib,
      );
      addTearDown(engine.unload);
      final calcul = expectLater(
        engine.complete(system: 'Consigne', user: 'Texte', maxTokens: 400),
        throwsA(isA<AiException>()),
      );
      await Future<void>.delayed(Duration.zero);
      expect(engine.isLoaded, isFalse);
      await engine.unload();
      await calcul;
      expect(engine.isLoaded, isFalse);
      // Une demande suivante repart normalement.
      expect(
        await engine.complete(system: 'Consigne', user: 'Texte', maxTokens: 8),
        isA<String>(),
      );
    },
    skip: lib == null || model == null ? 'moteur intégré non configuré' : null,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
