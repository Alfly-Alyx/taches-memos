/// Moteur d'IA embarqué : llama.cpp compilé dans l'appli et appelé par FFI.
///
/// Les appels sont bloquants (plusieurs secondes) : les faire depuis un
/// isolate dédié, jamais depuis celui de l'interface.
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

final class _Moteur extends Opaque {}

typedef _VersionC = Pointer<Utf8> Function();
typedef _ChargerC = Pointer<_Moteur> Function(
  Pointer<Utf8>,
  Int32,
  Int32,
  Pointer<Int32>,
  Pointer<Utf8>,
  Int32,
);
typedef _ChargerD = Pointer<_Moteur> Function(
  Pointer<Utf8>,
  int,
  int,
  Pointer<Int32>,
  Pointer<Utf8>,
  int,
);
typedef _GenererC = Pointer<Utf8> Function(
  Pointer<_Moteur>,
  Pointer<Utf8>,
  Pointer<Utf8>,
  Pointer<Utf8>,
  Int32,
  Float,
  Pointer<Int32>,
  Pointer<Utf8>,
  Int32,
);
typedef _GenererD = Pointer<Utf8> Function(
  Pointer<_Moteur>,
  Pointer<Utf8>,
  Pointer<Utf8>,
  Pointer<Utf8>,
  int,
  double,
  Pointer<Int32>,
  Pointer<Utf8>,
  int,
);
typedef _TexteC = Void Function(Pointer<Utf8>);
typedef _TexteD = void Function(Pointer<Utf8>);
typedef _StatsC = Void Function(Pointer<_Moteur>, Pointer<Int64>);
typedef _StatsD = void Function(Pointer<_Moteur>, Pointer<Int64>);
typedef _DechargerC = Void Function(Pointer<_Moteur>);
typedef _DechargerD = void Function(Pointer<_Moteur>);

class LlamaEmbarqueException implements Exception {
  LlamaEmbarqueException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Mesures d'une génération.
class LlamaStats {
  const LlamaStats({
    required this.promptTokens,
    required this.generatedTokens,
    required this.promptMs,
    required this.generationMs,
    this.cachedTokens = 0,
    this.threads = 0,
    this.decodeMs = 0,
    this.samplingMs = 0,
    this.grammarRetries = 0,
    this.cacheSource = 0,
    this.cacheWritten = false,
  });

  final int promptTokens;
  final int generatedTokens;
  final int promptMs;
  final int generationMs;

  /// Jetons de la consigne repris de l'appel précédent, sans relecture
  /// (compris dans [promptTokens]).
  final int cachedTokens;

  /// Fils de calcul utilisés (Android : selon les cœurs que le système
  /// laisse à l'appli à ce moment).
  final int threads;

  /// Pendant l'écriture : temps de calcul du modèle et temps de tirage des
  /// jetons (grammaire comprise), en millisecondes.
  final int decodeMs;
  final int samplingMs;

  /// Jetons tirés une seconde fois, la grammaire appliquée à tout le
  /// vocabulaire (le premier tirage, libre, ne convenait pas).
  final int grammarRetries;

  /// Provenance de la consigne reprise : 0 aucune (lue en entier),
  /// 1 mémoire (appel précédent), 2 fichier (enregistrée lors d'un
  /// chargement précédent du modèle).
  final int cacheSource;

  /// La consigne lue en entier a été enregistrée dans un fichier, pour les
  /// prochains chargements du modèle.
  final bool cacheWritten;

  /// Jetons produits par seconde (un jeton vaut environ 0,75 mot).
  double get tokensPerSecond =>
      generationMs <= 0 ? 0 : generatedTokens * 1000 / generationMs;

  /// Jetons de l'invite lus par seconde.
  double get promptTokensPerSecond =>
      promptMs <= 0 ? 0 : (promptTokens - cachedTokens) * 1000 / promptMs;
}

/// Bibliothèque native chargée.
class LlamaEmbarque {
  LlamaEmbarque._(DynamicLibrary lib)
    : _version = lib.lookupFunction<_VersionC, _VersionC>('le_version'),
      _charger = lib.lookupFunction<_ChargerC, _ChargerD>('le_charger'),
      _generer = lib.lookupFunction<_GenererC, _GenererD>('le_generer'),
      _liberer = lib.lookupFunction<_TexteC, _TexteD>('le_liberer_texte'),
      _stats = lib.lookupFunction<_StatsC, _StatsD>('le_statistiques'),
      _decharger = lib.lookupFunction<_DechargerC, _DechargerD>('le_decharger');

