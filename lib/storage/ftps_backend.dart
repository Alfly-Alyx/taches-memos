import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:taches_memos/l10n/tr.dart';
import 'package:uuid/uuid.dart';

import 'storage_backend.dart';
import 'tls_trust.dart';

/// Paramètres d'un espace FTPS (FTP chiffré par TLS).
class FtpsSettings {
  const FtpsSettings({
    required this.host,
    this.port = 21,
    required this.username,
    required this.password,
    this.remoteDir = 'taches-memos',
    this.implicitTls = false,
    this.trustedCertificate,
  });

  final String host;
  final int port;
  final String username;
  final String password;

  /// Dossier de l'espace : relatif au dossier d'arrivée de l'utilisateur,
  /// ou absolu s'il commence par « / ».
  final String remoteDir;

  /// TLS dès la connexion (FTPS « implicite », port 990 en général) ; sinon
  /// AUTH TLS sur une connexion ordinaire (« explicite », port 21).
  final bool implicitTls;

  /// Empreinte SHA-256 d'un certificat auto-signé accepté par l'utilisateur.
  final String? trustedCertificate;
}

/// Connecteur FTPS : commandes et données chiffrées (PROT P), mode passif.
///
/// Écriture atomique : envoi dans un fichier temporaire, puis RNFR/RNTO.
///
/// Limite : Dart ne sait pas reprendre la session TLS de la connexion de
/// commande sur la connexion de données. Les serveurs qui l'exigent
/// (vsftpd avec `require_ssl_reuse`, ProFTPD, FileZilla Server par défaut)
/// refusent les transferts : un message l'explique.
class FtpsBackend implements StorageBackend {
  FtpsBackend(
    this.settings, {
    this.timeout = const Duration(seconds: 30),
    this.transferTimeout = const Duration(minutes: 2),
  }) : _pin = CertificatePin(settings.trustedCertificate);

  final FtpsSettings settings;
  final Duration timeout;
  final Duration transferTimeout;
  final CertificatePin _pin;

  _Session? _session;
  Future<void> _lock = Future.value();
  final Set<String> _knownDirs = {};

  @override
  String get displayName => 'FTPS';

  @override
  bool get isExperimental => false;

  /// Racine de l'espace, sans « / » final ; vide = dossier d'arrivée.
  String get _root {
    final dir = settings.remoteDir.trim().replaceAll('\\', '/');
    final abs = dir.startsWith('/');
    final rel = normalizeRemotePath(dir);
    return abs ? '/$rel' : rel;
  }

  String _abs(String path) {
    final p = normalizeRemotePath(path);
    final root = _root;
    if (p.isEmpty) return root.isEmpty ? '.' : root;
    if (root.isEmpty) return p;
    return root == '/' ? '/$p' : '$root/$p';
  }

  // ------------------------------------------------------------ Session

