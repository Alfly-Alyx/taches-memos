import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:taches_memos/import/todo_graph.dart';
import 'package:taches_memos/model/models.dart';

/// Simulateur minimal de l'API To Do de Microsoft Graph.
Future<HttpServer> _fakeGraph() async {
  final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final base = 'http://127.0.0.1:${s.port}/';
  s.listen((req) async {
    final auth = req.headers.value(HttpHeaders.authorizationHeader);
    Object? body;
    if (auth != 'Bearer jeton') {
      req.response.statusCode = 401;
    } else if (req.uri.path == '/me/todo/lists') {
      body = {
        'value': [
          {
            'id': 'L1',
            'displayName': 'Tâches',
            'wellknownListName': 'defaultList',
          },
          {
            'id': 'L2',
            'displayName': 'Achats en ligne',
            'wellknownListName': 'none',
          },
          {
            'id': 'L3',
            'displayName': 'E-mails',
            'wellknownListName': 'flaggedEmails',
          },
        ],
      };
    } else if (req.uri.path == '/me/todo/lists/L1/tasks') {
      body = {
        'value': [
          {
            'title': 'Email devis plombier',
            'status': 'notStarted',
            'importance': 'normal',
            'body': {'content': '', 'contentType': 'text'},
          },
          {
            'title': 'Payer la cotisation',
            'status': 'completed',
            'importance': 'high',
            'dueDateTime': {
              'dateTime': '2026-12-12T00:00:00.0000000',
              'timeZone': 'UTC',
            },
          },
        ],
        '@odata.nextLink': '${base}me/todo/lists/L1/tasks2',
      };
    } else if (req.uri.path == '/me/todo/lists/L1/tasks2') {
      body = {
        'value': [
          {'title': 'Page deux', 'status': 'notStarted', 'importance': 'low'},
        ],
      };
    } else if (req.uri.path == '/me/todo/lists/L2/tasks') {
      body = {
        'value': [
          {
            'title': 'Acheter objectif 35mm',
            'status': 'notStarted',
            'importance': 'normal',
            'body': {
              'content': '<p>Voir <b>prix</b></p>',
              'contentType': 'html',
            },
            'checklistItems': [
              {'displayName': 'Comparer', 'isChecked': true},
              {'displayName': 'Commander', 'isChecked': false},
            ],
          },
        ],
      };
    } else {
      req.response.statusCode = 404;
    }
    if (body != null) {
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode(body));
    }
    await req.response.close();
  });
  return s;
}

void main() {
  test('Microsoft To Do : listes, échéances, étapes, notes, pages', () async {
    final s = await _fakeGraph();
    addTearDown(() => s.close(force: true));
    final r = await fetchMicrosoftTodo(
      FixedToken('jeton'),
      apiBase: Uri.parse('http://127.0.0.1:${s.port}/'),
    );
    expect(r.map((c) => c.title), [
      'Email devis plombier',
      'Payer la cotisation',
      'Page deux',
      'Acheter objectif 35mm',
    ]);
    expect(r.every((c) => c.kind == ItemKind.task), isTrue);
    expect(r[0].listName, isNull, reason: 'liste par défaut');
    expect(r[0].importance, Importance.none);
    expect(r[1].done, isTrue);
    expect(r[1].dueDate, '2026-12-12');
    expect(r[1].importance, Importance.high);
    expect(r[2].importance, Importance.none, reason: 'l\'IA décidera');
    expect(r[3].listName, 'Achats en ligne');
    expect(r[3].body, 'Voir prix');
    expect(r[3].steps.map((e) => (e.title, e.done)), [
      ('Comparer', true),
      ('Commander', false),
    ]);
  });
}
