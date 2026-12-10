import '../model/models.dart';
import '../ui/format.dart' show toIsoDate;
import 'french_dates.dart';

/// Élément proposé à l'import, modifiable dans l'aperçu avant l'ajout.
class ImportCandidate {
  ImportCandidate({
    required this.title,
    required this.kind,
    this.body = '',
    this.done = false,
    this.dueDate,
    this.importance = Importance.none,
    this.estimateMinutes,
    this.listName,
    this.include = true,
    List<({String title, bool done})>? steps,
  }) : steps = steps ?? [];

  String title;
  ItemKind kind;
  String body;
  bool done;

  /// AAAA-MM-JJ.
  String? dueDate;
  Importance importance;
  int? estimateMinutes;

  /// Liste détectée (titre de section dans le texte), ou `null`.
  String? listName;

  /// Coché dans l'aperçu : sera ajouté.
  bool include;

  /// Étapes (import Microsoft To Do).
  final List<({String title, bool done})> steps;

  @override
  String toString() =>
      '${kind.name}(${done ? 'x ' : ''}$title'
      '${dueDate == null ? '' : ', $dueDate'}'
      '${importance == Importance.none ? '' : ', ${importance.name}'}'
      '${estimateMinutes == null ? '' : ', ${estimateMinutes}min'}'
      '${listName == null ? '' : ', liste: $listName'})';
}

final _unreadableBullet = RegExp(
  r'^\s*[\u0000-\u0008\u000e-\u001f\ufffd\ue000-\uf8ff]+\s*',
  unicode: true,
);

// Puces et cases à cocher reconnues en début de ligne.
final _bullet = RegExp(
  r'^\s*(?:(?:[-*+•◦○◯●▪▫■□–—>]|\d{1,3}[.)])\s+)?'
  r'(\[[ xX✓✔]?\]|[☐☑☒✓✔✗✘])?\s*(.*)$',
  unicode: true,
);
final _hasBulletPrefix = RegExp(
  r'^\s*(?:[-*+•◦○◯●▪▫■□–—>]|\d{1,3}[.)]|\[[ xX✓✔]?\]|[☐☑☒✓✔✗✘])\s*',
  unicode: true,
);
final _markdownHeading = RegExp(r'^\s*#{1,6}\s+(.+?)\s*#*\s*$');
final _colonHeading = RegExp(r'^\s*([^\s].{0,58}?)\s*:\s*$', unicode: true);

/// Métadonnées ajoutées par Microsoft To Do sous une tâche (copie ou PDF).
final _todoDue = RegExp(
  r'^\s*(?:échéance|echeance|date d.échéance|due|à faire pour le)\s*:?\s*(.+)$',
  caseSensitive: false,
  unicode: true,
);
final _todoImportant = RegExp(
  r'^\s*(?:★|☆|⭐)?\s*(?:importante?|important)\s*$',
  caseSensitive: false,
  unicode: true,
);
final _todoNoise = RegExp(
  r'^\s*(?:rappel|me le rappeler|mon jour|ajouté à mon jour|répéter|'
  r'terminée?s?\s*\d*|créée? le .*|\d+ sur \d+|étape \d+.*)\s*$',
  caseSensitive: false,
  unicode: true,
);

/// Verbes d'action fréquents en début de tâche (texte libre).
final _actionStart = RegExp(
  r"^(?:penser à|ne pas oublier (?:de|d')|il faut|faut|à faire\s*:|todo\s*:|"
  r'acheter|appeler|rappeler|envoyer|écrire|ecrire|répondre|repondre|'
  r'payer|réserver|reserver|prendre|faire|finir|terminer|préparer|preparer|'
  r'vérifier|verifier|contacter|demander|relancer|réparer|reparer|ranger|'
  r'nettoyer|commander|imprimer|signer|déclarer|declarer|renouveler|'
  r'mettre à jour|installer|lire|relire|rédiger|rediger|planifier|organiser|'
  r'inscrire|annuler|confirmer|valider|corriger|tester|livrer|récupérer|'
  r'recuperer|déposer|deposer|aller|passer|voir|chercher|trouver|noter)\b',
  caseSensitive: false,
  unicode: true,
);