  /// Exécute [action] seule sur la connexion (FTP ne traite qu'une commande
  /// à la fois). Connexion coupée par le serveur (inactivité) : une seule
  /// reconnexion, puis nouvel essai.
  Future<T> _run<T>(Future<T> Function(_Session s) action) {
    final result = _lock.then((_) async {
      for (var attempt = 0; ; attempt++) {
        final s = _session ??= await _open();
        try {
          return await action(s);
        } on _ConnectionLost catch (e) {
          await _drop();
          if (attempt > 0) {
            throw StorageException(tr('Connexion au serveur perdue.'), e);
          }
        } catch (_) {
          if (s.broken) await _drop();
          rethrow;
        }
      }
    });
    _lock = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<void> _drop() async {
    final s = _session;
    _session = null;
    s?.destroy();
  }

  Future<_Session> _open() async {
    final host = settings.host.trim();
    Socket socket;
    _pin.rejected = null;
    try {
      socket = settings.implicitTls
          ? await SecureSocket.connect(
              host,
              settings.port,
              onBadCertificate: _pin.accept,
              timeout: timeout,
            )
          : await Socket.connect(host, settings.port, timeout: timeout);
    } on TlsException catch (e) {
      throw _pin.handshakeError(host, e);
    } on SocketException catch (e) {
      throw StorageException(
        tr(
          'Serveur injoignable ({host}). Vérifiez l\'adresse et la connexion.',
          {'host': host},
        ),
        e,
      );
    }
    var s = _Session(socket, timeout);
    try {
      final hello = await s.reply();
      if (hello.code != 220) {
        throw StorageException(
          tr('Le serveur refuse la connexion : {v}', {'v': hello.text}),
        );
      }
      if (!settings.implicitTls) {
        final auth = await s.command('AUTH TLS');
        if (auth.code != 234) {
          throw StorageException(
            tr(
              'Le serveur ne propose pas FTPS (AUTH TLS refusé : {v}). Essayez le mode implicite (port 990), ou SFTP.',
              {'v': auth.text},
            ),
          );
        }
        s = await s.upgrade(host, _pin);
      }
      final user = await s.command('USER ${settings.username}');
      var login = user;
      if (user.code == 331) {
        login = await s.command('PASS ${settings.password}');
      }
      if (login.code != 230 && login.code != 202) {
        throw StorageException(
          login.code == 530
              ? tr('Identifiant ou mot de passe refusé.')
              : tr('Connexion refusée par le serveur : {v}', {'v': login.text}),
        );
      }
      await s.expect('PBSZ 0', [200]);
      final prot = await s.command('PROT P');
      if (prot.code != 200) {
        throw StorageException(
          tr('Le serveur refuse de chiffrer les transferts (PROT P : {v}).', {
            'v': prot.text,
          }),
        );
      }
      await s.expect('TYPE I', [200]);
      // Noms de fichiers en UTF-8 (sans effet si non pris en charge).
      await s.command('OPTS UTF8 ON');
      return s;
    } on TlsException catch (e) {
      s.destroy();
      throw _pin.handshakeError(host, e);
    } catch (_) {
      s.destroy();
      rethrow;
    }
  }

  /// Ouvre la connexion de données (mode passif), envoie [cmd] et renvoie
  /// la connexion chiffrée. Si le serveur répond par l'un des codes
  /// d'erreur [missing], renvoie `null` et ce code.
  Future<(SecureSocket?, int)> _data(
    _Session s,
    String cmd, {
    List<int> missing = const [],
  }) async {
    final host = settings.host.trim();
    var port = await _passivePort(s);
    Socket raw;
    try {
      raw = await Socket.connect(host, port, timeout: timeout);
    } on SocketException catch (e) {
      throw StorageException(
        tr(
          'Connexion de données impossible ({host}:{port}). Un pare-feu bloque peut-être le mode passif.',
          {'host': host, 'port': port},
        ),
        e,
      );
    }
    // Comme les clients courants (curl, ftplib), le chiffrement de la
    // connexion de données commence après la réponse 1xx du serveur.
    final r = await s.command(cmd);
    if (r.code == 125 || r.code == 150) {
      _pin.rejected = null;
      try {
        final tls = await SecureSocket.secure(
          raw,
          host: host,
          onBadCertificate: _pin.accept,
        ).timeout(timeout);
        return (tls, r.code);
      } on TlsException catch (e) {
        raw.destroy();
        s.broken = true;
        if (_pin.rejected != null) throw _pin.handshakeError(host, e);
        throw StorageException(_reuseMessage(), e);
      } on TimeoutException catch (e) {
        raw.destroy();
        s.broken = true;
        throw StorageException(_reuseMessage(), e);
      }
    }
    raw.destroy();
    // Certains serveurs (pyftpdlib) avaient déjà accepté la connexion de
    // données et commencé le chiffrement : la fermer provoque une réponse
    // de plus (« 522 SSL handshake failed »), à écarter.
    await s.discardStray(const Duration(milliseconds: 400));
    if (missing.contains(r.code)) return (null, r.code);
    if (_needsSessionReuse(r)) throw StorageException(_reuseMessage());
    throw StorageException(
      tr('Erreur du serveur ({status}) : {what}.', {
        'status': r.code,
        'what': r.text,
      }),
    );
  }

  static bool _needsSessionReuse(_Reply r) =>
      (r.code == 425 || r.code == 450 || r.code == 522 || r.code == 534) &&
      RegExp(r'session|reuse|resum', caseSensitive: false).hasMatch(r.text);

  String _reuseMessage() => tr(
    'Le serveur FTPS exige la reprise de la session TLS sur les transferts, ce que l\'application ne sait pas faire. Désactivez cette exigence sur le serveur (vsftpd : require_ssl_reuse=NO ; ProFTPD : TLSOptions NoSessionReuseRequired ; FileZilla Server : décocher la reprise de session), ou utilisez SFTP ou WebDAV.',
  );

  Future<int> _passivePort(_Session s) async {
    final e = await s.command('EPSV');
    if (e.code == 229) {
      final m = RegExp(r'\|\|\|(\d+)\|').firstMatch(e.text);
      if (m != null) return int.parse(m[1]!);
    }
    final p = await s.command('PASV');
    if (p.code == 227) {
      final m = RegExp(r'(\d+),\s*(\d+),\s*(\d+),\s*(\d+),\s*(\d+),\s*(\d+)')
          .firstMatch(p.text);
      // L'adresse annoncée est ignorée (souvent privée derrière un NAT) :
      // on se connecte au même serveur que la connexion de commande.
      if (m != null) return int.parse(m[5]!) * 256 + int.parse(m[6]!);
    }
    throw StorageException(
      tr('Le serveur refuse le mode passif : {v}', {'v': p.text}),
    );
  }

  /// Fin d'un transfert : réponse 226 ou 250 attendue.
  Future<void> _finish(_Session s, String what) async {
    final r = await s.reply(transferTimeout);
    if (r.code == 226 || r.code == 250) return;
    if (_needsSessionReuse(r)) throw StorageException(_reuseMessage());
    throw StorageException(
      tr('Erreur du serveur ({status}) : {what}.', {
        'status': r.code,
        'what': '$what : ${r.text}',
      }),
    );
  }

  /// Reçoit le contenu d'une connexion de données.
  ///
  /// Dart ignore l'alerte TLS « close_notify » : il ne voit la fin qu'à la
  /// fermeture TCP. Or certains serveurs (vsftpd) attendent notre fermeture
  /// avant de fermer la leur. Quand la taille est connue ([length]), on
  /// ferme dès que tout est arrivé ; sinon on attend la fermeture du
  /// serveur (pyftpdlib, ProFTPD…).
  Future<Uint8List> _receive(
    _Session s,
    SecureSocket data,
    String what, {
    int? length,
  }) async {
    final b = BytesBuilder(copy: false);
    final complete = Completer<void>();
    late final StreamSubscription<Uint8List> sub;
    sub = data.listen(
      (chunk) {
        b.add(chunk);
        if (length != null && b.length >= length && !complete.isCompleted) {
          complete.complete();
        }
      },
      onError: (Object e) {
        if (!complete.isCompleted) complete.completeError(e);
      },
      onDone: () {
        if (!complete.isCompleted) complete.complete();
      },
      cancelOnError: true,
    );
    if (length == 0) complete.complete();
    try {
      await complete.future.timeout(transferTimeout);
    } on TimeoutException catch (e) {
      s.broken = true;
      throw StorageException(tr('Le serveur ne répond pas.'), e);
    } on Object catch (e) {
      throw await _dataFailure(s, e);
    } finally {
      unawaited(sub.cancel());
      data.destroy();
    }
    await _finish(s, what);
    final bytes = b.takeBytes();
    if (length != null && bytes.length != length) {
      throw StorageException(
        tr('Transfert incomplet ({p} : {v} octets reçus sur {n}).', {
          'p': what,
          'v': bytes.length,
          'n': length,
        }),
      );
    }
    return bytes;
  }

  /// Échec sur la connexion de données : la réponse du serveur sur la
  /// connexion de commande l'explique souvent (reprise de session TLS).
  Future<StorageException> _dataFailure(_Session s, Object e) async {
    s.broken = true;
    try {
      final r = await s.reply(const Duration(seconds: 5));
      if (_needsSessionReuse(r)) return StorageException(_reuseMessage(), e);
      return StorageException(
        tr('Erreur du serveur ({status}) : {what}.', {
          'status': r.code,
          'what': r.text,
        }),
        e,
      );
    } on Object {
      return StorageException(tr('Connexion au serveur perdue.'), e);
    }
  }

  // ------------------------------------------------------- Dossiers

  /// Crée la racine de l'espace et les dossiers de [dir] s'ils manquent.
  Future<void> _mkdirs(_Session s, String dir) async {
    final root = _root;
    final absolute = root.startsWith('/');
    final segments = [
      ...root.split('/').where((p) => p.isNotEmpty),
      ...normalizeRemotePath(dir).split('/').where((p) => p.isNotEmpty),
    ];
    var cur = '';
    for (final seg in segments) {
      cur = cur.isEmpty ? seg : '$cur/$seg';
      final path = absolute ? '/$cur' : cur;
      if (_knownDirs.contains(path)) continue;
      final r = await s.command('MKD $path');
      // 550 : existe déjà (ou refus, visible à l'écriture qui suit).
      if (r.code != 257 && r.code != 550 && r.code != 521) {
        throw StorageException(
          tr('Erreur du serveur ({status}) : {what}.', {
            'status': r.code,
            'what': tr('création du dossier {dir}', {'dir': path}),
          }),
        );
      }
      _knownDirs.add(path);
    }
  }

  // ------------------------------------------------------- Interface

  @override
  Future<void> checkConnection() async {
    await _run((s) => _mkdirs(s, ''));
    final probe = '.essai-${const Uuid().v4()}';
    await write(probe, Uint8List.fromList(utf8.encode('ok')));
    final back = await read(probe);
    await delete(probe);
    if (back == null || utf8.decode(back) != 'ok') {
      throw StorageException(
        tr('Le fichier d\'essai n\'a pas pu être relu sur le serveur.'),
      );
    }
  }

  @override
  Future<List<RemoteFile>> list(String prefix) => _run((s) async {
    final out = <RemoteFile>[];
    await _walk(s, normalizeRemotePath(prefix), out);
    out.sort((a, b) => a.path.compareTo(b.path));
    return out;
  });

  Future<void> _walk(_Session s, String dir, List<RemoteFile> out) async {
    final entries = await _listDir(s, dir);
    if (entries == null) return;
    final subdirs = <String>[];
    for (final e in entries) {
      final rel = dir.isEmpty ? e.name : '$dir/${e.name}';
      if (e.isDir) {
        subdirs.add(rel);
        continue;
      }
      if (e.name.endsWith('.tmp') || e.name.startsWith('.essai-')) continue;
      out.add(RemoteFile(path: rel, size: e.size, modified: e.modified));
    }
    for (final d in subdirs) {
      await _walk(s, d, out);
    }
  }

  bool? _mlsd;
  bool? _stat;

  /// Contenu d'un dossier, `null` s'il n'existe pas.
  ///
  /// D'abord STAT, qui renvoie la liste sur la connexion de commande : pas
  /// de connexion de données à chiffrer, et pas d'attente de fin (voir
  /// [_receive]). Sinon MLSD, puis LIST.
  Future<List<FtpEntry>?> _listDir(_Session s, String dir) async {
    final path = _abs(dir);
    if (_stat != false) {
      final r = await s.command('STAT $path');
      // 213/212 : état du fichier ou du dossier demandé. 211 : état
      // général du serveur, donc chemin ignoré.
      if (r.code == 213 || r.code == 212) {
        _stat = true;
        return parseList(r.text);
      }
      // 450/550 : chemin introuvable. Le reste (211, 500-504) : STAT
      // avec chemin non pris en charge.
      if (r.code == 450 || r.code == 550) return null;
      _stat = false;
    }
    if (_mlsd != false) {
      final (data, code) = await _data(
        s,
        'MLSD $path',
        missing: [500, 501, 502, 504, 450, 550],
      );
      if (data != null) {
        _mlsd = true;
        final text = utf8.decode(
          await _receive(s, data, path),
          allowMalformed: true,
        );
        return parseMlsd(text);
      }
      // 450/550 : dossier absent ; 500-504 : MLSD non pris en charge.
      if (code == 450 || code == 550) return null;
      _mlsd = false;
    }
    final (data, _) = await _data(s, 'LIST -a $path', missing: [450, 550]);
    if (data == null) return null;
    final text = utf8.decode(
      await _receive(s, data, path),
      allowMalformed: true,
    );
    return parseList(text);
  }

  @override
  Future<Uint8List?> read(String path) => _run((s) async {
    final p = _abs(path);
    // Taille connue : la lecture s'arrête d'elle-même (voir _receive).
    final size = await s.command('SIZE $p');
    if (size.code == 550 || size.code == 450) return null;
    final length = size.code == 213 ? int.tryParse(size.text.trim()) : null;
    final (data, _) = await _data(s, 'RETR $p', missing: [450, 550]);
    if (data == null) return null;
    return _receive(
      s,
      data,
      tr('lecture de {path}', {'path': path}),
      length: length,
    );
  });

  @override
  Future<void> write(String path, Uint8List data) => _run((s) async {
    final p = normalizeRemotePath(path);
    final slash = p.lastIndexOf('/');
    await _mkdirs(s, slash > 0 ? p.substring(0, slash) : '');
    final what = tr('écriture de {p}', {'p': p});
    final tmp = _abs('$p.${const Uuid().v4().substring(0, 8)}.tmp');
    final (out, _) = await _data(s, 'STOR $tmp');
    try {
      // Dart ne sait pas envoyer l'alerte TLS « close_notify » : la fin de
      // l'envoi est signalée par la seule fermeture TCP, que Dart fait après
      // avoir tout écrit. On attend alors que le serveur ferme de son côté
      // (ou réponde par une alerte), puis on libère la connexion. Les
      // serveurs récents (vsftpd avec OpenSSL 3) répondent 426 tout en
      // gardant le fichier complet : la taille reçue tranche, plus bas.
      final closed = Completer<void>();
      out!.listen(
        (_) {},
        onError: (Object _) {
          if (!closed.isCompleted) closed.complete();
        },
        onDone: () {
          if (!closed.isCompleted) closed.complete();
        },
        cancelOnError: true,
      );
      out.add(data);
      await out.close().timeout(transferTimeout);
      await closed.future.timeout(transferTimeout, onTimeout: () {});
    } on Object catch (e) {
      out?.destroy();
      throw await _dataFailure(s, e);
    } finally {
      out?.destroy();
    }
    final end = await s.reply(transferTimeout);
    final clean = end.code == 226 || end.code == 250;
    if (!clean && end.code != 426 && end.code != 451) {
      // vsftpd coupe la connexion après « 522 … session reuse required ».
      if (_needsSessionReuse(end)) {
        s.broken = true;
        throw StorageException(_reuseMessage());
      }
      await s.command('DELE $tmp');
      throw StorageException(
        tr('Erreur du serveur ({status}) : {what}.', {
          'status': end.code,
          'what': '$what : ${end.text}',
        }),
      );
    }
    // Envoi tronqué (connexion coupée) : refusé. Sans fin propre, la
    // taille doit pouvoir être vérifiée.
    final size = await s.command('SIZE $tmp');
    final got = size.code == 213 ? int.tryParse(size.text.trim()) : null;
    if ((got != null && got != data.length) || (got == null && !clean)) {
      await s.command('DELE $tmp');
      throw StorageException(
        tr('Envoi incomplet de {p} ({v} octets reçus sur {n}).', {
          'p': p,
          'v': got ?? '?',
          'n': data.length,
        }),
      );
    }
    final target = _abs(p);
    if (!await _rename(s, tmp, target)) {
      // Certains serveurs refusent de renommer sur un fichier existant.
      await s.command('DELE $target');
      if (!await _rename(s, tmp, target)) {
        await s.command('DELE $tmp');
        throw StorageException(
          tr('Erreur du serveur ({status}) : {what}.', {
            'status': 'RNTO',
            'what': what,
          }),
        );
      }
    }
  });

  Future<bool> _rename(_Session s, String from, String to) async {
    final a = await s.command('RNFR $from');
    if (a.code != 350) return false;
    final b = await s.command('RNTO $to');
    return b.code == 250;
  }

  @override
  Future<void> delete(String path) => _run((s) async {
    final r = await s.command('DELE ${_abs(path)}');
    if (r.code == 250 || r.code == 550 || r.code == 450) return;
    throw StorageException(
      tr('Erreur du serveur ({status}) : {what}.', {
        'status': r.code,
        'what': tr('suppression de {path}', {'path': path}),
      }),
    );
  });

  /// Tests : coupe la connexion comme le ferait un serveur après une
  /// longue inactivité.
  @visibleForTesting
  Future<void> debugDropConnection() async => _session?.socket.destroy();

  Future<void> close() async {
    final s = _session;
    _session = null;
    if (s == null) return;
    try {
      await s.command('QUIT').timeout(const Duration(seconds: 3));
    } catch (_) {}
    s.destroy();
  }
}

// ------------------------------------------------------------ Analyse

/// Élément d'un dossier FTP.
class FtpEntry {
  FtpEntry(this.name, {required this.isDir, this.size = 0, this.modified});
  final String name;
  final bool isDir;
  final int size;
  final DateTime? modified;
}

/// Réponse MLSD : `type=file;size=12;modify=20261211103000; nom`.
List<FtpEntry> parseMlsd(String text) {
  final out = <FtpEntry>[];
  for (final line in const LineSplitter().convert(text)) {
    final sp = line.indexOf(' ');
    if (sp < 0) continue;
    final name = line.substring(sp + 1);
    final facts = <String, String>{};
    for (final f in line.substring(0, sp).split(';')) {
      final eq = f.indexOf('=');
      if (eq > 0) facts[f.substring(0, eq).toLowerCase()] = f.substring(eq + 1);
    }
    final type = facts['type']?.toLowerCase() ?? '';
    if (type == 'cdir' || type == 'pdir' || name == '.' || name == '..') {
      continue;
    }
    out.add(
      FtpEntry(
        name,
        isDir: type == 'dir' || type.startsWith('os.unix=slink'),
        size: int.tryParse(facts['size'] ?? '') ?? 0,
        modified: _mlsdTime(facts['modify']),
      ),
    );
  }
  return out;
}

DateTime? _mlsdTime(String? v) {
  if (v == null || v.length < 14) return null;
  final n = int.tryParse;
  final y = n(v.substring(0, 4)), mo = n(v.substring(4, 6));
  final d = n(v.substring(6, 8)), h = n(v.substring(8, 10));
  final mi = n(v.substring(10, 12)), s = n(v.substring(12, 14));
  if ([y, mo, d, h, mi, s].contains(null)) return null;
  return DateTime.utc(y!, mo!, d!, h!, mi!, s!);
}

/// Réponse LIST au format Unix (`-rw-r--r-- 1 u g 12 Dec 11 10:30 nom`).
List<FtpEntry> parseList(String text) {
  final out = <FtpEntry>[];
  final re = RegExp(
    r'^\s*([\-dl])\S*\s+\S+\s+\S+\s+\S+\s+(\d+)\s+\S+\s+\S+\s+\S+\s(.+)$',
  );
  for (final line in const LineSplitter().convert(text)) {
    final m = re.firstMatch(line);
    if (m == null) continue;
    var name = m[3]!;
    if (m[1] == 'l') name = name.split(' -> ').first;
    if (name == '.' || name == '..') continue;
    out.add(FtpEntry(name, isDir: m[1] == 'd', size: int.parse(m[2]!)));
  }
  return out;
}

// ------------------------------------------------- Connexion de commande

class _Reply {
  _Reply(this.code, this.text);
  final int code;
  final String text;

