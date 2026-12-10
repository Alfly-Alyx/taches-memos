import 'dart:typed_data';

import 'package:taches_memos/l10n/tr.dart';

import 'storage_backend.dart';

/// Stockage en mémoire, pour les tests de la synchronisation.
class MemoryBackend extends StorageBackend {
  final Map<String, Uint8List> files = {};

  @override
  String get displayName => tr('Mémoire (test)');

  @override
  Future<void> checkConnection() async {}

  @override
  Future<List<RemoteFile>> list(String prefix) async {
    final norm = normalizeRemotePath(prefix);
    final start = norm.isEmpty ? '' : '$norm/';
    return (files.entries
          .where((e) => e.key.startsWith(start))
          .map((e) => RemoteFile(path: e.key, size: e.value.length))
          .toList())
      ..sort((a, b) => a.path.compareTo(b.path));
  }

  @override
  Future<Uint8List?> read(String path) async =>
      files[normalizeRemotePath(path)];

  @override
  Future<void> write(String path, Uint8List data) async {
    files[normalizeRemotePath(path)] = Uint8List.fromList(data);
  }

  @override
  Future<void> delete(String path) async {
    files.remove(normalizeRemotePath(path));
  }
}
