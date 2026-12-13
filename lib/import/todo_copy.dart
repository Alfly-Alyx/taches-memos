import '../model/models.dart';
import '../ui/format.dart' show toIsoDate;
import 'french_dates.dart';
import 'text_import.dart';

// ------------------------------------------------- Copie ou PDF de To Do
//
// Microsoft To Do dessine ses cases à cocher, étoiles, soleils (« Ma
// journée ») et calendriers avec une police d'icônes. Copiés ou extraits
// d'un PDF, ces dessins deviennent :
// - un caractère de la zone privée Unicode (U+E000-U+F8FF), souvent
//   affiché comme un rectangle ;
// - ou une lettre ordinaire (souvent « K ») seule sur sa ligne ou devant
//   le titre ;
// - ou une marque de sens d'écriture suivie d'une lettre étrangère.
// Sous chaque tâche, To Do ajoute une ligne de détails (« Ma journée ·
// Aujourd'hui », « Achats en ligne · mar. 15 déc. », « 1 sur 3 »).

/// Icône de la police de To Do (zone privée, ou rectangle de
/// remplacement) ou case dessinée.
const _iconClass = r'\ue000-\uf8ff▯�';
const _circleClass = r'○◯⚪◦◌☐□▢';
const _checkedClass = r'☑☒✓✔✅';

final _leadingIcon = RegExp(
  '^[$_iconClass$_circleClass$_checkedClass]+',
  unicode: true,
);

/// Caractères invisibles ou illisibles : icônes (zone privée), marques de
/// sens d'écriture, caractères de contrôle.
final _junkChars = RegExp(
  r'[\u0000-\u0008\u000b\u000c\u000e-\u001f\u200b-\u200f\u202a-\u202e'
  '\\u2060-\\u2069\\ufeff$_iconClass]',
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
  'importante',
  'planifié',
  'planifiés',
  'planifiées',
  'toutes',
  'tout',
  'terminé',
  'terminée',
  'terminées',
  'terminés',
  'attribuées à moi',
  'attribué à moi',
  'aujourd\'hui',
  'demain',
  'hier',
  'avant-hier',
  'yesterday',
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
  'later',
  'earlier',
  'this week',
  'next week',
};

/// Mots de détails qui ne sont pas des dates d'échéance.
const _notDueWords = {'ma journée', 'my day', 'plus tôt', 'earlier'};

/// Groupes de la vue « Planifié » : ils donnent l'échéance des tâches
/// qui suivent quand la ligne de détails n'en a pas.
const _plannedGroups = {
  'en retard',
  'aujourd\'hui',
  'demain',
  'cette semaine',
  'semaine prochaine',
  'plus tard',
  'overdue',
  'today',
  'tomorrow',
  'this week',
  'next week',
  'later',
};

const _todoDefaultLists = {'tâches', 'tasks'};

final _viewHeader = RegExp(
  r'^(?:toutes|ma journée|important|planifiée?s?|tâches|attribuées à moi|'
  r'my day|all|planned|tasks|assigned to me)(?=$|[\s·,.:])',
  caseSensitive: false,
  unicode: true,
);

final _todoDoneHeader = RegExp(
  r'^(?:terminée?s?|completed)(?:\s*\(?\d+\)?)?$',
  caseSensitive: false,
  unicode: true,
);

final _dueLine = RegExp(
  r'^\s*(?:échéance|echeance|date d.échéance|due|à faire pour le|'
  r'à faire le|prévue? le|pour le)\s*:?\s*(.+)$',
  caseSensitive: false,
  unicode: true,
);

final _todoNoise = RegExp(
  r'^\s*(?:rappel|me le rappeler|remind me|répéter|repeat|'
  r'ajouter une étape|add step|ajouter une note|add note|'
  r'ajouter une tâche|add a task|créée? (?:le|par|aujourd).*|'
  r'created .*|terminée? le .*|completed on .*|fichier|file|note)\b.*$',
  caseSensitive: false,
  unicode: true,
);

/// Lignes ajoutées par l'impression (en-tête et pied de page du
/// navigateur ou de l'appli) : adresse, numéro de page, date et heure.
final _printNoise = RegExp(
  r'^(?:https?://\S+(?:\s+\d+\s*/\s*\d+)?|\d+\s*/\s*\d+|'
  r'(?:page|p\.)\s*\d+(?:\s*(?:sur|/|of)\s*\d+)?|'
  r'\d{1,2}/\d{1,2}/\d{2,4},?\s+\d{1,2}:\d{2}(?::\d{2})?(?:\s*[AP]M)?(?:\s+.*)?|'
  r'microsoft to do|to do|'
  r'(?:imprimé avec|printed with) microsoft to do(?:\s+\d+\s*/\s*\d+)?)$',
  caseSensitive: false,
  unicode: true,
);

