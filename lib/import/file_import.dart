import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import '../l10n/tr.dart';
import '../model/models.dart';
import '../ui/format.dart' show toIsoDate;
import 'french_dates.dart';
import 'pdf_text.dart';
import 'text_import.dart';

/// Extensions de fichiers acceptées par l'écran « Importer ».
const importExtensions = [
  'pdf',
  'txt',
  'text',
  'md',
  'markdown',
  'csv',
  'tsv',
  'docx',
  'odt',
  'html',
  'htm',
  'ics',
];

/// Contenu lu dans un fichier : soit du texte à analyser, soit des
/// éléments déjà structurés (tableau, calendrier).
class ImportFileContent {
  ImportFileContent({required this.name, this.text, this.candidates});

  final String name;

  /// Texte à passer à l'analyse (PDF, texte, Word, page web).
  final String? text;

  /// Éléments lus directement (CSV, calendrier).
  final List<ImportCandidate>? candidates;
}

/// Erreur de lecture d'un fichier, avec un message pour l'utilisateur.
class ImportFileException implements Exception {
  ImportFileException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Lit un fichier à importer selon son extension.
Future<ImportFileContent> readImportFile(String path, DateTime today) async {
  final name = path.split(RegExp(r'[/\\]')).last;
  final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
  switch (ext) {
    case 'pdf':
      return ImportFileContent(name: name, text: await extractPdfText(path));
    case 'docx':
      return ImportFileContent(
        name: name,
        text: docxToText(await File(path).readAsBytes()),
      );
    case 'odt':
      return ImportFileContent(
        name: name,
        text: odtToText(await File(path).readAsBytes()),
      );
    case 'html':
    case 'htm':
      return ImportFileContent(
        name: name,
        text: htmlToText(decodeText(await File(path).readAsBytes())),
      );
    case 'csv':
    case 'tsv':
      return ImportFileContent(
        name: name,
        candidates: parseCsvTasks(
          decodeText(await File(path).readAsBytes()),
          today,
        ),
      );
    case 'ics':
      return ImportFileContent(
        name: name,
        candidates: parseIcs(decodeText(await File(path).readAsBytes()), today),
      );
    default:
      return ImportFileContent(
        name: name,
        text: decodeText(await File(path).readAsBytes()),
      );
  }
}

// ------------------------------------------------------------------ Texte

/// Décode un fichier texte : UTF-8 (avec ou sans BOM), UTF-16 (avec BOM),
/// sinon Windows-1252 / Latin-1 (anciens fichiers Windows).
String decodeText(Uint8List bytes) {
  if (bytes.length >= 2) {
    if (bytes[0] == 0xff && bytes[1] == 0xfe) {
      return _utf16(bytes.sublist(2), little: true);
    }
    if (bytes[0] == 0xfe && bytes[1] == 0xff) {
      return _utf16(bytes.sublist(2), little: false);
    }
  }
  var b = bytes;
  if (b.length >= 3 && b[0] == 0xef && b[1] == 0xbb && b[2] == 0xbf) {
    b = b.sublist(3);
  }
  try {
    return utf8.decode(b);
  } on FormatException {
    return _cp1252(b);
  }
}

String _utf16(Uint8List b, {required bool little}) {
  final units = <int>[];
  for (var i = 0; i + 1 < b.length; i += 2) {
    units.add(little ? b[i] | (b[i + 1] << 8) : (b[i] << 8) | b[i + 1]);
  }
  return String.fromCharCodes(units);
}

const _cp1252High = {
  0x80: 0x20ac, 0x82: 0x201a, 0x83: 0x0192, 0x84: 0x201e, 0x85: 0x2026, //
  0x86: 0x2020, 0x87: 0x2021, 0x88: 0x02c6, 0x89: 0x2030, 0x8a: 0x0160,
  0x8b: 0x2039, 0x8c: 0x0152, 0x8e: 0x017d, 0x91: 0x2018, 0x92: 0x2019,
  0x93: 0x201c, 0x94: 0x201d, 0x95: 0x2022, 0x96: 0x2013, 0x97: 0x2014,
  0x98: 0x02dc, 0x99: 0x2122, 0x9a: 0x0161, 0x9b: 0x203a, 0x9c: 0x0153,
  0x9e: 0x017e, 0x9f: 0x0178,
};

String _cp1252(Uint8List b) =>
    String.fromCharCodes(b.map((c) => _cp1252High[c] ?? c));

// ------------------------------------------------------------- Word (docx)

/// Texte d'un document Word : titres en « # », listes à puces ou
/// numérotées en « - » avec leur retrait, cases à cocher en « [ ] » /
/// « [x] », paragraphe barré = terminé.
String docxToText(Uint8List bytes) {
  final archive = _unzip(bytes);
  final file = archive.findFile('word/document.xml');
  if (file == null) {
    throw ImportFileException(tr('Document Word illisible.'));
  }
  final doc = XmlDocument.parse(utf8.decode(file.content));
  final out = StringBuffer();
  for (final p in doc.findAllElements('w:p')) {
    final props = p.getElement('w:pPr');
    final style =
        props?.getElement('w:pStyle')?.getAttribute('w:val')?.toLowerCase() ??
        '';
    final numPr = props?.getElement('w:numPr');
    final level =
        int.tryParse(
          numPr?.getElement('w:ilvl')?.getAttribute('w:val') ?? '',
        ) ??
        0;
    final text = StringBuffer();
    bool? checkbox;
    var allStrike = true;
    var anyText = false;
    for (final node in p.descendants.whereType<XmlElement>()) {
      switch (node.qualifiedName) {
        case 'w:t':
          text.write(node.innerText);
          if (node.innerText.trim().isNotEmpty) {
            anyText = true;
            final rPr = node.parentElement?.getElement('w:rPr');
            final strike = rPr?.getElement('w:strike');
            if (strike == null ||
                strike.getAttribute('w:val') == '0' ||
                strike.getAttribute('w:val') == 'false') {
              allStrike = false;
            }
          }
        case 'w:tab':
          text.write(' ');
        case 'w:br':
          text.write('\n');
        case 'w14:checked':
          checkbox = node.getAttribute('w14:val') == '1';
      }
    }
    var line = text.toString();
    // Cases dessinées par un caractère (☐ / ☒) dans un contrôle de case :
    // remplacées par la case reconnue.
    if (checkbox != null) {
      line = line.replaceFirst(RegExp(r'^\s*[☐☒☑✓✔]\s*'), '');
    }
    if (line.trim().isEmpty) {
      out.write('\n');
      continue;
    }
    final isHeading =
        style.startsWith('heading') ||
        style.startsWith('titre') ||
        style == 'title';
    final box = checkbox == null ? '' : (checkbox ? '[x] ' : '[ ] ');
    final done = anyText && allStrike && checkbox == null && numPr != null;
    if (isHeading) {
      out.write('# ${line.trim()}\n');
    } else if (numPr != null) {
      out.write('${'  ' * level}- ${done ? '[x] ' : box}${line.trim()}\n');
    } else if (box.isNotEmpty) {
      out.write('- $box${line.trim()}\n');
    } else {
      out.write('${line.trim()}\n');
    }
  }
  return out.toString().trim();
}

// ---------------------------------------------------- LibreOffice (odt)

/// Texte d'un document OpenDocument (LibreOffice) : titres, listes
/// imbriquées, paragraphes.
String odtToText(Uint8List bytes) {
  final archive = _unzip(bytes);
  final file = archive.findFile('content.xml');
  if (file == null) {
    throw ImportFileException(tr('Document OpenDocument illisible.'));
  }
  final doc = XmlDocument.parse(utf8.decode(file.content));
  final body = doc.findAllElements('office:text').firstOrNull;
  if (body == null) return '';
  final out = StringBuffer();

  String inline(XmlElement e) {
    final b = StringBuffer();
    for (final n in e.children) {
      if (n is XmlText) {
        b.write(n.value);
      } else if (n is XmlElement) {
        switch (n.qualifiedName) {
          case 'text:s':
            b.write(' ' * (int.tryParse(n.getAttribute('text:c') ?? '') ?? 1));
          case 'text:tab':
            b.write(' ');
          case 'text:line-break':
            b.write('\n');
          case 'office:annotation':
            break;
          default:
            b.write(inline(n));
        }
      }
    }
    return b.toString();
  }

  void walk(XmlElement e, int listLevel) {
    for (final n in e.children.whereType<XmlElement>()) {
      switch (n.qualifiedName) {
        case 'text:h':
          out.write('# ${inline(n).trim()}\n');
        case 'text:p':
          final t = inline(n).trim();
          if (listLevel > 0) {
            if (t.isNotEmpty) out.write('${'  ' * (listLevel - 1)}- $t\n');
          } else {
            out.write(t.isEmpty ? '\n' : '$t\n');
          }
        case 'text:list':
          walk(n, listLevel + 1);
        case 'text:list-item':
        case 'text:list-header':
        case 'text:section':
        case 'table:table':
        case 'table:table-row':
        case 'table:table-cell':
          walk(n, listLevel);
        default:
          break;
      }
    }
  }

  walk(body, 0);
  return out.toString().trim();
}

Archive _unzip(Uint8List bytes) {
  try {
    return ZipDecoder().decodeBytes(bytes);
  } catch (_) {
    throw ImportFileException(tr('Fichier illisible (archive abîmée).'));
  }
}

// ---------------------------------------------------------- Page web

/// Texte d'une page web enregistrée : titres en « # », éléments de liste
/// en « - » (avec leur retrait), cases à cocher, paragraphes. Les scripts
/// et styles sont retirés.
String htmlToText(String html) {
  var s = html.replaceAll(
    RegExp(
      r'<(script|style|head|noscript|svg)\b[^>]*>[\s\S]*?</\1\s*>',
      caseSensitive: false,
    ),
    '',
  );
  s = s.replaceAll(RegExp(r'<!--[\s\S]*?-->'), '');
  final out = StringBuffer();
  var listLevel = 0;
  var pendingBox = '';
  final tag = RegExp(r'<(/?)([a-zA-Z0-9]+)([^>]*)>');
  var pos = 0;
  void text(String t) {
    final decoded = _htmlEntities(t).replaceAll(RegExp(r'\s+'), ' ');
    if (decoded.trim().isEmpty) {
      if (decoded.isNotEmpty && !out.toString().endsWith('\n')) out.write(' ');
      return;
    }
    if (pendingBox.isNotEmpty) {
      out.write(pendingBox);
      pendingBox = '';
    }
    final current = out.toString();
    out.write(
      current.isEmpty || current.endsWith('\n') || current.endsWith(' ')
          ? decoded.trimLeft()
          : decoded,
    );
  }

  void newline() {
    final current = out.toString();
    if (current.isNotEmpty && !current.endsWith('\n')) out.write('\n');
  }

  for (final m in tag.allMatches(s)) {
    text(s.substring(pos, m.start));
    pos = m.end;
    final closing = m[1] == '/';
    final name = m[2]!.toLowerCase();
    final attrs = m[3] ?? '';
    switch (name) {
      case 'ul':
      case 'ol':
        newline();
        listLevel += closing ? -1 : 1;
        if (listLevel < 0) listLevel = 0;
      case 'li':
        newline();
        if (!closing) out.write('${'  ' * (listLevel - 1).clamp(0, 6)}- ');
      case 'h1':
      case 'h2':
      case 'h3':
      case 'h4':
      case 'h5':
      case 'h6':
        newline();
        if (!closing) {
          out.write('# ');
        } else {
          out.write('\n');
        }
      case 'p':
      case 'div':
      case 'tr':
      case 'section':
      case 'article':
      case 'header':
      case 'footer':
      case 'blockquote':
      case 'pre':
        newline();
        if (closing && (name == 'p' || name == 'section')) out.write('\n');
      case 'br':
        out.write('\n');
      case 'td':
      case 'th':
        if (!closing) out.write(' ');
      case 'input':
        if (RegExp(
          r'''type\s*=\s*["']?checkbox''',
          caseSensitive: false,
        ).hasMatch(attrs)) {
          pendingBox =
              RegExp(r'\bchecked\b', caseSensitive: false).hasMatch(attrs)
              ? '[x] '
              : '[ ] ';
        }
    }
  }
  text(s.substring(pos));
  return out
      .toString()
      .split('\n')
      .map((l) => l.trimRight())
      .join('\n')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .replaceAll(RegExp(r'^- \s*$', multiLine: true), '')
      .trim();
}

String _htmlEntities(String s) =>
    s.replaceAllMapped(RegExp(r'&(#x[0-9a-fA-F]+|#\d+|[a-zA-Z]+);'), (m) {
      final e = m[1]!;
      if (e.startsWith('#x')) {
        return String.fromCharCode(int.parse(e.substring(2), radix: 16));
      }
      if (e.startsWith('#')) {
        return String.fromCharCode(int.parse(e.substring(1)));
      }
      return _namedEntities[e] ?? m[0]!;
    });

const _namedEntities = {
  'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'", //
  'nbsp': ' ', 'eacute': 'é', 'egrave': 'è', 'ecirc': 'ê', 'agrave': 'à',
  'acirc': 'â', 'ccedil': 'ç', 'ocirc': 'ô', 'ucirc': 'û', 'ugrave': 'ù',
  'icirc': 'î', 'iuml': 'ï', 'euml': 'ë', 'Eacute': 'É', 'Agrave': 'À',
  'rsquo': '’', 'lsquo': '‘', 'laquo': '«', 'raquo': '»', 'hellip': '…',
  'ndash': '–', 'mdash': '—', 'oelig': 'œ', 'deg': '°', 'euro': '€',
};

// -------------------------------------------------------------- Tableau

/// Lit un tableau (CSV ou TSV) : une ligne par tâche. Les colonnes sont
/// reconnues par leur nom (français ou anglais : titre, note, échéance,
/// importance, liste, terminée, durée) ; sans en-tête reconnu, la 1re
/// colonne non vide est le titre.
///
/// Les exports de Todoist (TYPE, CONTENT, PRIORITY…) sont reconnus : une
/// ligne « section » devient le nom de liste des suivantes.
List<ImportCandidate> parseCsvTasks(String text, DateTime today) {
  final rows = parseCsv(text);
  if (rows.isEmpty) return [];
  final header = rows.first.map(_norm).toList();
  int? col(List<String> names) {
    for (final n in names) {
      final i = header.indexOf(n);
      if (i >= 0) return i;
    }
    for (var i = 0; i < header.length; i++) {
      if (names.any((n) => n.length > 3 && header[i].contains(n))) return i;
    }
    return null;
  }

  final title = col([
    'titre',
    'title',
    'tache',
    'task',
    'nom',
    'name',
    'content',
    'sujet',
    'subject',
    'objet',
    'intitule',
    'libelle',
    'description de la tache',
  ]);
  final notes = col([
    'note',
    'notes',
    'description',
    'body',
    'contenu',
    'details',
    'commentaire',
    'comment',
  ]);
  final due = col([
    'echeance',
    'date d echeance',
    'due',
    'due date',
    'date',
    'deadline',
    'pour le',
    'date limite',
  ]);
  final importance = col(['importance', 'priorite', 'priority', 'important']);
  final list = col([
    'liste',
    'list',
    'projet',
    'project',
    'dossier',
    'folder',
    'categorie',
    'category',
    'section',
  ]);
  final done = col([
    'terminee',
    'termine',
    'fait',
    'done',
    'completed',
    'statut',
    'status',
    'etat',
  ]);
  final duration = col(['duree', 'duration', 'estimation', 'estimate']);
  final type = col(['type']);
  final hasHeader = title != null;
  final body = hasHeader ? rows.skip(1) : rows;
  final result = <ImportCandidate>[];
  String? section;
  for (final r in body) {
    String? cell(int? i) =>
        i == null || i >= r.length || r[i].trim().isEmpty ? null : r[i].trim();
    final t = hasHeader
        ? cell(title)
        : r.firstWhere((c) => c.trim().isNotEmpty, orElse: () => '').trim();
    if (t == null || t.isEmpty) continue;
    final kind = cell(type)?.toLowerCase();
    if (kind == 'section') {
      section = t;
      continue;
    }
    if (kind == 'note' || kind == 'meta') continue;
    final c = parseTaskHints(t, today)..listName = cell(list) ?? section;
    final n = cell(notes);
    if (n != null) c.body = n;
    final d = cell(due);
    if (d != null) {
      final m = findDate(d, today) ?? _findIsoDateTime(d);
      if (m != null) c.dueDate = toIsoDate(m.date);
    }
    final imp = cell(importance)?.toLowerCase();
    if (imp != null) c.importance = _importanceFrom(imp, todoist: type != null);
    final dn = cell(done)?.toLowerCase();
    if (dn != null) {
      c.done = RegExp(
        r'^(?:oui|yes|vrai|true|x|1|fait|terminée?|done|completed?|complete)$',
      ).hasMatch(dn);
    }
    final du = cell(duration);
    if (du != null) {
      final minutes =
          parseTaskHints('x $du', today).estimateMinutes ?? int.tryParse(du);
      if (minutes != null && minutes > 0 && minutes <= 24 * 60) {
        c.estimateMinutes = minutes;
      }
    }
    result.add(c);
  }
  return result;
}

DateMatch? _findIsoDateTime(String s) {
  final m = RegExp(r'(\d{4})(\d{2})(\d{2})').firstMatch(s);
  if (m == null) return null;
  return DateMatch(
    DateTime(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!)),
    m.start,
    m.end,
  );
}