final _importanceHigh = RegExp(
  r'\s*(?:\(\s*)?(?:!!+|\b(?:très urgent|urgente?|important(?:e)?|prioritaire|priorité haute|asap)\b)(?:\s*\))?\s*',
  caseSensitive: false,
  unicode: true,
);
final _importanceLow = RegExp(
  r"\s*(?:\(\s*)?\b(?:pas urgent|quand j'ai le temps|un jour|priorité basse|facultatif)\b(?:\s*\))?\s*",
  caseSensitive: false,
  unicode: true,
);
// Durée : « 30 min », « (1 h) », « ~2h30 », « environ 1 heure ».
// Une heure seule sans indice (« réunion 14h ») est une heure de la
// journée, pas une durée : elle n'est pas retenue.
final _duration = RegExp(
  r'\s*(\(\s*|[~≈]\s*|(?:environ|pendant|durée\s*:?)\s+)?'
  r'(?:(\d{1,2})\s*(?:h|heures?)\s*(\d{1,2})?(?:\s*min(?:utes?)?)?|(\d{1,3})\s*(?:min|mn|minutes?))\b\s*\)?',
  caseSensitive: false,
  unicode: true,
);
final _datePrepositions = RegExp(
  r"(?:\s*[-–,(]?\s*(?:pour|avant|d'ici|d’ici|au plus tard|pour le|avant le|le|au|à|a|échéance\s*:?)\s*)$",
  caseSensitive: false,
  unicode: true,
);