  /// Ouvre la bibliothèque livrée avec l'appli, ou celle de [path].
  factory LlamaEmbarque.open({String? path}) {
    final name =
        path ??
        Platform.environment['LLAMA_EMBARQUE_LIB'] ??
        (Platform.isWindows
            ? 'llama_embarque.dll'
            : Platform.isMacOS || Platform.isIOS
            ? 'llama_embarque.framework/llama_embarque'
            : 'libllama_embarque.so');
    try {
      return LlamaEmbarque._(DynamicLibrary.open(name));
    } on ArgumentError catch (e) {
      throw LlamaEmbarqueException(
        'Moteur d\'IA absent de l\'application ($name) : $e',
      );
    }
  }

  final _VersionC _version;
  final _ChargerD _charger;
  final _GenererD _generer;
  final _TexteD _liberer;
  final _StatsD _stats;
  final _DechargerD _decharger;

  static const _errLen = 2048;

  /// Version de llama.cpp intégrée.
  String get version => _version().toDartString();

  /// Charge un modèle .gguf. Renvoie une adresse opaque, à passer aux
  /// autres méthodes (elle peut circuler entre isolates sous forme d'entier).
  /// [cancelFlag] : comme pour [generate], abandonne le chargement.
  int load(
    String modelPath, {
    int contextSize = 4096,
    int threads = 0,
    int cancelFlag = 0,
  }) {
    return using((arena) {
      final err = arena<Uint8>(_errLen).cast<Utf8>();
      final p = _charger(
        modelPath.toNativeUtf8(allocator: arena),
        contextSize,
        threads,
        Pointer<Int32>.fromAddress(cancelFlag),
        err,
        _errLen,
      );
      if (p == nullptr) throw LlamaEmbarqueException(_texte(err));
      return p.address;
    });
  }

  /// Génère une réponse. [cancelFlag] : adresse d'un entier 32 bits qui,
  /// s'il passe à une valeur non nulle, arrête la génération.
  String generate(
    int handle, {
    required String system,
    required String user,
    String? grammar,
    int maxTokens = 512,
    double temperature = 0.2,
    int cancelFlag = 0,
  }) {
    return using((arena) {
      final err = arena<Uint8>(_errLen).cast<Utf8>();
      final out = _generer(
        Pointer<_Moteur>.fromAddress(handle),
        system.toNativeUtf8(allocator: arena),
        user.toNativeUtf8(allocator: arena),
        grammar == null || grammar.isEmpty
            ? nullptr
            : grammar.toNativeUtf8(allocator: arena),
        maxTokens,
        temperature,
        Pointer<Int32>.fromAddress(cancelFlag),
        err,
        _errLen,
      );
      if (out == nullptr) throw LlamaEmbarqueException(_texte(err));
      try {
        return _texte(out);
      } finally {
        _liberer(out);
      }
    });
  }

  LlamaStats stats(int handle) {
    return using((arena) {
      final s = arena<Int64>(11);
      _stats(Pointer<_Moteur>.fromAddress(handle), s);
      return LlamaStats(
        promptTokens: s[0],
        generatedTokens: s[1],
        promptMs: s[2],
        generationMs: s[3],
        cachedTokens: s[4],
        threads: s[5],
        decodeMs: s[6],
        samplingMs: s[7],
        grammarRetries: s[8],
        cacheSource: s[9],
        cacheWritten: s[10] != 0,
      );
    });
  }

  /// Texte UTF-8 natif ; une coupure au milieu d'un caractère (fin de
  /// génération) ne doit pas faire échouer la lecture.
  static String _texte(Pointer<Utf8> p) =>
      utf8.decode(p.cast<Uint8>().asTypedList(p.length), allowMalformed: true);

  void unload(int handle) => _decharger(Pointer<_Moteur>.fromAddress(handle));
}
