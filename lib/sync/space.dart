import 'dart:convert';
import 'dart:typed_data';

import 'package:uuid/uuid.dart';

import '../storage/storage_backend.dart';
import 'crypto.dart';

/// Description d'un espace de données, stockée en clair dans `espace.json`
/// à la racine du dossier distant. Elle ne contient aucun secret : seulement
/// l'identifiant de l'espace, les paramètres de dérivation de la clé et une
/// valeur chiffrée servant à vérifier la phrase secrète.
class SpaceDescriptor {
  SpaceDescriptor({
    required this.spaceId,
    required this.kdf,
    required this.check,
    this.format = currentFormat,
  });

  static const path = 'espace.json';
  static const currentFormat = 1;

  final int format;
  final String spaceId;
  final KdfParams kdf;
  final String check;

  Map<String, Object?> toJson() => {
    'application': 'taches-memos',
    'format': format,
    'space_id': spaceId,
    'kdf': kdf.toJson(),
    'check': check,
  };

  factory SpaceDescriptor.fromJson(Map<String, dynamic> j) => SpaceDescriptor(
    format: j['format'] as int,
    spaceId: j['space_id'] as String,
    kdf: KdfParams.fromJson(j['kdf'] as Map<String, dynamic>),
    check: j['check'] as String,
  );

  static String _checkText(String spaceId) => 'taches-memos:$spaceId';
}

/// Erreur lisible lors de l'ouverture d'un espace.
class SpaceException implements Exception {
  SpaceException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Résultat de l'ouverture d'un espace.
class OpenedSpace {
  OpenedSpace(this.descriptor, this.cipher, {required this.created});

  final SpaceDescriptor descriptor;
  final SpaceCipher cipher;

  /// `true` si l'espace vient d'être créé (dossier distant vide).
  final bool created;
}

/// Ouvre l'espace situé à la racine de [backend], ou le crée s'il n'existe
/// pas encore. Vérifie la phrase secrète.
Future<OpenedSpace> openOrCreateSpace(
  StorageBackend backend,
  String passphrase, {
  KdfParams Function() newParams = KdfParams.generate,
}) async {
  if (passphrase.length < 8) {
    throw SpaceException(
      'La phrase secrète doit contenir au moins 8 caractères.',
    );
  }
  final raw = await backend.read(SpaceDescriptor.path);
  if (raw == null) {
    final spaceId = const Uuid().v4();
    final params = newParams();
    final cipher = await SpaceCipher.derive(passphrase, params);
    final check = await cipher.encrypt(
      utf8.encode(SpaceDescriptor._checkText(spaceId)),
      path: SpaceDescriptor.path,
    );
    final d = SpaceDescriptor(
      spaceId: spaceId,
      kdf: params,
      check: base64Encode(check),
    );
    await backend.write(
      SpaceDescriptor.path,
      Uint8List.fromList(
        utf8.encode(const JsonEncoder.withIndent('  ').convert(d.toJson())),
      ),
    );
    return OpenedSpace(d, cipher, created: true);
  }

  final SpaceDescriptor d;
  try {
    d = SpaceDescriptor.fromJson(
      jsonDecode(utf8.decode(raw)) as Map<String, dynamic>,
    );
  } catch (_) {
    throw SpaceException(
      'Le fichier ${SpaceDescriptor.path} du dossier distant est illisible.',
    );
  }
  if (d.format > SpaceDescriptor.currentFormat) {
    throw SpaceException(
      'Cet espace a été créé par une version plus récente de l\'application. '
      'Mettez l\'application à jour.',
    );
  }
  final cipher = await SpaceCipher.derive(passphrase, d.kdf);
  try {
    final text = utf8.decode(
      await cipher.decrypt(base64Decode(d.check), path: SpaceDescriptor.path),
    );
    if (text != SpaceDescriptor._checkText(d.spaceId)) throw Exception();
  } catch (_) {
    throw SpaceException('Phrase secrète incorrecte pour cet espace.');
  }
  return OpenedSpace(d, cipher, created: false);
}
