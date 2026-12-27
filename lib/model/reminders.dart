import 'dart:convert';

/// Règle de rappel d'une tâche, comptée à rebours depuis son échéance :
/// « 2 jours avant », « tous les 2 jours avant », « 3 heures avant »,
/// « toutes les 3 heures avant » (demande d'Alyx, 23/12/2026).
class ReminderRule {
  const ReminderRule(this.count, {this.hours = false, this.repeat = false});

  /// Nombre de jours ou d'heures ; 0 : à l'échéance même.
  final int count;

  /// Compte en heures ; sinon en jours.
  final bool hours;

  /// Répété jusqu'à l'échéance, comprise ; sinon une seule fois.
  final bool repeat;

  Map<String, Object?> toJson() => {
    'n': count,
    'u': hours ? 'h' : 'j',
    if (repeat) 'r': true,
  };

  static ReminderRule? fromJson(Object? j) {
    if (j is! Map) return null;
    final n = j['n'];
    if (n is! int || n < 0) return null;
    return ReminderRule(
      n,
      hours: j['u'] == 'h',
      repeat: j['r'] == true && n > 0,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ReminderRule &&
      other.count == count &&
      (count == 0 || other.hours == hours) &&
      other.repeat == repeat;

  @override
  int get hashCode => Object.hash(count, count != 0 && hours, repeat);
}

/// Rappels d'une tâche et heure de son échéance (l'échéance elle-même est
/// une date sans heure). Immuable. Stocké en JSON dans la tâche.
class ReminderPlan {
  const ReminderPlan({
    this.minuteOfDay = defaultMinuteOfDay,
    this.rules = const [],
  });

  static const defaultMinuteOfDay = 9 * 60;

  /// Répétitions en heures : silence de 22 h à 7 h.
  static const quietFrom = 22;
  static const quietTo = 7;

  /// Heure de l'échéance, en minutes depuis minuit.
  final int minuteOfDay;
  final List<ReminderRule> rules;

  ReminderPlan withTime(int minutes) =>
      ReminderPlan(minuteOfDay: minutes, rules: rules);

  ReminderPlan add(ReminderRule r) => rules.contains(r)
      ? this
      : ReminderPlan(minuteOfDay: minuteOfDay, rules: [...rules, r]);

  ReminderPlan remove(ReminderRule r) => ReminderPlan(
    minuteOfDay: minuteOfDay,
    rules: [
      for (final x in rules)
        if (x != r) x,
    ],
  );

  String encode() => jsonEncode({
    'h': minuteOfDay,
    'r': [for (final r in rules) r.toJson()],
  });

  /// `null` si [raw] est absent ou illisible.
  static ReminderPlan? decode(Object? raw) {
    if (raw is! String || raw.isEmpty) return null;
    try {
      final j = jsonDecode(raw) as Map;
      final h = j['h'];
      return ReminderPlan(
        minuteOfDay: h is int && h >= 0 && h < 24 * 60 ? h : defaultMinuteOfDay,
        rules: [
          for (final r in j['r'] as List? ?? const [])
            ?ReminderRule.fromJson(r),
        ],
      );
    } catch (_) {
      return null;
    }
  }

  /// Moment de l'échéance [dueDate] (AAAA-MM-JJ), heure locale.
  DateTime dueAt(String dueDate) {
    final d = DateTime.parse(dueDate);
    return DateTime(
      d.year,
      d.month,
      d.day,
      minuteOfDay ~/ 60,
      minuteOfDay % 60,
    );
  }

  /// Prochains rappels après [now], dans l'ordre, sans doublon, [limit] au
  /// plus. Un rappel dont l'heure est déjà passée n'est pas rattrapé.
  List<DateTime> upcoming(String dueDate, DateTime now, {int limit = 500}) {
    final due = dueAt(dueDate);
    if (!due.isAfter(now)) return const [];
    final result = <DateTime>{};
    for (final r in rules) {
      result.addAll(_of(r, due, now, limit));
    }
    return (result.toList()..sort()).take(limit).toList();
  }

  static Iterable<DateTime> _of(
    ReminderRule r,
    DateTime due,
    DateTime now,
    int limit,
  ) sync* {
    // En jours : même heure d'horloge, changement d'heure compris.
    DateTime at(int n) => r.hours
        ? due.subtract(Duration(hours: n))
        : DateTime(due.year, due.month, due.day - n, due.hour, due.minute);
    if (!r.repeat || r.count == 0) {
      final t = at(r.count);
      if (t.isAfter(now)) yield t;
      return;
    }
    final left = due.difference(now);
    // Une période de plus que nécessaire : le changement d'heure peut
    // décaler d'une heure ; les moments passés sont écartés ci-dessous.
    final k = (r.hours ? left.inHours : left.inDays) ~/ r.count + 1;
    var n = 0;
    for (var i = k; i >= 0 && n < limit; i--) {
      final t = at(i * r.count);
      if (!t.isAfter(now)) continue;
      if (r.hours && i > 0 && (t.hour >= quietFrom || t.hour < quietTo)) {
        continue;
      }
      n++;
      yield t;
    }
  }
}
