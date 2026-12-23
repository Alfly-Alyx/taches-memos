import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../l10n/tr.dart';
import '../model/models.dart';
import '../services/vikunja_service.dart' show htmlToPlain;
import '../ui/format.dart' show toIsoDate;
import 'file_import.dart' show ImportFileException;
import 'french_dates.dart';
import 'text_import.dart';

/// Fichiers d'export d'autres logiciels de tâches : Todoist, TickTick et
/// Asana (CSV), Google Tasks, Trello et Tasks.org (JSON), Vikunja (ZIP).
///
/// Les titres sont repris tels quels : ces fichiers ont déjà une colonne
/// pour chaque information.

/// Tâche lue, avant le rattachement des sous-tâches.
class _Row {
  _Row(this.task, {this.id, this.parent});

  final ImportCandidate task;
  final Object? id;
  final Object? parent;
}

/// Range les sous-tâches en étapes de leur tâche. Une sous-tâche qui a sa
/// propre note ou sa propre échéance reste une tâche : une étape n'a qu'un
/// titre.
List<ImportCandidate> _attach(List<_Row> rows) {
  final byId = {
    for (final r in rows)
      if (r.id != null) r.id!: r,
  };
  _Row rootOf(_Row r) {
    var top = r;
    final seen = {r};
    while (true) {
      final next = byId[top.parent];
      if (next == null || !seen.add(next)) return top;
      top = next;
    }
  }

  final result = <ImportCandidate>[];
  for (final r in rows) {
    final root = rootOf(r);
    final t = r.task;
    if (identical(root, r) || t.body.isNotEmpty || t.dueDate != null) {
      result.add(t);
    } else {
      root.task.steps.add((title: t.title, done: t.done));
    }
  }
  return result;
}

String? _day(DateTime? d) => d == null ? null : toIsoDate(d.toLocal());

// --------------------------------------------------------------------- CSV

/// Lit l'export CSV d'un logiciel connu ; `null` s'il n'est pas reconnu.
/// [rows] : lignes du fichier.
List<ImportCandidate>? parseKnownCsv(List<List<String>> rows, DateTime today) {
  // TickTick met plusieurs lignes d'explication avant les colonnes.
  for (var i = 0; i < rows.length && i < 12; i++) {
    final header = {
      for (final (n, c) in rows[i].indexed) c.trim().toLowerCase(): n,
    };
    final body = rows.sublist(i + 1);
    if (header.keys.toSet().containsAll({'list name', 'title', 'taskid'})) {
      return _ticktick(header, body);
    }
    if (header.keys.toSet().containsAll({'type', 'content', 'indent'})) {
      return _todoist(header, body, today);
    }
    if (header.keys.toSet().containsAll({'task id', 'completed at', 'name'})) {
      return _asana(header, body);
    }
  }
  return null;
}

typedef _Cell = String Function(String column);

_Cell _cells(Map<String, int> header, List<String> row) => (name) {
  final i = header[name];
  return i == null || i >= row.length ? '' : row[i].trim();
};

/// TickTick : une ligne par tâche, sous-tâches reliées par `parentId`,
/// listes à cocher dans le contenu (▫ à faire, ▪ fait).
List<ImportCandidate> _ticktick(Map<String, int> h, List<List<String>> rows) {
  final out = <_Row>[];
  for (final row in rows) {
    final cell = _cells(h, row);
    final title = cell('title');
    if (title.isEmpty) continue;
    final note = cell('kind').toUpperCase() == 'NOTE';
    final steps = <({String title, bool done})>[];
    final body = <String>[];
    for (final l in cell('content').split('\n')) {
      final m = RegExp(r'^\s*([▫▪])\s*(.+)$').firstMatch(l);
      if (m == null || note) {
        body.add(l.trimRight());
      } else {
        steps.add((title: m[2]!.trim(), done: m[1] == '▪'));
      }
    }
    // « 2027-01-12T23:00:00+0000 » : jour vu dans le fuseau de l'appareil.
    final due = DateTime.tryParse(
      cell('due date').isEmpty ? cell('start date') : cell('due date'),
    );
    out.add(
      _Row(
        ImportCandidate(
          title: title,
          kind: note ? ItemKind.memo : ItemKind.task,
          body: body.join('\n').trim(),
          done: const {'1', '2'}.contains(cell('status')),
          dueDate: _day(due),
          importance: switch (cell('priority')) {
            '5' => Importance.high,
            '3' => Importance.normal,
            '1' => Importance.low,
            _ => Importance.none,
          },
          listName: _orNull(cell('list name')),
          steps: steps,
        ),
        id: _orNull(cell('taskid')),
        parent: _orNull(cell('parentid')),
      ),
    );
  }
  return _attach(out);
}