  @override
  String toString() => '$code $text';
}

/// La connexion de commande a été coupée (par exemple après une longue
/// inactivité) : une reconnexion suffit.
class _ConnectionLost implements Exception {
  _ConnectionLost(this.message);
  final String message;
  @override
  String toString() => message;
}

class _Session {
  _Session(this.socket, this.timeout) {
    _sub = socket.listen(
      _onData,
      onError: (Object e) {
        _error = e;
        _wake();
      },
      onDone: () {
        _closed = true;
        _wake();
      },
    );
  }

  final Socket socket;
  final Duration timeout;
  late final StreamSubscription<List<int>> _sub;
  final _pending = <int>[];
  final _lines = Queue<String>();
  Completer<void>? _waiter;
  Object? _error;
  bool _closed = false;

  /// Échange interrompu au milieu : la connexion ne doit plus servir.
  bool broken = false;

  void _onData(List<int> d) {
    for (final b in d) {
      if (b == 10) {
        var line = utf8.decode(_pending, allowMalformed: true);
        if (line.endsWith('\r')) line = line.substring(0, line.length - 1);
        _lines.add(line);
        _pending.clear();
      } else {
        _pending.add(b);
      }
    }
    _wake();
  }

  void _wake() {
    final w = _waiter;
    _waiter = null;
    w?.complete();
  }

