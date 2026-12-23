import 'dart:convert';
import 'dart:io';

import 'package:taches_memos/l10n/tr.dart';
import 'package:uuid/uuid.dart';

import '../model/models.dart';
import '../storage/storage_backend.dart';
import 'service_http.dart';
import 'task_service.dart';

/// Todoist, par son API v1 et un jeton personnel (Paramètres › Intégrations
/// › Développeur) : aucune application à enregistrer.
///
/// Lecture par `sync` : seulement ce qui a changé depuis la dernière fois.
/// Un projet = une liste, une sous-tâche = une étape.
class TodoistService extends TaskService {
  TodoistService(String token, {Uri? apiBase, HttpClient? client})
    : _base = apiBase ?? Uri.parse('https://api.todoist.com/api/v1/'),
      _http = ServiceHttp('Todoist', 'Bearer ${token.trim()}', client: client);

  final Uri _base;
  final ServiceHttp _http;
  static const _uuid = Uuid();

  String _token = '*';
  final _items = <String, Map<String, dynamic>>{};
  final _projects = <String, Map<String, dynamic>>{};

  /// Tâches que Todoist a dit supprimées.
  final _deleted = <String>{};

  static const _itemKeys = [
    'id', 'project_id', 'parent_id', 'content', 'description', 'due', //
    'priority', 'checked', 'updated_at', 'child_order',
  ];

  @override
  String? get cache => jsonEncode({
    'token': _token,
    'items': _items.values.toList(),
    'projects': _projects.values.toList(),
    'deleted': _deleted.toList(),
  });

  @override
  set cache(String? value) {
    _token = '*';
    _items.clear();
    _projects.clear();
    _deleted.clear();
    if (value == null) return;
    try {
      final j = jsonDecode(value) as Map<String, dynamic>;
      for (final i in (j['items'] as List).cast<Map<String, dynamic>>()) {
        _items[i['id'] as String] = i;
      }
      for (final p in (j['projects'] as List).cast<Map<String, dynamic>>()) {
        _projects[p['id'] as String] = p;
      }
      _deleted.addAll((j['deleted'] as List).cast<String>());
      _token = j['token'] as String;
    } catch (_) {
      _token = '*';
    }
  }

  Future<Map<String, dynamic>> _sync(Map<String, String> form) async {
    final r = await _http.send(
      'POST',
      _base.resolve('sync'),
      headers: {'Content-Type': 'application/x-www-form-urlencoded'},
      body: utf8.encode(Uri(queryParameters: form).query),
    );
    _http.check(r, tr('synchronisation'));
    return r.json! as Map<String, dynamic>;
  }

  Future<void> _refresh({List<String> also = const []}) async {
    final j = await _sync({
      'sync_token': _token,
      'resource_types': jsonEncode(['items', 'projects', ...also]),
    });
    _absorb(j);
    _userId = (j['user'] as Map?)?['id']?.toString() ?? _userId;
  }

  String? _userId;

  void _absorb(Map<String, dynamic> j) {
    final items = (j['items'] as List? ?? const [])
        .cast<Map<String, dynamic>>();
    final projects = (j['projects'] as List? ?? const [])
        .cast<Map<String, dynamic>>();
    if (j['full_sync'] == true) {
      // Une lecture complète ne donne que les tâches à faire : une tâche
      // connue qui n'y est plus a été terminée, ou supprimée. Dans le
      // doute, elle est gardée comme terminée.
      final here = {for (final i in items) i['id']};
      for (final i in _items.values) {
        if (!here.contains(i['id'])) i['checked'] = true;
      }
      _projects.clear();
    }
    for (final p in projects) {
      final id = p['id'].toString();
      if (p['is_deleted'] == true || p['is_archived'] == true) {
        _projects.remove(id);
      } else {
        _projects[id] = {
          'id': id,
          'name': p['name'],
          'inbox': p['inbox_project'] == true || p['is_inbox_project'] == true,
        };
      }
    }
    for (final i in items) {
      final id = i['id'].toString();
      if (i['is_deleted'] == true) {
        _items.remove(id);
        _deleted.add(id);
        continue;
      }
      _deleted.remove(id);
      _items[id] = {
        for (final k in _itemKeys)
          if (i[k] != null) k: k.endsWith('id') ? i[k].toString() : i[k],
      };
    }
    // Assez pour ne rien oublier entre deux synchronisations.
    while (_deleted.length > 2000) {
      _deleted.remove(_deleted.first);
    }
    _token = j['sync_token'] as String? ?? _token;
  }

  @override
  Future<String> identify() async {
    await _refresh(also: ['user']);
    final id =
        _userId ??
        _projects.values.where((p) => p['inbox'] == true).firstOrNull?['id'];
    if (id == null) {
      throw StorageException(tr('Réponse inattendue de Todoist.'));
    }
    return '$id';
  }

