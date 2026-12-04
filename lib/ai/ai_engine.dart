/// Moteur de génération de texte local.
///
/// L'implémentation de l'application est l'IA intégrée ([EmbeddedEngine],
/// llama.cpp compilé dans l'appli) : aucun service en ligne, aucun
/// programme externe.
abstract class AiEngine {
  String get displayName;

  /// Envoie une demande et renvoie la réponse brute du modèle. Si
  /// [jsonSchema] est donné, la sortie est contrainte à ce schéma JSON.
  Future<String> complete({
    required String system,
    required String user,
    Map<String, Object?>? jsonSchema,
    int maxTokens = 512,
    double temperature = 0.2,
  });

  /// Vérifie que le moteur répond (le démarre au besoin).
  Future<void> check();

  /// Libère la mémoire (arrête le modèle s'il a été lancé par l'appli).
  Future<void> unload();
}

class AiException implements Exception {
  AiException(this.message, [this.cause]);
  final String message;
  final Object? cause;

  @override
  String toString() => message;
}