  Future<String> _line(Duration t) async {
    while (_lines.isEmpty) {
      if (_error != null || _closed) {
        broken = true;
        throw _ConnectionLost(tr('Connexion au serveur perdue.'));
      }
      _waiter = Completer<void>();
      try {
        await _waiter!.future.timeout(t);
      } on TimeoutException catch (e) {
        broken = true;
        throw StorageException(tr('Le serveur ne répond pas.'), e);
      }
    }
    return _lines.removeFirst();
  }

  /// Lit une réponse complète, sur une ou plusieurs lignes.
  Future<_Reply> reply([Duration? t]) async {
    final first = await _line(t ?? timeout);
    final code = int.tryParse(first.length >= 3 ? first.substring(0, 3) : '');
    if (code == null) {
      broken = true;
      throw StorageException(
        tr('Réponse inattendue du serveur : {v}', {'v': first}),
      );
    }
    final text = StringBuffer(first.length > 4 ? first.substring(4) : '');
    if (first.length > 3 && first[3] == '-') {
      while (true) {
        final l = await _line(t ?? timeout);
        if (l.startsWith('$code ')) {
          text.write('\n${l.substring(4)}');
          break;
        }
        text.write('\n$l');
      }
    }
    // 421 : le serveur ferme la connexion (inactivité, trop de clients).
    if (code == 421) {
      broken = true;
      throw _ConnectionLost(text.toString());
    }
    return _Reply(code, text.toString());
  }

