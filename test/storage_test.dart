import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:taches_memos/storage/local_folder_backend.dart';
import 'package:taches_memos/storage/memory_backend.dart';
import 'package:taches_memos/storage/storage_backend.dart';

Uint8List bytes(String s) => Uint8List.fromList(utf8.encode(s));

/// Même série de vérifications pour chaque connecteur : tout connecteur
/// futur (SFTP, WebDAV, Drive, OneDrive) devra passer ce contrat.
void contract(String name, Future<StorageBackend> Function() create) {
  group(name, () {
    test('écrire, lire, lister, supprimer', () async {
      final s = await create();
      await s.checkConnection();
      expect(await s.read('journaux/a.bin'), isNull);
      await s.write('journaux/a.bin', bytes('un'));
      await s.write('journaux/sous/b.bin', bytes('deux'));
      await s.write('autre/c.bin', bytes('trois'));
      expect(utf8.decode((await s.read('journaux/a.bin'))!), 'un');

      final listed = await s.list('journaux');
      expect(listed.map((f) => f.path), [
        'journaux/a.bin',
        'journaux/sous/b.bin',
      ]);
      expect(listed.first.size, 2);

      await s.write('journaux/a.bin', bytes('remplacé'));
      expect(utf8.decode((await s.read('journaux/a.bin'))!), 'remplacé');

      await s.delete('journaux/a.bin');
      await s.delete('journaux/absent.bin');
      expect(await s.read('journaux/a.bin'), isNull);
      expect((await s.list('')).length, 2);
    });

    test('refuse les chemins qui sortent de la racine', () async {
      final s = await create();
      expect(
        () => s.write('../evasion.bin', bytes('x')),
        throwsA(isA<StorageException>()),
      );
    });
  });
}

void main() {
  contract('MemoryBackend', () async => MemoryBackend());
  contract('LocalFolderBackend', () async {
    final dir = await Directory.systemTemp.createTemp('stockage');
    addTearDown(() => dir.delete(recursive: true));
    return LocalFolderBackend(dir.path);
  });

  test('LocalFolderBackend signale un dossier absent', () async {
    final s = LocalFolderBackend('/chemin/qui/n/existe/pas');
    expect(s.checkConnection, throwsA(isA<StorageException>()));
  });
}
