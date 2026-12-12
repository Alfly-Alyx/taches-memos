import 'dart:convert';

import '../import/text_import.dart';
import '../l10n/tr.dart';
import '../model/models.dart';
import '../ui/format.dart' show toIsoDate;
import 'ai_engine.dart';

/// Suggestions pour une tâche. Les champs `null` : pas de proposition.
class TaskSuggestion {
  TaskSuggestion({
    this.dueDate,
    this.importance,
    this.estimateMinutes,
    this.dependsOn = const [],
    this.reason = '',
    this.byAi = false,
  });

  final String? dueDate;
  final Importance? importance;
  final int? estimateMinutes;

  /// Identifiants des tâches dont celle-ci devrait dépendre.
  final List<String> dependsOn;
  final String reason;

  /// Vrai si la suggestion vient du modèle (sinon des règles).
  final bool byAi;

  bool get isEmpty =>
      dueDate == null &&
      importance == null &&
      estimateMinutes == null &&
      dependsOn.isEmpty;

  Map<String, Object?> toJson() => {
    'due_date': dueDate,
    'importance': importance?.value,
    'estimate_minutes': estimateMinutes,
    'depends_on': dependsOn,
    'reason': reason,
    'by_ai': byAi,
  };

  /// Relit une suggestion enregistrée. Les valeurs invalides (venant par
  /// exemple d'une autre version) sont ignorées.
  factory TaskSuggestion.fromJson(Map<String, dynamic> j) {
    final due = j['due_date'];
    final imp = j['importance'];
    final est = j['estimate_minutes'];
    final deps = j['depends_on'];
    return TaskSuggestion(
      dueDate: due is String && RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(due)
          ? due
          : null,
      importance: imp is int && imp > 0 && imp <= 3
          ? Importance.fromValue(imp)
          : null,
      estimateMinutes: est is int && est > 0 && est <= 24 * 60 ? est : null,
      dependsOn: deps is List ? deps.whereType<String>().toList() : const [],
      reason: j['reason'] is String ? j['reason'] as String : '',
      byAi: j['by_ai'] == true,
    );
  }
}

/// Résultat d'une fusion de deux éléments.
class MergeResult {
  MergeResult(this.title, this.body);
  final String title;
  final String body;
}

const _weekdays = [
  'lundi',
  'mardi',
  'mercredi',
  'jeudi',
  'vendredi',
  'samedi',
  'dimanche',
];

String _todayText(DateTime t) => '${_weekdays[t.weekday - 1]} ${toIsoDate(t)}';

/// Repères de dates donnés au modèle : sans eux, « avant jeudi » ou
/// « samedi » étaient souvent mal convertis (banc du 05/12/2026). Chaque
/// jour de la semaine y figure une fois (les 7 prochains jours), avec la
/// semaine prochaine, la fin du mois et les dates dans 2, 3, 4 et 6
/// semaines (le modèle calculait mal « dans 3 à 6 semaines », 10/12/2026).
String calendarText(DateTime today) {
  final t = DateTime(today.year, today.month, today.day);
  final b = StringBuffer('Aujourd\'hui : ${_todayText(t)}.\nProchains jours :');
  for (var i = 1; i <= 7; i++) {
    final d = DateTime(t.year, t.month, t.day + i);
    final tag = switch (i) {
      1 => ' (demain)',
      2 => ' (après-demain)',
      _ => '',
    };
    b.write(' ${_todayText(d)}$tag${i < 7 ? ',' : '.'}');
  }
  final nextMonday = DateTime(t.year, t.month, t.day + 8 - t.weekday);
  final nextSunday = DateTime(
    nextMonday.year,
    nextMonday.month,
    nextMonday.day + 6,
  );
  final endOfMonth = DateTime(t.year, t.month + 1, 0);
  b.write(
    '\nSemaine prochaine : du ${toIsoDate(nextMonday)} au '
    '${toIsoDate(nextSunday)}. Fin du mois : ${toIsoDate(endOfMonth)}.',
  );
  String inWeeks(int w) => toIsoDate(DateTime(t.year, t.month, t.day + 7 * w));
  b.write(
    '\nDans 1 semaine : ${inWeeks(1)} ; dans 2 semaines : ${inWeeks(2)} ; '
    'dans 3 semaines : ${inWeeks(3)} ; '
    'dans 4 semaines : ${inWeeks(4)} ; dans 6 semaines : ${inWeeks(6)}.',
  );
  // Jours fériés des 6 prochaines semaines : l'IA proposait un achat le
  // 25 décembre (Pixel 8, 11/12/2026).
  final end = DateTime(t.year, t.month, t.day + 42);
  final days =
      [
          for (final y in {t.year, end.year}) ...publicHolidays(y).entries,
        ].where((e) => !e.key.isBefore(t) && !e.key.isAfter(end)).toList()
        ..sort((x, y) => x.key.compareTo(y.key));
  if (days.isNotEmpty) {
    b.write(
      '\nJours fériés (magasins et services souvent fermés) : '
      '${days.map((e) => '${toIsoDate(e.key)} (${e.value})').join(', ')}.',
    );
  }
  return b.toString();
}

