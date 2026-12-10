import 'dart:io';

import 'package:taches_memos/l10n/tr.dart';

import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'storage_backend.dart';

/// Stockage dans un dossier local.
///
/// Sert aux tests et à une variante simple sur PC : un dossier OneDrive,
/// Nextcloud ou autre déjà synchronisé par le système.
class LocalFolderBackend extends StorageBackend {
  LocalFolderBackend(this.root);

  final String root;

  @override
  String get displayName => tr('Dossier local');

  String _abs(String path) =>
      p.joinAll([root, ...normalizeRemotePath(path).split('/')]);

  @override
  Future<void> checkConnection() async {
    final dir = Directory(root);
    if (!await dir.exists()) {
      throw StorageException(
        tr('Le dossier {root} n\'existe pas.', {'root': root}),
      );
    }
    final probe = File(p.join(root, '.test-ecriture'));
    try {
      await probe.writeAsString('ok');
      await probe.delete();
    } on FileSystemException catch (e) {
      throw StorageException(
        tr('Le dossier {root} n\'est pas accessible en écriture.', {
          'root': root,
        }),
        e,
      );
    }
  }

  @override
  Future<List<RemoteFile>> list(String prefix) async {
    final dir = Directory(_abs(prefix));
    if (!await dir.exists()) return [];
    final result = <RemoteFile>[];
    await for (final e in dir.list(recursive: true)) {
      if (e is! File || p.basename(e.path).endsWith('.tmp')) continue;
      final stat = await e.stat();
      result.add(
        RemoteFile(
          path: p.split(p.relative(e.path, from: root)).join('/'),
          size: stat.size,
          modified: stat.modified,
        ),
      );
    }
    result.sort((a, b) => a.path.compareTo(b.path));
    return result;
  }

  @override
  Future<Uint8List?> read(String path) async {
    final f = File(_abs(path));
    return await f.exists() ? f.readAsBytes() : null;
  }

  @override
  Future<void> write(String path, Uint8List data) async {
    final target = File(_abs(path));
    await target.parent.create(recursive: true);
    final tmp = File('${target.path}.tmp');
    await tmp.writeAsBytes(data, flush: true);
    await tmp.rename(target.path);
  }

  @override
  Future<void> delete(String path) async {
    final f = File(_abs(path));
    if (await f.exists()) await f.delete();
  }
}
