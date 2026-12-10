import 'dart:convert';

import 'package:taches_memos/l10n/tr.dart';

import 'dart:io';
import 'dart:typed_data';

import 'http_api.dart';
import 'oauth.dart';
import 'storage_backend.dart';

const _folderMime = 'application/vnd.google-apps.folder';

/// Connecteur Google Drive (statut « test »), par l'API Drive v3.
///
/// Droit limité aux fichiers créés par l'application (`drive.file`) : elle
/// ne voit pas le reste du Drive. Les fichiers sont dans un dossier visible
/// (par défaut « taches-memos ») à la racine du Drive.
///
/// Drive n'adresse pas les fichiers par chemin : les identifiants des
/// dossiers et fichiers sont retrouvés par nom puis gardés en mémoire.
class GoogleDriveBackend implements StorageBackend {
  GoogleDriveBackend(
    AccessTokenSource tokens, {
    String remoteDir = 'taches-memos',
    Uri? apiBase,
    HttpClient? client,
  }) : _api = ApiClient(tr('Google Drive'), tokens, client: client),
       _dir = normalizeRemotePath(remoteDir),
       _base = apiBase ?? Uri.parse('https://www.googleapis.com/');

  final ApiClient _api;
  final String _dir;
  final Uri _base;

  /// Chemin complet (depuis la racine du Drive) → identifiant.
  final Map<String, String> _ids = {'': 'root'};

  @override
  String get displayName => tr('Google Drive');

  @override
  bool get isExperimental => true;

  String _full(String path) {
    final p = normalizeRemotePath(path);
    return [_dir, p].where((s) => s.isNotEmpty).join('/');
  }

  static String _q(String s) =>
      "'${s.replaceAll(r'\', r'\\').replaceAll("'", r"\'")}'";

  Uri _files([String suffix = '', Map<String, String>? query]) =>
      _base.resolve('drive/v3/files$suffix').replace(queryParameters: query);

  /// Cherche un enfant par nom. Renvoie son identifiant et s'il s'agit d'un
  /// dossier.
  Future<(String, bool)?> _child(String parentId, String name) async {
    final r = await _api.send(
      'GET',
      _files('', {
        'q':
            'name = ${_q(name)} and ${_q(parentId)} in parents and trashed = false',
        'fields': 'files(id,mimeType)',
        'pageSize': '10',
        'spaces': 'drive',
      }),
    );
    _api.check(r, tr('recherche de {name}', {'name': name}));
    final files = (r.json['files'] as List).cast<Map<String, dynamic>>();
    if (files.isEmpty) return null;
    final f = files.first;
    return (f['id'] as String, f['mimeType'] == _folderMime);
  }

  /// Identifiant d'un chemin complet, ou `null` s'il n'existe pas. Avec
  /// [create], les dossiers manquants sont créés.
  Future<String?> _resolve(String full, {bool createDirs = false}) async {
    final cached = _ids[full];
    if (cached != null) return cached;
    final slash = full.lastIndexOf('/');
    final parentPath = slash < 0 ? '' : full.substring(0, slash);
    final name = slash < 0 ? full : full.substring(slash + 1);
    final parentId = await _resolve(parentPath, createDirs: createDirs);
    if (parentId == null) return null;
    final found = await _child(parentId, name);
    if (found != null) return _ids[full] = found.$1;
    if (!createDirs) return null;
    final r = await _api.send(
      'POST',
      _files('', {'fields': 'id'}),
      headers: {'Content-Type': 'application/json; charset=utf-8'},
      body: utf8.encode(
        jsonEncode({
          'name': name,
          'mimeType': _folderMime,
          'parents': [parentId],
        }),
      ),
    );
    _api.check(r, tr('création du dossier {name}', {'name': name}));
    return _ids[full] = r.json['id'] as String;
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
    final id = await _resolve(_full(start));
    final out = <RemoteFile>[];
    if (id != null) await _walk(id, start, out);
    out.sort((a, b) => a.path.compareTo(b.path));
    return out;
  }