/// Jours fériés de l'année [year] : ceux de France quand l'interface est
/// en français, sinon seulement le jour de l'an et Noël.
Map<DateTime, String> publicHolidays(int year) {
  final r = <DateTime, String>{
    DateTime(year, 1, 1): 'jour de l\'an',
    DateTime(year, 12, 25): 'Noël',
  };
  if (AppLanguage.isEnglish) return r;
  final easter = _easterSunday(year);
  DateTime fromEaster(int d) =>
      DateTime(easter.year, easter.month, easter.day + d);
  r.addAll({
    fromEaster(1): 'lundi de Pâques',
    DateTime(year, 5, 1): 'fête du Travail',
    DateTime(year, 5, 8): 'Victoire 1945',
    fromEaster(39): 'Ascension',
    fromEaster(50): 'lundi de Pentecôte',
    DateTime(year, 7, 14): 'fête nationale',
    DateTime(year, 8, 15): 'Assomption',
    DateTime(year, 11, 1): 'Toussaint',
    DateTime(year, 11, 11): 'Armistice',
  });
  return r;
}

/// Dimanche de Pâques (calendrier grégorien, méthode de Meeus).
DateTime _easterSunday(int y) {
  final a = y % 19, b = y ~/ 100, c = y % 100;
  final d = b ~/ 4, e = b % 4, f = (b + 8) ~/ 25, g = (b - f + 1) ~/ 3;
  final h = (19 * a + b - d - g + 15) % 30;
  final i = c ~/ 4, k = c % 4;
  final l = (32 + 2 * e + 2 * i - h - k) % 7;
  final m = (a + 11 * h + 22 * l) ~/ 451;
  final month = (h + l - 7 * m + 114) ~/ 31;
  final day = (h + l - 7 * m + 114) % 31 + 1;
  return DateTime(y, month, day);
}

/// Texte coupé par la longueur maximale du schéma ([max] caractères) :
/// on garde les phrases complètes, sinon on termine par « … » (Pixel 8 et 9,
/// 12/12/2026 : analyse « ranger le garage » coupée en pleine phrase).
String completeSentences(String text, int max) {
  if (text.length < max - 1) return text;
  final end = RegExp(r'[.!?…](?=\s|$)').allMatches(text).lastOrNull;
  if (end != null && end.end >= text.length ~/ 3) {
    return text.substring(0, end.end).trimRight();
  }
  final space = text.lastIndexOf(' ');
  return '${(space > 0 ? text.substring(0, space) : text).trimRight()}…';
}

/// Consigne générale. Les titres restent dans la langue du texte de
/// l'utilisateur ; les explications suivent la langue de l'interface.
String get _system =>
    'Tu es l\'assistant d\'une application de tâches et de mémos. Tu réponds '
    'brièvement, uniquement au format JSON demandé. Tu ne '
    'inventes pas d\'information absente du texte. Les titres, textes et '
    'étapes sont écrits dans la langue du texte de l\'utilisateur ; la '
    'raison est écrite en ${AppLanguage.isEnglish ? 'anglais' : 'français'}.';

