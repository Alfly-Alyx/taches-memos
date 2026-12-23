import 'dart:convert';
import 'dart:io';

/// Simulateur minimal de l'API v1 de Todoist (`sync`), d'après sa
/// documentation : lecture complète ou depuis un jeton, commandes,
/// identifiants temporaires, « item_close » qui avance une tâche
/// récurrente et termine les sous-tâches.
class FakeTodoist {
  FakeTodoist._(this._server);
  final HttpServer _server;
  Uri get base => Uri.parse('http://127.0.0.1:${_server.port}/api/v1/');

  final items = <String, Map<String, dynamic>>{};
  final projects = <String, Map<String, dynamic>>{
    'p0': {
      'id': 'p0',
      'name': 'Inbox',
      'inbox_project': true,
      'is_deleted': false,
    },
  };

  /// Numéro de la dernière modification de chaque objet.
  final _rev = <String, int>{'p0': 1};
  int _clock = 1;
  int _next = 1;

  /// Les anciens jetons ne sont plus reconnus : lecture complète.
  bool forgetTokens = false;
  int fullSyncs = 0;

  static Future<FakeTodoist> start() async {
    final f = FakeTodoist._(
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    );
    f._server.listen(f._handle);
    return f;
  }

  Future<void> close() => _server.close(force: true);

  void touch(String id) => _rev[id] = ++_clock;

  void _closeItem(Map<String, dynamic> i) {
    final due = i['due'] as Map?;
    if (due?['is_recurring'] == true) {
      final d = DateTime.parse((due!['date'] as String).substring(0, 10));
      final n = DateTime.utc(d.year, d.month, d.day + 1);
      due['date'] =
          n.toIso8601String().substring(0, 10) +
          (due['date'] as String).substring(10);
    } else {
      i['checked'] = true;
    }
    touch(i['id'] as String);
    for (final c in items.values.where((c) => c['parent_id'] == i['id'])) {
      if (c['checked'] != true) _closeItem(c);
    }
  }

  void _delete(String id) {
    items[id]!['is_deleted'] = true;
    touch(id);
    for (final c in items.values.toList()) {
      if (c['parent_id'] == id && c['is_deleted'] != true) {
        _delete(c['id'] as String);
      }
    }
  }

  Object _command(Map<String, dynamic> c, Map<String, String> temp) {
    final a = (c['args'] as Map).cast<String, dynamic>();
    String real(Object? id) => temp[id] ?? '$id';
    Map<String, dynamic>? item() {
      final i = items[real(a['id'])];
      return i == null || i['is_deleted'] == true ? null : i;
    }

    const missing = {'error': 'Item not found', 'error_code': 22};
    switch (c['type']) {
      case 'project_add':
        final id = 'p${_next++}';
        temp[c['temp_id'] as String] = id;
        projects[id] = {'id': id, 'name': a['name'], 'is_deleted': false};
        touch(id);
      case 'project_update':
        projects[real(a['id'])]!['name'] = a['name'];
        touch(real(a['id']));
      case 'item_add':
        final id = 'i${_next++}';
        temp[c['temp_id'] as String] = id;
        final parent = a['parent_id'] == null ? null : real(a['parent_id']);
        items[id] = {
          'id': id,
          'content': a['content'],
          'description': a['description'] ?? '',
          'project_id':
              items[parent]?['project_id'] ?? real(a['project_id'] ?? 'p0'),
          'parent_id': parent,
          'priority': a['priority'] ?? 1,
          'due': a['due'],
          'checked': false,
          'is_deleted': false,
          'child_order': _next,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        };
        touch(id);
      case 'item_update':
        final i = item();
        if (i == null) return missing;
        for (final k in ['content', 'description', 'priority', 'due']) {
          if (a.containsKey(k)) i[k] = a[k];
        }
        i['updated_at'] = DateTime.now().toUtc().toIso8601String();
        touch(i['id'] as String);
      case 'item_move':
        final i = item();
        if (i == null) return missing;
        void move(Map<String, dynamic> x) {
          x['project_id'] = real(a['project_id']);
          touch(x['id'] as String);
          items.values.where((c) => c['parent_id'] == x['id']).forEach(move);
        }
        move(i);
      case 'item_close':
        final i = item();
        if (i == null) return missing;
        _closeItem(i);
      case 'item_uncomplete':
        final i = item();
        if (i == null) return missing;
        i['checked'] = false;
        touch(i['id'] as String);
      case 'item_delete':
        final i = item();
        if (i == null) return missing;
        _delete(i['id'] as String);
      default:
        return {'error': 'Unknown command', 'error_code': 1};
    }
    return 'ok';
  }