  @override
  Future<List<RemoteList>> lists() async => [
    for (final p in _projects.values)
      RemoteList(id: p['id'] as String, name: p['name'] as String? ?? ''),
  ];

  String get _inbox =>
      (_projects.values.where((p) => p['inbox'] == true).firstOrNull ??
              _projects.values.firstOrNull)?['id']
          as String? ??
      '';

  @override
  Future<RemoteSnapshot> pull() async {
    await _refresh();
    return RemoteSnapshot(
      tasks: assembleTasks(_nodes()),
      lists: await lists(),
      defaultList: _inbox,
    );
  }

  List<TaskNode> _nodes() {
    int order(Map<String, dynamic> i) =>
        (i['child_order'] as num? ?? 0).toInt();
    final all = _items.values.toList()
      ..sort((a, b) => order(a).compareTo(order(b)));
    return [for (final i in all) _node(i)];
  }

  static TaskNode _node(Map<String, dynamic> i) {
    final date = (i['due'] as Map?)?['date'] as String?;
    return TaskNode(
      id: i['id'] as String,
      parent: i['parent_id'] as String?,
      updatedAt: DateTime.tryParse('${i['updated_at']}')?.toLocal(),
      data: TaskData(
        title: (i['content'] as String? ?? '').trim(),
        body: (i['description'] as String? ?? '').trim(),
        done: i['checked'] == true,
        due: _day(date),
        importance: switch ((i['priority'] as num?)?.toInt()) {
          4 => Importance.high,
          3 => Importance.normal,
          2 => Importance.low,
          _ => Importance.none,
        },
        list: i['project_id'] as String?,
      ),
    );
  }

  static String? _day(String? date) {
    if (date == null || date.length < 10) return null;
    if (!date.endsWith('Z')) return date.substring(0, 10);
    final d = DateTime.tryParse(date);
    return d == null ? null : isoDay(d.toLocal());
  }

  /// 4 est la priorité 1 de Todoist (la plus haute), 1 l'absence de
  /// priorité.
  static int _priority(Importance i) => switch (i) {
    Importance.high => 4,
    Importance.normal => 3,
    Importance.low => 2,
    Importance.none => 1,
  };

  /// Échéance au jour [day], en gardant l'heure et la récurrence de
  /// [old].
  static Map<String, Object?>? _due(String? day, Map? old) {
    if (day == null) return null;
    final date = old?['date'] as String?;
    String? time;
    if (date != null && date.length > 10) {
      if (date.endsWith('Z')) {
        final l = DateTime.parse(date).toLocal();
        final d = DateTime.parse(day);
        final u = DateTime(d.year, d.month, d.day, l.hour, l.minute).toUtc();
        return {
          'date': '${u.toIso8601String().substring(0, 19)}Z',
          'timezone': ?old?['timezone'],
          ..._recurrence(old),
        };
      }
      time = date.substring(10);
    }
    return {'date': '$day${time ?? ''}', ..._recurrence(old)};
  }

  static Map<String, Object?> _recurrence(Map? old) =>
      old?['is_recurring'] == true
      ? {'string': old!['string'], 'lang': ?old['lang'], 'is_recurring': true}
      : const {};

  @override
  Future<Absence> checkAbsent(String remoteId) async =>
      _deleted.contains(remoteId) || _items[remoteId]?['parent_id'] != null
      ? const Absence.deleted()
      // Terminée avant la première lecture : Todoist ne la donne pas.
      : const Absence.unknown();

  @override
  bool get hidesDoneSteps => true;

  // ---------------------------------------------------------- Écriture

  /// Envoie des commandes (100 au plus par requête) et renvoie les
  /// identifiants des éléments créés. L'échec d'une commande est signalé
  /// après l'envoi des autres.
  Future<Map<String, String>> _run(List<Map<String, Object?>> commands) async {
    final created = <String, String>{};
    String? error;
    for (var i = 0; i < commands.length; i += 100) {
      final part = commands.skip(i).take(100).toList();
      final j = await _sync({
        'sync_token': _token,
        'resource_types': jsonEncode(['items', 'projects']),
        'commands': jsonEncode(part),
      });
      created.addAll((j['temp_id_mapping'] as Map? ?? const {}).cast());
      _absorb(j);
      final status = j['sync_status'] as Map? ?? const {};
      for (final c in part) {
        final s = status[c['uuid']];
        if (s is Map) error ??= '${s['error'] ?? s['error_code']}';
      }
    }
    if (error != null) {
      throw StorageException(
        tr('Todoist a refusé une modification : {error}', {'error': error}),
      );
    }
    return created;
  }

  Map<String, Object?> _command(
    String type,
    Map<String, Object?> args, {
    String? tempId,
    String? uuid,
  }) => {
    'type': type,
    'uuid': uuid ?? _uuid.v4(),
    'temp_id': ?tempId,
    'args': args,
  };