/// Fonctions d'IA de l'application. Sans moteur ([engine] `null`), elles
/// se replient sur les règles quand c'est possible.
///
/// Toutes les réponses du modèle sont vérifiées (format des dates, bornes,
/// identifiants connus) avant d'être proposées ; rien n'est appliqué sans
/// l'accord de l'utilisateur.
class Assistant {
  Assistant(this.engine);

  final AiEngine? engine;

  bool get hasModel => engine != null;

  // ------------------------------------------------------------ Suggestions

  /// L'analyse vient en premier : le modèle dit pourquoi la tâche presse
  /// ou non avant de choisir la date et l'importance. Écrite en dernier,
  /// la raison ne faisait que justifier après coup (banc du 10/12/2026 :
  /// tâche sans urgence prévue « lundi prochain, normale »).
  static const _suggestSchema = {
    'type': 'object',
    'properties': {
      'analyse': {'type': 'string', 'maxLength': 320},
      'echeance': {
        'type': ['string', 'null'],
        'pattern': r'^[0-9]{4}-[0-9]{2}-[0-9]{2}$',
      },
      'importance': {
        'type': 'string',
        'enum': ['aucune', 'basse', 'normale', 'haute'],
      },
      'duree_minutes': {
        'type': ['integer', 'null'],
        'minimum': 5,
        'maximum': 480,
      },
      'depend_de': {
        'type': 'array',
        'items': {'type': 'integer', 'minimum': 1, 'maximum': 99},
        'maxItems': 5,
      },
    },
    'required': [
      'analyse',
      'echeance',
      'importance',
      'duree_minutes',
      'depend_de',
    ],
  };

