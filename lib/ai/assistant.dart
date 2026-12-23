import 'dart:convert';

import '../import/text_import.dart';
import '../l10n/tr.dart';
import '../model/models.dart';
import '../ui/format.dart' show toIsoDate;
import 'ai_engine.dart';
import 'web_lookup.dart';

/// Suggestions pour une tâche. Les champs `null` : pas de proposition.
class TaskSuggestion {
  TaskSuggestion({
    this.dueDate,
    this.importance,
    this.estimateMinutes,
    this.dependsOn = const [],
    this.reason = '',
    this.byAi = false,
    this.genre,
    this.firstStep,
  });

  final String? dueDate;
  final Importance? importance;
  final int? estimateMinutes;

  /// Identifiants des tâches dont celle-ci devrait dépendre.
  final List<String> dependsOn;
  final String reason;

  /// Vrai si la suggestion vient du modèle (sinon des règles).
  final bool byAi;

  /// Genre de tâche choisi par le modèle (voir `Assistant.fourchettes`),
  /// pour le journal et le banc.
  final String? genre;

  /// Petite action pour commencer (quelques minutes), proposée pour les
  /// tâches qu'on repousse facilement.
  final String? firstStep;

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
    if (genre != null) 'genre': genre,
    if (firstStep != null) 'premier_pas': firstStep,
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
      genre: j['genre'] is String ? j['genre'] as String : null,
      firstStep: j['premier_pas'] is String ? j['premier_pas'] as String : null,
    );
  }
}

/// Résultat d'une fusion de deux éléments.
class MergeResult {
  MergeResult(this.title, this.body);
  final String title;
  final String body;
}

/// Liste proposée par l'IA pour des tâches qui n'en ont pas.
class ListProposal {
  ListProposal({required this.name, required this.itemIds, this.listId});

  final String name;

  /// Tâches à y ranger.
  final List<String> itemIds;

  /// Liste existante, ou `null` si la liste est à créer.
  final String? listId;

  Map<String, Object?> toJson() => {
    'nom': name,
    'taches': itemIds,
    if (listId != null) 'liste': listId,
  };

