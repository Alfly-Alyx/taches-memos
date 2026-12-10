import 'package:intl/intl.dart';
import 'package:taches_memos/l10n/tr.dart';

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