  /// Propose échéance, importance, durée et dépendances pour [task], parmi
  /// les tâches ouvertes [others].
  Future<TaskSuggestion> suggest(
    Item task,
    List<Item> others,
    DateTime today,
  ) async {
    final rules = parseTaskHints(task.title, today);
    final ruleSuggestion = TaskSuggestion(
      dueDate: task.dueDate == null ? rules.dueDate : null,
      importance:
          task.importance == Importance.none &&
              rules.importance != Importance.none
          ? rules.importance
          : null,
      estimateMinutes: task.estimateMinutes == null
          ? rules.estimateMinutes
          : null,
      reason: 'Indices trouvés dans le titre.',
    );
    final e = engine;
    if (e == null) return ruleSuggestion;

    final candidates = others
        .where((o) => o.id != task.id && o.isTask && !o.done)
        .take(30)
        .toList();
    final list = StringBuffer();
    for (var i = 0; i < candidates.length; i++) {
      list.writeln('${i + 1}. ${candidates[i].title}');
    }
    // Consigne et calendrier d'abord, identiques pour toutes les tâches
    // d'une même journée : le moteur les garde lus d'une tâche à l'autre
    // au lieu de les relire (64 % du calcul, Pixel 8, 11/12/2026).
    final system =
        '''
$_system

${calendarText(today)}

Lis le titre comme une note écrite vite. Seulement s'il contient « rdv » ou « rendez-vous » sans date ni heure, il veut dire PRENDRE ce rendez-vous (appeler ou réserver en ligne), pas y aller. « Voir », « revoir » ou « aller voir » quelqu'un veut dire lui rendre visite.
Réponds dans cet ordre :
- analyse : deux phrases courtes : ce que la tâche demande vraiment et ce qui se passe si elle attend, puis pour quand il faut raisonnablement l'avoir faite ;
- echeance : AAAA-MM-JJ, toujours, d'après ton analyse. Si le titre ou la note donne une date ou un jour, convertis-le avec les dates ci-dessus (« avant jeudi » = ce jeudi). Pour préparer un événement (cadeau, fête, Noël le 25 décembre, anniversaire), l'échéance est quelques jours AVANT l'événement. Sinon, repères : urgence (fuite, panne, sécurité, date limite très proche) aujourd'hui ou demain ; courses et besoins du quotidien (nourriture, animal, produits d'hygiène ou d'entretien), prendre un rendez-vous, dans les 2 à 5 jours ; démarche ou cadeau sans date dans 1 à 2 semaines ; achat d'un objet qui ne se consomme pas (outil, meuble, appareil, vêtement) sans date dans 1 à 3 semaines ; entretien, mises à jour, petites réparations dans 1 à 3 semaines ; rangement, tri, loisir, projet personnel, « un jour » dans 3 à 6 semaines. Jamais une date passée ; pas de jour férié pour un achat ou une démarche ;
- importance : haute si un retard a des conséquences sérieuses (fuite, panne, pénalité, obligation avec date proche) ; basse si attendre plusieurs semaines ne change rien (rangement, tri, « un jour », sortie ou loisir sans date comme aller au parc ou au cinéma, achat d'un objet non urgent comme un outil ou de la décoration) ; sinon normale. Un achat courant (nourriture, animal, produits) est normal, sauf si le texte dit que ça manque déjà. Prendre un rendez-vous de routine (dentiste, médecin, coiffeur, garage) est normal, sauf si le texte parle de douleur, de panne ou d'urgence ;
- duree_minutes : temps total estimé pour CETTE tâche, trajet aller-retour compris quand il faut se déplacer, entre 5 et 480. Repères : envoyer un court e-mail ou un SMS 5 ; supprimer des messages, payer une facture en ligne, prendre un rendez-vous par téléphone ou en ligne 10 ; passer un coup de fil, commander un article déjà choisi 15 ; acheter un ou deux articles dans un commerce proche 20 à 30 ; comparer et acheter un objet en ligne 30 à 45 ; acheter un objet dans un magasin spécialisé (bricolage, jardinerie) 45 à 60 ; faire toutes les courses de la semaine 60 ; aller à un rendez-vous (médecin, dentiste) 90 ; une sortie ou une promenade (parc, balade) 60 à 120 ; rendre visite à un proche 120 à 180 ; préparer une réunion 60 à 120 ; ranger une pièce 120 ; repeindre une pièce, bricolage 240 ou plus. Ne mets pas 30 par défaut : choisis la valeur la plus proche de la tâche ;
- depend_de : numéros des autres tâches qui doivent vraiment être terminées avant celle-ci : celles qui fournissent un élément nécessaire (pièces à commander avant de réparer, chiffres à récupérer avant de présenter, certificat avant d'envoyer un dossier) ; une tâche sans rapport n'en fait jamais partie ; souvent aucune.''';
    final prompt =
        '''
Tâche : « ${task.title} »
${task.body.trim().isEmpty ? '' : 'Note : ${_clip(task.body, 600)}\n'}
Autres tâches en cours :
${list.isEmpty ? '(aucune)' : list}''';
    final raw = await e.complete(
      system: system,
      user: prompt,
      jsonSchema: _suggestSchema,
      maxTokens: 400,
    );
    final j = _decode(raw);
    String? due = _validDate(j['echeance'], today);
    final imp = switch (j['importance']) {
      'basse' => Importance.low,
      'normale' => Importance.normal,
      'haute' => Importance.high,
      _ => null,
    };
    // Sans repère dans le texte, l'IA choisit elle-même l'échéance
    // (demande d'Alyx, 10/12/2026 : elle propose seule l'échéance) ; une
    // date à plus de 90 jours n'est pas une priorisation utile.
    if (due != null &&
        !hasDateCue('${task.title} ${task.body}') &&
        DateTime.parse(due).difference(today).inDays > 90) {
      due = null;
    }
    var minutes = j['duree_minutes'] is int ? j['duree_minutes'] as int : null;
    if (minutes != null && (minutes < 5 || minutes > 480)) minutes = null;
    final deps = <String>{};
    for (final n in (j['depend_de'] as List? ?? const [])) {
      if (n is int && n >= 1 && n <= candidates.length) {
        deps.add(candidates[n - 1].id);
      }
    }
    // Les indices explicites du titre l'emportent sur le modèle.
    due = rules.dueDate ?? due;
    return TaskSuggestion(
      dueDate: task.dueDate == null ? due : null,
      importance: task.importance == Importance.none ? imp : null,
      estimateMinutes: task.estimateMinutes == null
          ? (rules.estimateMinutes ?? minutes)
          : null,
      dependsOn: deps.toList(),
      reason: completeSentences((j['analyse'] as String? ?? '').trim(), 320),
      byAi: true,
    );
  }