Importance _importanceFrom(String v, {bool todoist = false}) {
  if (RegExp(
    r'^(?:haute?|élevée?|elevee?|high|urgent|importante?|important|oui|yes|true|!!+|★|⭐|p1)$',
  ).hasMatch(v)) {
    return Importance.high;
  }
  if (RegExp(r'^(?:normale?|moyenne?|medium|normal|p2|p3)$').hasMatch(v)) {
    return Importance.normal;
  }
  if (RegExp(r'^(?:basse?|faible|low|p4)$').hasMatch(v)) return Importance.low;
  final n = int.tryParse(v);
  if (n != null) {
    // Todoist (export) : 4 = priorité 1 (la plus haute).
    if (todoist) {
      return n >= 4
          ? Importance.high
          : (n == 1 ? Importance.none : Importance.normal);
    }
    // Échelle de 1 (haute) à 9 (basse), comme les calendriers.
    if (n >= 1 && n <= 3) return Importance.high;
    if (n >= 4 && n <= 6) return Importance.normal;
    if (n >= 7 && n <= 9) return Importance.low;
  }
  return Importance.none;
}

String _norm(String s) => s
    .trim()
    .toLowerCase()
    .replaceAll(RegExp('[éèêë]'), 'e')
    .replaceAll(RegExp('[àâä]'), 'a')
    .replaceAll(RegExp('[îï]'), 'i')
    .replaceAll(RegExp('[ôö]'), 'o')
    .replaceAll(RegExp('[ùûü]'), 'u')
    .replaceAll('ç', 'c')
    .replaceAll(RegExp(r"[_'’\-]"), ' ')
    .replaceAll(RegExp(r'\s+'), ' ');