/// Todoist : un projet par fichier. La priorité 1 est la plus haute ;
/// « INDENT » donne le niveau de la sous-tâche ; une ligne « note » est un
/// commentaire de la tâche qui précède.
List<ImportCandidate> _todoist(
  Map<String, int> h,
  List<List<String>> rows,
  DateTime today,
) {
  final out = <_Row>[];
  final parents = <int, int>{};
  String? section;
  for (final row in rows) {
    final cell = _cells(h, row);
    final content = cell('content');
    if (content.isEmpty) continue;
    switch (cell('type').toLowerCase()) {
      case 'section':
        section = content;
        parents.clear();
        continue;
      case 'note':
        if (out.isNotEmpty) {
          final t = out.last.task;
          t.body = [if (t.body.isNotEmpty) t.body, content].join('\n');
        }
        continue;
      case 'task':
        break;
      default:
        continue;
    }
    final level = int.tryParse(cell('indent')) ?? 1;
    final date = cell('date').isEmpty ? null : findDate(cell('date'), today);
    final minutes = int.tryParse(cell('duration'));
    parents
      ..removeWhere((l, _) => l >= level)
      ..[level] = out.length;
    out.add(
      _Row(
        ImportCandidate(
          title: content,
          kind: ItemKind.task,
          body: cell('description'),
          dueDate: date == null ? null : toIsoDate(date.date),
          importance: switch (cell('priority')) {
            '1' => Importance.high,
            '2' => Importance.normal,
            '3' => Importance.low,
            _ => Importance.none,
          },
          estimateMinutes: minutes != null && minutes > 0 && minutes <= 1440
              ? minutes
              : null,
          listName: section,
        ),
        id: out.length,
        parent: parents[level - 1],
      ),
    );
  }
  return _attach(out);
}

/// Asana : la tâche parente n'est donnée que par son nom.
List<ImportCandidate> _asana(Map<String, int> h, List<List<String>> rows) {
  final ids = <String, String>{};
  for (final row in rows) {
    final cell = _cells(h, row);
    if (cell('parent task').isEmpty) {
      ids.putIfAbsent(cell('name'), () => cell('task id'));
    }
  }
  return _attach([
    for (final row in rows)
      if (_cells(h, row) case final cell when cell('name').isNotEmpty)
        _Row(
          ImportCandidate(
            title: cell('name'),
            kind: ItemKind.task,
            body: cell('notes'),
            done: cell('completed at').isNotEmpty,
            dueDate: _asanaDay(cell('due date')),
            listName: _orNull(cell('projects').split(',').first.trim()),
          ),
          id: cell('task id'),
          parent: ids[cell('parent task')],
        ),
  ]);
}

/// Date seule : pas de fuseau à appliquer.
String? _asanaDay(String v) {
  final iso = RegExp(r'^\d{4}-\d{2}-\d{2}').stringMatch(v);
  if (iso != null) return iso;
  // Format américain des exports d'Asana : mois/jour/année.
  final m = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})').firstMatch(v);
  if (m == null) return null;
  return toIsoDate(
    DateTime(int.parse(m[3]!), int.parse(m[1]!), int.parse(m[2]!)),
  );
}

String? _orNull(String v) => v.isEmpty ? null : v;

// -------------------------------------------------------------------- JSON

/// Lit l'export JSON de Google Tasks (Google Takeout), Trello, Tasks.org ou
/// Vikunja.
List<ImportCandidate> parseAppJson(String text) {
  final Object? j;
  try {
    j = jsonDecode(text);
  } on FormatException {
    throw ImportFileException(tr('Fichier JSON illisible.'));
  }
  try {
    if (j is Map<String, dynamic>) {
      if (j['kind'] == 'tasks#taskLists') return _googleTasks(j);
      if (j['cards'] is List && j['lists'] is List) return _trello(j);
      if (j['data'] case {'tasks': final List<dynamic> _}) {
        return _tasksOrg(j['data'] as Map<String, dynamic>);
      }
    }
    if (j is List && j.every((p) => p is Map && p.containsKey('title'))) {
      return _vikunja(j);
    }
  } on TypeError {
    throw ImportFileException(tr('Fichier JSON illisible.'));
  }
  throw ImportFileException(
    tr(
      'Ce fichier JSON n\'est pas un export reconnu (Google Tasks, Trello, Tasks.org ou Vikunja).',
    ),
  );
}

/// Lit l'archive d'un export : Vikunja (`data.json`) ou Google Takeout
/// (`Tasks.json`).
List<ImportCandidate> parseAppZip(Uint8List bytes) {
  final Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(bytes);
  } catch (_) {
    throw ImportFileException(tr('Fichier illisible (archive abîmée).'));
  }
  for (final f in archive.files) {
    final name = f.name.split('/').last.toLowerCase();
    if (f.isFile && const {'data.json', 'tasks.json'}.contains(name)) {
      return parseAppJson(utf8.decode(f.content));
    }
  }
  throw ImportFileException(
    tr(
      'Cette archive ne contient pas d\'export de tâches reconnu (Vikunja ou Google Tasks).',
    ),
  );
}

List<Map<String, dynamic>> _maps(Object? v) =>
    v == null ? const [] : (v as List).cast<Map<String, dynamic>>();

String _text(Object? v) => (v as String? ?? '').trim();