  // -------------------------------------------------------------- Détection

  static const _detectSchema = {
    'type': 'object',
    'properties': {
      'elements': {
        'type': 'array',
        'maxItems': 40,
        'items': {
          'type': 'object',
          'properties': {
            'type': {
              'type': 'string',
              'enum': ['tache', 'memo'],
            },
            'titre': {'type': 'string', 'maxLength': 120},
            'texte': {'type': 'string', 'maxLength': 400},
            'liste': {
              'type': ['string', 'null'],
              'maxLength': 60,
            },
          },
          'required': ['type', 'titre', 'texte', 'liste'],
        },
      },
    },
    'required': ['elements'],
  };

  /// Taille d'un morceau de texte envoyé au modèle. Petite, pour que la
  /// réponse (au plus 40 éléments) tienne toujours : une longue liste de
  /// tâches courtes faisait sinon perdre la plupart des éléments (21 sur
  /// 91, constaté le 06/12/2026).
  static const detectChunkChars = 1500;

  /// Nombre de lignes non vides au plus par morceau.
  static const detectChunkLines = 15;

  /// Découpe un texte en morceaux d'au plus [max] caractères et
  /// [maxLines] lignes non vides, aux fins de ligne quand c'est possible.
  static List<String> splitForModel(
    String text, [
    int max = detectChunkChars,
    int maxLines = detectChunkLines,
  ]) {
    final chunks = <String>[];
    final buf = StringBuffer();
    var lines = 0;
    for (var line in text.split('\n')) {
      while (line.length > max) {
        if (buf.isNotEmpty) {
          chunks.add(buf.toString());
          buf.clear();
        }
        chunks.add(line.substring(0, max));
        line = line.substring(max);
      }
      if ((buf.length + line.length + 1 > max ||
              (line.trim().isNotEmpty && lines >= maxLines)) &&
          buf.isNotEmpty) {
        chunks.add(buf.toString());
        buf.clear();
        lines = 0;
      }
      if (buf.isNotEmpty) buf.write('\n');
      buf.write(line);
      if (line.trim().isNotEmpty) lines++;
    }
    if (buf.toString().trim().isNotEmpty) chunks.add(buf.toString());
    return chunks.where((c) => c.trim().isNotEmpty).toList();
  }

  /// Repère tâches et mémos dans un texte libre, morceau par morceau. Sans
  /// modèle : règles. Une copie de Microsoft To Do, dont la forme est
  /// connue, est lue par les règles (plus juste et immédiat).
  ///
  /// [onProgress] reçoit le nombre de morceaux traités et le total ;
  /// [cancelled] permet d'arrêter entre deux morceaux.
  Future<List<ImportCandidate>> detect(
    String text,
    DateTime today, {
    void Function(int done, int total)? onProgress,
    bool Function()? cancelled,
  }) async {
    if (engine == null || text.trim().isEmpty) {
      return parseImportText(text, today);
    }
    final todo = parseTodoCopy(text, today);
    if (todo != null) return todo;
    final result = <ImportCandidate>[];
    final chunks = splitForModel(text);
    onProgress?.call(0, chunks.length);
    for (var i = 0; i < chunks.length; i++) {
      if (cancelled?.call() ?? false) break;
      result.addAll(await _detectChunk(chunks[i], today));
      onProgress?.call(i + 1, chunks.length);
    }
    return result.isEmpty ? parseImportText(text, today) : result;
  }

