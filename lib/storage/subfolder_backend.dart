import 'dart:typed_data';

import 'package:taches_memos/l10n/tr.dart';

import 'storage_backend.dart';

/// Stockage limité à un sous-dossier d'un autre : sert à ranger l'espace
/// de chaque personne (pseudo) à part, sur un serveur partagé.
///
/// Les chemins vus par l'application sont relatifs au sous-dossier ; rien
/// en dehors n'est lisible ni modifiable par ce stockage.
class SubfolderBackend extends StorageBackend {
  SubfolderBackend(this.inner, String folder)
    : folder = normalizeRemotePath(folder) {
    if (this.folder.isEmpty) {
      throw StorageException(tr('Sous-dossier vide.'));
    }
  }

  final StorageBackend inner;
  final String folder;

  @override
  String get displayName => '${inner.displayName} · $folder';

  @override
  bool get isExperimental => inner.isExperimental;

  String _full(String path) {
    final p = normalizeRemotePath(path);
    return p.isEmpty ? folder : '$folder/$p';
  }

  @override
  Future<void> checkConnection() => inner.checkConnection();

  @override
  Future<List<RemoteFile>> list(String prefix) async {
    final start = '$folder/';
    return [
      for (final f in await inner.list(_full(prefix)))
        if (f.path.startsWith(start))
          RemoteFile(
            path: f.path.substring(start.length),
            size: f.size,
            modified: f.modified,
          ),
    ];
  }

  @override
  Future<Uint8List?> read(String path) => inner.read(_full(path));

  @override
  Future<void> write(String path, Uint8List data) =>
      inner.write(_full(path), data);

  @override
  Future<void> delete(String path) => inner.delete(_full(path));
}

/// Nom de dossier tiré d'un pseudo : minuscules sans accents, lettres,
/// chiffres et tirets (« Léa B. » → « lea-b »). Vide si le pseudo ne
/// contient aucune lettre ni chiffre.
String pseudoFolderName(String pseudo) {
  const from = 'àâäáãåçéèêëíìîïñóòôöõúùûüýÿ';
  const to = 'aaaaaaceeeeiiiinooooouuuuyy';
  final b = StringBuffer();
  for (final r in pseudo.trim().toLowerCase().runes) {
    final c = String.fromCharCode(r);
    final k = from.indexOf(c);
    final d = c == 'œ'
        ? 'oe'
        : c == 'æ'
        ? 'ae'
        : k >= 0
        ? to[k]
        : c;
    b.write(RegExp(r'^[a-z0-9]+$').hasMatch(d) ? d : '-');
  }
  final s = b
      .toString()
      .replaceAll(RegExp(r'-+'), '-')
      .replaceAll(RegExp(r'^-|-$'), '');
  return s.length > 40 ? s.substring(0, 40) : s;
}

/// Dossier de l'espace d'une personne, relatif au dossier de l'application
/// sur le serveur.
String pseudoSpaceFolder(String pseudo) =>
    'personnes/${pseudoFolderName(pseudo)}';