  /// Commande de création d'une étape sous [parent].
  Map<String, Object?> _addStep(String parent, StepData s, String tempId) =>
      _command('item_add', {
        'content': s.title,
        'parent_id': parent,
      }, tempId: tempId);

  @override
  Future<RemoteTask> create(String localId, TaskData data) async {
    final temp = _uuid.v4();
    final stepTemps = [for (final _ in data.steps) _uuid.v4()];
    final ids = await _run([
      _command('item_add', {
        'content': data.title,
        if (data.body.isNotEmpty) 'description': data.body,
        'project_id': data.list ?? _inbox,
        'priority': _priority(data.importance),
        'due': ?_due(data.due, null),
      }, tempId: temp),
      for (final (i, s) in data.steps.indexed) ...[
        _addStep(temp, s, stepTemps[i]),
        if (s.done) _command('item_close', {'id': stepTemps[i]}),
      ],
      if (data.done) _command('item_close', {'id': temp}),
    ]);
    final id = ids[temp];
    if (id == null) {
      throw StorageException(tr('Réponse inattendue de Todoist.'));
    }
    return RemoteTask(
      id: id,
      updatedAt: DateTime.now(),
      data: data.copyWith(
        list: data.list ?? _inbox,
        steps: [
          for (final (i, s) in data.steps.indexed)
            s.copyWith(remote: ids[stepTemps[i]]),
        ],
      ),
    );
  }

  @override
  Future<RemoteTask> update(
    String remoteId,
    TaskData before,
    TaskData after,
  ) async {
    final raw = _items[remoteId];
    final commands = <Map<String, Object?>>[];
    final args = {
      if (before.title != after.title) 'content': after.title,
      if (before.body != after.body) 'description': after.body,
      if (before.importance != after.importance)
        'priority': _priority(after.importance),
      if (before.due != after.due) 'due': _due(after.due, raw?['due'] as Map?),
    };
    if (args.isNotEmpty) {
      commands.add(_command('item_update', {'id': remoteId, ...args}));
    }
    if (after.list != null && before.list != after.list) {
      commands.add(
        _command('item_move', {'id': remoteId, 'project_id': after.list}),
      );
    }
    // Réouverte avant les étapes, terminée après (Todoist termine alors
    // aussi les sous-tâches).
    if (before.done && !after.done) {
      commands.add(_command('item_uncomplete', {'id': remoteId}));
    }
    final temps = <int, String>{};
    final old = {for (final s in before.steps) s.remote: s};
    for (final (i, s) in after.steps.indexed) {
      final was = old.remove(s.remote);
      if (s.remote == null || was == null) {
        temps[i] = _uuid.v4();
        commands.add(_addStep(remoteId, s, temps[i]!));
        if (s.done) commands.add(_command('item_close', {'id': temps[i]}));
        continue;
      }
      if (was.title != s.title) {
        commands.add(
          _command('item_update', {'id': s.remote, 'content': s.title}),
        );
      }
      if (was.done != s.done) {
        commands.add(
          _command(s.done ? 'item_close' : 'item_uncomplete', {'id': s.remote}),
        );
      }
    }
    for (final id in old.keys.whereType<String>()) {
      commands.add(_command('item_delete', {'id': id}));
    }
    // « item_close » fait comme l'appli Todoist : une tâche récurrente passe
    // à la fois suivante.
    if (!before.done && after.done) {
      commands.add(_command('item_close', {'id': remoteId}));
    }
    final ids = commands.isEmpty
        ? const <String, String>{}
        : await _run(commands);
    final now = _items[remoteId];
    final data = now == null ? after : _node(now).data;
    return RemoteTask(
      id: remoteId,
      updatedAt: DateTime.now(),
      data: data.copyWith(
        steps: [
          for (final (i, s) in after.steps.indexed)
            temps.containsKey(i) ? s.copyWith(remote: ids[temps[i]]) : s,
        ],
      ),
    );
  }

  @override
  Future<void> delete(String remoteId) async {
    if (_deleted.contains(remoteId)) return;
    await _run([
      _command('item_delete', {'id': remoteId}),
    ]);
    _items.remove(remoteId);
    _deleted.add(remoteId);
  }

  @override
  Future<RemoteList?> createList(String name) async {
    final temp = _uuid.v4();
    final Map<String, String> ids;
    try {
      ids = await _run([
        _command('project_add', {'name': name}, tempId: temp),
      ]);
    } on StorageException catch (e) {
      // Nombre de projets limité par la formule d'abonnement : la tâche va
      // dans la boîte de réception.
      if (e.cause != null) rethrow;
      return null;
    }
    final id = ids[temp];
    if (id == null) return null;
    _projects[id] ??= {'id': id, 'name': name, 'inbox': false};
    return RemoteList(id: id, name: name);
  }

  @override
  Future<void> renameList(String id, String name) => _run([
    _command('project_update', {'id': id, 'name': name}),
  ]);

  @override
  void close() => _http.close();
}
