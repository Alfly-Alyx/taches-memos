import 'dart:convert';
import 'dart:io';

import 'package:taches_memos/l10n/tr.dart';

import '../model/models.dart';
import '../storage/storage_backend.dart';
import 'service_http.dart';
import 'task_service.dart';

/// Vikunja, par son API v1 et un jeton (Paramètres › Jetons d'API).
///
/// Un projet = une liste, une sous-tâche = une étape. Une mise à jour
/// remplace la tâche entière : elle est relue juste avant, pour garder ce
/// que l'appli ne connaît pas (étiquettes, rappels, récurrence…).
class VikunjaService extends TaskService {
  VikunjaService({
    required String serverUrl,
    required String token,
    this.preferredList,
    String? trustedCertificate,
    HttpClient? client,
  }) : _base = _api(serverUrl),
       _http = ServiceHttp(
         'Vikunja',
         'Bearer ${token.trim()}',
         trustedCertificate: trustedCertificate,
         client: client,
       );

  static Uri _api(String serverUrl) {
    final u = parseServerUrl(serverUrl);
    return u.path.contains('/api/v1') ? u : u.resolve('api/v1/');
  }

  final Uri _base;
  final String? preferredList;
  final ServiceHttp _http;

  final _projects = <String, String>{};
  String? _default;

  @override
  String? get cache => null;

  @override
  set cache(String? value) {}

  Future<List<Map<String, dynamic>>> _pages(String path, String what) async {
    final out = <Map<String, dynamic>>[];
    for (var page = 1; page <= 500; page++) {
      final r = await _http.send(
        'GET',
        _base.resolve('$path?page=$page&per_page=50'),
      );
      if (r.status == 404 && path == 'tasks') {
        // Adresse des versions antérieures à la 1.0.
        return _pages('tasks/all', what);
      }
      _http.check(r, what);
      final list = (r.json as List? ?? const []).cast<Map<String, dynamic>>();
      out.addAll(list);
      final total = int.tryParse(
        r.headers.value('x-pagination-total-pages') ?? '',
      );
      if (list.isEmpty || total == null || page >= total) break;
    }
    return out;
  }

  Future<void> _readProjects() async {
    final all = await _pages('projects', tr('listes'));
    _projects.clear();
    for (final p in all) {
      // Identifiants négatifs : favoris et filtres enregistrés.
      final id = (p['id'] as num).toInt();
      if (id <= 0 || p['is_archived'] == true) continue;
      _projects['$id'] = p['title'] as String? ?? '';
    }
    if (_projects.isEmpty) {
      throw StorageException(
        tr('Aucun projet Vikunja accessible avec ce jeton.'),
      );
    }
    final keys = _projects.keys.toList()
      ..sort((a, b) => int.parse(a).compareTo(int.parse(b)));
    _default = _projects.containsKey(preferredList)
        ? preferredList
        : _default != null && _projects.containsKey(_default)
        ? _default
        : keys.first;
  }

  @override
  Future<String> identify() async {
    // Le jeton n'a pas toujours le droit de lire le profil : le plus ancien
    // projet accessible identifie alors le compte.
    final r = await _http.send('GET', _base.resolve('user'));
    String? user;
    if (r.ok) {
      final j = r.json! as Map<String, dynamic>;
      user = 'u${j['id']}';
      final d = (j['settings'] as Map?)?['default_project_id'] as num?;
      if (d != null && d > 0) _default = '${d.toInt()}';
    }
    await _readProjects();
    user ??= 'p${(_projects.keys.map(int.parse).toList()..sort()).first}';
    return '${_base.replace(userInfo: '')}|$user';
  }

  @override
  Future<List<RemoteList>> lists() async => [
    for (final e in _projects.entries) RemoteList(id: e.key, name: e.value),
  ];

  @override
  Future<RemoteSnapshot> pull() async {
    await _readProjects();
    final raw = await _pages('tasks', tr('tâches'));
    final nodes = [
      for (final t in raw)
        if (_projects.containsKey('${t['project_id']}')) _node(t),
    ];
    return RemoteSnapshot(
      tasks: assembleTasks(nodes),
      lists: await lists(),
      defaultList: _default!,
    );
  }