/// Analyse un texte collé (notes, export ou copie de Microsoft To Do, texte
/// d'un PDF) et propose des tâches, des mémos et des listes.
///
/// Règles :
/// - une ligne à puce ou à case à cocher devient une tâche (cochée si la case
///   l'est) ;
/// - un titre (`# Titre` ou `Titre :`) suivi d'éléments devient une liste ;
/// - sous une tâche, les lignes « Échéance : … » ou « Importante » de To Do
///   complètent la tâche ; les autres lignes en retrait deviennent sa note ;
/// - hors puces, une ligne commençant par un verbe d'action ou contenant une
///   date devient une tâche ; les autres paragraphes deviennent des mémos.
///
/// Dans chaque tâche, l'échéance, l'importance et la durée écrites en
/// toutes lettres sont reconnues et retirées du titre quand elles sont à la
/// fin (« Envoyer le devis avant vendredi » → « Envoyer le devis »).
List<ImportCandidate> parseImportText(String text, DateTime today) {
  final todo = parseTodoCopy(text, today);
  if (todo != null) return todo;
  final lines = text
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAll('\u00a0', ' ')
      .split('\n')
      // Symbole de puce illisible dans un PDF (glyphe absent de la police,
      // zone privée Unicode) : traité comme une puce.
      .map((l) => l.replaceFirst(_unreadableBullet, '• '))
      .toList();
  final result = <ImportCandidate>[];
  String? currentList;
  ImportCandidate? lastTask;
  final paragraph = <String>[];

  void flushParagraph() {
    if (paragraph.isEmpty) return;
    final title = _truncate(paragraph.first.trim(), 120);
    final body = paragraph.length > 1
        ? paragraph.sublist(1).map((l) => l.trim()).join('\n')
        : (paragraph.first.trim().length > 120 ? paragraph.first.trim() : '');
    result.add(
      ImportCandidate(
        title: title,
        kind: ItemKind.memo,
        body: body,
        listName: currentList,
      ),
    );
    paragraph.clear();
  }

  for (var i = 0; i < lines.length; i++) {
    final raw = lines[i];
    final line = raw.trimRight();
    if (line.trim().isEmpty) {
      flushParagraph();
      lastTask = null;
      continue;
    }

    // Métadonnées To Do sous la tâche précédente.
    if (lastTask != null) {
      final due = _todoDue.firstMatch(line);
      if (due != null) {
        final d = findDate(due[1]!, today);
        if (d != null) {
          lastTask.dueDate = toIsoDate(d.date);
          continue;
        }
      }
      if (_todoImportant.hasMatch(line)) {
        lastTask.importance = Importance.high;
        continue;
      }
      if (_todoNoise.hasMatch(line)) continue;
    } else if (_todoNoise.hasMatch(line) && !_hasBulletPrefix.hasMatch(line)) {
      continue;
    }

    final indented = RegExp(r'^(?:\t|\s{2,})').hasMatch(raw);
    final isBullet = _hasBulletPrefix.hasMatch(line);

    // Note en retrait sous une tâche.
    if (indented && !isBullet && lastTask != null) {
      lastTask.body = lastTask.body.isEmpty
          ? line.trim()
          : '${lastTask.body}\n${line.trim()}';
      continue;
    }

    // Titre de section → liste.
    final md = _markdownHeading.firstMatch(line);
    final colon = isBullet ? null : _colonHeading.firstMatch(line);
    if (md != null || (colon != null && _nextIsItem(lines, i))) {
      flushParagraph();
      currentList = (md?[1] ?? colon![1]!).trim();
      lastTask = null;
      continue;
    }

    if (isBullet) {
      flushParagraph();
      final m = _bullet.firstMatch(line)!;
      final box = m[1];
      final content = m[2]!.trim();
      if (content.isEmpty) continue;
      final done = box != null && !(box == '[]' || box == '[ ]' || box == '☐');
      final c = _taskFrom(content, today, currentList)..done = done;
      result.add(c);
      lastTask = c;
      continue;
    }

    // Ligne ordinaire.
    final content = line.trim();
    if (paragraph.isEmpty &&
        (_actionStart.hasMatch(content) ||
            (content.length <= 100 && findDate(content, today) != null))) {
      final c = _taskFrom(content, today, currentList);
      result.add(c);
      lastTask = c;
      continue;
    }
    lastTask = null;
    paragraph.add(content);
  }
  flushParagraph();
  return result;
}

bool _nextIsItem(List<String> lines, int i) {
  for (var j = i + 1; j < lines.length; j++) {
    final l = lines[j];
    if (l.trim().isEmpty) continue;
    return _hasBulletPrefix.hasMatch(l) || _actionStart.hasMatch(l.trim());
  }
  return false;
}

ImportCandidate _taskFrom(String content, DateTime today, String? list) {
  var title = content;
  var importance = Importance.none;
  int? minutes;
  String? due;

  // Importance (« pas urgent » est testé avant « urgent »).
  final low = _importanceLow.firstMatch(title);
  if (low != null) {
    importance = Importance.low;
    title = _removeIfEdge(title, low);
  } else {
    final high = _importanceHigh.firstMatch(title);
    if (high != null) {
      importance = Importance.high;
      title = _removeIfEdge(title, high);
    }
  }

  // Durée.
  final dur = _duration
      .allMatches(title)
      .where((m) => m[4] != null || m[1] != null)
      .firstOrNull;
  if (dur != null) {
    if (dur[4] != null) {
      minutes = int.parse(dur[4]!);
    } else {
      minutes = int.parse(dur[2]!) * 60 + int.parse(dur[3] ?? '0');
    }
    if (minutes == 0 || minutes > 24 * 60) {
      minutes = null;
    } else {
      title = _removeIfEdge(title, dur);
    }
  }

  // Échéance.
  final d = findDate(title, today);
  if (d != null) {
    due = toIsoDate(d.date);
    final after = title.substring(d.end).trim();
    if (after.isEmpty || RegExp(r'^[).,;!]*$').hasMatch(after)) {
      var before = title.substring(0, d.start);
      before = before.replaceFirst(_datePrepositions, '');
      if (before.trim().isNotEmpty) title = before;
    }
  }

  title = title.trim().replaceAll(RegExp(r'\s{2,}'), ' ');
  title = title.replaceAll(RegExp(r'[\s,;:–-]+$'), '');
  if (title.isEmpty) title = content;
  return ImportCandidate(
    title: _capitalize(_truncate(title, 200)),
    kind: ItemKind.task,
    dueDate: due,
    importance: importance,
    estimateMinutes: minutes,
    listName: list,
  );
}

