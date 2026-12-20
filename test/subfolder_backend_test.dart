import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:taches_memos/storage/memory_backend.dart';
import 'package:taches_memos/storage/subfolder_backend.dart';

Uint8List b(String s) => Uint8List.fromList(utf8.encode(s));

void main() {
  test('nom de dossier tiré du pseudo', () {
    expect(pseudoFolderName('Léa B.'), 'lea-b');
    expect(pseudoFolderName('  Œdipe  '), 'oedipe');
    expect(pseudoFolderName('Paul_2'), 'paul-2');
    expect(pseudoFolderName('…'), '');
    expect(pseudoFolderName('a' * 60).length, 40);
    expect(pseudoSpaceFolder('Léa'), 'personnes/lea');
    // Majuscules et accents ne comptent pas.
    for (final v in ['Alyx', 'alyx', 'ALYX', ' Alyx ']) {
      expect(pseudoSpaceFolder(v), 'personnes/alyx');
    }
  });

  test('sous-dossier : chemins relatifs, rien en dehors', () async {
    final inner = MemoryBackend();
    await inner.write('espace.json', b('racine'));
    await inner.write('personnes/paul/a.txt', b('paul'));
    final lea = SubfolderBackend(inner, 'personnes/lea');
    await lea.write('journal/1.bin', b('un'));
    await lea.write('espace.json', b('léa'));

    expect(utf8.decode((await lea.read('espace.json'))!), 'léa');
    expect(utf8.decode((await inner.read('espace.json'))!), 'racine');
    expect((await inner.read('personnes/lea/journal/1.bin')) != null, isTrue);
    expect((await lea.list('')).map((f) => f.path).toList()..sort(), [
      'espace.json',
      'journal/1.bin',
    ]);
    expect((await lea.list('journal')).map((f) => f.path), ['journal/1.bin']);
    expect(await lea.read('a.txt'), isNull);

    await lea.delete('journal/1.bin');
    expect(await inner.read('personnes/lea/journal/1.bin'), isNull);
  });
}
