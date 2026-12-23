import 'dart:async';

import 'package:taches_memos/l10n/tr.dart';

import 'dart:convert';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import 'storage_backend.dart';

/// Paramètres d'une connexion SFTP.
class SftpSettings {
  const SftpSettings({
    required this.host,
    this.port = 22,
    required this.username,
    required this.remoteDir,
    this.password,
    this.privateKeyPem,
    this.privateKeyPassphrase,
    this.hostKeyFingerprint,
  });

  final String host;
  final int port;
  final String username;

  /// Dossier de l'espace sur le serveur, par exemple `taches-memos`
  /// (relatif au dossier de connexion) ou `/home/utilisateur/taches-memos`.
  /// Sur un hébergement web, il doit être hors du dossier public (`www`).
  final String remoteDir;

  final String? password;
  final String? privateKeyPem;
  final String? privateKeyPassphrase;

  /// Empreinte SHA-256 de la clé du serveur, mémorisée à la première
  /// connexion. Une empreinte différente ensuite bloque la connexion.
  final String? hostKeyFingerprint;
}

/// Connecteur SFTP (connecteur principal, par exemple un hébergement OVH).
///
/// Aucun programme n'est installé sur le serveur : l'application y dépose et
/// lit seulement des fichiers chiffrés, dans [SftpSettings.remoteDir].
class SftpBackend extends StorageBackend {
  SftpBackend(this.settings, {this.onNewHostKey, this.timeout});

  final SftpSettings settings;
  final Duration? timeout;

  /// Appelé à la première connexion avec l'empreinte du serveur, pour
  /// qu'elle soit mémorisée.
  final void Function(String fingerprint)? onNewHostKey;

  SSHClient? _client;
  SftpClient? _sftp;
  String? _seenFingerprint;

  @override
  String get displayName => 'SFTP';

  /// Empreinte vue lors de la dernière connexion.
  String? get seenFingerprint => _seenFingerprint;

  Future<SftpClient> _connect() async {
    // Connexion fermée par le serveur pendant l'inactivité (appli en
    // arrière-plan, PC en veille) : on en ouvre une nouvelle.
    if (_client?.isClosed ?? false) await close();
    if (_sftp != null) return _sftp!;
    final s = settings;
    final SSHSocket socket;
    try {
      socket = await SSHSocket.connect(
        s.host,
        s.port,
        timeout: timeout ?? const Duration(seconds: 15),
      );
    } catch (e) {
      throw StorageException(
        tr(
          'Impossible de joindre {host}:{port}. Vérifiez l\'adresse, le port et la connexion Internet.',
          {'host': s.host, 'port': s.port},
        ),
        e,
      );
    }

    final identities = <SSHKeyPair>[];
    if (s.privateKeyPem != null && s.privateKeyPem!.trim().isNotEmpty) {
      try {
        identities.addAll(
          SSHKeyPair.fromPem(s.privateKeyPem!, s.privateKeyPassphrase),
        );
      } catch (e) {
        socket.destroy();
        throw StorageException(
          tr('Clé privée illisible ou mot de passe de clé incorrect.'),
          e,
        );
      }
    }

    var hostKeyRejected = false;
    final client = SSHClient(
      socket,
      username: s.username,
      identities: identities.isEmpty ? null : identities,
      onPasswordRequest: s.password == null ? null : () => s.password,
      onVerifyHostKey: (type, fingerprint) {
        final fp = base64Encode(fingerprint);
        _seenFingerprint = fp;
        if (s.hostKeyFingerprint == null) {
          onNewHostKey?.call(fp);
          return true;
        }
        if (s.hostKeyFingerprint == fp) return true;
        hostKeyRejected = true;
        return false;
      },
    );
    try {
      await client.authenticated;
      _client = client;
      _sftp = await client.sftp();
      return _sftp!;
    } catch (e) {
      client.close();
      if (hostKeyRejected) {
        throw StorageException(
          tr(
            'L\'identité du serveur a changé depuis la première connexion. Connexion bloquée par sécurité. Si le changement est normal (changement d\'hébergement), reconfigurez le compte.',
          ),
          e,
        );
      }
      if (e is SSHAuthError || e is SSHAuthFailError) {
        throw StorageException(
          tr('Identifiant, mot de passe ou clé refusés par le serveur.'),
          e,
        );
      }
      throw StorageException(
        tr('Connexion SFTP impossible : {e}', {'e': e}),
        e,
      );
    }
  }

  /// Essais : ferme le canal SFTP comme le fait un serveur après une
  /// période d'inactivité, sans que l'appli en soit prévenue.
  @visibleForTesting
  void simulateServerClosedChannel() => _sftp?.close();

  /// Ferme la connexion. Elle sera rouverte à la prochaine opération.
  Future<void> close() async {
    _sftp?.close();
    _client?.close();
    _sftp = null;
    _client = null;
  }

  String _abs(String path) {
    final root = settings.remoteDir.replaceAll(RegExp(r'/+$'), '');
    final rel = normalizeRemotePath(path);
    if (root.isEmpty) return rel.isEmpty ? '.' : rel;
    return rel.isEmpty ? root : '$root/$rel';
  }