  Future<void> _walk(String folderId, String rel, List<RemoteFile> out) async {
    String? page;
    do {
      final r = await _api.send(
        'GET',
        _files('', {
          'q': '${_q(folderId)} in parents and trashed = false',
          'fields': 'nextPageToken,files(id,name,mimeType,size,modifiedTime)',
          'pageSize': '1000',
          'spaces': 'drive',
          'pageToken': ?page,
        }),
      );
      if (r.status == 404) return;
      _api.check(
        r,
        rel.isEmpty ? tr('liste de l\'espace') : tr('liste de {v}', {'v': rel}),
      );
      final j = r.json;
      for (final f in (j['files'] as List).cast<Map<String, dynamic>>()) {
        final name = f['name'] as String;
        final childRel = rel.isEmpty ? name : '$rel/$name';
        _ids[_full(childRel)] = f['id'] as String;
        if (f['mimeType'] == _folderMime) {
          await _walk(f['id'] as String, childRel, out);
        } else if (!name.startsWith('.essai-')) {
          out.add(
            RemoteFile(
              path: childRel,
              size: int.tryParse('${f['size'] ?? 0}') ?? 0,
              modified: DateTime.tryParse(f['modifiedTime'] as String? ?? ''),
            ),
          );
        }
      }
      page = j['nextPageToken'] as String?;
    } while (page != null);
  }

  @override
  Future<Uint8List?> read(String path) async {
    final full = _full(path);
    final id = await _resolve(full);
    if (id == null) return null;
    final r = await _api.send('GET', _files('/$id', {'alt': 'media'}));
    if (r.status == 404) {
      _ids.remove(full);
      return null;
    }
    _api.check(r, tr('lecture de {path}', {'path': path}));
    return r.body;
  }

  @override
  Future<void> write(String path, Uint8List data) async {
    final full = _full(path);
    final id = await _resolve(full);
    if (id != null) {
      final r = await _api.send(
        'PATCH',
        _base
            .resolve('upload/drive/v3/files/$id')
            .replace(queryParameters: {'uploadType': 'media', 'fields': 'id'}),
        headers: {'Content-Type': 'application/octet-stream'},
        body: data,
      );
      if (r.status != 404) {
        _api.check(r, tr('écriture de {path}', {'path': path}));
        return;
      }
      _ids.remove(full);
    }
    final slash = full.lastIndexOf('/');
    final parentId = await _resolve(
      slash < 0 ? '' : full.substring(0, slash),
      createDirs: true,
    );
    final name = full.substring(slash + 1);
    final boundary = 'tm${DateTime.now().microsecondsSinceEpoch}';
    final body = BytesBuilder(copy: false)
      ..add(
        utf8.encode(
          '--$boundary\r\n'
          'Content-Type: application/json; charset=UTF-8\r\n\r\n'
          '${jsonEncode({
            'name': name,
            'parents': [parentId],
          })}\r\n'
          '--$boundary\r\n'
          'Content-Type: application/octet-stream\r\n\r\n',
        ),
      )
      ..add(data)
      ..add(utf8.encode('\r\n--$boundary--\r\n'));
    final r = await _api.send(
      'POST',
      _base
          .resolve('upload/drive/v3/files')
          .replace(
            queryParameters: {'uploadType': 'multipart', 'fields': 'id'},
          ),
      headers: {'Content-Type': 'multipart/related; boundary=$boundary'},
      body: body.takeBytes(),
    );
    _api.check(r, tr('écriture de {path}', {'path': path}));
    _ids[full] = r.json['id'] as String;
  }

  @override
  Future<void> delete(String path) async {
    final full = _full(path);
    final id = await _resolve(full);
    if (id == null) return;
    final r = await _api.send('DELETE', _files('/$id'));
    _ids.remove(full);
    _api.check(r, tr('suppression de {path}', {'path': path}), ok: [404]);
  }

  void close() => _api.close();
}
