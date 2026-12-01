import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Simulateurs minimaux de Microsoft Graph (dossier d'application), de
/// Google Drive v3 et d'un serveur de jetons OAuth, pour tester les
/// connecteurs sans compte réel. Ils reproduisent le sous-ensemble d'API
/// utilisé et les comportements documentés (codes 404, 409, 401, 429,
/// redirection de téléchargement, pagination).
class FakeCloud {
  FakeCloud._(this._server);

  final HttpServer _server;
  Uri get base => Uri.parse('http://127.0.0.1:${_server.port}/');

  /// Jeton d'accès valide ; les autres sont refusés (401).
  String validToken = 'acces-1';
  int tokenRequests = 0;
  String refreshToken = 'durable-1';

  /// Renvoie un 429 à la prochaine requête d'API.
  bool throttleOnce = false;

  // ---------------------------------------------- OneDrive : chemin → data
  final Map<String, Uint8List?> graph = {}; // null = dossier

  // ---------------------------------------------- Drive : id → nœud
  final Map<String, DriveNode> drive = {};
  int _nextId = 1;

  static Future<FakeCloud> start() async {
    final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final c = FakeCloud._(s);
    s.listen(c._handle);
    return c;
  }

  Future<void> close() => _server.close(force: true);

  Future<void> _handle(HttpRequest req) async {
    final body = await req.fold<BytesBuilder>(
      BytesBuilder(),
      (b, d) => b..add(d),
    );
    final data = body.takeBytes();
    final res = req.response;
    try {
      final path = req.uri.path;
      if (path == '/token') return _token(req, data);
      if (path.startsWith('/download/')) {
        final key = Uri.decodeComponent(path.substring('/download/'.length));
        final d = graph[key];
        if (d == null) {
          res.statusCode = 404;
        } else {
          res.add(d);
        }
        return;
      }
      if (req.headers.value('authorization') != 'Bearer $validToken') {
        res.statusCode = 401;
        return;
      }
      if (throttleOnce) {
        throttleOnce = false;
        res
          ..statusCode = 429
          ..headers.set('retry-after', '1');
        return;
      }
      if (path.startsWith('/v1.0/me/drive/special/approot')) {
        return _graph(req, data);
      }
      if (path.startsWith('/drive/v3/files') ||
          path.startsWith('/upload/drive/v3/files')) {
        return _drive(req, data);
      }
      res.statusCode = 404;
    } finally {
      await res.close();
    }
  }

  void _json(HttpResponse res, Object o, [int status = 200]) {
    res
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(o));
  }

  void _token(HttpRequest req, Uint8List data) {
    tokenRequests++;
    final p = Uri.splitQueryString(utf8.decode(data));
    final ok =
        p['client_id'] == 'client-test' &&
        ((p['grant_type'] == 'authorization_code' &&
                p['code'] == 'code-ok' &&
                p['code_verifier'] != null) ||
            (p['grant_type'] == 'refresh_token' &&
                p['refresh_token'] == refreshToken));
    if (!ok) {
      _json(req.response, {'error': 'invalid_grant'}, 400);
      return;
    }
    // Rotation du jeton durable à chaque renouvellement.
    final n = tokenRequests;
    validToken = 'acces-$n';
    refreshToken = 'durable-${n + 1}';
    _json(req.response, {
      'access_token': validToken,
      'refresh_token': refreshToken,
      'expires_in': 3600,
    });
  }

  // ------------------------------------------------------------- Graph

  void _graph(HttpRequest req, Uint8List data) {
    final res = req.response;
    // /v1.0/me/drive/special/approot[:/chemin:][/suffixe]
    var rest = req.uri.path.substring('/v1.0/me/drive/special/approot'.length);
    var itemPath = '';
    if (rest.startsWith(':/')) {
      final end = rest.indexOf(':', 2);
      itemPath = Uri.decodeComponent(rest.substring(2, end));
      rest = rest.substring(end + 1);
    }
    final suffix = rest.startsWith('/') ? rest.substring(1) : rest;
    bool exists(String p) => p.isEmpty || graph.containsKey(p);
    bool isDir(String p) =>
        p.isEmpty || (graph.containsKey(p) && graph[p] == null);
    String parentOf(String p) =>
        p.contains('/') ? p.substring(0, p.lastIndexOf('/')) : '';

    switch ((req.method, suffix)) {
      case ('GET', 'children'):
        if (!isDir(itemPath)) return _json(res, {'error': {}}, 404);
        final kids =
            graph.keys
                .where((k) => parentOf(k) == itemPath && k != itemPath)
                .toList()
              ..sort();
        // Pagination : 2 éléments par page.
        final skip = int.tryParse(req.uri.queryParameters['skip'] ?? '') ?? 0;
        final page = kids.skip(skip).take(2).toList();
        _json(res, {
          'value': [
            for (final k in page)
              {
                'name': k.split('/').last,
                if (graph[k] == null) 'folder': {'childCount': 0},
                if (graph[k] != null) 'file': {},
                'size': graph[k]?.length ?? 0,
                'lastModifiedDateTime': '2026-12-01T10:00:00Z',
              },
          ],
          if (skip + 2 < kids.length)
            '@odata.nextLink': req.requestedUri
                .replace(
                  queryParameters: {
                    ...req.uri.queryParameters,
                    'skip': '${skip + 2}',
                  },
                )
                .toString(),
        });
      case ('GET', 'content'):
        if (!exists(itemPath) || isDir(itemPath)) {
          return _json(res, {'error': {}}, 404);
        }
        res
          ..statusCode = 302
          ..headers.set(
            'location',
            base
                .resolve('download/${Uri.encodeComponent(itemPath)}')
                .toString(),
          );
      case ('PUT', 'content'):
        // Comme OneDrive : les dossiers parents sont créés au besoin.
        var p = parentOf(itemPath);
        while (p.isNotEmpty) {
          graph.putIfAbsent(p, () => null);
          p = parentOf(p);
        }
        final existed = graph.containsKey(itemPath);
        graph[itemPath] = data;
        _json(res, {'name': itemPath.split('/').last}, existed ? 200 : 201);
      case ('POST', 'children'):
        final j = jsonDecode(utf8.decode(data)) as Map<String, dynamic>;
        final p = [
          itemPath,
          j['name'] as String,
        ].where((s) => s.isNotEmpty).join('/');
        if (graph.containsKey(p)) return _json(res, {'error': {}}, 409);
        graph[p] = null;
        _json(res, {'name': j['name']}, 201);
      case ('DELETE', ''):
        if (!graph.containsKey(itemPath)) return _json(res, {'error': {}}, 404);
        graph.removeWhere(
          (k, _) => k == itemPath || k.startsWith('$itemPath/'),
        );
        res.statusCode = 204;
      default:
        res.statusCode = 400;
    }
  }

  // ------------------------------------------------------------- Drive

  void _drive(HttpRequest req, Uint8List data) {
    final res = req.response;
    final q = req.uri.queryParameters;
    final segs = req.uri.pathSegments;
    final upload = segs.first == 'upload';
    final id = segs.length > (upload ? 4 : 3) ? segs.last : null;

    if (req.method == 'GET' && id == null) {
      // Recherche : « name = '…' and 'p' in parents » ou « 'p' in parents ».
      final query = q['q'] ?? '';
      final parent = RegExp(r"'([^']*)' in parents")
          .firstMatch(query)!
          .group(1)!;
      final nameM = RegExp(r"name = '((?:[^'\\]|\\.)*)'").firstMatch(query);
      final name = nameM?.group(1)?.replaceAll(r"\'", "'");
      final all =
          drive.entries
              .where(
                (e) =>
                    e.value.parent == parent &&
                    (name == null || e.value.name == name),
              )
              .toList()
            ..sort((a, b) => a.value.name.compareTo(b.value.name));
      final skip = int.tryParse(q['pageToken'] ?? '') ?? 0;
      final page = all.skip(skip).take(2).toList();
      return _json(res, {
        'files': [
          for (final e in page)
            {
              'id': e.key,
              'name': e.value.name,
              'mimeType': e.value.data == null
                  ? 'application/vnd.google-apps.folder'
                  : 'application/octet-stream',
              if (e.value.data != null) 'size': '${e.value.data!.length}',
              'modifiedTime': '2026-12-01T10:00:00.000Z',
            },
        ],
        if (skip + 2 < all.length) 'nextPageToken': '${skip + 2}',
      });
    }
    if (req.method == 'GET' && id != null) {
      final n = drive[id];
      if (n == null) return _json(res, {'error': {}}, 404);
      res.add(n.data!);
      return;
    }
    if (req.method == 'POST' && !upload) {
      final j = jsonDecode(utf8.decode(data)) as Map<String, dynamic>;
      final newId = 'id${_nextId++}';
      drive[newId] = DriveNode(
        j['name'] as String,
        (j['parents'] as List).first as String,
        null,
      );
      return _json(res, {'id': newId});
    }
    if (req.method == 'POST' && upload) {
      final ct = req.headers.contentType!;
      final boundary = ct.parameters['boundary']!;
      final parts = _splitMultipart(data, boundary);
      final meta = jsonDecode(utf8.decode(parts[0])) as Map<String, dynamic>;
      final newId = 'id${_nextId++}';
      drive[newId] = DriveNode(
        meta['name'] as String,
        (meta['parents'] as List).first as String,
        parts[1],
      );
      return _json(res, {'id': newId});
    }
    if (req.method == 'PATCH' && upload && id != null) {
      final n = drive[id];
      if (n == null) return _json(res, {'error': {}}, 404);
      n.data = data;
      return _json(res, {'id': id});
    }
    if (req.method == 'DELETE' && id != null) {
      if (drive.remove(id) == null) return _json(res, {'error': {}}, 404);
      res.statusCode = 204;
      return;
    }
    res.statusCode = 400;
  }

  static List<Uint8List> _splitMultipart(Uint8List data, String boundary) {
    final s = latin1.decode(data);
    final parts = s.split('--$boundary');
    final out = <Uint8List>[];
    for (final p in parts) {
      final i = p.indexOf('\r\n\r\n');
      if (i < 0) continue;
      var content = p.substring(i + 4);
      if (content.endsWith('\r\n')) {
        content = content.substring(0, content.length - 2);
      }
      out.add(Uint8List.fromList(latin1.encode(content)));
    }
    return out;
  }

  /// Chemins des fichiers Drive (pour les vérifications).
  List<String> drivePaths() {
    String pathOf(String id) {
      final n = drive[id]!;
      return n.parent == 'root' ? n.name : '${pathOf(n.parent)}/${n.name}';
    }

    return [
      for (final e in drive.entries)
        if (e.value.data != null) pathOf(e.key),
    ]..sort();
  }
}

class DriveNode {
  DriveNode(this.name, this.parent, this.data);
  final String name;
  final String parent;
  Uint8List? data;
}
