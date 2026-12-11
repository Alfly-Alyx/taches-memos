import 'dart:async';

import 'package:taches_memos/l10n/tr.dart';

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:uuid/uuid.dart';
import 'package:xml/xml.dart';

import 'storage_backend.dart';
import 'tls_trust.dart';

/// Paramètres d'un espace WebDAV (Nextcloud ou autre serveur WebDAV).
class WebDavSettings {
  const WebDavSettings({
    required this.serverUrl,
    required this.username,
    required this.password,
    this.remoteDir = 'taches-memos',
    this.nextcloud = true,
    this.trustedCertificate,
  });

  /// Adresse du serveur. Nextcloud : par exemple `https://cloud.exemple.fr`
  /// (une adresse WebDAV complète, contenant `/remote.php/` ou `/dav`, est
  /// utilisée telle quelle). Autre serveur WebDAV : l'adresse WebDAV
  /// complète, toujours utilisée telle quelle.
  final String serverUrl;

  /// Serveur Nextcloud (adresse WebDAV déduite) ou WebDAV quelconque.
  final bool nextcloud;

  /// Empreinte SHA-256 d'un certificat non reconnu par le système (auto-
  /// signé) que l'utilisateur a accepté.
  final String? trustedCertificate;
  final String username;

  /// Mot de passe d'application Nextcloud (conseillé) ou mot de passe.
  final String password;

  /// Dossier de l'espace, relatif au dossier personnel.
  final String remoteDir;

  /// Adresse WebDAV du dossier personnel de l'utilisateur.
  Uri get davBase {
    var url = serverUrl.trim();
    if (!url.contains('://')) url = 'https://$url';
    if (!url.endsWith('/')) url = '$url/';
    final base = Uri.parse(url);
    if (!nextcloud ||
        base.path.contains('/remote.php/') ||
        base.path.contains('/dav')) {
      return base;
    }
    return base.resolve(
      'remote.php/dav/files/${Uri.encodeComponent(username)}/',
    );
  }
}

/// Connecteur WebDAV : Nextcloud ou tout autre serveur WebDAV (NAS,
/// hébergeur, Apache, nginx…). Authentification « Basic » : utilisez une
/// adresse en https.
///
/// Écriture atomique : envoi dans un fichier temporaire puis `MOVE`.
class WebDavBackend implements StorageBackend {
  WebDavBackend(this.settings, {HttpClient? client})
    : _http = client ?? HttpClient() {
    _http.connectionTimeout = const Duration(seconds: 15);
    _http.badCertificateCallback = (cert, host, port) => _pin.accept(cert);
    final dir = normalizeRemotePath(settings.remoteDir);
    var root = settings.davBase;
    for (final part in dir.split('/').where((p) => p.isNotEmpty)) {
      root = root.resolve('${Uri.encodeComponent(part)}/');
    }
    _root = root;
  }

  final WebDavSettings settings;
  final HttpClient _http;
  late final Uri _root;
  final Set<String> _knownDirs = {};
  late final CertificatePin _pin = CertificatePin(settings.trustedCertificate);

  @override
  String get displayName =>
      settings.nextcloud ? tr('Nextcloud (WebDAV)') : 'WebDAV';

  @override
  bool get isExperimental => false;

  String get _auth =>
      'Basic ${base64Encode(utf8.encode('${settings.username}:${settings.password}'))}';

  Uri _url(String path, {bool dir = false}) {
    final parts = normalizeRemotePath(path)
        .split('/')
        .where((p) => p.isNotEmpty);
    final encoded = parts.map(Uri.encodeComponent).join('/');
    if (encoded.isEmpty) return _root;
    return _root.resolve(dir ? '$encoded/' : encoded);
  }

  Future<_Response> _send(
    String method,
    Uri url, {
    Map<String, String> headers = const {},
    List<int>? body,
  }) async {
    _pin.rejected = null;
    try {
      final req = await _http.openUrl(method, url);
      req.followRedirects = false;
      req.headers.set(HttpHeaders.authorizationHeader, _auth);
      headers.forEach(req.headers.set);
      if (body != null) {
        req.contentLength = body.length;
        req.add(body);
      }
      final res = await req.close().timeout(const Duration(minutes: 2));
      final bytes = await res.fold<BytesBuilder>(
        BytesBuilder(copy: false),
        (b, d) => b..add(d),
      );
      return _Response(res.statusCode, bytes.takeBytes());
    } on SocketException catch (e) {
      throw StorageException(
        tr(
          'Serveur injoignable ({host}). Vérifiez l\'adresse et la connexion.',
          {'host': url.host},
        ),
        e,
      );
    } on TlsException catch (e) {
      // Dont HandshakeException : certificat refusé, TLS impossible.
      throw _pin.handshakeError(url.host, e);
    } on TimeoutException catch (e) {
      throw StorageException(tr('Le serveur ne répond pas.'), e);
    }
  }

  void _check(_Response r, String what, {List<int> ok = const []}) {
    if (r.status >= 200 && r.status < 300) return;
    if (ok.contains(r.status)) return;
    throw StorageException(switch (r.status) {
      401 =>
        settings.nextcloud
            ? tr(
                'Identifiant ou mot de passe refusé. Avec Nextcloud, utilisez un mot de passe d\'application (Paramètres › Sécurité).',
              )
            : tr('Identifiant ou mot de passe refusé.'),
      403 => tr('Accès refusé ({what}).', {'what': what}),
      404 => tr(
        'Dossier introuvable ({what}). Vérifiez l\'adresse du serveur.',
        {'what': what},
      ),
      507 => tr('Espace de stockage plein.'),
      _ => tr('Erreur du serveur ({status}) : {what}.', {
        'status': r.status,
        'what': what,
      }),
    });
  }