  Future<List<ImportCandidate>> _detectChunk(
    String text,
    DateTime today,
  ) async {
    final e = engine!;
    final prompt =
        '''
${calendarText(today)}
Repère dans le texte ci-dessous :
- les tâches : chaque action que le lecteur doit faire, même écrite « il faut… », « penser à… », « n'oublie pas… », « toi tu… », ou sous forme de problème à régler (« a expiré », « est en panne ») ; une action par tâche, titre court commençant par un verbe ;
- les mémos : seulement les informations sans action à faire (code, mot de passe, adresse, idée), ainsi que les recettes et modes d'emploi en entier (un seul mémo, pas de tâche pour leurs étapes).
Ce qu'une autre personne dit faire elle-même (« moi j'apporte… ») n'est pas une tâche du lecteur. Un titre, une salutation ou une signature n'est rien.
Chaque ligne du texte qui est une action donne une tâche : n'en saute aucune. Garde dans le titre les dates et indications écrites (« avant jeudi », « urgent »).
Liste : nom de la section si le texte en a, sinon null.

Texte :
"""
$text
"""''';
    final raw = await e.complete(
      system: _system,
      user: prompt,
      jsonSchema: _detectSchema,
      maxTokens: 2000,
    );
    final j = _decode(raw);
    final result = <ImportCandidate>[];
    for (final el in (j['elements'] as List? ?? const [])) {
      if (el is! Map) continue;
      final title = (el['titre'] as String? ?? '').trim();
      if (title.isEmpty) continue;
      final isTask = el['type'] != 'memo';
      // Échéance et importance : seulement celles écrites dans le texte
      // (les règles les retirent du titre). Le reste est proposé ensuite,
      // tâche par tâche, par l'IA (suggestions).
      final hints = isTask ? parseTaskHints(title, today) : null;
      result.add(
        ImportCandidate(
          title: _clip(hints?.title ?? title, 200),
          kind: isTask ? ItemKind.task : ItemKind.memo,
          body: (el['texte'] as String? ?? '').trim(),
          dueDate: hints?.dueDate,
          importance: hints?.importance ?? Importance.none,
          estimateMinutes: hints?.estimateMinutes,
          listName: (el['liste'] as String?)?.trim().isEmpty ?? true
              ? null
              : (el['liste'] as String).trim(),
        ),
      );
    }
    return result;
  }

  // ------------------------------------------- Reformuler, scinder, fusionner

  void _requireModel() {
    if (engine == null) {
      throw AiException(
        'Cette fonction demande un modèle d\'IA. Configurez-le dans '
        '« IA locale ».',
      );
    }
  }

