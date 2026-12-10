import 'dart:io';

import '../l10n/tr.dart';
import '../model/models.dart';
import '../storage/http_api.dart';
import '../storage/oauth.dart';
import 'text_import.dart';

/// Jeton d'accès obtenu juste avant l'import (pas de renouvellement : un
/// import dure quelques secondes).
class FixedToken implements AccessTokenSource {
  FixedToken(this.token);

  final String token;

  @override
  Future<String> accessToken() async => token;

  @override
  void invalidate() {}
}

/// Lit toutes les listes et tâches de Microsoft To Do par l'API Microsoft
/// Graph (droit « Tasks.Read », lecture seule) et les convertit pour
/// l'aperçu d'import.
///
/// Repris de To Do : titre, note, échéance, étapes, terminée ou non, liste
/// (la liste par défaut « Tâches » ne crée pas de liste). L'importance
/// « haute » (étoile) est gardée ; sinon l'IA la propose ensuite.
Future<List<ImportCandidate>> fetchMicrosoftTodo(
  AccessTokenSource tokens, {
  Uri? apiBase,
  HttpClient? client,
}) async {
  final api = ApiClient('Microsoft To Do', tokens, client: client);
  final base = apiBase ?? Uri.parse('https://graph.microsoft.com/v1.0/');
  try {
    final result = <ImportCandidate>[];
    final lists = await _all(api, base.resolve('me/todo/lists'), tr('listes'));
    for (final l in lists) {
      final known = l['wellknownListName'] as String? ?? 'none';
      if (known == 'flaggedEmails') continue;
      final name = known == 'defaultList'
          ? null
          : (l['displayName'] as String?)?.trim();
      final id = Uri.encodeComponent(l['id'] as String);
      List<Map<String, dynamic>> tasks;
      try {
        tasks = await _all(
          api,
          base.resolve('me/todo/lists/$id/tasks?\$expand=checklistItems'),
          name ?? tr('Tâches'),
        );
      } on Exception {
        // Sans les étapes si le serveur refuse l'expansion.
        tasks = await _all(
          api,
          base.resolve('me/todo/lists/$id/tasks'),
          name ?? tr('Tâches'),
        );
      }
      for (final t in tasks) {
        final title = (t['title'] as String? ?? '').trim();
        if (title.isEmpty) continue;
        final due = (t['dueDateTime'] as Map?)?['dateTime'] as String?;
        final body = t['body'] as Map?;
        var note = (body?['content'] as String? ?? '').trim();
        if ((body?['contentType'] as String?) == 'html') note = _text(note);
        result.add(
          ImportCandidate(
            title: title,
            kind: ItemKind.task,
            body: note,
            done: t['status'] == 'completed',
            dueDate: due != null && due.length >= 10
                ? due.substring(0, 10)
                : null,
            importance: t['importance'] == 'high'
                ? Importance.high
                : Importance.none,
            listName: name == null || name.isEmpty ? null : name,
            steps: [
              for (final c in (t['checklistItems'] as List? ?? const []))
                if (c is Map &&
                    (c['displayName'] as String? ?? '').trim().isNotEmpty)
                  (
                    title: (c['displayName'] as String).trim(),
                    done: c['isChecked'] == true,
                  ),
            ],
          ),
        );
      }
    }
    return result;
  } finally {
    api.close();
  }
}

Future<List<Map<String, dynamic>>> _all(
  ApiClient api,
  Uri first,
  String what,
) async {
  final out = <Map<String, dynamic>>[];
  Uri? next = first;
  var pages = 0;
  while (next != null && pages++ < 200) {
    final r = await api.send('GET', next);
    api.check(r, what);
    final j = r.json;
    out.addAll((j['value'] as List? ?? const []).cast<Map<String, dynamic>>());
    final link = j['@odata.nextLink'] as String?;
    next = link == null ? null : Uri.parse(link);
  }
  return out;
}

/// Texte brut d'une note HTML.
String _text(String html) => html
    .replaceAll(RegExp(r'<br\s*/?>|</p>|</div>', caseSensitive: false), '\n')
    .replaceAll(RegExp(r'<[^>]+>'), '')
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&amp;', '&')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll(RegExp(r'\n{3,}'), '\n\n')
    .trim();
