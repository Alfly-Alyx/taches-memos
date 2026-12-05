// Scénario d'utilisation réaliste pour mesurer temps et consommation :
// des notes sont écrites dans l'appli (vraie base de données), puis
// traitées par l'IA comme le ferait une personne : tâches détectées dans
// chaque mémo, suggestions appliquées, reformulation, étapes.
import 'package:taches_memos/ai/assistant.dart';
import 'package:taches_memos/ai/embedded_engine.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/state/app_state.dart';

import 'mesure_commune.dart';

/// Mémos écrits pendant le scénario (titre, texte).
const memosScenario = [
  (
    'Réunion d\'équipe du lundi',
    'Point sur le chantier de la salle de réunion.\n'
        'Sophie envoie le planning des travaux d\'ici jeudi.\n'
        'Il faut commander les chaises avant la fin du mois.\n'
        'Prévoir un devis pour la climatisation (urgent, il fait trop chaud).\n'
        'Prochaine réunion le 12.',
  ),
  (
    'Maison',
    'La chaudière fait du bruit, appeler le chauffagiste.\n'
        'Changer l\'ampoule de l\'entrée.\n'
        'Le code du portail est 2580.\n'
        'Penser à payer la cotisation avant le 10.',
  ),
  (
    'Idées pour le site',
    'Ajouter une page avec les horaires d\'ouverture.\n'
        'Refaire les photos de la boutique.\n'
        'Idée : une lettre d\'information tous les mois.\n'
        'Demander à Marc combien coûte l\'hébergement.',
  ),
  (
    'Appel avec la banque',
    'Le conseiller rappelle mardi pour le prêt.\n'
        'Envoyer les trois derniers relevés de salaire.\n'
        'Taux proposé : 3,1 %, à comparer avec une autre banque.',
  ),
  (
    'Vacances de février',
    'Réserver le gîte avant fin décembre.\n'
        'Vérifier la date de validité des passeports.\n'
        'Faire réviser la voiture avant le départ.',
  ),
];

/// Tâches tapées directement pendant le scénario.
const tachesScenario = [
  'appeler dentiste pr rdv',
  'Préparer la présentation pour le client Dupont',
  'Faire les courses pour le repas de samedi',
  'Trier les papiers administratifs',
];

/// Écrit les notes et les fait traiter par l'IA ; renvoie le nombre
/// d'appels à l'IA.
Future<int> scenarioUsage(
  AppState state,
  EmbeddedEngine engine,
  void Function(String) log,
) async {
  final a = Assistant(engine);
  final today = DateTime.now();
  var calls = 0;
  var aiTime = Duration.zero;
  var generated = 0;
  final total = Stopwatch()..start();

  Future<T?> ia<T>(String what, Future<T> Function() f) async {
    final sw = Stopwatch()..start();
    try {
      final r = await f();
      return r;
    } catch (e) {
      log('  $what : erreur : $e');
      return null;
    } finally {
      calls++;
      aiTime += sw.elapsed;
      final s = engine.lastStats;
      generated += s?.generatedTokens ?? 0;
      log(
        '  $what : ${sec(sw.elapsed)} s'
        '${s == null ? '' : ' (${s.generatedTokens} jetons)'}',
      );
    }
  }

  Future<void> suggerer(Item t) async {
    final s = await ia(
      'suggestion « ${t.title} »',
      () => a.suggest(t, state.openTasks, today),
    );
    if (s == null) return;
    await state.updateItem(t, (i) {
      i.dueDate ??= s.dueDate;
      if (i.importance == Importance.none && s.importance != null) {
        i.importance = s.importance!;
      }
      i.estimateMinutes ??= s.estimateMinutes;
    });
  }

  for (final (title, body) in memosScenario) {
    log('Mémo écrit : « $title » (${body.split('\n').length} lignes)');
    await state.addItem(ItemKind.memo, title, body: body);
    final found = await ia('tâches détectées', () => a.detect(body, today));
    final tasks = (found ?? []).where((c) => c.kind == ItemKind.task);
    for (final c in tasks.take(3)) {
      final t = await state.addItem(ItemKind.task, c.title, body: c.body);
      await state.updateItem(t, (i) {
        i.dueDate = c.dueDate;
        i.importance = c.importance;
        i.estimateMinutes = c.estimateMinutes;
      });
      log('  → tâche créée : « ${t.title} »');
      await suggerer(t);
    }
  }

  for (final title in tachesScenario) {
    log('Tâche écrite : « $title »');
    final t = await state.addItem(ItemKind.task, title);
    await suggerer(t);
  }
  final first = state.openTasks.firstWhere(
    (t) => t.title == tachesScenario.first,
  );
  final newTitle = await ia('reformulation', () => a.rephrase(first));
  if (newTitle != null) {
    await state.updateItem(first, (i) => i.title = newTitle);
    log('  → « $newTitle »');
  }
  final big = state.openTasks.firstWhere((t) => t.title == tachesScenario[1]);
  final steps = await ia('étapes', () => a.split(big));
  if (steps != null) await state.addSteps(big, steps);

  log(
    'Scénario : ${memosScenario.length} mémos et ${tachesScenario.length} '
    'tâches écrits, ${state.openTasks.length} tâches au total, $calls appels '
    'à l\'IA, ${sec(aiTime)} s de calcul sur ${sec(total.elapsed)} s, '
    '$generated jetons générés',
  );
  return calls;
}