/// Retire le passage reconnu s'il est en début ou en fin de titre, ou entre
/// parenthèses ; sinon garde le titre tel quel.
String _removeIfEdge(String title, RegExpMatch m) {
  final text = m[0]!;
  final atEdge = m.start == 0 || m.end == title.length;
  final parenthesized = text.contains('(') && text.contains(')');
  if (!atEdge && !parenthesized) return title;
  return '${title.substring(0, m.start)} ${title.substring(m.end)}'.trim();
}

String _truncate(String s, int max) =>
    s.length <= max ? s : '${s.substring(0, max - 1).trimRight()}…';

String _capitalize(String s) =>
    s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// Indices tirés du titre d'une tâche par les règles (échéance, importance,
/// durée). Sert de repli quand l'IA n'est pas disponible.
ImportCandidate parseTaskHints(String title, DateTime today) =>
    _taskFrom(title, today, null);

// ----------------------------------------------- Copie de Microsoft To Do

/// Caractères invisibles ou illisibles d'une copie depuis To Do : icônes
/// (zone privée Unicode), marques de sens d'écriture, caractères de
/// contrôle.
final _junkChars = RegExp(
  r'[\u0000-\u0008\u000b\u000c\u000e-\u001f\u200b-\u200f\u202a-\u202e'
  r'\u2060-\u2069\ufeff\ufffd\ue000-\uf8ff\u25af]',
  unicode: true,
);

/// Une marque de sens d'écriture suivie d'un seul signe en fin de ligne :
/// icône copiée comme une lettre étrangère (ex. « \u202b + ט »).
final _trailingIcon = RegExp(
  r'\s*[\u200e\u200f\u202a-\u202e\u2066-\u2069]+\S{0,2}\s*$',
  unicode: true,
);

/// Noms des vues et des détails affichés par To Do (pas des tâches).
const _todoViewWords = {
  'ma journée',
  'important',
  'planifié',
  'planifiés',
  'toutes',
  'tout',
  'terminé',
  'terminées',
  'terminés',
  'attribuées à moi',
  'attribué à moi',
  'aujourd\'hui',
  'demain',
  'hier',
  'en retard',
  'cette semaine',
  'semaine prochaine',
  'plus tard',
  'plus tôt',
  'tâches',
  'flagged email',
  'courrier marqué d\'un indicateur',
  'my day',
  'planned',
  'all',
  'tasks',
  'completed',
  'assigned to me',
  'today',
  'tomorrow',
  'overdue',
};

const _todoDefaultLists = {'tâches', 'tasks'};

final _todoDoneHeader = RegExp(
  r'^(?:terminée?s?|completed)(?:\s*\d+)?$',
  caseSensitive: false,
  unicode: true,
);

/// Ligne de détails To Do : mots de vue et dates séparés par « · ».
bool _isTodoMeta(String line, DateTime today) {
  final parts = line
      .split(RegExp(r'\s*[·•|]\s*'))
      .map((p) => p.trim().toLowerCase())
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.isEmpty) return true;
  for (final p in parts) {
    if (_todoViewWords.contains(p)) continue;
    // « Toutes dimanche 6 décembre 2026 » : vue + date du jour.
    final firstWord = p.split(' ').first;
    if (_todoViewWords.contains(firstWord) && findDate(p, today) != null) {
      continue;
    }
    final d = findDate(p, today);
    if (d != null && d.end - d.start >= p.length - 4) continue;
    if (RegExp(r'^\d+ (?:sur|of) \d+$').hasMatch(p)) continue;
    if (RegExp(r'^(?:rappel|remind|répéter|repeat|fichier|note)\b')
        .hasMatch(p)) {
      continue;
    }
    return false;
  }
  return true;
}