/// Ligne lue : texte nettoyé, retrait, et ce qui la précède.
class _Line {
  _Line(this.text, this.indent, this.icon, this.checked);

  final String text;
  final int indent;

  /// La ligne commençait par une icône de case (zone privée ou cercle).
  final bool icon;

  /// Case cochée (✓, ☑).
  final bool checked;
}

List<_Line> _readLines(String text) {
  final result = <_Line>[];
  for (var raw
      in text
          .replaceAll('\r\n', '\n')
          .replaceAll('\r', '\n')
          .replaceAll(' ', ' ')
          .replaceAll(' ', ' ')
          .split('\n')) {
    final indentMatch = RegExp(r'^[ \t]*').firstMatch(raw)![0]!;
    final indent = indentMatch.replaceAll('\t', '    ').length;
    var l = raw.trim().replaceFirst(_trailingIcon, '');
    final icon = _leadingIcon.firstMatch(l);
    var checked = false;
    if (icon != null) {
      checked = RegExp('[$_checkedClass]').hasMatch(icon[0]!);
      l = l.substring(icon.end);
    }
    l = l.replaceAll(_junkChars, '').replaceAll(RegExp(r'\s{2,}'), ' ').trim();
    result.add(_Line(l, indent, icon != null, checked));
  }
  return result;
}

/// Parties d'une ligne de détails, séparées par « · ».
List<String> _metaParts(String line) => line
    .split(RegExp(r'\s*[·•|]\s*'))
    .map((p) => p.trim())
    .where((p) => p.isNotEmpty)
    .toList();

bool _isMetaPart(String part, DateTime today) {
  final p = part.toLowerCase();
  if (_todoViewWords.contains(p)) return true;
  // « Toutes dimanche 6 décembre 2026 » : vue + date du jour.
  final firstWord = p.split(' ').first;
  if (_todoViewWords.contains(firstWord) && findDate(p, today) != null) {
    return true;
  }
  if (_isDatePart(p, today)) return true;
  if (RegExp(r'^\d+ (?:sur|of|/) ?\d+$').hasMatch(p)) return true;
  if (RegExp(
    r'^(?:échéance|due|rappel|remind|répéter|repeat|fichier|file|note|'
    r'en retard|overdue)\b',
  ).hasMatch(p)) {
    return true;
  }
  return false;
}

bool _isDatePart(String p, DateTime today) {
  final d = findDate(p, today);
  if (d == null) return false;
  final rest = (p.substring(0, d.start) + p.substring(d.end))
      .replaceAll(
        RegExp(
          r'\b(?:échéance|echeance|due|le|pour|en retard|overdue|à)\b|[:,.]',
        ),
        '',
      )
      .trim();
  return rest.isEmpty;
}

/// Date d'échéance tirée des parties d'une ligne de détails.
String? _dueFromParts(List<String> parts, DateTime today) {
  for (final p in parts) {
    final low = p.toLowerCase();
    if (_notDueWords.contains(low)) continue;
    if (RegExp(r'^(?:rappel|remind)').hasMatch(low)) continue;
    // Échéance passée affichée par To Do : « Hier », « Avant-hier ».
    final past = switch (low) {
      'hier' || 'yesterday' => 1,
      'avant-hier' => 2,
      _ => 0,
    };
    if (past > 0) {
      return toIsoDate(DateTime(today.year, today.month, today.day - past));
    }
    if (_isDatePart(low, today) ||
        low.startsWith('échéance') ||
        low.startsWith('due')) {
      final d = findDate(low, today);
      if (d != null) return toIsoDate(d.date);
    }
  }
  return null;
}

