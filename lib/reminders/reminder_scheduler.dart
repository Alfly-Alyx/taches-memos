import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:taches_memos/l10n/tr.dart';

import '../diag/usage_journal.dart';
import '../model/models.dart';
import '../state/app_state.dart';
import '../ui/format.dart';

/// Un rappel prévu.
class PlannedReminder {
  PlannedReminder(this.at, this.item, this.text);

  final DateTime at;
  final Item item;
  final String text;

  /// L'heure est donnée en heure d'horloge : elle reste juste si le fuseau
  /// du téléphone change.
  Map<String, Object?> toJson() => {
    'quand': DateFormat("yyyy-MM-dd'T'HH:mm", 'en_US').format(at),
    'id': item.id,
    'titre': item.title,
    'texte': text,
  };
}

/// Accès aux notifications d'Android (Rappels.kt) et de Windows
/// (windows/runner/rappels.cpp). Ailleurs : rien.
class ReminderChannel {
  static const _channel = MethodChannel('fr.alyx.taches_memos/rappels');
  static final _opened = StreamController<String>.broadcast();
  static bool _listening = false;

  /// Tests d'écrans : se comporte comme sur Android.
  @visibleForTesting
  static bool supportedInTests = false;

  static bool get supported =>
      Platform.isAndroid || Platform.isWindows || supportedInTests;

  static Future<T?> _call<T>(String method, [Object? args]) async {
    if (!supported) return null;
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      UsageJournal.log('erreur', {'source': 'rappels', 'message': '$e'});
      return null;
    }
  }

  /// Remplace les rappels programmés. [active] : tâches qui gardent leur
  /// notification déjà affichée ; les autres sont retirées.
  static Future<void> schedule(String remindersJson, List<String> active) =>
      _call<void>('programmer', {
        'liste': remindersJson,
        'actives': active,
        'canal': tr('Rappels de tâches'),
        // Nom affiché par Windows ; Android a déjà celui de l'appli.
        'appli': tr('Tâches et mémos'),
      });

  /// Les notifications de rappel peuvent s'afficher.
  static Future<bool> allowed() async => await _call<bool>('autorise') ?? true;

  /// Demande l'autorisation, ou ouvre les réglages si Android ne la
  /// demande plus. Windows : ouvre toujours les réglages.
  static Future<void> askPermission() => _call<void>('demander');

  /// Les rappels sonnent à la minute près ; sinon Android peut les
  /// retarder (version Google Play, tant que l'utilisateur n'a pas accordé
  /// « Alarmes et rappels »).
  static Future<bool> exact() async => await _call<bool>('exacts') ?? true;

  /// Ouvre la page d'Android « Alarmes et rappels » de l'appli.
  static Future<void> askExact() => _call<void>('demander_exacts');

  /// Tâche dont la notification a lancé l'appli, ou `null`.
  static Future<String?> takeOpened() => _call<String>('ouverte');

  /// Notifications touchées pendant que l'appli est ouverte.
  static Stream<String> get opened {
    if (!_listening && supported) {
      _listening = true;
      _channel.setMethodCallHandler((call) async {
        if (call.method != 'nouvelle') return;
        final id = await takeOpened();
        if (id != null) _opened.add(id);
      });
    }
    return _opened.stream;
  }
}

/// Tient à jour les rappels programmés dans le système : à chaque changement
/// des tâches (ici ou reçu par la synchronisation) et à chaque retour dans
/// l'appli. Le système les fait ensuite sonner, appli fermée comprise.
class ReminderScheduler {
  ReminderScheduler(
    this.state, {
    Future<void> Function(String json, List<String> active)? send,
    DateTime Function()? clock,
  }) : _send = send ?? ReminderChannel.schedule,
       _clock = clock ?? DateTime.now;

  final AppState state;
  final Future<void> Function(String json, List<String> active) _send;
  final DateTime Function() _clock;

  /// Rappels transmis au système au plus. La liste est recalculée à chaque
  /// ouverture de l'appli.
  static const maxPlanned = 500;

  static const _delay = Duration(milliseconds: 400);

  Timer? _timer;
  String? _last;

  void start() {
    state.addListener(_changed);
    refresh();
  }

  void dispose() {
    state.removeListener(_changed);
    _timer?.cancel();
  }

  void _changed() {
    // Pas de report à chaque changement : pendant une longue
    // synchronisation, la programmation n'arriverait jamais.
    _timer ??= Timer(_delay, refresh);
  }

  /// Recalcule et transmet, si quelque chose a changé.
  Future<void> refresh() async {
    _timer?.cancel();
    _timer = null;
    final active = [for (final i in _tasks(state)) i.id];
    final json = jsonEncode([
      for (final r in plan(state, _clock())) r.toJson(),
    ]);
    final key = '$json|${active.join(',')}';
    if (key == _last) return;
    _last = key;
    await _send(json, active);
  }

  /// Tâches à faire, avec une échéance et au moins un rappel.
  static Iterable<Item> _tasks(AppState state) => state.everyItem.where(
    (i) =>
        !i.deleted &&
        i.isTask &&
        !i.done &&
        i.dueDate != null &&
        (i.reminders?.rules.isNotEmpty ?? false),
  );

  /// Prochains rappels de toutes les tâches, dans l'ordre.
  static List<PlannedReminder> plan(AppState state, DateTime now) {
    final result = <PlannedReminder>[
      for (final i in _tasks(state))
        for (final at in i.reminders!.upcoming(
          i.dueDate!,
          now,
          limit: maxPlanned,
        ))
          PlannedReminder(at, i, _text(i, at)),
    ]..sort((a, b) => a.at.compareTo(b.at));
    return result.take(maxPlanned).toList();
  }

  /// « Échéance : Demain à 09:00 », vu du moment du rappel.
  static String _text(Item i, DateTime at) => tr('Échéance : {v} à {time}', {
    'v': formatDue(i.dueDate!, at),
    'time': formatMinuteOfDay(i.reminders!.minuteOfDay),
  });
}
