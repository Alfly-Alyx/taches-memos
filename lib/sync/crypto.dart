import 'dart:convert';

import 'package:taches_memos/l10n/tr.dart';

import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Paramètres de dérivation de la clé (Argon2id), enregistrés en clair dans
/// `espace.json` pour que chaque appareil retrouve la même clé de
/// verrouillage à partir du même accès au serveur.
class KdfParams {
  const KdfParams({
    required this.salt,
    this.memoryKiB = 19456,
    this.iterations = 2,
    this.parallelism = 1,
  });

  /// Paramètres réduits, pour les tests uniquement.
  const KdfParams.fastForTests({required this.salt})
    : memoryKiB = 64,
      iterations = 1,
      parallelism = 1;

  final Uint8List salt;
  final int memoryKiB;
  final int iterations;
  final int parallelism;

  static KdfParams generate() => KdfParams(salt: randomBytes(16));

  Map<String, Object?> toJson() => {
    'alg': 'argon2id',
    'salt': base64Encode(salt),
    'memory_kib': memoryKiB,
    'iterations': iterations,
    'parallelism': parallelism,
  };

  factory KdfParams.fromJson(Map<String, dynamic> j) {
    if (j['alg'] != 'argon2id') {
      throw FormatException(tr('Algorithme inconnu : {v}', {'v': j['alg']}));
    }
    return KdfParams(
      salt: base64Decode(j['salt'] as String),
      memoryKiB: j['memory_kib'] as int,
      iterations: j['iterations'] as int,
      parallelism: j['parallelism'] as int,
    );
  }
}

Uint8List randomBytes(int n) {
  final r = Random.secure();
  return Uint8List.fromList(List.generate(n, (_) => r.nextInt(256)));
}

/// Erreur de déchiffrement : mauvaise clé ou fichier altéré.
class DecryptionException implements Exception {
  DecryptionException(this.message);
  final String message;

  @override
  String toString() => 'DecryptionException: $message';
}

/// Chiffrement des fichiers de synchronisation (AES-256-GCM).
///
/// Format d'un fichier : `TM1` (3 octets) | nonce (12) | données chiffrées |
/// code d'authentification (16). Le chemin du fichier est authentifié
/// (données associées) : un fichier déplacé ou renommé est rejeté.
class SpaceCipher {
  SpaceCipher(this._key);

  final SecretKey _key;
  static final _aes = AesGcm.with256bits();
  static const _magic = [0x54, 0x4d, 0x31]; // « TM1 »

  /// Dérive une clé à partir d'un secret (accès au serveur).
  static Future<SpaceCipher> derive(String passphrase, KdfParams p) async {
    final kdf = Argon2id(
      parallelism: p.parallelism,
      memory: p.memoryKiB,
      iterations: p.iterations,
      hashLength: 32,
    );
    final key = await kdf.deriveKey(
      secretKey: SecretKey(utf8.encode(passphrase)),
      nonce: p.salt,
    );
    return SpaceCipher(key);
  }

  /// Recrée le chiffreur à partir d'une clé déjà dérivée et conservée.
  static SpaceCipher fromKeyBytes(List<int> bytes) =>
      SpaceCipher(SecretKey(bytes));

  Future<Uint8List> keyBytes() async =>
      Uint8List.fromList(await _key.extractBytes());

  Future<Uint8List> encrypt(List<int> clear, {required String path}) async {
    final box = await _aes.encrypt(
      clear,
      secretKey: _key,
      aad: utf8.encode(path),
    );
    return Uint8List.fromList([
      ..._magic,
      ...box.nonce,
      ...box.cipherText,
      ...box.mac.bytes,
    ]);
  }

  Future<Uint8List> decrypt(List<int> data, {required String path}) async {
    if (data.length < 3 + 12 + 16 ||
        data[0] != _magic[0] ||
        data[1] != _magic[1] ||
        data[2] != _magic[2]) {
      throw DecryptionException(
        tr('Fichier non reconnu : {path}', {'path': path}),
      );
    }
    final box = SecretBox(
      data.sublist(15, data.length - 16),
      nonce: data.sublist(3, 15),
      mac: Mac(data.sublist(data.length - 16)),
    );
    try {
      return Uint8List.fromList(
        await _aes.decrypt(box, secretKey: _key, aad: utf8.encode(path)),
      );
    } on SecretBoxAuthenticationError {
      throw DecryptionException(
        tr(
          'Impossible de déchiffrer {path} : clé différente ou fichier altéré.',
          {'path': path},
        ),
      );
    }
  }

  Future<Uint8List> encryptJson(Object? value, {required String path}) =>
      encrypt(utf8.encode(jsonEncode(value)), path: path);

  Future<dynamic> decryptJson(List<int> data, {required String path}) async =>
      jsonDecode(utf8.decode(await decrypt(data, path: path)));
}
