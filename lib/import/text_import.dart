import '../model/models.dart';
import '../ui/format.dart' show toIsoDate;
import 'french_dates.dart';
import 'todo_copy.dart';

export 'todo_copy.dart' show parseTodoCopy;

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

  /// Étapes (sous-tâches).
  final List<({String title, bool done})> steps;

  /// Un élément de même titre existe déjà dans l'appli (décoché).
  bool duplicate = false;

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
  var lastTaskIndent = 0;
  // La dernière tâche avait une puce : ses lignes en retrait sans puce
  // sont sa note (ses étapes ont des puces).
  var lastTaskBulleted = false;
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

  final listLike = _listLikeLines(lines);
  final titleIndex = _documentTitle(lines, listLike, today);
  // Après « Terminées » : les tâches suivantes sont terminées.
  var doneSection = false;

  for (var i = 0; i < lines.length; i++) {
    final raw = lines[i];
    final line = raw.trimRight();
    if (line.trim().isEmpty) {
      flushParagraph();
      lastTask = null;
      continue;
    }
    if (i == titleIndex) {
      currentList = line.trim();
      continue;
    }

    if (_doneHeader.hasMatch(line.trim())) {
      flushParagraph();
      doneSection = true;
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
      // Ligne de détails de To Do (« Ma journée · mar. 15 déc. »,
      // « Demain · Important »), ou date seule sous la tâche.
      final meta = readTodoMeta(line.trim(), today);
      if (meta != null && lastTask.kind == ItemKind.task) {
        lastTask.dueDate ??= meta.due;
        if (meta.important) lastTask.importance = Importance.high;
        if (meta.list != null && lastTask.listName == null) {
          lastTask.listName = meta.list;
        }
        continue;
      }
    } else if (_todoNoise.hasMatch(line) && !_hasBulletPrefix.hasMatch(line)) {
      continue;
    }

    final indented = RegExp(r'^(?:\t|\s{2,})').hasMatch(raw);
    final isBullet = _hasBulletPrefix.hasMatch(line);

    // Ligne en retrait sous une tâche : étape (courte, sans
    // ponctuation, avant toute note) ou note.
    if (!isBullet &&
        lastTask != null &&
        lastTask.kind == ItemKind.task &&
        (indented && _indentOf(raw) > lastTaskIndent ||
            listLike[i] && _indentOf(raw) >= lastTaskIndent + 2)) {
      final t = line.trim();
      if (listLike[i] &&
          !lastTaskBulleted &&
          lastTask.body.isEmpty &&
          _looksLikeStep(t)) {
        lastTask.steps.add((title: _capitalize(t), done: false));
      } else {
        lastTask.body = lastTask.body.isEmpty ? t : '${lastTask.body}\n$t';
      }
      continue;
    }

    // Titre de section → liste.
    final md = _markdownHeading.firstMatch(line);
    final colon = isBullet ? null : _colonHeading.firstMatch(line);
    if (md != null || (colon != null && _nextIsItem(lines, i))) {
      flushParagraph();
      currentList = (md?[1] ?? colon![1]!).trim();
      lastTask = null;
      doneSection = false;
      continue;
    }

    if (isBullet) {
      flushParagraph();
      final m = _bullet.firstMatch(line)!;
      final box = m[1];
      final content = m[2]!.trim();
      if (content.isEmpty) continue;
      final done =
          doneSection ||
          box != null && !(box == '[]' || box == '[ ]' || box == '☐');
      final indent = _indentOf(raw);
      // Puce en retrait sous une tâche : étape de cette tâche.
      if (lastTask != null &&
          lastTask.kind == ItemKind.task &&
          indent >= lastTaskIndent + 2) {
        lastTask.steps.add((title: _capitalize(content), done: done));
        continue;
      }
      final c = _taskFrom(content, today, currentList)..done = done;
      result.add(c);
      lastTask = c;
      lastTaskIndent = indent;
      lastTaskBulleted = true;
      continue;
    }

    // Ligne ordinaire : tâche si elle commence par un verbe d'action, a
    // une date, ou fait partie d'une liste de lignes courtes (sauf
    // phrase terminée par un point, ou information « clé : valeur »).
    final content = line.trim();
    if (paragraph.isEmpty &&
        (_actionStart.hasMatch(content) ||
            (content.length <= 100 && findDate(content, today) != null) ||
            (listLike[i] && _looksLikeItem(content)))) {
      final c = _taskFrom(content, today, currentList)..done = doneSection;
      result.add(c);
      lastTask = c;
      lastTaskIndent = _indentOf(raw);
      lastTaskBulleted = false;
      continue;
    }
    lastTask = null;
    if (listLike[i]) {
      // Information dans une liste de lignes courtes : un mémo par ligne.
      flushParagraph();
      result.add(
        ImportCandidate(
          title: _truncate(content, 120),
          kind: ItemKind.memo,
          listName: currentList,
        ),
      );
      continue;
    }
    paragraph.add(content);
  }
  flushParagraph();
  return result;
}

final _doneHeader = RegExp(
  r'^(?:terminée?s?|terminés|faites?|déjà fait|done|completed)\s*(?:\(?\d+\)?)?\s*:?$',
  caseSensitive: false,
  unicode: true,
);

