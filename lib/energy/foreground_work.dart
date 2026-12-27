import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:taches_memos/l10n/tr.dart';

import '../diag/usage_journal.dart';
import '../store/play_store.dart';

/// Travail long à poursuivre écran éteint (Android) : calcul de l'IA ou
/// téléchargement du modèle.
///
/// Pendant ce travail, l'appli lance un service au premier plan (avec une
/// notification discrète) qui garde le processeur éveillé. Sans lui,
/// Android ralentit l'IA d'environ 5 fois dès que l'écran s'éteint et coupe
/// le réseau (mesuré sur un Pixel 8 le 05/12/2026). Le service s'arrête
/// [linger] après la fin du dernier travail, pour ne pas le relancer entre
/// deux demandes rapprochées (Android refuse de le démarrer quand l'appli
/// n'est plus visible). Sur les autres systèmes, rien n'est fait.
class ForegroundWork {
  ForegroundWork._();

  static const ai = 'ia';
  static const download = 'telechargement';

  static const _channel = MethodChannel('fr.alyx.taches_memos/premier_plan');

  /// Délai avant l'arrêt du service une fois le travail fini.
  static Duration linger = const Duration(seconds: 20);

  /// Remplaçable dans les tests.
  @visibleForTesting
  static Future<void> Function(String method, String reason)? handler;

  @visibleForTesting
  static bool? enabledOverride;

  static bool get _enabled => enabledOverride ?? Platform.isAndroid;

  static final _count = <String, int>{};
  static final _running = <String>{};
  static final _stopTimers = <String, Timer>{};

  /// Bouton « Arrêter » de la notification de l'IA (version Google Play) :
  /// appelle [onStop], le service étant déjà arrêté. `null` : plus d'écoute.
  static void listenStop(void Function()? onStop) {
    _onStop = onStop;
    if (!_enabled || handler != null) return;
    _channel.setMethodCallHandler(
      onStop == null
          ? null
          : (call) async {
              if (call.method == 'arrete') stoppedByUser();
            },
    );
  }

  static void Function()? _onStop;

  /// Le service de l'IA vient d'être arrêté par l'utilisateur : le prochain
  /// travail devra le relancer.
  @visibleForTesting
  static void stoppedByUser() {
    UsageJournal.log('service', {'action': 'arrete', 'raison': ai});
    _stopTimers.remove(ai)?.cancel();
    _running.remove(ai);
    _onStop?.call();
  }

  /// Exécute [work] sans jamais lancer le service, même si [work] appelle
  /// [run] : calcul que l'utilisateur n'a pas demandé.
  static Future<T> withoutService<T>(Future<T> Function() work) =>
      runZoned(work, zoneValues: {#sansService: true});

  /// Exécute [work] en gardant l'appli active écran éteint.
  static Future<T> run<T>(String reason, Future<T> Function() work) async {
    if (!_enabled || Zone.current[#sansService] == true) return work();
    _begin(reason);
    try {
      return await work();
    } finally {
      _end(reason);
    }
  }

  /// Garde le service actif jusqu'à l'appel de [end] (même raison), par
  /// exemple tant que des tâches attendent l'IA. À appeler quand l'appli
  /// est visible : Android refuse de démarrer le service après.
  static void begin(String reason) {
    if (_enabled) _begin(reason);
  }

  /// Fin d'une garde ouverte par [begin].
  static void end(String reason) {
    if (_enabled) _end(reason);
  }

  static void _begin(String reason) {
    _count[reason] = (_count[reason] ?? 0) + 1;
    _stopTimers.remove(reason)?.cancel();
    if (_running.add(reason)) _send('debut', reason);
  }

  static void _end(String reason) {
    final n = (_count[reason] ?? 1) - 1;
    _count[reason] = n;
    if (n > 0) return;
    _stopTimers[reason]?.cancel();
    _stopTimers[reason] = Timer(linger, () {
      _stopTimers.remove(reason);
      if ((_count[reason] ?? 0) == 0 && _running.remove(reason)) {
        _send('fin', reason);
      }
    });
  }

  static void _send(String method, String reason) {
    UsageJournal.log('service', {'action': method, 'raison': reason});
    final h = handler;
    final Future<void> f = h != null
        ? h(method, reason)
        : _channel.invokeMethod<void>(method, {
            'raison': reason,
            if (playStore && reason == ai) 'arreter': tr('Arrêter'),
          });
    // Échec (appli en arrière-plan, pas de moteur Flutter) : le travail
    // continue sans le service.
    f.catchError((Object _) {});
  }

  @visibleForTesting
  static void reset() {
    for (final t in _stopTimers.values) {
      t.cancel();
    }
    _stopTimers.clear();
    _count.clear();
    _running.clear();
    handler = null;
    _onStop = null;
    enabledOverride = null;
    linger = const Duration(seconds: 20);
  }
}