  /// Propose un titre plus clair (verbe d'action, court).
  Future<String> rephrase(Item item) async {
    _requireModel();
    final raw = await engine!.complete(
      system: _system,
      user:
          'Reformule ce ${item.isTask ? 'titre de tâche' : 'titre de mémo'} '
          'pour qu\'il soit clair et court (moins de 80 caractères'
          '${item.isTask ? ', commençant par un verbe à l\'infinitif' : ''}). '
          'Garde le sens et les noms propres.\n'
          'Titre : « ${item.title} »\n'
          '${item.body.trim().isEmpty ? '' : 'Contexte : ${_clip(item.body, 500)}\n'}',
      jsonSchema: const {
        'type': 'object',
        'properties': {
          'titre': {'type': 'string', 'maxLength': 100},
        },
        'required': ['titre'],
      },
      maxTokens: 160,
    );
    final t = (_decode(raw)['titre'] as String? ?? '').trim();
    if (t.isEmpty) throw AiException('Le modèle n\'a pas proposé de titre.');
    return _clip(t, 200);
  }

  /// Découpe une tâche en sous-tâches (2 à 8).
  Future<List<String>> split(Item task) async {
    _requireModel();
    final raw = await engine!.complete(
      system: _system,
      user:
          'Découpe cette tâche en 2 à 6 étapes concrètes, dans l\'ordre, '
          'chacune avec un titre court commençant par un verbe.\n'
          'Tâche : « ${task.title} »\n'
          '${task.body.trim().isEmpty ? '' : 'Note : ${_clip(task.body, 800)}\n'}',
      jsonSchema: const {
        'type': 'object',
        'properties': {
          'etapes': {
            'type': 'array',
            'items': {'type': 'string', 'maxLength': 100},
            'minItems': 2,
            'maxItems': 6,
          },
        },
        'required': ['etapes'],
      },
      maxTokens: 800,
    );
    final steps = [
      for (final s in (_decode(raw)['etapes'] as List? ?? const []))
        if (s is String && s.trim().isNotEmpty) _clip(s.trim(), 200),
    ];
    if (steps.length < 2) {
      throw AiException('Le modèle n\'a pas proposé de découpage.');
    }
    return steps.take(8).toList();
  }

  /// Fusionne deux éléments en un seul (titre et texte).
  Future<MergeResult> merge(Item a, Item b) async {
    _requireModel();
    final raw = await engine!.complete(
      system: _system,
      user:
          'Fusionne ces deux éléments en un seul, sans perdre d\'information.\n'
          '1. « ${a.title} »${a.body.trim().isEmpty ? '' : ' — ${_clip(a.body, 600)}'}\n'
          '2. « ${b.title} »${b.body.trim().isEmpty ? '' : ' — ${_clip(b.body, 600)}'}\n'
          'Donne un titre court et un texte qui reprend les détails.',
      jsonSchema: const {
        'type': 'object',
        'properties': {
          'titre': {'type': 'string', 'maxLength': 100},
          'texte': {'type': 'string', 'maxLength': 1200},
        },
        'required': ['titre', 'texte'],
      },
      maxTokens: 1000,
    );
    final j = _decode(raw);
    final title = (j['titre'] as String? ?? '').trim();
    if (title.isEmpty) {
      throw AiException('Le modèle n\'a pas proposé de fusion.');
    }
    return MergeResult(_clip(title, 200), (j['texte'] as String? ?? '').trim());
  }

  // ------------------------------------------------------------------ Outils

  static Map<String, dynamic> _decode(String raw) {
    var s = raw.trim();
    // Certains modèles entourent le JSON de ```json … ```.
    final fence = RegExp(r'^```(?:json)?\s*([\s\S]*?)\s*```$').firstMatch(s);
    if (fence != null) s = fence[1]!;
    try {
      final v = jsonDecode(s);
      if (v is Map<String, dynamic>) return v;
    } catch (_) {}
    throw AiException('Réponse du modèle illisible.');
  }

  /// Date AAAA-MM-JJ plausible (pas plus de 2 ans avant/après), sinon null.
  static final _dateCue = RegExp(
    r"\d|demain|aujourd|ce soir|cette semaine|semaine|mois|week|lundi|mardi|"
    r"mercredi|jeudi|vendredi|samedi|dimanche|janvier|f[eé]vrier|mars|avril|"
    r"mai\b|juin|juillet|ao[uû]t|septembre|octobre|novembre|d[eé]cembre|"
    r"no[eë]l|r[eé]veillon|urgent|vite|d[eè]s que|avant|apr[eè]s|fin |"
    r"prochain|rentr[eé]e",
    caseSensitive: false,
  );

  /// Vrai si le texte contient un repère de temps (date, jour, urgence…).
  static bool hasDateCue(String text) => _dateCue.hasMatch(text);

  static String? _validDate(Object? v, DateTime today) {
    if (v is! String) return null;
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(v.trim());
    if (m == null) return null;
    final y = int.parse(m[1]!), mo = int.parse(m[2]!), d = int.parse(m[3]!);
    final dt = DateTime(y, mo, d);
    if (dt.month != mo || dt.day != d) return null;
    if ((dt.difference(today).inDays).abs() > 730) return null;
    // Une échéance déjà passée n'est pas une proposition utile.
    if (dt.isBefore(DateTime(today.year, today.month, today.day))) return null;
    return toIsoDate(dt);
  }

  static String _clip(String s, int max) =>
      s.length <= max ? s : '${s.substring(0, max)}…';
}