/// Pour chaque ligne : fait-elle partie d'un bloc de lignes courtes (une
/// liste sans puces : copie d'une liste, PDF imprimé) plutôt que d'un
/// paragraphe de texte ?
List<bool> _listLikeLines(List<String> lines) {
  final result = List<bool>.filled(lines.length, false);
  var i = 0;
  while (i < lines.length) {
    if (lines[i].trim().isEmpty) {
      i++;
      continue;
    }
    var j = i;
    while (j < lines.length && lines[j].trim().isNotEmpty) {
      j++;
    }
    final block = [for (var k = i; k < j; k++) lines[k].trim()];
    final indents = [for (var k = i; k < j; k++) _indentOf(lines[k])];
    var listLike = block.length >= 2;
    if (listLike) {
      final lengths = block.map((l) => l.length).toList();
      final avg = lengths.reduce((a, b) => a + b) / lengths.length;
      final sentences = block.where((l) => RegExp(r'[.!?…]$').hasMatch(l));
      var wraps = 0;
      for (var k = 0; k + 1 < block.length; k++) {
        if ((block[k].length > 45 || RegExp(r'[:,]$').hasMatch(block[k])) &&
            indents[k] == indents[k + 1] &&
            !RegExp(r'[.!?;…]$').hasMatch(block[k]) &&
            RegExp(r'^\p{Ll}', unicode: true).hasMatch(block[k + 1])) {
          wraps++;
        }
      }
      listLike =
          lengths.every((n) => n <= 90) &&
          avg <= 55 &&
          wraps == 0 &&
          sentences.length * 2 <= block.length;
    }
    for (var k = i; k < j; k++) {
      result[k] = listLike;
    }
    i = j;
  }
  return result;
}

/// Titre du document (1re ligne courte, suivie d'une ligne vide puis
/// d'une liste) : nom de liste des éléments qui suivent. `null` sinon.
int? _documentTitle(List<String> lines, List<bool> listLike, DateTime today) {
  final f = lines.indexWhere((l) => l.trim().isNotEmpty);
  if (f < 0 || f + 2 >= lines.length) return null;
  final t = lines[f].trim();
  if (lines[f + 1].trim().isNotEmpty) return null;
  if (t.length > 50 ||
      RegExp(r'[.,;!?:…]$').hasMatch(t) ||
      _hasBulletPrefix.hasMatch(t) ||
      _markdownHeading.hasMatch(t) ||
      _actionStart.hasMatch(t) ||
      findDate(t, today) != null) {
    return null;
  }
  final next = lines.indexWhere((l) => l.trim().isNotEmpty, f + 1);
  if (next < 0) return null;
  return listLike[next] || _hasBulletPrefix.hasMatch(lines[next]) ? f : null;
}

/// Élément d'une liste de lignes courtes : pas une phrase terminée par
/// un point, ni une information (« Code : 1234 », adresse web, e-mail,
/// téléphone), ni un titre terminé par « : ».
bool _looksLikeItem(String l) {
  if (RegExp(r'[.:]$').hasMatch(l) && !l.endsWith('etc.')) return false;
  if (RegExp(r'\S\s*:\s+\S').hasMatch(l)) return false;
  if (RegExp(r'https?://|www\.|@\S+\.\S').hasMatch(l)) return false;
  if (RegExp(r'(?:\d[ .]?){9,}').hasMatch(l)) return false;
  return true;
}

/// Ligne en retrait qui ressemble à une étape plutôt qu'à une note.
bool _looksLikeStep(String l) =>
    !RegExp(r'[,.;:!?]').hasMatch(l) &&
    (l.length <= 45 || (_actionStart.hasMatch(l) && l.length <= 70));

int _indentOf(String raw) =>
    RegExp(r'^[ \t]*').firstMatch(raw)![0]!.replaceAll('\t', '    ').length;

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

/// Clé de comparaison d'un titre (doublons) : minuscules, sans accents,
/// ponctuation ni espaces en trop.
String importTitleKey(String title) => title
    .toLowerCase()
    .replaceAll(RegExp('[éèêë]'), 'e')
    .replaceAll(RegExp('[àâä]'), 'a')
    .replaceAll(RegExp('[îï]'), 'i')
    .replaceAll(RegExp('[ôö]'), 'o')
    .replaceAll(RegExp('[ùûü]'), 'u')
    .replaceAll('ç', 'c')
    .replaceAll('œ', 'oe')
    .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
    .trim();

/// Repère les éléments déjà présents ([existing] : clés de titres, voir
/// [importTitleKey]) et les doublons à l'intérieur de l'import : ils sont
/// marqués et décochés. Renvoie leur nombre.
int markDuplicates(List<ImportCandidate> candidates, Set<String> existing) {
  final seen = <String>{...existing};
  var n = 0;
  for (final c in candidates) {
    final k = importTitleKey(c.title);
    if (k.isEmpty) continue;
    if (!seen.add(k)) {
      c.duplicate = true;
      c.include = false;
      n++;
    }
  }
  return n;
}