/// Reconnaît une copie de la fenêtre de Microsoft To Do (vue « Toutes »,
/// « Ma journée », « Planifié », une liste…) ou le texte d'une liste
/// imprimée en PDF depuis To Do, et la convertit. `null` si le texte n'en
/// est pas une.
///
/// - les noms de listes sont des titres de groupe (vue « Toutes ») ou
///   viennent de la ligne de détails (« Achats en ligne · mar. 15 déc. ») ;
/// - la ligne de détails donne l'échéance (« Aujourd'hui », « mar. 15
///   déc. »), pas « Ma journée » ;
/// - dans une liste imprimée, la première ligne est le nom de la liste ;
///   les lignes sans case sous une tâche sont sa note, les lignes à case en
///   retrait ses étapes ;
/// - « Terminées » commence les tâches terminées.
List<ImportCandidate>? parseTodoCopy(String text, DateTime today) {
  final lines = _readLines(text);

  // Lettre servant de case à cocher : une même lettre seule, ou suivie
  // d'un espace, au début d'au moins trois lignes.
  final counts = <String, int>{};
  for (final l in lines) {
    if (l.icon) continue;
    final m = RegExp(r'^([A-Za-z])(?:\s|$)').firstMatch(l.text);
    if (m != null) counts[m[1]!] = (counts[m[1]!] ?? 0) + 1;
  }
  final best = counts.entries
      .where((e) => e.value >= 3)
      .fold<MapEntry<String, int>?>(
        null,
        (a, e) => a == null || e.value > a.value ? e : a,
      );
  final iconBoxes = lines
      .where(
        (l) =>
            l.icon &&
            (l.text.isEmpty ||
                !_metaParts(l.text).every((p) => _isMetaPart(p, today))),
      )
      .length;
  final firstText = lines
      .firstWhere(
        (l) => l.text.isNotEmpty,
        orElse: () => _Line('', 0, false, false),
      )
      .text;
  final viewHeader = _viewHeader.hasMatch(firstText);
  final letterBox = best != null && (viewHeader || best.value >= 5)
      ? best.key
      : null;
  if (letterBox == null && iconBoxes < 2) return null;
  // Une liste ordinaire à cases (☐ …) sans autre signe de To Do est lue
  // par l'analyse générale.
  final privateIcons = RegExp('[\\ue000-\\uf8ff\\u25af]');
  if (letterBox == null &&
      !viewHeader &&
      !privateIcons.hasMatch(text) &&
      !lines.any((l) => _printNoise.hasMatch(l.text.toLowerCase()))) {
    return null;
  }
  final letterLine = letterBox == null
      ? null
      : RegExp('^$letterBox(?:\\s+(.*))?\$');

  final result = <ImportCandidate>[];
  String? group;
  String? groupDue;
  var done = false;
  ImportCandidate? last;
  var lastIndent = 0;
  var expectTitle = false;
  var expectTitleIndent = 0;
  var expectTitleChecked = false;
  // Liste imprimée (pas une vue) : la 1re ligne est le nom de la liste,
  // et les lignes ordinaires sous une tâche sont sa note.
  final singleList = !viewHeader;
  var sawFirst = false;
  // La ligne précédente était le titre d'une tâche (sa ligne de détails
  // suit).
  var prevWasTitle = false;

  void addTask(String title, int indent, bool checked) {
    final isStep =
        last != null && indent >= lastIndent + 2 && result.isNotEmpty;
    if (isStep) {
      last!.steps.add((title: title, done: checked));
      return;
    }
    // Titre repris tel quel : l'échéance et l'importance de To Do sont
    // dans la ligne de détails, pas dans le titre (« … le samedi matin »
    // n'est pas une échéance).
    final t = title.trim();
    final c = ImportCandidate(
      title: t.isEmpty ? t : t[0].toUpperCase() + t.substring(1),
      kind: ItemKind.task,
      listName: group,
      done: done || checked,
      dueDate: groupDue,
    );
    result.add(c);
    last = c;
    lastIndent = indent;
  }

  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final l = line.text;
    final low = l.toLowerCase();
    if (l.isEmpty && !line.icon) continue;
    if (_printNoise.hasMatch(low)) continue;
    final afterTitle = prevWasTitle;
    prevWasTitle = false;

    // Case à cocher (icône ou lettre).
    String? boxTitle;
    var boxed = false;
    if (line.icon) {
      final parts = _metaParts(l);
      final isMeta = l.isNotEmpty && parts.every((p) => _isMetaPart(p, today));
      if (!isMeta) {
        boxed = true;
        boxTitle = l;
      }
    }
    if (!boxed && letterLine != null) {
      final m = letterLine.firstMatch(l);
      if (m != null) {
        boxed = true;
        boxTitle = (m[1] ?? '').trim();
      }
    }
    if (boxed) {
      sawFirst = true;
      if (boxTitle!.isEmpty) {
        expectTitle = true;
        expectTitleIndent = line.indent;
        expectTitleChecked = line.checked;
        continue;
      }
      addTask(boxTitle, line.indent, line.checked);
      expectTitle = false;
      prevWasTitle = true;
      continue;
    }
    if (expectTitle) {
      addTask(l, expectTitleIndent, expectTitleChecked);
      expectTitle = false;
      prevWasTitle = true;
      continue;
    }

    if (_todoDoneHeader.hasMatch(l)) {
      done = true;
      last = null;
      sawFirst = true;
      continue;
    }

    // Échéance écrite en toutes lettres sous la tâche.
    final dueLine = _dueLine.firstMatch(l);
    if (dueLine != null && last != null) {
      final d = findDate(dueLine[1]!, today);
      if (d != null) {
        last!.dueDate = toIsoDate(d.date);
        continue;
      }
    }

    // Ligne de détails.
    final parts = _metaParts(l);
    final unknown = parts.where((p) => !_isMetaPart(p, today)).toList();
    final hasSeparator = parts.length > 1;
    if (unknown.isEmpty ||
        (hasSeparator && unknown.length == 1 && last != null)) {
      if (!sawFirst) {
        sawFirst = true;
        continue; // « Toutes dimanche 6 décembre 2026 ».
      }
      // Groupe de la vue « Planifié » (seul sur sa ligne, après une
      // ligne de détails ou au début).
      if (parts.length == 1 &&
          _plannedGroups.contains(low) &&
          (last == null || _nextIsBox(lines, i, letterLine, today))) {
        if (!afterTitle) {
          final d = findDate(low, today);
          groupDue = d == null ? null : toIsoDate(d.date);
          last = null;
          continue;
        }
      }
      if (last != null) {
        last!.dueDate ??= _dueFromParts(parts, today);
        if (unknown.length == 1 && group == null) {
          final name = unknown.single;
          if (!_todoDefaultLists.contains(name.toLowerCase()) &&
              name.length <= 60) {
            last!.listName = name;
          }
        }
        if (parts.any((p) => p.toLowerCase().startsWith('important'))) {
          last!.importance = Importance.high;
        }
      }
      continue;
    }
    if (_todoNoise.hasMatch(l)) continue;

    // Première ligne d'une liste imprimée ou copiée : son nom.
    if (!sawFirst) {
      sawFirst = true;
      group = _listName(l);
      continue;
    }

    // Ligne ordinaire : note de la tâche (liste imprimée), ou nom de
    // groupe (vue « Toutes »).
    if (singleList && last != null) {
      last!.body = last!.body.isEmpty ? l : '${last!.body}\n$l';
      continue;
    }
    if (last != null &&
        !_nextIsBox(lines, i, letterLine, today) &&
        _nextIsText(lines, i)) {
      last!.body = last!.body.isEmpty ? l : '${last!.body}\n$l';
      continue;
    }
    group = _listName(l);
    groupDue = null;
    done = false;
    last = null;
  }
  return result;
}

