import 'model_manager.dart';

/// Téléchargement automatique du modèle d'IA (2,7 Go) : seulement hors
/// forfait mobile (Wi-Fi, Ethernet). Sur données mobiles, l'utilisateur le
/// lance avec le bouton « Télécharger » des réglages de l'IA.
class ModelAutoStart {
  ModelAutoStart(
    this.models, {
    required this.isMetered,
    required this.enabled,
    this.resumeOnly = false,
  });

  final ModelManager models;
  final Future<bool> Function() isMetered;

  /// Faux si l'utilisateur a désactivé l'IA.
  final bool Function() enabled;

  /// Version Google Play : le premier téléchargement est toujours lancé par
  /// l'utilisateur (règle sur les services de premier plan « dataSync ») ;
  /// ici, il est seulement repris.
  final bool resumeOnly;

  /// Vrai si le téléchargement en cours a été lancé automatiquement.
  bool _auto = false;

  /// À appeler au démarrage et au retour au premier plan.
  Future<void> check() async {
    if (models.isReady || !enabled()) return;
    if (resumeOnly && models.status == ModelStatus.absent) return;
    final metered = await isMetered();
    if (models.status == ModelStatus.downloading) {
      // Passé du Wi-Fi aux données mobiles : le téléchargement automatique
      // s'arrête (il reprendra en Wi-Fi). Un téléchargement demandé par
      // l'utilisateur continue.
      if (metered && _auto) models.pause();
      return;
    }
    if (metered) return;
    _auto = true;
    await models.download().whenComplete(() => _auto = false);
  }
}