/// Reconnaît une copie de la fenêtre de Microsoft To Do (vue « Toutes »,
/// « Ma journée », liste…) et la convertit. `null` si le texte n'en est pas
/// une.
///
/// Dans une telle copie, l'icône de case à cocher devient une lettre
/// (souvent « K ») seule sur sa ligne ou devant le titre ; les noms de
/// listes sont des titres de groupe ; sous une tâche, une ligne de détails
/// (« Ma journée · Aujourd'hui ») est ajoutée par To Do.
List<ImportCandidate>? parseTodoCopy(String text, DateTime today) {
  final lines = text
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAll(' ', ' ')
      .split('\n')
      .map((l) => l.replaceFirst(_trailingIcon, ''))
      .map((l) => l.replaceAll(_junkChars, '').trim())
      .toList();

  // Lettre servant de case à cocher : une même lettre seule, ou suivie
  // d'un espace, au début d'au moins trois lignes.
  final counts = <String, int>{};
  for (final l in lines) {
    final m = RegExp(r'^([A-Za-z])(?:\s|$)').firstMatch(l);
    if (m != null) counts[m[1]!] = (counts[m[1]!] ?? 0) + 1;
  }
  final best = counts.entries
      .where((e) => e.value >= 3)
      .fold<MapEntry<String, int>?>(
        null,
        (a, e) => a == null || e.value > a.value ? e : a,
      );
  final viewHeader =
      lines.isNotEmpty &&
      RegExp(
        r'^(?:toutes|ma journée|important|planifiés?|tâches|my day|all|planned)\b',
        caseSensitive: false,
        unicode: true,
      ).hasMatch(lines.firstWhere((l) => l.isNotEmpty, orElse: () => ''));
  if (best == null || (!viewHeader && best.value < 5)) return null;
  final box = best.key;
  final boxLine = RegExp('^$box(?:\\s+(.*))?\$');

  final result = <ImportCandidate>[];
  String? list;
  var done = false;
  ImportCandidate? last;
  var expectTitle = false;

  for (final l in lines) {
    if (l.isEmpty) continue;
    final m = boxLine.firstMatch(l);
    if (m != null) {
      final title = (m[1] ?? '').trim();
      if (title.isEmpty) {
        expectTitle = true;
        continue;
      }
      last = _todoTask(title, today, list, done);
      result.add(last);
      expectTitle = false;
      continue;
    }
    if (expectTitle) {
      last = _todoTask(l, today, list, done);
      result.add(last);
      expectTitle = false;
      continue;
    }
    if (_todoDoneHeader.hasMatch(l)) {
      done = true;
      last = null;
      continue;
    }
    if (_isTodoMeta(l, today)) {
      // Détails d'une tâche : seule une vraie date est gardée (pas
      // « Aujourd'hui » de Ma journée, qui n'est pas une échéance).
      if (last != null && last.dueDate == null) {
        final d = findDate(l, today);
        final word = l.toLowerCase();
        if (d != null &&
            !word.contains('ma journée') &&
            !word.contains('my day') &&
            RegExp(r'\d').hasMatch(l)) {
          last.dueDate = toIsoDate(d.date);
        }
      }
      continue;
    }
    // Autre ligne : titre de groupe = nom de liste.
    final name = l.length > 60 ? l.substring(0, 60) : l;
    list = _todoDefaultLists.contains(name.toLowerCase()) ? null : name;
    done = false;
    last = null;
  }
  return result;
}

ImportCandidate _todoTask(
  String title,
  DateTime today,
  String? list,
  bool done,
) {
  final c = _taskFrom(title, today, list)..done = done;
  return c;
}
