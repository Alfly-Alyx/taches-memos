import 'package:intl/intl.dart';
import 'package:taches_memos/l10n/tr.dart';

import '../model/reminders.dart';

/// Échéance en texte court : « Aujourd'hui », « Demain », « En retard · … ».
String formatDue(String isoDate, DateTime today) {
  final due = DateTime.parse(isoDate);
  final d0 = DateTime(today.year, today.month, today.day);
  final days = DateTime(due.year, due.month, due.day).difference(d0).inDays;
  final label = DateFormat.MMMEd(AppLanguage.intlLocale).format(due);
  if (days < 0) return tr('En retard · {label}', {'label': label});
  if (days == 0) return tr('Aujourd\'hui');
  if (days == 1) return tr('Demain');
  return label;
}

/// Durée en texte court : « 15 min », « 1 h », « 1 h 30 ».
String formatDuration(int minutes) {
  if (minutes < 60) return '$minutes\u00a0min';
  final h = minutes ~/ 60;
  final m = minutes % 60;
  return m == 0
      ? '$h\u00a0h'
      : '$h\u00a0h\u00a0${m.toString().padLeft(2, '0')}';
}

/// Date au format AAAA-MM-JJ utilisé en base.
String toIsoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// Durées proposées dans le détail d'une tâche, en minutes.
const durationChoices = [5, 15, 30, 45, 60, 90, 120, 180, 240, 480];

/// Heure d'horloge (« 09:00 ») depuis les minutes écoulées depuis minuit.
String formatMinuteOfDay(int minutes) =>
    DateFormat.Hm(AppLanguage.intlLocale)
        .format(DateTime(2000, 1, 1, minutes ~/ 60, minutes % 60));

/// Règle de rappel en toutes lettres : « Tous les 2 jours avant ».
String formatReminder(ReminderRule r) {
  final n = r.count;
  if (n == 0) return tr('À l\'échéance');
  if (r.repeat) {
    return r.hours
        ? plural(n, 'Toutes les heures avant', 'Toutes les {n} heures avant')
        : plural(n, 'Tous les jours avant', 'Tous les {n} jours avant');
  }
  return r.hours
      ? plural(n, '{n} heure avant', '{n} heures avant')
      : plural(n, '{n} jour avant', '{n} jours avant');
}