  /// Crée les dossiers de [dirPath] (relatif à la racine) s'ils manquent.
  Future<void> _mkdirs(String dirPath) async {
    final parts = normalizeRemotePath(dirPath)
        .split('/')
        .where((p) => p.isNotEmpty);
    var cur = '';
    if (!_knownDirs.contains('')) {
      await _mkcol('');
      _knownDirs.add('');
    }
    for (final p in parts) {
      cur = cur.isEmpty ? p : '$cur/$p';
      if (_knownDirs.contains(cur)) continue;
      await _mkcol(cur);
      _knownDirs.add(cur);
    }
  }

  Future<void> _mkcol(String dir) async {
    final url = _url(dir, dir: true);
    if (dir.isEmpty) {
      // La racine de l'espace peut être sur plusieurs niveaux.
      var base = settings.davBase;
      final parts = normalizeRemotePath(settings.remoteDir)
          .split('/')
          .where((p) => p.isNotEmpty);
      for (final p in parts) {
        base = base.resolve('${Uri.encodeComponent(p)}/');
        final r = await _send('MKCOL', base);
        // 405 : existe déjà.
        _check(r, tr('création du dossier'), ok: [405]);
      }
      return;
    }
    final r = await _send('MKCOL', url);
    _check(r, tr('création du dossier {dir}', {'dir': dir}), ok: [405]);
  }

  @override
  Future<void> checkConnection() async {
    await _mkdirs('');
    final probe = '.essai-${const Uuid().v4()}';
    await write(probe, Uint8List.fromList(utf8.encode('ok')));
    await delete(probe);
  }

  @override
  Future<List<RemoteFile>> list(String prefix) async {
    final start = normalizeRemotePath(prefix);
    final result = <RemoteFile>[];
    await _walk(start, result);
    result.sort((a, b) => a.path.compareTo(b.path));
    return result;
  }

  Future<void> _walk(String dir, List<RemoteFile> out) async {
    final url = _url(dir, dir: true);
    final r = await _send(
      'PROPFIND',
      url,
      headers: {'Depth': '1', 'Content-Type': 'application/xml'},
      body: utf8.encode(
        '<?xml version="1.0"?><d:propfind xmlns:d="DAV:"><d:prop>'
        '<d:resourcetype/><d:getcontentlength/><d:getlastmodified/>'
        '</d:prop></d:propfind>',
      ),
    );
    if (r.status == 404) return;
    _check(r, tr('liste de {dir}', {'dir': dir}));
    final doc = XmlDocument.parse(utf8.decode(r.body));
    final selfPath = Uri.decodeFull(url.path);
    final subdirs = <String>[];
    for (final resp in doc.findAllElements('response', namespaceUri: 'DAV:')) {
      final href = resp.getElement('href', namespaceUri: 'DAV:')?.innerText;
      if (href == null) continue;
      final hrefPath = Uri.decodeFull(Uri.parse(href).path);
      if (_trim(hrefPath) == _trim(selfPath)) continue;
      final name = _trim(hrefPath).split('/').last;
      final rel = dir.isEmpty ? name : '$dir/$name';
      final isDir = resp
          .findAllElements('collection', namespaceUri: 'DAV:')
          .isNotEmpty;
      if (isDir) {
        subdirs.add(rel);
        continue;
      }
      if (name.endsWith('.tmp') || name.startsWith('.essai-')) continue;
      final len = resp
          .findAllElements('getcontentlength', namespaceUri: 'DAV:')
          .firstOrNull
          ?.innerText;
      final mod = resp
          .findAllElements('getlastmodified', namespaceUri: 'DAV:')
          .firstOrNull
          ?.innerText;
      out.add(
        RemoteFile(
          path: rel,
          size: int.tryParse(len ?? '') ?? 0,
          modified: mod == null ? null : _parseHttpDate(mod),
        ),
      );
    }
    for (final d in subdirs) {
      await _walk(d, out);
    }
  }

  static String _trim(String p) =>
      p.endsWith('/') ? p.substring(0, p.length - 1) : p;

  static DateTime? _parseHttpDate(String s) {
    try {
      return HttpDate.parse(s);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<Uint8List?> read(String path) async {
    final r = await _send('GET', _url(path));
    if (r.status == 404) return null;
    _check(r, tr('lecture de {path}', {'path': path}));
    return r.body;
  }

  @override
  Future<void> write(String path, Uint8List data) async {
    final p = normalizeRemotePath(path);
    final slash = p.lastIndexOf('/');
    if (slash > 0) {
      await _mkdirs(p.substring(0, slash));
    } else {
      await _mkdirs('');
    }
    final tmp = '$p.${const Uuid().v4().substring(0, 8)}.tmp';
    final put = await _send(
      'PUT',
      _url(tmp),
      headers: {'Content-Type': 'application/octet-stream'},
      body: data,
    );
    _check(put, tr('écriture de {p}', {'p': p}));
    final move = await _send(
      'MOVE',
      _url(tmp),
      headers: {'Destination': _url(p).toString(), 'Overwrite': 'T'},
    );
    if (move.status >= 300) {
      await _send('DELETE', _url(tmp));
    }
    _check(move, tr('écriture de {p}', {'p': p}));
  }

  @override
  Future<void> delete(String path) async {
    final r = await _send('DELETE', _url(path));
    _check(r, tr('suppression de {path}', {'path': path}), ok: [404]);
  }

  void close() => _http.close(force: true);
}

class _Response {
  _Response(this.status, this.body);
  final int status;
  final Uint8List body;
}