/// Lit un CSV (séparateur « ; », « , » ou tabulation, deviné sur la
/// 1re ligne ; champs entre guillemets).
List<List<String>> parseCsv(String text) {
  final t = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final first = t
      .split('\n')
      .firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
  final sep = [
    '\t',
    ';',
    ',',
  ].reduce((a, b) => first.split(b).length >= first.split(a).length ? b : a);
  final rows = <List<String>>[];
  var row = <String>[];
  final field = StringBuffer();
  var quoted = false;
  for (var i = 0; i < t.length; i++) {
    final ch = t[i];
    if (quoted) {
      if (ch == '"') {
        if (i + 1 < t.length && t[i + 1] == '"') {
          field.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        field.write(ch);
      }
    } else if (ch == '"' && field.isEmpty) {
      quoted = true;
    } else if (ch == sep) {
      row.add(field.toString());
      field.clear();
    } else if (ch == '\n') {
      row.add(field.toString());
      field.clear();
      if (row.any((c) => c.trim().isNotEmpty)) rows.add(row);
      row = <String>[];
    } else {
      field.write(ch);
    }
  }
  row.add(field.toString());
  if (row.any((c) => c.trim().isNotEmpty)) rows.add(row);
  return rows;
}

// ----------------------------------------------------------- Calendrier

/// Lit un calendrier (.ics) : chaque tâche (VTODO) devient une tâche avec
/// son échéance, sa priorité, sa description et son état ; chaque
/// événement (VEVENT) devient une tâche à la date de l'événement, cochée
/// pour l'import seulement s'il n'est pas passé.
List<ImportCandidate> parseIcs(String text, DateTime today) {
  // Lignes repliées : une ligne qui commence par un espace continue la
  // précédente.
  final lines = text
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAll(RegExp(r'\n[ \t]'), '')
      .split('\n');
  final result = <ImportCandidate>[];
  Map<String, String>? cur;
  String? kind;
  final day = DateTime(today.year, today.month, today.day);
  for (final l in lines) {
    if (l == 'BEGIN:VTODO' || l == 'BEGIN:VEVENT') {
      cur = {};
      kind = l.substring(6);
      continue;
    }
    if (l == 'END:VTODO' || l == 'END:VEVENT') {
      final c = cur;
      cur = null;
      if (c == null) continue;
      final summary = _icsText(c['SUMMARY'] ?? '').trim();
      if (summary.isEmpty) continue;
      final cand = parseTaskHints(summary, today);
      final desc = _icsText(c['DESCRIPTION'] ?? '').trim();
      if (desc.isNotEmpty) cand.body = desc;
      final date = _icsDate(
        c[kind == 'VTODO' ? 'DUE' : 'DTSTART'] ??
            (kind == 'VTODO' ? c['DTSTART'] : null),
      );
      if (date != null) cand.dueDate = toIsoDate(date);
      final prio = int.tryParse(c['PRIORITY'] ?? '');
      if (prio != null && prio > 0) {
        cand.importance = _importanceFrom('$prio');
      }
      final cat = _icsText(c['CATEGORIES'] ?? '').split(',').first.trim();
      if (cat.isNotEmpty) cand.listName = cat;
      if ((c['STATUS'] ?? '').toUpperCase() == 'COMPLETED' ||
          c.containsKey('COMPLETED')) {
        cand.done = true;
      }
      if (kind == 'VEVENT' && date != null && date.isBefore(day)) {
        cand.include = false;
      }
      result.add(cand);
      continue;
    }
    if (cur == null) continue;
    final colon = l.indexOf(':');
    if (colon <= 0) continue;
    final key = l.substring(0, colon).split(';').first.toUpperCase();
    cur.putIfAbsent(key, () => l.substring(colon + 1));
  }
  return result;
}

String _icsText(String s) => s
    .replaceAll(r'\n', '\n')
    .replaceAll(r'\N', '\n')
    .replaceAll(r'\,', ',')
    .replaceAll(r'\;', ';')
    .replaceAll(r'\\', r'\');

DateTime? _icsDate(String? v) {
  if (v == null) return null;
  final m = RegExp(r'(\d{4})(\d{2})(\d{2})').firstMatch(v);
  if (m == null) return null;
  return DateTime(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
}
