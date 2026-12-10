/// Règles d'économie d'énergie, sans dépendance à Flutter (testables).
///
/// Principe : les économies portent sur ce qui tourne sans que l'utilisateur
/// le demande (synchronisation automatique, travail de fond). L'IA garde
/// toujours des créneaux pour travailler :
/// - à la demande (bouton) : toujours autorisée ;
/// - en arrière-plan (suggestions automatiques) : quand l'appareil est en
///   charge ; sur PC portable, aussi au premier plan avec une batterie
///   suffisante. Sur téléphone, un calcul tire environ 2 A (mesure Pixel 8,
///   10/12/2026) : sur batterie, l'IA n'y travaille qu'à la demande.
library;

/// État énergétique de l'appareil.
class EnergyState {
  const EnergyState({
    this.foreground = true,
    this.charging = false,
    this.batteryLevel,
    this.powerSave = false,
  });

  /// Application visible à l'écran.
  final bool foreground;

  /// Sur secteur (en charge ou batterie pleine). Un PC fixe sans batterie
  /// est considéré comme sur secteur.
  final bool charging;

  /// Niveau de batterie de 0 à 100, `null` si inconnu (PC fixe).
  final int? batteryLevel;

  /// Mode économie d'énergie du système activé.
  final bool powerSave;

  /// Batterie faible et pas sur secteur.
  bool get lowBattery =>
      !charging && (powerSave || (batteryLevel != null && batteryLevel! < 20));

  EnergyState copyWith({
    bool? foreground,
    bool? charging,
    int? batteryLevel,
    bool? powerSave,
  }) => EnergyState(
    foreground: foreground ?? this.foreground,
    charging: charging ?? this.charging,
    batteryLevel: batteryLevel ?? this.batteryLevel,
    powerSave: powerSave ?? this.powerSave,
  );

  @override
  String toString() =>
      'EnergyState(premier plan: $foreground, secteur: $charging, '
      'batterie: $batteryLevel, économie: $powerSave)';
}

/// Décisions prises à partir de l'[EnergyState].
class EnergyPolicy {
  const EnergyPolicy({
    this.baseSyncInterval = const Duration(minutes: 5),
    this.maxSyncInterval = const Duration(minutes: 30),
    this.lowBatteryMaxSyncInterval = const Duration(minutes: 60),
    this.backgroundAiOnBattery = true,
  });

  /// Politique d'un téléphone : pas d'IA de fond sur batterie.
  const EnergyPolicy.phone() : this(backgroundAiOnBattery: false);

  /// IA de fond permise sur batterie (au premier plan, au moins 40 %).
  /// `false` sur téléphone.
  final bool backgroundAiOnBattery;

  final Duration baseSyncInterval;
  final Duration maxSyncInterval;
  final Duration lowBatteryMaxSyncInterval;

  /// Synchronisation périodique autorisée : seulement au premier plan (en
  /// arrière-plan, l'application envoie ses modifications une fois en
  /// passant en arrière-plan, puis s'arrête).
  bool periodicSyncAllowed(EnergyState s) => s.foreground;

  /// Délai entre une modification et son envoi automatique.
  Duration changeDelay(EnergyState s) =>
      s.lowBattery ? const Duration(seconds: 60) : const Duration(seconds: 10);

  /// Délai avant la prochaine synchronisation périodique.
  ///
  /// L'intervalle s'adapte à l'usage : chaque synchronisation sans aucun
  /// changement (ni envoyé ni reçu) double l'intervalle, jusqu'à un maximum ;
  /// dès qu'un changement passe, il revient à la valeur de base.
  Duration nextSyncDelay(EnergyState s, int quietRuns) {
    final max = s.lowBattery ? lowBatteryMaxSyncInterval : maxSyncInterval;
    final base = s.lowBattery ? baseSyncInterval * 2 : baseSyncInterval;
    var d = base;
    for (var i = 0; i < quietRuns && d < max; i++) {
      d *= 2;
    }
    return d > max ? max : d;
  }

  /// IA lancée par l'utilisateur (bouton) : toujours autorisée.
  bool onDemandAiAllowed(EnergyState s) => true;

  /// IA de fond (suggestions automatiques, analyse des nouvelles tâches) :
  /// en charge ; sur PC, aussi au premier plan avec au moins 40 % de
  /// batterie hors mode économie.
  bool backgroundAiAllowed(EnergyState s) {
    if (s.charging) return true;
    if (!backgroundAiOnBattery) return false;
    if (!s.foreground || s.powerSave) return false;
    return s.batteryLevel == null || s.batteryLevel! >= 40;
  }

  /// Durée d'inactivité après laquelle le modèle d'IA est déchargé de la
  /// mémoire. Plus longue sur secteur pour éviter de le recharger souvent.
  Duration aiUnloadAfter(EnergyState s) =>
      s.charging ? const Duration(minutes: 15) : const Duration(minutes: 2);
}
