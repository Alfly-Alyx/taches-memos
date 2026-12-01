/// Reconnaissance des dates écrites en français dans un texte libre.
///
/// Fonctionne par règles, sans IA : « demain », « vendredi », « jeudi
/// prochain », « dans 3 jours », « 12/03 », « 12 mars 2027 », « mar. 3 déc. »
/// (format de Microsoft To Do), « fin du mois », etc.
library;

/// Date trouvée dans un texte, avec sa position.
class DateMatch {
  DateMatch(this.date, this.start, this.end);

  final DateTime date;
  final int start;
  final int end;
}

const _weekdays = {
  'lundi': DateTime.monday,
  'mardi': DateTime.tuesday,
  'mercredi': DateTime.wednesday,
  'jeudi': DateTime.thursday,
  'vendredi': DateTime.friday,
  'samedi': DateTime.saturday,
  'dimanche': DateTime.sunday,
};

/// Mois, noms complets et abréviations usuelles (avec ou sans point).
const _months = {
  'janvier': 1, 'janv': 1, 'jan': 1, //
  'février': 2, 'fevrier': 2, 'févr': 2, 'fevr': 2, 'fév': 2, 'fev': 2,
  'mars': 3, 'mar': 3,
  'avril': 4, 'avr': 4,
  'mai': 5,
  'juin': 6,
  'juillet': 7, 'juil': 7,
  'août': 8, 'aout': 8,
  'septembre': 9, 'sept': 9, 'sep': 9,
  'octobre': 10, 'oct': 10,
  'novembre': 11, 'nov': 11,
  'décembre': 12, 'decembre': 12, 'déc': 12, 'dec': 12,
};

const _weekdayAbbr =
    r'(?:lun|mar|mer|jeu|ven|sam|dim)\.?|lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche';

final _monthAlternation =
    (_months.keys.toList()..sort((a, b) => b.length.compareTo(a.length)))
        .map(RegExp.escape)
        .join('|');

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

DateTime _addDays(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);

/// Prochain [weekday] strictement après [today].
DateTime _nextWeekday(DateTime today, int weekday) {
  var delta = (weekday - today.weekday) % 7;
  if (delta == 0) delta = 7;
  return _addDays(today, delta);
}

/// Date sans année : cette année, ou l'an prochain si elle est passée depuis
/// plus de 60 jours (« 12 janvier » écrit en décembre).
DateTime _resolveYear(int day, int month, DateTime today) {
  final candidate = DateTime(today.year, month, day);
  if (candidate.isBefore(_addDays(_day(today), -60))) {
    return DateTime(today.year + 1, month, day);
  }
  return candidate;
}

bool _valid(int y, int m, int d) {
  if (m < 1 || m > 12 || d < 1 || d > 31) return false;
  final dt = DateTime(y, m, d);
  return dt.month == m && dt.day == d;
}

class _Rule {
  _Rule(String pattern, this.resolve)
    : re = RegExp(pattern, caseSensitive: false, unicode: true);

  final RegExp re;
  final DateTime? Function(RegExpMatch m, DateTime today) resolve;
}

final _rules = <_Rule>[
  // 2027-03-12
  _Rule(r'\b(\d{4})-(\d{1,2})-(\d{1,2})\b', (m, t) {
    final y = int.parse(m[1]!), mo = int.parse(m[2]!), d = int.parse(m[3]!);
    return _valid(y, mo, d) ? DateTime(y, mo, d) : null;
  }),
  // 12/03/2027, 12/03/27, 12.03.2027, 12-03-2027, 12/03
  _Rule(r'\b(\d{1,2})[/.\-](\d{1,2})(?:[/.\-](\d{2}|\d{4}))?\b', (m, t) {
    final d = int.parse(m[1]!), mo = int.parse(m[2]!);
    if (m[3] == null) {
      return _valid(t.year, mo, d) ? _resolveYear(d, mo, t) : null;
    }
    var y = int.parse(m[3]!);
    if (y < 100) y += 2000;
    return _valid(y, mo, d) ? DateTime(y, mo, d) : null;
  }),
  // (mar.) 3 déc. (2026), 1er mars, 12 mars 2027
  _Rule(
    '(?:\\b(?:$_weekdayAbbr)\\s+)?\\b(\\d{1,2})(?:er)?\\s+($_monthAlternation)\\.?(?:\\s+(\\d{4}))?(?![\\p{L}])',
    (m, t) {
      final d = int.parse(m[1]!);
      final mo = _months[m[2]!.toLowerCase()]!;
      if (m[3] != null) {
        final y = int.parse(m[3]!);
        return _valid(y, mo, d) ? DateTime(y, mo, d) : null;
      }
      return _valid(t.year, mo, d) ? _resolveYear(d, mo, t) : null;
    },
  ),
  _Rule(r"\baujourd['’]hui\b|\bce soir\b|\bce matin\b", (m, t) => _day(t)),
  _Rule(r'\baprès[- ]demain\b|\bapres[- ]demain\b', (m, t) => _addDays(t, 2)),
  _Rule(r'\bdemain\b', (m, t) => _addDays(t, 1)),
  _Rule(
    r'\bdans\s+(\d{1,3}|un|une|deux|trois|quatre|cinq|six|sept|huit|dix|quinze)\s+(jours?|semaines?|mois)\b',
    (m, t) {
      const words = {
        'un': 1,
        'une': 1,
        'deux': 2,
        'trois': 3,
        'quatre': 4,
        'cinq': 5,
        'six': 6,
        'sept': 7,
        'huit': 8,
        'dix': 10,
        'quinze': 15,
      };
      final n = int.tryParse(m[1]!) ?? words[m[1]!.toLowerCase()]!;
      final unit = m[2]!.toLowerCase();
      if (unit.startsWith('jour')) return _addDays(t, n);
      if (unit.startsWith('semaine')) return _addDays(t, 7 * n);
      return DateTime(t.year, t.month + n, t.day);
    },
  ),
  _Rule(r'\bsemaine prochaine\b', (m, t) => _nextWeekday(t, DateTime.monday)),
  _Rule(
    r'\b(?:cette semaine|fin de (?:la )?semaine)\b',
    (m, t) => t.weekday <= DateTime.friday
        ? _addDays(t, DateTime.friday - t.weekday)
        : _nextWeekday(t, DateTime.friday),
  ),
  _Rule(
    r'\bce week-?end\b',
    (m, t) => t.weekday == DateTime.saturday || t.weekday == DateTime.sunday
        ? _day(t)
        : _nextWeekday(t, DateTime.saturday),
  ),
  _Rule(
    r'\bfin (?:du|de ce) mois\b',
    (m, t) => DateTime(t.year, t.month + 1, 0),
  ),
  _Rule(r'\bmois prochain\b', (m, t) => DateTime(t.year, t.month + 1, 1)),
  // vendredi, ce vendredi, vendredi prochain
  _Rule(
    r'\b(?:ce\s+)?(lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche)(\s+prochain)?\b',
    (m, t) => _nextWeekday(t, _weekdays[m[1]!.toLowerCase()]!),
  ),
];

/// Cherche la première date du texte (au sens de la position).
DateMatch? findDate(String text, DateTime today) {
  DateMatch? best;
  for (final rule in _rules) {
    for (final m in rule.re.allMatches(text)) {
      if (best != null && m.start >= best.start) break;
      final d = rule.resolve(m, today);
      if (d != null) {
        best = DateMatch(d, m.start, m.end);
        break;
      }
    }
  }
  return best;
}