List<ImportCandidate> _googleTasks(Map<String, dynamic> j) {
  final rows = <_Row>[];
  for (final l in _maps(j['items'])) {
    for (final t in _maps(l['items'])) {
      final title = _text(t['title']);
      if (title.isEmpty || t['deleted'] == true) continue;
      final due = t['due'] as String?;
      rows.add(
        _Row(
          ImportCandidate(
            title: title,
            kind: ItemKind.task,
            body: _text(t['notes']),
            done: t['status'] == 'completed',
            // Google ne garde que le jour, écrit à minuit UTC.
            dueDate: due == null || due.length < 10
                ? null
                : due.substring(0, 10),
            listName: _orNull(_text(l['title'])),
          ),
          id: t['id'],
          parent: t['parent'],
        ),
      );
    }
  }
  return _attach(rows);
}

/// Trello : une carte = une tâche, les listes de contrôle = ses étapes. Le
/// tableau devient la liste ; la colonne est ajoutée à la note.
List<ImportCandidate> _trello(Map<String, dynamic> j) {
  final columns = {
    for (final l in _maps(j['lists'])) l['id']: _text(l['name']),
  };
  final closed = {
    for (final l in _maps(j['lists']))
      if (l['closed'] == true) l['id'],
  };
  final checks = <Object?, List<Map<String, dynamic>>>{};
  for (final c in _maps(j['checklists'])) {
    final items = _maps(c['checkItems']).toList()
      ..sort(
        (a, b) => (a['pos'] as num? ?? 0).compareTo(b['pos'] as num? ?? 0),
      );
    (checks[c['idCard']] ??= []).addAll(items);
  }
  return [
    for (final c in _maps(j['cards']))
      // Une carte archivée n'est plus affichée dans Trello.
      if (c['closed'] != true &&
          !closed.contains(c['idList']) &&
          _text(c['name']).isNotEmpty)
        ImportCandidate(
          title: _text(c['name']),
          kind: ItemKind.task,
          body: [
            _text(c['desc']),
            if (columns[c['idList']] case final String col when col.isNotEmpty)
              tr('Colonne Trello : {name}', {'name': col}),
          ].where((s) => s.isNotEmpty).join('\n\n'),
          done: c['dueComplete'] == true,
          dueDate: _day(DateTime.tryParse(c['due'] as String? ?? '')),
          listName: _orNull(_text(j['name'])),
          steps: [
            for (final i in checks[c['id']] ?? const <Map<String, dynamic>>[])
              if (_text(i['name']).isNotEmpty)
                (title: _text(i['name']), done: i['state'] == 'complete'),
          ],
        ),
  ];
}

List<ImportCandidate> _tasksOrg(Map<String, dynamic> data) {
  final lists = {
    for (final c in _maps(data['caldavCalendars'])) c['uuid']: _text(c['name']),
  };
  final rows = <_Row>[];
  for (final w in _maps(data['tasks'])) {
    final t = w['task'] as Map<String, dynamic>;
    final title = _text(t['title']);
    if (title.isEmpty || (t['deletionDate'] as num? ?? 0) > 0) continue;
    final remote = _maps(w['caldavTasks']).firstOrNull;
    final due = (t['dueDate'] as num? ?? 0).toInt();
    rows.add(
      _Row(
        ImportCandidate(
          title: title,
          kind: ItemKind.task,
          body: _text(t['notes']),
          done: (t['completionDate'] as num? ?? 0) > 0,
          dueDate: due <= 0
              ? null
              : toIsoDate(DateTime.fromMillisecondsSinceEpoch(due)),
          importance: switch (t['priority']) {
            0 => Importance.high,
            1 => Importance.normal,
            2 => Importance.low,
            _ => Importance.none,
          },
          listName: _orNull(lists[remote?['calendar']] ?? ''),
        ),
        id: remote?['remoteId'] ?? t['remoteId'],
        parent: remote?['remoteParent'],
      ),
    );
  }
  return _attach(rows);
}

List<ImportCandidate> _vikunja(List<dynamic> projects) {
  final rows = <_Row>[];
  for (final p in projects.cast<Map<String, dynamic>>()) {
    for (final t in _maps(p['tasks'])) {
      final title = _text(t['title']);
      if (title.isEmpty) continue;
      final due = DateTime.tryParse(t['due_date'] as String? ?? '');
      final related = t['related_tasks'];
      final parent = related is Map
          ? _maps(related['parenttask']).firstOrNull
          : null;
      rows.add(
        _Row(
          ImportCandidate(
            title: title,
            kind: ItemKind.task,
            body: htmlToPlain(_text(t['description'])),
            done: t['done'] == true,
            // « 0001-01-01 » : pas de date.
            dueDate: due == null || due.year < 1900 ? null : _day(due),
            importance: switch ((t['priority'] as num? ?? 0).toInt()) {
              <= 0 => Importance.none,
              1 => Importance.low,
              2 => Importance.normal,
              _ => Importance.high,
            },
            listName: _orNull(_text(p['title'])),
          ),
          id: t['id'],
          parent: parent?['id'],
        ),
      );
    }
  }
  return _attach(rows);
}