  /// Écarte les réponses arrivées sans commande (voir [FtpsBackend._data]).
  Future<void> discardStray(Duration wait) async {
    await Future<void>.delayed(wait);
    _lines.clear();
  }

  Future<_Reply> command(String cmd) async {
    // Une ligne déjà reçue avant la commande ne peut pas lui répondre.
    _lines.clear();
    if (_closed || _error != null) {
      broken = true;
      throw _ConnectionLost(tr('Connexion au serveur perdue.'));
    }
    try {
      socket.add(utf8.encode('$cmd\r\n'));
    } on Object catch (_) {
      broken = true;
      throw _ConnectionLost(tr('Connexion au serveur perdue.'));
    }
    return reply();
  }

  Future<void> expect(String cmd, List<int> codes) async {
    final r = await command(cmd);
    if (!codes.contains(r.code)) {
      throw StorageException(
        tr('Erreur du serveur ({status}) : {what}.', {
          'status': r.code,
          'what': '${cmd.split(' ').first} : ${r.text}',
        }),
      );
    }
  }

  /// Passe la connexion de commande en TLS, après « 234 » à AUTH TLS.
  Future<_Session> upgrade(String host, CertificatePin pin) async {
    // Pause, pas d'annulation : annuler fermerait la lecture du socket.
    _sub.pause();
    pin.rejected = null;
    final secure = await SecureSocket.secure(
      socket,
      host: host,
      onBadCertificate: pin.accept,
    ).timeout(timeout);
    return _Session(secure, timeout);
  }

  void destroy() {
    unawaited(_sub.cancel());
    socket.destroy();
  }
}
