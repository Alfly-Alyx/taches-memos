import 'dart:convert';

import 'package:taches_memos/l10n/tr.dart';

import 'dart:typed_data';

import 'package:uuid/uuid.dart';

import '../storage/storage_backend.dart';
import 'crypto.dart';

/// Description d'un espace de données, stockée en clair dans `espace.json`
/// à la racine du dossier distant de l'espace.
///
/// La clé de l'espace est tirée au hasard à sa création. Elle est rangée
/// ici, verrouillée (chiffrée) par une clé dérivée de l'accès au serveur
/// (mot de passe SFTP…) : chaque appareil qui se connecte avec cet accès
/// la retrouve sans rien saisir de plus. Le fichier ne contient rien de
/// lisible sans cet accès.
class SpaceDescriptor {
  SpaceDescriptor({
    required this.spaceId,
    required this.kdf,
    required this.wrappedKey,
    this.format = currentFormat,
  });

  static const path = 'espace.json';
  static const currentFormat = 2;

  final int format;
  final String spaceId;

  /// Paramètres de dérivation de la clé de verrouillage.
  final KdfParams kdf;

  /// Clé de l'espace, chiffrée par la clé de verrouillage.
  final String wrappedKey;

  Map<String, Object?> toJson() => {
    'application': 'taches-memos',
    'format': format,
    'space_id': spaceId,
    'kdf': kdf.toJson(),
    'key': wrappedKey,
  };

  factory SpaceDescriptor.fromJson(Map<String, dynamic> j) => SpaceDescriptor(
    format: j['format'] as int,
    spaceId: j['space_id'] as String,
    kdf: KdfParams.fromJson(j['kdf'] as Map<String, dynamic>),
    wrappedKey: j['key'] as String,
  );

  static String _wrapPath(String spaceId) => '$path#cle:$spaceId';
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
  OpenedSpace(
    this.descriptor,
    this.cipher, {
    required this.created,
    this.relocked = false,
  });

  final SpaceDescriptor descriptor;
  final SpaceCipher cipher;

  /// `true` si l'espace vient d'être créé (dossier distant vide).
  final bool created;

  /// `true` si la clé a été reverrouillée avec un nouvel accès (mot de
  /// passe changé).
  final bool relocked;
}

Future<SpaceDescriptor> _lock(
  StorageBackend backend,
  String spaceId,
  List<int> key,
  String access,
  KdfParams params,
) async {
  final kek = await SpaceCipher.derive(access, params);
  final wrapped = await kek.encrypt(
    key,
    path: SpaceDescriptor._wrapPath(spaceId),
  );
  final d = SpaceDescriptor(
    spaceId: spaceId,
    kdf: params,
    wrappedKey: base64Encode(wrapped),
  );
  await backend.write(
    SpaceDescriptor.path,
    Uint8List.fromList(
      utf8.encode(const JsonEncoder.withIndent('  ').convert(d.toJson())),
    ),
  );
  return d;
}

/// Ouvre l'espace situé à la racine de [backend], ou le crée s'il n'existe
/// pas encore.
///
/// [access] est le secret d'accès au serveur (voir `accessSecret`). Si la
/// clé de l'espace ne s'ouvre pas avec lui (mot de passe changé) et que cet
/// appareil connaît déjà la clé de cet espace ([knownKey] pour
/// [knownSpaceId]), elle est reverrouillée avec le nouvel accès.
Future<OpenedSpace> openOrCreateSpace(
  StorageBackend backend,
  String access, {
  KdfParams Function() newParams = KdfParams.generate,
  List<int>? knownKey,
  String? knownSpaceId,
}) async {
  final raw = await backend.read(SpaceDescriptor.path);
  if (raw == null) {
    final spaceId = const Uuid().v4();
    final key = randomBytes(32);
    final d = await _lock(backend, spaceId, key, access, newParams());
    return OpenedSpace(d, SpaceCipher.fromKeyBytes(key), created: true);
  }

  final Map<String, dynamic> json;
  try {
    json = jsonDecode(utf8.decode(raw)) as Map<String, dynamic>;
  } catch (_) {
    throw SpaceException(
      tr('Le fichier {path} du dossier distant est illisible.', {
        'path': SpaceDescriptor.path,
      }),
    );
  }
  final format = json['format'];
  if (format is int && format > SpaceDescriptor.currentFormat) {
    throw SpaceException(
      tr(
        'Cet espace a été créé par une version plus récente de l\'application. Mettez l\'application à jour.',
      ),
    );
  }
  if (format == 1) {
    throw SpaceException(
      tr(
        'Ce dossier contient un espace d\'une version d\'essai, protégé par une phrase secrète. Choisissez un autre dossier, ou videz celui-ci.',
      ),
    );
  }
  final SpaceDescriptor d;
  try {
    d = SpaceDescriptor.fromJson(json);
  } catch (_) {
    throw SpaceException(
      tr('Le fichier {path} du dossier distant est illisible.', {
        'path': SpaceDescriptor.path,
      }),
    );
  }
  final kek = await SpaceCipher.derive(access, d.kdf);
  try {
    final key = await kek.decrypt(
      base64Decode(d.wrappedKey),
      path: SpaceDescriptor._wrapPath(d.spaceId),
    );
    if (key.length != 32) throw Exception();
    return OpenedSpace(d, SpaceCipher.fromKeyBytes(key), created: false);
  } catch (_) {
    // Accès différent de celui qui a verrouillé la clé.
  }
  if (knownKey != null && knownSpaceId == d.spaceId) {
    final locked = await _lock(
      backend,
      d.spaceId,
      knownKey,
      access,
      newParams(),
    );
    return OpenedSpace(
      locked,
      SpaceCipher.fromKeyBytes(knownKey),
      created: false,
      relocked: true,
    );
  }
  throw SpaceException(
    tr(
      'Les données de ce dossier ont été verrouillées avec un autre mot de passe (ou une autre clé). Si le mot de passe du serveur a changé, utilisez « Modifier le mot de passe » sur un appareil déjà connecté, puis réessayez ici.',
    ),
  );
}