  Future<T> _guard<T>(
    Future<T> Function(SftpClient sftp) op, {
    String? check,
  }) async {
    // Chemin vérifié avant toute connexion.
    if (check != null) normalizeRemotePath(check);
    // Une connexion gardée d'une synchro précédente peut avoir été fermée
    // par le serveur sans que l'appli le sache encore (« SFTP channel
    // closed », 21-23/12/2026 : 16 synchros sur 100). Dans ce cas, on se
    // reconnecte et on refait l'opération une fois, sans erreur affichée.
    // Les opérations peuvent être refaites sans risque : l'écriture passe
    // par un fichier temporaire tronqué puis renommé.
    var reused = _sftp != null;
    while (true) {
      final sftp = await _connect();
      try {
        return await op(sftp);
      } on StorageException {
        rethrow;
      } on SftpStatusError catch (e) {
        throw StorageException(
          tr('Erreur SFTP : {message}', {'message': e.message}),
          e,
        );
      } catch (e) {
        // Connexion probablement perdue : on la rouvrira.
        await close();
        if (reused) {
          reused = false;
          continue;
        }
        throw StorageException(
          tr('Erreur pendant l\'échange SFTP : {e}', {'e': e}),
          e,
        );
      }
    }
  }

  static bool _isNoSuchFile(Object e) =>
      e is SftpStatusError && e.code == SftpStatusCode.noSuchFile;

  Future<bool> _exists(SftpClient sftp, String abs) async {
    try {
      await sftp.stat(abs);
      return true;
    } catch (e) {
      if (_isNoSuchFile(e)) return false;
      rethrow;
    }
  }

  /// Crée [abs] et ses dossiers parents s'ils n'existent pas.
  Future<void> _mkdirs(SftpClient sftp, String abs) async {
    final absolute = abs.startsWith('/');
    final parts = abs.split('/').where((p) => p.isNotEmpty).toList();
    var current = absolute ? '' : '.';
    for (final part in parts) {
      current = absolute
          ? '$current/$part'
          : (current == '.' ? part : '$current/$part');
      if (!await _exists(sftp, current)) {
        try {
          await sftp.mkdir(current);
        } catch (e) {
          // Un autre appareil a pu créer le dossier entre-temps.
          if (!await _exists(sftp, current)) rethrow;
        }
      }
    }
  }

  @override
  Future<void> checkConnection() => _guard((sftp) async {
    final root = _abs('');
    await _mkdirs(sftp, root);
    final probe = '$root/.test-ecriture';
    final f = await sftp.open(
      probe,
      mode:
          SftpFileOpenMode.create |
          SftpFileOpenMode.write |
          SftpFileOpenMode.truncate,
    );
    await f.writeBytes(Uint8List.fromList(utf8.encode('ok')));
    await f.close();
    await sftp.remove(probe);
  });

  @override
  Future<List<RemoteFile>> list(String prefix) =>
      _guard(check: prefix, (sftp) async {
        final rootLen = _abs('').length + 1;
        final start = _abs(prefix);
        final result = <RemoteFile>[];
        Future<void> walk(String dir) async {
          final List<SftpName> names;
          try {
            names = await sftp.listdir(dir);
          } catch (e) {
            if (_isNoSuchFile(e)) return;
            rethrow;
          }
          for (final n in names) {
            if (n.filename == '.' || n.filename == '..') continue;
            final full = '$dir/${n.filename}';
            if (n.attr.isDirectory) {
              await walk(full);
            } else if (!n.filename.endsWith('.tmp')) {
              final mtime = n.attr.modifyTime;
              result.add(
                RemoteFile(
                  path: _abs('') == '.' ? full : full.substring(rootLen),
                  size: n.attr.size ?? 0,
                  modified: mtime == null
                      ? null
                      : DateTime.fromMillisecondsSinceEpoch(mtime * 1000),
                ),
              );
            }
          }
        }

        await walk(start);
        result.sort((a, b) => a.path.compareTo(b.path));
        return result;
      });

  @override
  Future<Uint8List?> read(String path) => _guard(check: path, (sftp) async {
    final SftpFile f;
    try {
      f = await sftp.open(_abs(path));
    } catch (e) {
      if (_isNoSuchFile(e)) return null;
      rethrow;
    }
    try {
      return await f.readBytes();
    } finally {
      await f.close();
    }
  });

  @override
  Future<void> write(String path, Uint8List data) =>
      _guard(check: path, (sftp) async {
        final target = _abs(path);
        final slash = target.lastIndexOf('/');
        if (slash > 0) await _mkdirs(sftp, target.substring(0, slash));
        final tmp = '$target.tmp';
        final f = await sftp.open(
          tmp,
          mode:
              SftpFileOpenMode.create |
              SftpFileOpenMode.write |
              SftpFileOpenMode.truncate,
        );
        try {
          await f.writeBytes(data);
        } finally {
          await f.close();
        }
        try {
          await sftp.rename(tmp, target);
        } catch (_) {
          // Serveur sans renommage avec remplacement : on supprime d'abord.
          if (await _exists(sftp, target)) await sftp.remove(target);
          await sftp.rename(tmp, target);
        }
      });

  @override
  Future<void> delete(String path) => _guard(check: path, (sftp) async {
    try {
      await sftp.remove(_abs(path));
    } catch (e) {
      if (!_isNoSuchFile(e)) rethrow;
    }
  });
}
