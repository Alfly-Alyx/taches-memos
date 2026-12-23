import 'dart:convert';
import 'dart:io';

import 'package:taches_memos/l10n/tr.dart';

import '../model/models.dart';
import '../storage/http_api.dart';
import '../storage/oauth.dart';
import 'task_service.dart';
import 'vikunja_service.dart' show htmlToPlain;

/// Microsoft To Do, par l'API Microsoft Graph (droit « Tasks.ReadWrite »).
///
/// Demande un identifiant d'application Microsoft, fourni à la compilation
/// ou saisi dans l'appli. Écrit d'après la documentation et essayé sur un
/// simulateur, jamais contre le vrai service.
class MicrosoftTodoService extends TaskService {
  MicrosoftTodoService(
    AccessTokenSource tokens, {
    Uri? apiBase,
    HttpClient? client,
  }) : _base = apiBase ?? Uri.parse('https://graph.microsoft.com/v1.0/'),
       _api = ApiClient('Microsoft To Do', tokens, client: client);

  final Uri _base;
  final ApiClient _api;
  final _lists = <String, String>{};
  String _default = '';

  @override
  String? get cache => null;

  @override
  set cache(String? value) {}

  /// To Do n'a que « importante » ou non.
  @override
  Importance keepImportance(Importance i) =>
      i == Importance.high ? i : Importance.none;

  Uri _list(String list) =>
      _base.resolve('me/todo/lists/${Uri.encodeComponent(list)}');

  /// Une tâche est désignée par sa liste et son identifiant.
  static String _id(String list, String task) => '$list|$task';

  Uri _task(String id) {
    final i = id.indexOf('|');
    return Uri.parse(
      '${_list(id.substring(0, i))}/tasks/'
      '${Uri.encodeComponent(id.substring(i + 1))}',
    );
  }

  Future<List<Map<String, dynamic>>> _all(Uri first, String what) async {
    final out = <Map<String, dynamic>>[];
    Uri? next = first;
    while (next != null) {
      final r = await _api.send('GET', next);
      _api.check(r, what);
      final j = r.json;
      out.addAll((j['value'] as List? ?? const []).cast());
      final link = j['@odata.nextLink'] as String?;
      next = link == null ? null : Uri.parse(link);
    }
    return out;
  }

  Future<Map<String, dynamic>> _send(
    String method,
    Uri url,
    String what, [
    Map<String, Object?>? body,
  ]) async {
    final r = await _api.send(
      method,
      url,
      headers: {if (body != null) 'Content-Type': 'application/json'},
      body: body == null ? null : utf8.encode(jsonEncode(body)),
    );
    _api.check(r, what);
    return r.body.isEmpty ? {} : r.json;
  }

  Future<void> _readLists() async {
    final all = await _all(_base.resolve('me/todo/lists'), tr('listes'));
    _lists.clear();
    for (final l in all) {
      final known = l['wellknownListName'] as String? ?? 'none';
      if (known == 'flaggedEmails') continue;
      _lists[l['id'] as String] = l['displayName'] as String? ?? '';
      if (known == 'defaultList') _default = l['id'] as String;
    }
    if (!_lists.containsKey(_default)) _default = _lists.keys.firstOrNull ?? '';
  }

  @override
  Future<String> identify() async {
    await _readLists();
    // La liste « Tâches » ne peut être ni supprimée ni recréée.
    return _default;
  }

  @override
  Future<List<RemoteList>> lists() async => [
    for (final e in _lists.entries) RemoteList(id: e.key, name: e.value),
  ];

  @override
  Future<RemoteSnapshot> pull() async {
    await _readLists();
    return RemoteSnapshot(
      tasks: [
        for (final l in _lists.entries)
          for (final t in await _all(
            Uri.parse(
              '${_list(l.key)}/tasks?\$expand=checklistItems&\$top=100',
            ),
            l.value,
          ))
            _parse(l.key, t),
      ],
      lists: await lists(),
      defaultList: _default,
    );
  }

  static RemoteTask _parse(String list, Map<String, dynamic> t) {
    final body = t['body'] as Map?;
    final note = body?['content'] as String? ?? '';
    return RemoteTask(
      id: _id(list, t['id'] as String),
      updatedAt: DateTime.tryParse('${t['lastModifiedDateTime']}')?.toLocal(),
      data: TaskData(
        title: (t['title'] as String? ?? '').trim(),
        body: body?['contentType'] == 'html' ? htmlToPlain(note) : note.trim(),
        done: t['status'] == 'completed',
        due: _day(t['dueDateTime'] as Map?),
        importance: t['importance'] == 'high'
            ? Importance.high
            : Importance.none,
        list: list,
        steps: [
          for (final c in t['checklistItems'] as List? ?? const [])
            StepData(
              remote: (c as Map)['id'] as String,
              title: (c['displayName'] as String? ?? '').trim(),
              done: c['isChecked'] == true,
            ),
        ],
      ),
    );
  }