  static TaskNode _node(Map<String, dynamic> t) {
    final up = (t['related_tasks'] as Map?)?['parenttask'] as List?;
    return TaskNode(
      id: '${t['id']}',
      parent: up == null || up.isEmpty ? null : '${(up.first as Map)['id']}',
      updatedAt: DateTime.tryParse('${t['updated']}')?.toLocal(),
      data: TaskData(
        title: (t['title'] as String? ?? '').trim(),
        body: htmlToPlain(t['description'] as String? ?? ''),
        done: t['done'] == true,
        due: _day(t['due_date'] as String?),
        importance: switch ((t['priority'] as num? ?? 0).toInt()) {
          <= 0 => Importance.none,
          1 => Importance.low,
          2 => Importance.normal,
          _ => Importance.high,
        },
        list: '${t['project_id']}',
      ),
    );
  }

  static DateTime? _date(String? s) {
    final d = s == null ? null : DateTime.tryParse(s);
    // Vikunja écrit « 0001-01-01 » pour une date absente.
    return d == null || d.year <= 1 ? null : d.toLocal();
  }

  static String? _day(String? s) {
    final d = _date(s);
    return d == null ? null : isoDay(d);
  }

  /// Échéance au jour [day] : l'heure de [old] est gardée, midi sinon
  /// (Vikunja demande une heure ; midi reste le même jour ailleurs).
  static String? _due(String? day, String? old) {
    if (day == null) return null;
    final d = DateTime.parse(day);
    final o = _date(old);
    return DateTime(
      d.year,
      d.month,
      d.day,
      o?.hour ?? 12,
      o?.minute ?? 0,
    ).toUtc().toIso8601String();
  }

  static int _priority(Importance i) => i.value;

  Future<Map<String, dynamic>?> _get(String id) async {
    final r = await _http.send('GET', _base.resolve('tasks/$id'));
    if (r.status == 404) return null;
    _http.check(r, tr('tâches'));
    return r.json! as Map<String, dynamic>;
  }

  @override
  Future<Absence> checkAbsent(String remoteId) async {
    final t = await _get(remoteId);
    if (t == null) return const Absence.deleted();
    if (!_projects.containsKey('${t['project_id']}')) {
      return const Absence.unknown();
    }
    final n = _node(t);
    return n.parent != null
        ? const Absence.deleted()
        : Absence.found(
            RemoteTask(id: n.id, data: n.data, updatedAt: n.updatedAt),
          );
  }

  Future<Map<String, dynamic>> _add(
    String project,
    Map<String, Object?> t,
  ) async {
    final r = await _http.send(
      'PUT',
      _base.resolve('projects/$project/tasks'),
      json: t,
    );
    _http.check(r, '${t['title']}');
    return r.json! as Map<String, dynamic>;
  }

  /// Relit la tâche, applique [change] et la renvoie entière.
  Future<Map<String, dynamic>?> _edit(
    String id,
    void Function(Map<String, dynamic>) change,
  ) async {
    final t = await _get(id);
    if (t == null) return null;
    change(t);
    final r = await _http.send('POST', _base.resolve('tasks/$id'), json: t);
    _http.check(r, '${t['title']}');
    return r.json! as Map<String, dynamic>;
  }

  Future<StepData> _createStep(
    String project,
    String parent,
    StepData s,
  ) async {
    final t = await _add(project, {'title': s.title, 'done': s.done});
    final id = '${t['id']}';
    final r = await _http.send(
      'PUT',
      _base.resolve('tasks/$parent/relations'),
      json: {'other_task_id': t['id'], 'relation_kind': 'subtask'},
    );
    if (!r.ok) await delete(id);
    _http.check(r, s.title);
    if (s.done && t['done'] != true) {
      await _edit(id, (t) => t['done'] = true);
    }
    return s.copyWith(remote: id);
  }

  @override
  Future<RemoteTask> create(String localId, TaskData data) async {
    final project = data.list ?? _default!;
    final t = await _add(project, {
      'title': data.title,
      if (data.body.isNotEmpty) 'description': plainToHtml(data.body),
      'priority': _priority(data.importance),
      'due_date': ?_due(data.due, null),
    });
    final id = '${t['id']}';
    final steps = [
      for (final s in data.steps) await _createStep(project, id, s),
    ];
    if (data.done) await _edit(id, (t) => t['done'] = true);
    return RemoteTask(
      id: id,
      updatedAt: DateTime.now(),
      data: data.copyWith(list: project, steps: steps),
    );
  }