String? _listName(String l) {
  final name = l.length > 60 ? l.substring(0, 60).trimRight() : l;
  return _todoDefaultLists.contains(name.toLowerCase()) ? null : name;
}

bool _nextIsBox(List<_Line> lines, int i, RegExp? letterLine, DateTime today) {
  for (var j = i + 1; j < lines.length; j++) {
    final l = lines[j];
    if (l.text.isEmpty && !l.icon) continue;
    if (_printNoise.hasMatch(l.text.toLowerCase())) continue;
    if (l.icon) return true;
    return letterLine?.hasMatch(l.text) ?? false;
  }
  return false;
}

bool _nextIsText(List<_Line> lines, int i) {
  for (var j = i + 1; j < lines.length; j++) {
    if (lines[j].text.isEmpty && !lines[j].icon) continue;
    return !lines[j].icon;
  }
  return false;
}

/// Ce que dit une ligne de détails de To Do.
class TodoMeta {
  TodoMeta({this.due, this.list, this.important = false});

  /// Échéance (AAAA-MM-JJ).
  final String? due;

  /// Nom de liste écrit dans la ligne (« Achats en ligne · demain »).
  final String? list;

  final bool important;
}

/// Lit une ligne de détails de To Do (« Ma journée · mar. 15 déc. »,
/// « Achats en ligne · Demain · Important », ou une date seule), ou
/// `null` si la ligne n'en est pas une.
TodoMeta? readTodoMeta(String line, DateTime today) {
  final l = line.replaceAll(_junkChars, '').trim();
  if (l.isEmpty) return null;
  final parts = _metaParts(l);
  if (parts.isEmpty) return null;
  final unknown = parts.where((p) => !_isMetaPart(p, today)).toList();
  if (unknown.length > 1 || (unknown.length == 1 && parts.length < 2)) {
    return null;
  }
  final list = unknown.isEmpty ? null : unknown.single;
  if (list != null &&
      (list.length > 60 || _todoDefaultLists.contains(list.toLowerCase()))) {
    return TodoMeta(
      due: _dueFromParts(parts, today),
      important: parts.any((p) => p.toLowerCase().startsWith('important')),
    );
  }
  return TodoMeta(
    due: _dueFromParts(parts, today),
    list: list,
    important: parts.any((p) => p.toLowerCase().startsWith('important')),
  );
}
