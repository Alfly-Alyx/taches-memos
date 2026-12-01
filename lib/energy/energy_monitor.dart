import 'dart:async';

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/widgets.dart';

import 'energy_policy.dart';

/// Suit l'état énergétique de l'appareil : premier plan / arrière-plan,
/// secteur, niveau de batterie, mode économie.
///
/// Les mesures sont peu coûteuses : un abonnement au changement d'état de
/// charge, et une lecture du niveau au plus toutes les 5 minutes.
class EnergyMonitor extends ChangeNotifier {
  EnergyMonitor({Battery? battery, this.policy = const EnergyPolicy()})
    // ignore: prefer_initializing_formals
    : _battery = battery;

  /// Moniteur figé, pour les tests.
  EnergyMonitor.fixed(EnergyState state, {this.policy = const EnergyPolicy()})
    : _battery = null,
      _state = state,
      _fixed = true;

  final Battery? _battery;
  final EnergyPolicy policy;
  EnergyState _state = const EnergyState(charging: true);
  bool _fixed = false;
  StreamSubscription<BatteryState>? _sub;
  AppLifecycleListener? _lifecycle;
  Timer? _levelTimer;

  EnergyState get state => _state;

  void _set(EnergyState s) {
    if (s.foreground == _state.foreground &&
        s.charging == _state.charging &&
        s.batteryLevel == _state.batteryLevel &&
        s.powerSave == _state.powerSave) {
      return;
    }
    _state = s;
    notifyListeners();
  }

  /// Simule un changement d'état (tests).
  @visibleForTesting
  void debugSet(EnergyState s) => _set(s);

  Future<void> start() async {
    if (_fixed) return;
    _lifecycle = AppLifecycleListener(
      onStateChange: (s) =>
          _set(_state.copyWith(foreground: s == AppLifecycleState.resumed)),
    );
    final battery = _battery ?? Battery();
    try {
      await _read(battery, await battery.batteryState);
      _sub = battery.onBatteryStateChanged.listen((b) => _read(battery, b));
      _levelTimer = Timer.periodic(const Duration(minutes: 5), (_) async {
        if (_state.foreground) _read(battery, await battery.batteryState);
      });
    } catch (_) {
      // Pas de batterie lisible (PC fixe, plateforme non gérée) : on
      // considère l'appareil sur secteur.
      _set(_state.copyWith(charging: true));
    }
  }

  Future<void> _read(Battery battery, BatteryState b) async {
    final mains =
        b == BatteryState.charging ||
        b == BatteryState.full ||
        b == BatteryState.connectedNotCharging;
    int? level;
    var saver = false;
    try {
      level = await battery.batteryLevel;
      saver = await battery.isInBatterySaveMode;
    } catch (_) {}
    // Sans batterie connue, un PC est sur secteur.
    final charging = mains || (b == BatteryState.unknown && level == null);
    _set(
      EnergyState(
        foreground: _state.foreground,
        charging: charging,
        batteryLevel: level,
        powerSave: saver,
      ),
    );
  }

  @override
  void dispose() {
    _sub?.cancel();
    _lifecycle?.dispose();
    _levelTimer?.cancel();
    super.dispose();
  }
}
