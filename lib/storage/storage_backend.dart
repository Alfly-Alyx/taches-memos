import 'dart:typed_data';

import 'package:taches_memos/l10n/tr.dart';

/// Interface commune à tous les espaces de stockage distants.
///
/// La synchronisation ne manipule que des fichiers par chemins relatifs
/// (séparateur « / ») et n'a besoin que de ces quatre opérations. Chaque
/// connecteur (dossier local, SFTP, Nextcloud/WebDAV, Google Drive,
/// OneDrive) les implémente ; le reste de l'application ignore où les
/// fichiers sont rangés.
///
/// Les données sont chiffrées sur l'appareil avant d'arriver ici : un
/// connecteur ne voit que des octets opaques.
abstract class StorageBackend {
  /// Nom affiché dans les réglages, par exemple « SFTP ».
  String get displayName;

  /// `true` pour les connecteurs encore en test (Google Drive, OneDrive).
  bool get isExperimental => false;

  /// Vérifie que l'espace est joignable et accessible en écriture.
  Future<void> checkConnection();

  /// Liste les fichiers situés sous [prefix] (récursivement).
  Future<List<RemoteFile>> list(String prefix);

  /// Lit un fichier. Renvoie `null` s'il n'existe pas.
  Future<Uint8List?> read(String path);

  /// Écrit un fichier en remplaçant l'existant. Les dossiers manquants sont
  /// créés. L'écriture doit être atomique quand le service le permet
  /// (écriture dans un fichier temporaire puis renommage).
  Future<void> write(String path, Uint8List data);

  /// Supprime un fichier. Ne fait rien s'il n'existe pas.
  Future<void> delete(String path);
}

/// Fichier distant tel que listé par un [StorageBackend].
class RemoteFile {
  const RemoteFile({required this.path, required this.size, this.modified});

  /// Chemin relatif à la racine de l'espace, séparé par « / ».
  final String path;
  final int size;
  final DateTime? modified;

  @override
  String toString() => 'RemoteFile($path, $size octets)';
}

/// Erreur levée par un connecteur, avec un message lisible par l'utilisateur.
class StorageException implements Exception {
  StorageException(this.message, [this.cause]);

  final String message;
  final Object? cause;

  @override
  String toString() => 'StorageException: $message';
}

/// Rejette les chemins qui sortiraient de la racine de l'espace.
String normalizeRemotePath(String path) {
  final parts = path
      .replaceAll('\\', '/')
      .split('/')
      .where((p) => p.isNotEmpty && p != '.')
      .toList();
  if (parts.any((p) => p == '..')) {
    throw StorageException(tr('Chemin non autorisé : {path}', {'path': path}));
  }
  return parts.join('/');
}