  Future<void> _handle(HttpRequest req) async {
    final form = Uri.splitQueryString(await utf8.decodeStream(req));
    final res = req.response..headers.contentType = ContentType.json;
    if (req.headers.value('authorization') != 'Bearer jeton') {
      res.statusCode = 401;
    } else if (!req.uri.path.endsWith('/api/v1/sync')) {
      res.statusCode = 404;
    } else {
      final temp = <String, String>{};
      final status = <String, Object>{};
      for (final c in jsonDecode(form['commands'] ?? '[]') as List) {
        status[(c as Map)['uuid'] as String] = _command(
          c.cast<String, dynamic>(),
          temp,
        );
      }
      final since = forgetTokens
          ? null
          : int.tryParse(form['sync_token'] ?? '');
      forgetTokens = false;
      if (since == null) fullSyncs++;
      final types = jsonDecode(form['resource_types']!) as List;
      bool fresh(Map m) => since == null
          ? m['is_deleted'] != true && m['checked'] != true
          : _rev[m['id']]! > since;
      res.write(
        jsonEncode({
          'full_sync': since == null,
          'sync_token': '$_clock',
          'temp_id_mapping': temp,
          'sync_status': status,
          'items': items.values.where(fresh).toList(),
          'projects': projects.values.where(fresh).toList(),
          if (types.contains('user')) 'user': {'id': '42'},
        }),
      );
    }
    await res.close();
  }
}

/// Simulateur minimal des tâches Microsoft To Do (Microsoft Graph v1.0),
/// d'après sa documentation : pages, étapes, dates avec fuseau.
class FakeMicrosoftTodo {
  FakeMicrosoftTodo._(this._server);
  final HttpServer _server;
  Uri get base => Uri.parse('http://127.0.0.1:${_server.port}/v1.0/');

  final lists = <String, Map<String, dynamic>>{
    'L=0': {
      'id': 'L=0',
      'displayName': 'Tasks',
      'wellknownListName': 'defaultList',
    },
    'Lflag': {
      'id': 'Lflag',
      'displayName': 'Flagged',
      'wellknownListName': 'flaggedEmails',
    },
  };
  final tasks = <String, Map<String, Map<String, dynamic>>>{'L=0': {}};
  int _next = 1;

  static Future<FakeMicrosoftTodo> start() async {
    final f = FakeMicrosoftTodo._(
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    );
    f._server.listen(f._handle);
    return f;
  }

  Future<void> close() => _server.close(force: true);

  Future<void> _handle(HttpRequest req) async {
    final raw = await utf8.decodeStream(req);
    final body = raw.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(raw) as Map<String, dynamic>;
    final res = req.response..headers.contentType = ContentType.json;
    final p = req.uri.pathSegments.skip(4).toList(); // v1.0/me/todo/lists
    Object? out;
    var code = 200;
    final list = p.isEmpty ? null : tasks[p[0]];
    final task = p.length < 3 ? null : list?[p[2]];
    final now = DateTime.now().toUtc().toIso8601String();
    if (p.isEmpty) {
      if (req.method == 'POST') {
        final id = 'L${_next++}==';
        out = lists[id] = {
          'id': id,
          'wellknownListName': 'none',
          'displayName': body['displayName'],
        };
        tasks[id] = {};
        code = 201;
      } else {
        out = {'value': lists.values.toList()};
      }
    } else if (list == null || (p.length >= 3 && task == null)) {
      code = 404;
    } else if (p.length == 1) {
      out = lists[p[0]]!..addAll(body);
    } else if (p.length == 2 && req.method == 'POST') {
      final id = 'T/${_next++}+=';
      out = list[id] = {
        'id': id,
        'status': 'notStarted',
        'importance': 'normal',
        'body': {'content': '', 'contentType': 'text'},
        'checklistItems': <Map<String, dynamic>>[],
        ...body,
        'lastModifiedDateTime': now,
      };
      code = 201;
    } else if (p.length == 2) {
      // Deux tâches par page, comme si la limite était basse.
      final skip = int.parse(req.uri.queryParameters[r'$skip'] ?? '0');
      final all = list.values.toList();
      out = {
        'value': [
          for (final t in all.skip(skip).take(2))
            {...t}..removeWhere(
              (k, _) =>
                  k == 'checklistItems' &&
                  req.uri.queryParameters[r'$expand'] != 'checklistItems',
            ),
        ],
        if (skip + 2 < all.length)
          '@odata.nextLink': base
              .resolve(
                'me/todo/lists/${Uri.encodeComponent(p[0])}/tasks'
                '?\$expand=checklistItems&\$skip=${skip + 2}',
              )
              .toString(),
      };
    } else if (p.length == 3) {
      if (req.method == 'DELETE') {
        list.remove(p[2]);
        code = 204;
      } else {
        out = task!..addAll(body);
        if (req.method == 'PATCH') {
          task['lastModifiedDateTime'] = now;
          out = {...task}..remove('checklistItems');
        }
      }
    } else {
      final steps = task!['checklistItems'] as List<Map<String, dynamic>>;
      if (req.method == 'POST') {
        out = {'id': 'c${_next++}', ...body};
        steps.add(out as Map<String, dynamic>);
        code = 201;
      } else {
        final i = steps.indexWhere((s) => s['id'] == p[4]);
        if (i < 0) {
          code = 404;
        } else if (req.method == 'DELETE') {
          steps.removeAt(i);
          code = 204;
        } else {
          out = steps[i]..addAll(body);
        }
      }
    }
    res.statusCode = code;
    if (out != null) res.write(jsonEncode(out));
    await res.close();
  }
}