  /// Graph donne l'échéance à minuit UTC du jour choisi : la date écrite
  /// est la bonne, sans conversion.
  static String? _day(Map? due) {
    final d = due?['dateTime'] as String?;
    return d == null || d.length < 10 ? null : d.substring(0, 10);
  }

  static Map<String, Object?> _fields(TaskData? before, TaskData after) => {
    if (before?.title != after.title) 'title': after.title,
    if ((before?.body ?? '') != after.body)
      'body': {'content': after.body, 'contentType': 'text'},
    if (before?.due != after.due)
      'dueDateTime': after.due == null
          ? null
          : {'dateTime': '${after.due}T00:00:00', 'timeZone': 'UTC'},
    if ((before?.importance ?? Importance.none) != after.importance)
      'importance': after.importance == Importance.high ? 'high' : 'normal',
    if ((before?.done ?? false) != after.done)
      'status': after.done ? 'completed' : 'notStarted',
  };

  Future<StepData> _createStep(Uri task, StepData s) async {
    final r = await _send('POST', Uri.parse('$task/checklistItems'), s.title, {
      'displayName': s.title,
      'isChecked': s.done,
    });
    return s.copyWith(remote: r['id'] as String);
  }

  @override
  Future<RemoteTask> create(String localId, TaskData data) async {
    final list = data.list ?? _default;
    final t = await _send(
      'POST',
      Uri.parse('${_list(list)}/tasks'),
      data.title,
      _fields(null, data),
    );
    final id = _id(list, t['id'] as String);
    final steps = [for (final s in data.steps) await _createStep(_task(id), s)];
    return RemoteTask(
      id: id,
      updatedAt: DateTime.now(),
      data: data.copyWith(list: list, steps: steps),
    );
  }

  @override
  Future<RemoteTask> update(
    String remoteId,
    TaskData before,
    TaskData after,
  ) async {
    if (after.list != null && after.list != before.list) {
      // L'API ne sait pas déplacer une tâche : recréée dans l'autre liste.
      final moved = await create('', after);
      await delete(remoteId);
      return moved;
    }
    final task = _task(remoteId);
    final fields = _fields(before, after);
    var data = after;
    if (fields.isNotEmpty) {
      final t = await _send('PATCH', task, after.title, fields);
      if (t['id'] != null) {
        data = _parse(remoteId.substring(0, remoteId.indexOf('|')), t).data;
      }
    }
    final old = {for (final s in before.steps) s.remote: s};
    final steps = <StepData>[];
    for (final s in after.steps) {
      final was = old.remove(s.remote);
      if (s.remote == null || was == null) {
        steps.add(await _createStep(task, s));
        continue;
      }
      if (was.title != s.title || was.done != s.done) {
        await _send('PATCH', _step(task, s.remote!), s.title, {
          'displayName': s.title,
          'isChecked': s.done,
        });
      }
      steps.add(s);
    }
    for (final id in old.keys.whereType<String>()) {
      final r = await _api.send('DELETE', _step(task, id));
      _api.check(r, tr('suppression'), ok: [404]);
    }
    return RemoteTask(
      id: remoteId,
      updatedAt: DateTime.now(),
      data: data.copyWith(steps: steps),
    );
  }

  static Uri _step(Uri task, String id) =>
      Uri.parse('$task/checklistItems/${Uri.encodeComponent(id)}');

  @override
  Future<Absence> checkAbsent(String remoteId) async {
    final r = await _api.send(
      'GET',
      Uri.parse('${_task(remoteId)}?\$expand=checklistItems'),
    );
    if (r.status == 404) return const Absence.deleted();
    if (!r.ok) return const Absence.unknown();
    return Absence.found(
      _parse(remoteId.substring(0, remoteId.indexOf('|')), r.json),
    );
  }

  @override
  Future<void> delete(String remoteId) async {
    final r = await _api.send('DELETE', _task(remoteId));
    _api.check(r, tr('suppression'), ok: [404]);
  }

  @override
  Future<RemoteList?> createList(String name) async {
    final r = await _send('POST', _base.resolve('me/todo/lists'), name, {
      'displayName': name,
    });
    final id = r['id'] as String;
    _lists[id] = name;
    return RemoteList(id: id, name: name);
  }

  @override
  Future<void> renameList(String id, String name) async {
    if (id == _default) return;
    await _send('PATCH', _list(id), name, {'displayName': name});
    _lists[id] = name;
  }

  @override
  void close() => _api.close();
}