  static ListProposal? fromJson(Object? j) {
    if (j is! Map) return null;
    final nom = j['nom'], ids = j['taches'], liste = j['liste'];
    if (nom is! String || nom.isEmpty || ids is! List) return null;
    return ListProposal(
      name: nom,
      itemIds: ids.whereType<String>().toList(),
      listId: liste is String ? liste : null,
    );
  }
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

/// Minuscules sans accents, « rendez-vous » écrit « rdv ».
String _plie(String s) {
  const from = 'àâäáãåçéèêëíìîïñóòôöõúùûüýÿ';
  const to = 'aaaaaaceeeeiiiinooooouuuuyy';
  final b = StringBuffer();
  for (final r in s.toLowerCase().runes) {
    final c = String.fromCharCode(r);
    final k = from.indexOf(c);
    b.write(k < 0 ? c : to[k]);
  }
  return b
      .toString()
      .replaceAll(RegExp(r'rendez[- ]vous'), 'rdv')
      .replaceAll(RegExp(r'[^a-z0-9 ]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

const _joursPlies = [
  'lundi',
  'mardi',
  'mercredi',
  'jeudi',
  'vendredi',
  'samedi',
  'dimanche',
];

/// « pour samedi » dans le titre ou la note : le jour nommé et sa veille,
/// date limite de ce qui le prépare (message, réservation, achat).
(String, DateTime)? _pourUnJour(Item task, DateTime today) {
  final m = RegExp(
    r'\bpour (?:ce |le )?(lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche)\b',
  ).firstMatch(_plie('${task.title} ${task.body}'));
  if (m == null) return null;
  final jour = _joursPlies.indexOf(m.group(1)!) + 1;
  var ecart = (jour - today.weekday) % 7;
  if (ecart == 0) ecart = 7;
  return (
    m.group(1)!,
    DateTime(today.year, today.month, today.day + ecart - 1),
  );
}

/// Indices tirés du titre et de la liste, donnés au modèle avec la tâche.
/// Banc Réaliste (Pixel 8, 13/12/2026) : malgré la consigne, « rdv
/// dentiste » était lu comme « prendre rdv » alors que « prendre rdv
/// dentiste » existait déjà, et « sms pour samedi » daté du samedi.
List<String> suggestionHints(Item task, List<Item> candidates, DateTime today) {
  final out = <String>[];
  final t = _plie(task.title);
  const verbes = ['prendre ', 'reserver ', 'fixer ', 'caler '];
  if (t.contains('rdv') && !verbes.any(t.startsWith)) {
    for (var i = 0; i < candidates.length; i++) {
      final c = _plie(candidates[i].title);
      final v = verbes.where(c.startsWith).firstOrNull;
      if (v == null) continue;
      final reste = c.substring(v.length);
      if (reste == t || (reste.contains(t) && t.split(' ').length >= 2)) {
        String d(int n) =>
            toIsoDate(DateTime(today.year, today.month, today.day + n));
        out.add(
          'La tâche n° ${i + 1} « ${candidates[i].title} » existe déjà : '
          '« ${task.title} » veut donc dire ALLER au rendez-vous, une fois '
          'pris ; elle dépend de la tâche n° ${i + 1}. Le rendez-vous '
          'n\'est pas encore pris : échéance entre le ${d(7)} et le '
          '${d(21)}, importance normale.',
        );
        break;
      }
    }
  }
  final p = _pourUnJour(task, today);
  if (p != null) {
    final (jour, veille) = p;
    out.add(
      '« pour $jour » : à faire au plus tard le '
      '${_joursPlies[veille.weekday - 1]} ${toIsoDate(veille)}, la veille.',
    );
  }
  // Noël sans date écrite (banc du 13/12/2026 : « secret santa » classé
  // loisir, prévu après Noël).
  final texte = _plie('${task.title} ${task.body}');
  if (RegExp(r'\b(noel|santa)\b').hasMatch(texte) &&
      !RegExp(r'\d').hasMatch(texte)) {
    var noel = DateTime(today.year, 12, 25);
    final t0 = DateTime(today.year, today.month, today.day);
    if (t0.isAfter(noel)) noel = DateTime(today.year + 1, 12, 25);
    DateTime auPlusTot(DateTime x) => x.isBefore(t0) ? t0 : x;
    final debut = auPlusTot(DateTime(noel.year, 12, 18));
    final fin = auPlusTot(DateTime(noel.year, 12, 22));
    out.add(
      'Noël = le ${_joursPlies[noel.weekday - 1]} ${toIsoDate(noel)} : '
      'ce qui le prépare se fait entre le ${toIsoDate(debut)} et le '
      '${toIsoDate(fin)}.',
    );
  }
  // Autres jours nommés, surtout dans la note, que les règles ne lisent
  // pas (banc du 13/12/2026 : « Présentation vendredi à 14 h » datée du
  // samedi). « vendredi prochain » est ambigu : pas d'indice.
  final vus = <String>{if (p != null) p.$1};
  for (final m in RegExp(
    r'\b(lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche)\b(?! prochain)',
  ).allMatches(_plie('${task.title} ${task.body}'))) {
    final jour = m.group(1)!;
    if (!vus.add(jour)) continue;
    var ecart = (_joursPlies.indexOf(jour) + 1 - today.weekday) % 7;
    if (ecart == 0) ecart = 7;
    out.add(
      '« $jour » = le $jour '
      '${toIsoDate(DateTime(today.year, today.month, today.day + ecart))}.',
    );
  }
  return out;
}

/// Consigne générale. Les titres restent dans la langue du texte de
/// l'utilisateur ; les explications suivent la langue de l'interface.
String get _system =>
    'Tu es l\'assistant d\'une application de tâches et de mémos. Tu réponds '
    'brièvement, uniquement au format JSON demandé. Tu '
    'n\'inventes pas d\'information absente du texte. Les titres, textes et '
    'étapes sont écrits dans la langue du texte de l\'utilisateur ; la '
    'raison est écrite en ${AppLanguage.isEnglish ? 'anglais' : 'français'}.';

/// Fonctions d'IA de l'application. Sans moteur ([engine] `null`), elles
/// se replient sur les règles quand c'est possible.
///
/// Toutes les réponses du modèle sont vérifiées (format des dates, bornes,
/// identifiants connus) avant d'être proposées ; rien n'est appliqué sans
/// l'accord de l'utilisateur.
class Assistant {
  Assistant(this.engine, {this.temperature = 0, this.web});

  final AiEngine? engine;

  /// Température du tirage des jetons. 0 = toujours le jeton le plus
  /// probable : même réponse pour la même tâche, sur tous les appareils,
  /// et de meilleures propositions (banc Pixel 8, 12/12/2026 : suggestions
  /// 97 % à 0, 81 % à 0,2 sur le même passage).
  final double temperature;

  /// Recherche sur internet, seulement si l'utilisateur l'a autorisée.
  final WebLookup? web;

  bool get hasModel => engine != null;

  /// Ce que Wikipédia dit du sujet, à ajouter à la demande (ou rien).
  Future<String> _renseignements(Item item) async {
    final r = await web?.lookup(item);
    return r == null
        ? ''
        : 'Renseignements trouvés sur Wikipédia (parfois hors sujet : '
              'dans ce cas, ignore-les) : $r\n';
  }

  // ------------------------------------------------------------ Suggestions

  /// L'analyse vient en premier : le modèle dit pourquoi la tâche presse
  /// ou non avant de choisir la date et l'importance. Écrite en dernier,
  /// la raison ne faisait que justifier après coup (banc du 10/12/2026 :
  /// tâche sans urgence prévue « lundi prochain, normale »).
  /// Genres de tâche que le modèle choisit, et fourchette d'échéance de
  /// chacun en jours après aujourd'hui. La date du modèle est ramenée dans
  /// la fourchette de son genre (banc du 13/12/2026 : four et pelouse au
  /// surlendemain, poche poubelle et rendez-vous à prendre la semaine
  /// suivante, malgré les fourchettes écrites dans la consigne). Sans
  /// fourchette : la date vient du texte ou d'un événement.
  ///
  /// Délais courts exprès (demande du 22/12/2026 : aider quelqu'un qui
  /// repousse à agir). Une échéance lointaine dit « rien ne presse » : dans
  /// un essai sur 3 276 personnes, le délai d'un mois donne moins de
  /// réponses que celui d'une semaine (Knowles, Servátka, Sullivan et Genç,
  /// 2022). Et on repousse surtout ce qui est désagréable ou lointain
  /// (Steel, 2007) : démarches et rendez-vous à prendre passent en premier.
  /// Rien au-delà de trois semaines.
  static const fourchettes = <String, (int, int)?>{
    'urgence': (0, 1),
    'geste_quotidien': (0, 2),
    'courses': (1, 5),
    'prendre_rdv': (1, 3),
    'demarche': (2, 6),
    'visite': (3, 10),
    'achat_objet': (4, 14),
    'entretien': (4, 12),
    'aller_rdv': (7, 21),
    'rangement_loisir': (10, 21),
    'evenement': null,
    'date_donnee': null,
  };

  /// Phrase ajoutée à l'explication du modèle quand la date vient de la
  /// fourchette du genre : l'explication ne donne plus de date, elle ne
  /// peut plus contredire la date proposée (banc du 13/12/2026 :
  /// « aujourd'hui ou demain » pour une date au surlendemain).
  static String quand(String genre) =>
      (AppLanguage.isEnglish ? _quandEn : _quandFr)[genre] ?? '';

  static const _quandFr = {
    'urgence': 'Urgent : aujourd\'hui ou demain.',
    'geste_quotidien': 'Geste du quotidien : dans les deux jours.',
    'courses': 'Course courante : dans les cinq jours.',
    'prendre_rdv': 'Rendez-vous à prendre : dans les trois jours.',
    'demarche': 'Démarche, facile à repousser : dans les six jours.',
    'visite': 'Proche à voir ou à appeler : dans les dix jours.',
    'achat_objet': 'Achat d\'un objet durable : dans les deux semaines.',
    'entretien': 'Entretien : dans les douze jours.',
    'aller_rdv':
        'Rendez-vous à prendre d\'abord : d\'ici une à trois semaines.',
    'rangement_loisir':
        'Sans urgence, mais avec une date : d\'ici dix jours à trois semaines.',
  };

  static const _quandEn = {
    'urgence': 'Urgent: today or tomorrow.',
    'geste_quotidien': 'Daily chore: within two days.',
    'courses': 'Everyday shopping: within five days.',
    'prendre_rdv': 'Appointment to book: within three days.',
    'demarche': 'Paperwork, easy to put off: within six days.',
    'visite': 'Someone to see or call: within ten days.',
    'achat_objet': 'Lasting item to buy: within two weeks.',
    'entretien': 'Upkeep: within twelve days.',
    'aller_rdv': 'Appointment to book first: within one to three weeks.',
    'rangement_loisir':
        'Not urgent, but dated: within ten days to three weeks.',
  };

  /// Genres pour lesquels un jour férié est évité (magasins et services
  /// fermés).
  /// Genres qu'on repousse volontiers alors qu'ils comptent (papiers,
  /// argent, santé) : jamais « basse », et un premier pas est proposé.
  static const _repousses = {'demarche', 'prendre_rdv'};

  /// Genres faits d'un seul geste : pas de premier pas.
  static const _unSeulGeste = {'urgence', 'geste_quotidien', 'courses'};

  static const _sansFerie = {
    'courses',
    'prendre_rdv',
    'demarche',
    'achat_objet',
  };

  static final _appel = RegExp(r'^(r?appeler|telephoner|call|phone)\b');
  static final _paiement = RegExp(r'^(payer|regler|pay)\b');
  static final _preparatif = RegExp(
    r'^(prepar|organis|cadeau|achat|achet|trouver|prepare|organi[sz]e|gift|buy)',
  );

  /// Tâche d'un quart d'heure au plus : à faire dans les deux jours, quel
  /// que soit son genre. Journaux d'usage du 21 au 23/12/2026 : les six
  /// échéances posées par l'IA ont toutes été changées, quatre avancées au
  /// jour même ou au lendemain (facture à payer, message à écrire).
  static const _minutesCourte = 15;
  static const _joursCourte = 2;

  /// Délai quand le modèle dit « date donnée » alors que ni le titre ni la
  /// note n'en donnent.
  static const _sansDateEcrite = (1, 7);

  static const genres = [
    'urgence',
    'geste_quotidien',
    'courses',
    'prendre_rdv',
    'demarche',
    'visite',
    'achat_objet',
    'entretien',
    'aller_rdv',
    'rangement_loisir',
    'evenement',
    'date_donnee',
  ];

  static const _suggestSchema = {
    'type': 'object',
    'properties': {
      'analyse': {'type': 'string', 'maxLength': 320},
      'genre': {'type': 'string', 'enum': genres},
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
      'premier_pas': {
        'type': ['string', 'null'],
        'maxLength': 90,
      },
    },
    'required': [
      'analyse',
      'genre',
      'echeance',
      'importance',
      'duree_minutes',
      'depend_de',
      'premier_pas',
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
    // Fourchettes de dates écrites en clair : le modèle les calculait mal
    // à partir de « dans 3 à 6 semaines » (banc Réaliste, 12/12/2026 :
    // rangement au 20/12, courses de la semaine au 14/12).
    final t0 = DateTime(today.year, today.month, today.day);
    String d(int days) => toIsoDate(DateTime(t0.year, t0.month, t0.day + days));
    // Consigne et calendrier d'abord, identiques pour toutes les tâches
    // d'une même journée : le moteur les garde lus d'une tâche à l'autre
    // au lieu de les relire (64 % du calcul, Pixel 8, 11/12/2026).
    final system =
        '''
$_system

${calendarText(today)}

Lis le titre comme une note écrite vite. Seulement s'il contient « rdv » ou « rendez-vous » sans date ni heure, il veut dire PRENDRE ce rendez-vous (appeler ou réserver en ligne), pas y aller ; SAUF si une des autres tâches est déjà « prendre rdv » ou « prendre rendez-vous » pour la même chose : alors ce titre veut dire Y ALLER (durée d'un rendez-vous) et il dépend de cette autre tâche. « Voir », « revoir » ou « aller voir » quelqu'un veut dire lui rendre visite. « Trouver » un objet (sac, cadeau, outil) veut dire le choisir et l'acheter.
N'invente rien : aucun fait, aucune date, aucun événement ni aucune personne que le titre ou la note ne donne pas.
Réponds dans cet ordre :
- analyse : une ou deux phrases courtes sur CETTE tâche seulement, tirées uniquement du titre et de la note : ce que la tâche demande vraiment. Sans date ni délai, sans citer les autres tâches, sauf celle dont elle dépend, ni ces consignes ;
- genre : urgence (fuite, panne, sécurité, date limite très proche) ; geste_quotidien (petite tâche ménagère qui revient souvent : vider le lave-vaisselle, lancer une lessive (« faire une machine »), sortir les poubelles, arroser les plantes) ; courses (acheter ce qui s'use et se rachète : nourriture, carburant, animal, produits ménagers ou d'hygiène) ; prendre_rdv (appeler ou réserver un rendez-vous, une table, une place) ; demarche (papiers, facture, abonnement, banque, cadeau sans date) ; visite (rendre visite ou téléphoner à un proche) ; achat_objet (acheter ou choisir un objet qui dure : outil, meuble, appareil, vêtement, sac, équipement) ; entretien (ménage de fond, jardin, voiture, mises à jour, petites réparations ; un achat n'est jamais de l'entretien) ; aller_rdv (aller à un rendez-vous qu'une autre tâche doit d'abord prendre) ; rangement_loisir (rangement, tri, loisir, sortie, projet personnel, voyage sans date, « un jour ») ; evenement (préparer une fête, Noël, un échange de cadeaux, un anniversaire) ; date_donnee (le titre ou la note donne une date ou un jour) ;
- echeance : AAAA-MM-JJ, toujours. Si le titre ou la note donne une date ou un jour, convertis-le avec les dates ci-dessus (« avant jeudi » = ce jeudi ; un message ou une préparation « pour samedi » = au plus tard la veille). Pour préparer un événement (cadeau, fête, Noël le 25 décembre, anniversaire), l'échéance est 3 à 7 jours AVANT l'événement. Sinon, une date dans la fourchette du genre : urgence ${d(0)} ou ${d(1)} ; geste_quotidien du ${d(0)} au ${d(2)} ; courses du ${d(1)} au ${d(5)} ; prendre_rdv du ${d(1)} au ${d(3)} ; demarche du ${d(2)} au ${d(6)} ; visite du ${d(3)} au ${d(10)} ; achat_objet du ${d(4)} au ${d(14)} ; entretien du ${d(4)} au ${d(12)} ; aller_rdv du ${d(7)} au ${d(21)} ; rangement_loisir du ${d(10)} au ${d(21)}. Jamais une date passée ; pas de jour férié pour un achat ou une démarche ;
- importance : haute si un retard a des conséquences sérieuses (fuite, panne, pénalité, obligation avec date proche) ; basse si attendre plusieurs semaines ne change rien (rangement, tri, ranger le garage, la cave ou une pièce, « un jour », sortie ou loisir sans date comme aller au parc ou au cinéma, achat d'un objet non urgent comme un outil ou de la décoration) ; sinon normale. Un achat courant (nourriture, animal, produits) est normal, sauf si le texte dit que ça manque déjà. Prendre un rendez-vous de routine (dentiste, médecin, coiffeur, garage) est normal, sauf si le titre ou la note signale une urgence. Préparer un voyage ou un projet sans date est normal. Juge les conséquences si ce n'est jamais fait, pas la facilité ni l'envie : une démarche, une facture, un soin ou une promesse faite à quelqu'un est au moins normal, même sans date ;
- duree_minutes : temps total estimé pour CETTE tâche, trajet aller-retour compris quand il faut se déplacer, entre 5 et 480. Repères : envoyer un court e-mail ou un SMS 5 ; supprimer des messages, payer une facture en ligne, prendre un rendez-vous par téléphone ou en ligne 10 ; passer un coup de fil, même à un proche, ou commander un article déjà choisi 15 ; acheter un ou deux articles dans un commerce proche 20 à 30 ; comparer et acheter un objet en ligne 30 à 45 ; acheter un objet dans un magasin spécialisé (bricolage, jardinerie) 45 à 60 ; faire toutes les courses de la semaine 60 ; aller à un rendez-vous (médecin, dentiste) 90 ; une sortie ou une promenade (parc, balade) 60 à 120 ; rendre visite à un proche 120 à 180 ; préparer une réunion 60 à 120 ; ranger une pièce 120 ; repeindre une pièce, bricolage 240 ou plus. Ne mets pas 30 par défaut : choisis la valeur la plus proche de la tâche ;
- depend_de : numéros des autres tâches qui doivent vraiment être terminées avant celle-ci : celles qui fournissent un élément nécessaire (pièces à commander avant de réparer, chiffres à récupérer avant de présenter, certificat avant d'envoyer un dossier, rendez-vous à prendre avant d'y aller) ; elle porte sur le même objet, la même personne ou le même projet, un mot en commun ne suffit pas ; une tâche sans rapport, ou qui peut simplement se faire en même temps (même magasin, même sortie), n'en fait jamais partie ; souvent aucune ;
- premier_pas : la toute première action concrète pour commencer cette tâche, faisable en moins de 10 minutes, un verbe et peu de mots (« sortir les papiers sur la table », « chercher le numéro ») ; null si la tâche elle-même prend moins de 20 minutes.''';
    final hints = suggestionHints(task, candidates, today);
    final prompt =
        '''
Tâche : « ${task.title} »
${task.body.trim().isEmpty ? '' : 'Note : ${_clip(task.body, 600)}\n'}${await _renseignements(task)}${hints.isEmpty ? '' : 'À savoir : ${hints.join(' ')}\n'}
Autres tâches en cours :
${list.isEmpty ? '(aucune)' : list}''';
    final raw = await e.complete(
      temperature: temperature,
      system: system,
      user: prompt,
      jsonSchema: _suggestSchema,
      maxTokens: 460,
    );
    final j = _decode(raw);
    String? due = _validDate(j['echeance'], today);
    var imp = switch (j['importance']) {
      'basse' => Importance.low,
      'normale' => Importance.normal,
      'haute' => Importance.high,
      _ => null,
    };
    // Sans repère dans le texte, l'IA choisit elle-même l'échéance
    // (demande, 10/12/2026 : elle propose seule l'échéance) ; une
    // date à plus de 90 jours n'est pas une priorisation utile.
    if (due != null &&
        !hasDateCue('${task.title} ${task.body}') &&
        DateTime.parse(due).difference(today).inDays > 90) {
      due = null;
    }
    var minutes = j['duree_minutes'] is int ? j['duree_minutes'] as int : null;
    if (minutes != null && (minutes < 5 || minutes > 480)) minutes = null;
    // Un appel, même à un proche, n'est pas une visite (« appeler maman » :
    // 150 min, bancs du 13 et du 23/12/2026).
    if (minutes != null && minutes > 45 && _appel.hasMatch(_plie(task.title))) {
      minutes = 15;
    }
    // Une dépendance n'est gardée que si elle porte sur la même chose que
    // la tâche : un mot porteur de sens commun avec son titre, sa note ou
    // l'analyse du modèle. Bancs 134 et 138 : l'ampoule puis le joint de
    // douche dépendaient de « trouver sac a dos de randonnee » parce que
    // l'analyse parlait de trouver ou d'acheter la pièce.
    // Prendre un rendez-vous, une course ou un geste du quotidien ne
    // dépendent presque jamais d'autre chose : là, l'analyse ne suffit pas
    // (banc du 23/12/2026 : « rdv dentiste » liée à « achat croquette »,
    // que l'analyse citait elle-même).
    final genre = j['genre'] is String ? j['genre'] as String : null;
    final analyseCompte =
        genre != 'prendre_rdv' && !_unSeulGeste.contains(genre);
    final texteTache =
        '${task.title} ${task.body} '
        '${analyseCompte && j['analyse'] is String ? j['analyse'] : ''}';
    final deps = <String>{};
    for (final n in (j['depend_de'] as List? ?? const [])) {
      if (n is int &&
          n >= 1 &&
          n <= candidates.length &&
          dependanceJustifiee(candidates[n - 1], texteTache)) {
        deps.add(candidates[n - 1].id);
      }
    }
    // Date ramenée dans la fourchette du genre, quand rien dans le texte
    // ni dans les indices ne la fixe.
    final sansRepere =
        rules.dueDate == null &&
        hints.isEmpty &&
        !hasDateCue('${task.title} ${task.body}');
    var f = fourchettes[genre];
    if (genre == 'date_donnee' && sansRepere) f = _sansDateEcrite;
    final duree = task.estimateMinutes ?? rules.estimateMinutes ?? minutes;
    // Un rendez-vous où aller dépend d'une autre tâche : pas de raccourci.
    final courte =
        f != null &&
        genre != 'aller_rdv' &&
        ((duree != null && duree <= _minutesCourte) ||
            _paiement.hasMatch(_plie(task.title))) &&
        f.$2 > _joursCourte;
    if (courte) f = (f.$1.clamp(0, _joursCourte), _joursCourte);
    if (_repousses.contains(genre) && imp == Importance.low) {
      imp = Importance.normal;
    }
    final parGenre = f != null && due != null && sansRepere;
    if (parGenre) {
      due = _dansFourchette(
        due,
        t0,
        f.$1,
        f.$2,
        eviterFeries: _sansFerie.contains(genre),
      );
      due = _jourMoinsCharge(
        due,
        t0,
        f.$1,
        f.$2,
        others.where((o) => o.id != task.id && o.isTask && !o.done),
        eviterFeries: _sansFerie.contains(genre),
      );
    }
    final analyse = nettoyerAnalyse(
      completeSentences((j['analyse'] as String? ?? '').trim(), 320),
      task,
      candidates,
      avecDependance: deps.isNotEmpty,
    );
    final phrase = parGenre && courte
        ? (AppLanguage.isEnglish
              ? 'Quick to do: within two days.'
              : 'Vite fait : dans les deux jours.')
        : genre == 'date_donnee' && sansRepere
        ? (AppLanguage.isEnglish
              ? 'No date given: within a week.'
              : 'Sans date écrite : dans la semaine.')
        : genre == 'evenement' && sansRepere
        ? ''
        : parGenre || genre == 'aller_rdv'
        ? quand(genre!)
        : due != null && genre != null
        ? (AppLanguage.isEnglish
              ? 'Due date from the text.'
              : 'Échéance d\'après le texte.')
        : '';
    // Les indices explicites du titre l'emportent sur le modèle, sauf
    // « pour samedi » : les règles y lisent le samedi lui-même, alors que
    // ce qui le prépare se fait la veille au plus tard (banc Réaliste,
    // 13/12/2026 : « sms a julie pour samedi » daté du samedi alors que
    // l'analyse disait vendredi). La date du modèle reste si elle est
    // plus tôt.
    final pour = _pourUnJour(task, today);
    if (pour != null) {
      final veille = toIsoDate(pour.$2);
      if (due == null || due.compareTo(veille) > 0) due = veille;
    } else {
      due = rules.dueDate ?? due;
    }
    // Pas avant une tâche dont elle dépend et qui a déjà une échéance
    // (banc 140 : aller chez le vétérinaire le jour où l'on prend le
    // rendez-vous), sauf si le texte fixe lui-même la date.
    if (due != null &&
        pour == null &&
        rules.dueDate == null &&
        !hasDateCue('${task.title} ${task.body}')) {
      for (final c in candidates) {
        final d = c.dueDate;
        if (deps.contains(c.id) && d != null && d.compareTo(due!) > 0) {
          due = d;
        }
      }
    }
    // Préparer un événement : au moins deux jours avant, quand le modèle
    // rend le jour même (« preparer anniversaire lucas le 19 », banc du
    // 23/12/2026).
    if (genre == 'evenement' &&
        due != null &&
        rules.dueDate == null &&
        pour == null &&
        _preparatif.hasMatch(_plie(task.title)) &&
        RegExp('\\b0?${DateTime.parse(due).day}\\b').hasMatch(task.title)) {
      final d = DateTime.parse(due);
      final avant = DateTime(d.year, d.month, d.day - 2);
      due = toIsoDate(avant.isBefore(t0) ? t0 : avant);
    }
    return TaskSuggestion(
      dueDate: task.dueDate == null ? due : null,
      importance: task.importance == Importance.none ? imp : null,
      estimateMinutes: task.estimateMinutes == null
          ? (rules.estimateMinutes ?? minutes)
          : null,
      dependsOn: deps.toList(),
      reason: [analyse, phrase].where((x) => x.isNotEmpty).join(' '),
      byAi: true,
      genre: genre,
      firstStep:
          // Pas de premier pas pour une tâche qui en attend une autre.
          _unSeulGeste.contains(genre) ||
              deps.isNotEmpty ||
              (duree != null && duree < 20)
          ? null
          : _premierPas(j['premier_pas'], task),
    );
  }

  /// Premier pas proposé par le modèle, s'il dit autre chose que le titre.
  static String? _premierPas(Object? v, Item task) {
    if (v is! String) return null;
    final s = v.trim();
    if (s.length < 5 ||
        _plie(s) == _plie(task.title) ||
        RegExp(r't[âa]che n?°? ?\d', caseSensitive: false).hasMatch(s)) {
      return null;
    }
    return s[0].toUpperCase() + s.substring(1);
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
      temperature: temperature,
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

  // ---------------------------------------------------------------- Listes

  static const _listesSchema = {
    'type': 'object',
    'properties': {
      'listes': {
        'type': 'array',
        'maxItems': 6,
        'items': {
          'type': 'object',
          'properties': {
            'nom': {'type': 'string', 'maxLength': 30},
            'taches': {
              'type': 'array',
              'items': {'type': 'integer'},
              'minItems': 1,
              'maxItems': 40,
            },
          },
          'required': ['nom', 'taches'],
        },
      },
    },
    'required': ['listes'],
  };

  /// Nombre de tâches différentes qu'il faut pour proposer une nouvelle
  /// liste.
  static const minPourUneListe = 3;

  /// Noms qui ne disent rien : une liste « Divers » ne range pas.
  static const _nomsVides = {
    'divers',
    'autre',
    'autres',
    'tache',
    'taches',
    'liste',
    'general',
    'a faire',
    'personnel',
    'quotidien',
    'other',
    'others',
    'misc',
    'miscellaneous',
    'tasks',
    'to do',
    'general tasks',
  };

  /// Propose des listes pour les tâches [items] qui n'en ont pas : listes
  /// existantes ([lists], avec quelques titres en exemple) ou nouvelles.
  /// Une tâche qui revient (même titre) ne compte qu'une fois.
  /// [refused] : noms déjà refusés par l'utilisateur.
  Future<List<ListProposal>> proposeLists(
    List<Item> items,
    List<(TaskList, List<String>)> lists, {
    Set<String> refused = const {},
  }) async {
    _requireModel();
    final groupes = <String, List<Item>>{};
    for (final i in items) {
      groupes.putIfAbsent(_plie(i.title), () => []).add(i);
    }
    final lignes = groupes.values.take(40).toList();
    if (lignes.isEmpty) return const [];
    final existantes = StringBuffer();
    for (final (l, exemples) in lists.take(20)) {
      existantes.writeln(
        '- ${l.name}${exemples.isEmpty ? '' : ' (${exemples.take(4).join(' ; ')})'}',
      );
    }
    final numeros = StringBuffer();
    for (var i = 0; i < lignes.length; i++) {
      final n = lignes[i].length;
      numeros.writeln(
        '${i + 1}. ${_clip(lignes[i].first.title, 90)}'
        '${n > 1 ? ' ($n fois)' : ''}',
      );
    }
    final raw = await engine!.complete(
      temperature: temperature,
      system: _system,
      user:
          'Range ces tâches dans des listes par domaine de la vie, comme le '
          'ferait une personne organisée : par exemple Courses, Maison, '
          'Papiers, Santé, Famille, Voyage, Travail, Jardin, Voiture.\n'
          '- Si une liste existante convient, reprends son nom exact.\n'
          '- Une nouvelle liste regroupe au moins $minPourUneListe tâches du '
          'même domaine ; son nom fait un ou deux mots.\n'
          '- Une tâche va dans une seule liste. Laisse de côté celles qui ne '
          'vont clairement nulle part. Pas de liste « Divers ».\n'
          '${refused.isEmpty ? '' : '- Noms refusés, à ne pas proposer : ${refused.join(', ')}.\n'}'
          '\nListes existantes :\n'
          '${existantes.isEmpty ? '(aucune)\n' : existantes}'
          '\nTâches :\n$numeros',
      jsonSchema: _listesSchema,
      maxTokens: 700,
    );
    final parNom = {for (final (l, _) in lists) _plie(l.name): l};
    final refuses = refused.map(_plie).toSet();
    final prises = <int>{};
    final out = <String, ListProposal>{};
    for (final g in (_decode(raw)['listes'] as List? ?? const [])) {
      if (g is! Map) continue;
      final nom = (g['nom'] as String? ?? '').trim();
      final cle = _plie(nom);
      if (cle.isEmpty || _nomsVides.contains(cle) || refuses.contains(cle)) {
        continue;
      }
      final nums = {
        for (final n in (g['taches'] as List? ?? const []))
          if (n is int && n >= 1 && n <= lignes.length && !prises.contains(n))
            n,
      };
      final liste = parNom[cle];
      if (nums.isEmpty || (liste == null && nums.length < minPourUneListe)) {
        continue;
      }
      // Au moins une tâche encore à faire.
      if (!nums.any((n) => lignes[n - 1].any((i) => !i.done))) continue;
      prises.addAll(nums);
      out[cle] = ListProposal(
        name: liste?.name ?? nom[0].toUpperCase() + nom.substring(1),
        listId: liste?.id,
        itemIds: [
          ...?out[cle]?.itemIds,
          for (final n in nums) ...lignes[n - 1].map((i) => i.id),
        ],
      );
    }
    return out.values.toList();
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
      temperature: temperature,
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
      temperature: temperature,
      system: _system,
      user:
          'Découpe cette tâche en 2 à 6 étapes concrètes, dans l\'ordre, '
          'chacune avec un titre court commençant par un verbe.\n'
          'Tâche : « ${task.title} »\n'
          '${task.body.trim().isEmpty ? '' : 'Note : ${_clip(task.body, 800)}\n'}'
          '${await _renseignements(task)}',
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
      temperature: temperature,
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
    // « 3d », « 4k » ou « a4 » ne sont pas des dates (journaux du 23/12/2026).
    r"(?<![a-z\d])\d+(?![a-z\d])|\d ?(?:h|j|er|am|pm)(?![a-z])|\d[hj]\d|demain|aujourd|ce soir|cette semaine|semaine|mois|week|lundi|mardi|"
    r"mercredi|jeudi|vendredi|samedi|dimanche|janvier|f[eé]vrier|mars|avril|"
    r"mai\b|juin|juillet|ao[uû]t|septembre|octobre|novembre|d[eé]cembre|"
    r"no[eë]l|r[eé]veillon|urgent|vite|d[eè]s que|avant|apr[eè]s|fin |"
    r"prochain|rentr[eé]e",
    caseSensitive: false,
  );

  /// Analyse du modèle débarrassée de ce qui parle des autres tâches ou
  /// des consignes au lieu de la tâche (banc 140 : « Elle est liée à la
  /// tâche de revoir la grand-mère » pour « appeler maman », « liée à
  /// l'achat de croquettes » pour le vétérinaire, « Selon les
  /// consignes… », « la tâche 8 », « la note précise » sans note). La
  /// première phrase reste ; une phrase sur la dépendance reste quand la
  /// tâche en a une.
  static String nettoyerAnalyse(
    String analyse,
    Item task,
    List<Item> candidates, {
    required bool avecDependance,
  }) {
    var a = analyse;
    final consignes = RegExp(
      r'^selon (les|ces) consignes\s*,?\s*',
      caseSensitive: false,
    ).firstMatch(a);
    if (consignes != null && consignes.end < a.length) {
      a = a.substring(consignes.end);
      a = a[0].toUpperCase() + a.substring(1);
    }
    a = a.replaceAllMapped(RegExp(r't[âa]che (\d+)(\s*\([^)]*\))?'), (m) {
      final n = int.parse(m[1]!);
      return n >= 1 && n <= candidates.length
          ? 'tâche « ${candidates[n - 1].title} »'
          : m[0]!;
    });
    if (task.body.trim().isEmpty) {
      a = a
          .replaceAll(RegExp(r'\bLa note\b'), 'Le titre')
          .replaceAll(RegExp(r'\bla note\b'), 'le titre');
    }
    final phrases = a.split(RegExp(r'(?<=[.!?])\s+'));
    final autres = RegExp(
      r'li[ée]e?s? (à|a|aux) |d[ée]pend|autres? t[âa]ches?|consigne',
      caseSensitive: false,
    );
    final dependance = RegExp(r'd[ée]pend', caseSensitive: false);
    final negation = RegExp(r'ne d[ée]pend|aucune', caseSensitive: false);
    final gardees = <String>[];
    for (var i = 0; i < phrases.length; i++) {
      final p = phrases[i];
      final garder =
          i == 0 ||
          !autres.hasMatch(p) ||
          (avecDependance && dependance.hasMatch(p) && !negation.hasMatch(p));
      if (garder) gardees.add(p);
    }
    return gardees.join(' ').trim();
  }

  /// Vrai si le texte contient un repère de temps (date, jour, urgence…).
  static bool hasDateCue(String text) => _dateCue.hasMatch(text);

  /// Débuts de mots (5 lettres au plus) qui ne disent pas sur quoi porte
  /// une tâche : verbes d'action, mots de liaison, mots des analyses.
  static const _debutsVides = {
    'achat',
    'achet',
    'prend',
    'pris',
    'trouv',
    'retro',
    'cherc',
    'aller',
    'allez',
    'appel',
    'rappe',
    'envoy',
    'prepa',
    'comma',
    'chang',
    'rempl',
    'repar',
    'range',
    'netto',
    'payer',
    'paiem',
    'reser',
    'revoi',
    'voir',
    'mettr',
    'deman',
    'recup',
    'insta',
    'monte',
    'termi',
    'finir',
    'utili',
    'effec',
    'organ',
    'gerer',
    'impli',
    'consi',
    'perme',
    'besoi',
    'depen',
    'tache',
    'autre',
    'faire',
    'fait',
    'faut',
    'doit',
    'doive',
    'avoir',
    'etre',
    'sont',
    'peut',
    'pour',
    'avec',
    'dans',
    'chez',
    'sans',
    'avant',
    'apres',
    'sous',
    'vers',
    'entre',
    'cette',
    'cela',
    'elle',
    'elles',
    'leur',
    'tous',
    'tout',
    'toute',
    'plus',
    'moins',
    'tres',
    'aussi',
    'deja',
    'encor',
    'celle',
    'celui',
    'ceux',
    'quelq',
    'chose',
    'objet',
    'actio',
    'activ',
    'coura',

    'suppo',
    'proba',
    'afin',
    'dont',
    'with',
    'from',
    'befor',
    'after',
    'this',
    'that',
    'task',
    'order',

    'repla',
    'find',
    'call',
    'book',
    'send',
    'clean',
    'pick',
    'fetch',
    'make',
    'take',
    'buyin',
    'getti',
  };

  static Set<String> _debuts(String texte) => {
    for (final m in _plie(texte).split(' '))
      if (m.length >= 4)
        if (m.substring(0, m.length < 5 ? m.length : 5) case final d
            when !_debutsVides.contains(d))
          d,
  };

  /// Vrai si [dep] porte sur la même chose que [texte] (titre, note et
  /// analyse de la tâche) : au moins un début de mot porteur de sens en
  /// commun (« porte du garage », « dentiste », « chiffres »).
  static bool dependanceJustifiee(Item dep, String texte) =>
      _debuts('${dep.title} ${dep.body}')
          .intersection(_debuts(texte))
          .isNotEmpty;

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

  /// [due] ramenée entre [t0] + [min] et [t0] + [max] jours. Avec
  /// [eviterFeries], un jour férié recule d'un jour (ou avance, au début
  /// de la fourchette).
  static String _dansFourchette(
    String due,
    DateTime t0,
    int min,
    int max, {
    bool eviterFeries = false,
  }) {
    DateTime j(int n) => DateTime(t0.year, t0.month, t0.day + n);
    bool ferie(int n) => publicHolidays(j(n).year).containsKey(j(n));
    final d = DateTime.parse(due);
    var n = DateTime.utc(
      d.year,
      d.month,
      d.day,
    ).difference(DateTime.utc(t0.year, t0.month, t0.day)).inDays;
    n = n.clamp(min, max);
    if (eviterFeries && ferie(n)) {
      for (final pas in const [-1, 1]) {
        var k = n + pas;
        while (k >= min && k <= max && ferie(k)) {
          k += pas;
        }
        if (k >= min && k <= max) return toIsoDate(j(k));
      }
    }
    return toIsoDate(j(n));
  }

  /// Au-delà, une journée est jugée pleine : la date proposée par l'IA va
  /// au jour le moins chargé de la fourchette (des échéances réparties sont
  /// mieux tenues que groupées : Ariely et Wertenbroch, 2002).
  static const _tachesParJour = 3;
  static const _minutesParJour = 180;

  static String _jourMoinsCharge(
    String due,
    DateTime t0,
    int min,
    int max,
    Iterable<Item> autres, {
    bool eviterFeries = false,
  }) {
    final nb = <String, int>{}, minutes = <String, int>{};
    for (final o in autres) {
      final d = o.dueDate;
      if (d == null) continue;
      nb[d] = (nb[d] ?? 0) + 1;
      minutes[d] = (minutes[d] ?? 0) + (o.estimateMinutes ?? 30);
    }
    bool plein(String d) =>
        (nb[d] ?? 0) >= _tachesParJour || (minutes[d] ?? 0) >= _minutesParJour;
    if (!plein(due)) return due;
    var mieux = due;
    // Du plus proche au plus lointain : à charge égale, le plus tôt gagne.
    for (var n = min; n <= max; n++) {
      final j = DateTime(t0.year, t0.month, t0.day + n);
      if (eviterFeries && publicHolidays(j.year).containsKey(j)) continue;
      final d = toIsoDate(j);
      if ((nb[d] ?? 0) < (nb[mieux] ?? 0) ||
          (plein(mieux) && !plein(d) && (nb[d] ?? 0) <= (nb[mieux] ?? 0))) {
        mieux = d;
      }
    }
    return mieux;
  }

  static String _clip(String s, int max) =>
      s.length <= max ? s : '${s.substring(0, max)}…';
}