  @override
  Future<RemoteTask> update(
    String remoteId,
    TaskData before,
    TaskData after,
  ) async {
    Map<String, dynamic>? written;
    if (before.title != after.title ||
        before.body != after.body ||
        before.due != after.due ||
        before.importance != after.importance ||
        before.list != after.list ||
        before.done != after.done) {
      written = await _edit(remoteId, (t) {
        if (before.title != after.title) t['title'] = after.title;
        if (before.body != after.body) {
          t['description'] = plainToHtml(after.body);
        }
        if (before.importance != after.importance) {
          t['priority'] = _priority(after.importance);
        }
        if (before.due != after.due) {
          t['due_date'] = _due(after.due, t['due_date'] as String?);
        }
        if (before.list != after.list && after.list != null) {
          t['project_id'] = int.parse(after.list!);
        }
        t['done'] = after.done;
      });
    }
    final project = after.list ?? before.list ?? _default!;
    final old = {for (final s in before.steps) s.remote: s};
    final steps = <StepData>[];
    for (final s in after.steps) {
      final was = old.remove(s.remote);
      if (s.remote == null || was == null) {
        steps.add(await _createStep(project, remoteId, s));
        continue;
      }
      if (was.title != s.title || was.done != s.done) {
        await _edit(s.remote!, (t) {
          t['title'] = s.title;
          t['done'] = s.done;
        });
      }
      steps.add(s);
    }
    for (final id in old.keys.whereType<String>()) {
      await delete(id);
    }
    return RemoteTask(
      id: remoteId,
      updatedAt: DateTime.now(),
      // Une tâche récurrente terminée revient à faire, avec sa prochaine
      // date.
      data: (written == null ? after : _node(written).data).copyWith(
        steps: steps,
      ),
    );
  }

  @override
  Future<void> delete(String remoteId) async {
    // Les sous-tâches de la tâche sont supprimées avec elle.
    final t = await _get(remoteId);
    if (t == null) return;
    for (final s
        in (t['related_tasks'] as Map?)?['subtask'] as List? ?? const []) {
      await delete('${(s as Map)['id']}');
    }
    final r = await _http.send('DELETE', _base.resolve('tasks/$remoteId'));
    _http.check(r, tr('suppression'), ok: [404]);
  }

  @override
  Future<RemoteList?> createList(String name) async {
    final r = await _http.send(
      'PUT',
      _base.resolve('projects'),
      json: {'title': name},
    );
    // Jeton sans le droit de créer un projet.
    if (r.status == 401 || r.status == 403) return null;
    _http.check(r, name);
    final id = '${(r.json! as Map)['id']}';
    _projects[id] = name;
    return RemoteList(id: id, name: name);
  }

  @override
  Future<void> renameList(String id, String name) async {
    final get = await _http.send('GET', _base.resolve('projects/$id'));
    _http.check(get, name);
    final p = (get.json! as Map<String, dynamic>)..['title'] = name;
    final r = await _http.send('POST', _base.resolve('projects/$id'), json: p);
    _http.check(r, name);
    _projects[id] = name;
  }

  @override
  void close() => _http.close();
}

/// Texte simple d'une note en HTML (Vikunja, Microsoft To Do).
String htmlToPlain(String html) {
  if (!html.contains(RegExp(r'<[a-zA-Z/!]|&[a-zA-Z#]'))) return html.trim();
  return html
      .replaceAll(
        RegExp(r'\s*\n\s*'),
        html.contains(RegExp(r'<(p|br|div)\b')) ? '' : '\n',
      )
      .replaceAll(
        RegExp(r'<li[^>]*>(\s*<p[^>]*>)?', caseSensitive: false),
        '- ',
      )
      .replaceAll(
        RegExp(r'<br\s*/?>|</(p|div|li|h[1-6]|tr)>', caseSensitive: false),
        '\n',
      )
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll(RegExp('&#0?39;|&apos;'), "'")
      .replaceAll('&amp;', '&')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();
}

String plainToHtml(String text) => text.isEmpty
    ? ''
    : text
          .split('\n')
          .map(
            (l) =>
                '<p>${const HtmlEscape(HtmlEscapeMode.element).convert(l)}</p>',
          )
          .join();
