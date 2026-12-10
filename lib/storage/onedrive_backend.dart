import 'dart:convert';

import 'package:taches_memos/l10n/tr.dart';

import 'dart:io';
import 'dart:typed_data';

import 'http_api.dart';
import 'oauth.dart';
import 'storage_backend.dart';

/// Connecteur OneDrive (statut « test »), par l'API Microsoft Graph.
///
/// Les fichiers sont rangés dans le dossier propre à l'application
/// (« Applications/Tâches et mémos » dans OneDrive) : l'application
/// n'a accès à rien d'autre.
class OneDriveBackend implements StorageBackend {
  OneDriveBackend(
    AccessTokenSource tokens, {
    String remoteDir = 'taches-memos',
    Uri? apiBase,
    HttpClient? client,
  }) : _api = ApiClient('OneDrive', tokens, client: client),
       _dir = normalizeRemotePath(remoteDir),
       _base = apiBase ?? Uri.parse('https://graph.microsoft.com/v1.0/');

  final ApiClient _api;
  final String _dir;
  final Uri _base;

  @override
  String get displayName => 'OneDrive';

  @override
  bool get isExperimental => true;

  String _full(String path) {
    final p = normalizeRemotePath(path);
    return [_dir, p].where((s) => s.isNotEmpty).join('/');
  }

  /// Adresse d'un élément par son chemin, avec un suffixe éventuel
  /// (« content », « children »).
  Uri _item(String full, [String? suffix]) {
    final enc = full.split('/').map(Uri.encodeComponent).join('/');
    if (enc.isEmpty) {
      return _base.resolve(
        'me/drive/special/approot${suffix == null ? '' : '/$suffix'}',
      );
    }
    return _base.resolve(
      'me/drive/special/approot:/$enc:${suffix == null ? '' : '/$suffix'}',
    );
  }

  @override
  Future<void> checkConnection() async {
    final probe = '.essai-${DateTime.now().microsecondsSinceEpoch}';
    await write(probe, Uint8List.fromList(utf8.encode('ok')));
    await delete(probe);
  }

  @override
  Future<List<RemoteFile>> list(String prefix) async {
    final start = normalizeRemotePath(prefix);
    final out = <RemoteFile>[];
    await _walk(start, out);
    out.sort((a, b) => a.path.compareTo(b.path));
    return out;
  }

  Future<void> _walk(String rel, List<RemoteFile> out) async {
    Uri? url = _item(
      _full(rel),
      'children',
    ).replace(queryParameters: {r'$top': '1000'});
    while (url != null) {
      final r = await _api.send('GET', url);
      if (r.status == 404) return;
      _api.check(r, tr('liste de {v}', {'v': rel.isEmpty ? 'l\'espace' : rel}));
      final j = r.json;
      for (final v in (j['value'] as List).cast<Map<String, dynamic>>()) {
        final name = v['name'] as String;
        final childRel = rel.isEmpty ? name : '$rel/$name';
        if (v['folder'] != null) {
          await _walk(childRel, out);
        } else if (!name.startsWith('.essai-')) {
          out.add(
            RemoteFile(
              path: childRel,
              size: (v['size'] as num?)?.toInt() ?? 0,
              modified: DateTime.tryParse(
                v['lastModifiedDateTime'] as String? ?? '',
              ),
            ),
          );
        }
      }
      final next = j['@odata.nextLink'] as String?;
      url = next == null ? null : Uri.parse(next);
    }
  }

  @override
  Future<Uint8List?> read(String path) async {
    final r = await _api.send(
      'GET',
      _item(_full(path), 'content'),
      followRedirects: false,
    );
    if (r.status == 404) return null;
    if (r.status == 302 || r.status == 301 || r.status == 307) {
      // Adresse de téléchargement pré-autorisée : sans jeton.
      final loc = r.headers.value(HttpHeaders.locationHeader);
      if (loc == null) {
        throw StorageException(tr('Réponse OneDrive incomplète.'));
      }
      final http = HttpClient();
      try {
        final req = await http.getUrl(Uri.parse(loc));
        final res = await req.close();
        final b = await res.fold<BytesBuilder>(
          BytesBuilder(copy: false),
          (b, d) => b..add(d),
        );
        if (res.statusCode == 404) return null;
        if (res.statusCode != 200) {
          throw StorageException(
            tr('Téléchargement OneDrive impossible ({statusCode}).', {
              'statusCode': res.statusCode,
            }),
          );
        }
        return b.takeBytes();
      } on SocketException catch (e) {
        throw StorageException(
          tr('OneDrive injoignable (pas de réseau ?).'),
          e,
        );
      } finally {
        http.close();
      }
    }
    _api.check(r, tr('lecture de {path}', {'path': path}));
    return r.body;
  }

  @override
  Future<void> write(String path, Uint8List data) async {
    final full = _full(path);
    // Envoi simple (fichiers de moins de 4 Mo) ; le remplacement est
    // atomique côté OneDrive. Les dossiers manquants sont créés.
    Future<ApiResponse> put() => _api.send(
      'PUT',
      _item(full, 'content'),
      headers: {'Content-Type': 'application/octet-stream'},
      body: data,
    );
    var r = await put();
    final slash = full.lastIndexOf('/');
    if ((r.status == 404 || r.status == 409) && slash > 0) {
      await _mkdirs(full.substring(0, slash));
      r = await put();
    }
    _api.check(r, tr('écriture de {path}', {'path': path}));
  }

  Future<void> _mkdirs(String full) async {
    var parent = '';
    for (final part in full.split('/').where((p) => p.isNotEmpty)) {
      final r = await _api.send(
        'POST',
        _item(parent, 'children'),
        headers: {'Content-Type': 'application/json'},
        body: utf8.encode(
          jsonEncode({
            'name': part,
            'folder': <String, Object>{},
            '@microsoft.graph.conflictBehavior': 'fail',
          }),
        ),
      );
      _api.check(
        r,
        tr('création du dossier {part}', {'part': part}),
        ok: [409],
      );
      parent = parent.isEmpty ? part : '$parent/$part';
    }
  }

  @override
  Future<void> delete(String path) async {
    final r = await _api.send('DELETE', _item(_full(path)));
    _api.check(r, tr('suppression de {path}', {'path': path}), ok: [404]);
  }

  void close() => _api.close();
}
