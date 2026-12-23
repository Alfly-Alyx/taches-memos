import 'dart:convert';

import '../model/models.dart';
import 'task_service.dart';

/// Tâche d'un calendrier (VTODO, RFC 5545), modifiable sans perdre ce que
/// l'appli ne connaît pas : rappels, étiquettes, récurrence, propriétés
/// d'autres logiciels restent dans le fichier.
class IcsTodo {
  IcsTodo._(this._lines, this._start, this._end);

  /// Lignes dépliées du fichier.
  final List<String> _lines;

  /// Lignes `BEGIN:VTODO` et `END:VTODO` de la tâche.
  final int _start;
  int _end;

  static IcsTodo? parse(String text) {
    final lines = text
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAll(RegExp(r'\n[ \t]'), '')
        .split('\n')
        .where((l) => l.isNotEmpty)
        .toList();
    IcsTodo? first;
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].toUpperCase() != 'BEGIN:VTODO') continue;
      final end = lines.indexWhere((l) => l.toUpperCase() == 'END:VTODO', i);
      if (end < 0) break;
      final t = IcsTodo._(lines, i, end);
      // Exceptions d'une série : la tâche principale d'abord.
      if (t.value('RECURRENCE-ID') == null) return t;
      first ??= t;
    }
    return first;
  }

  factory IcsTodo.create(String uid, DateTime now) {
    final stamp = _utc(now);
    return IcsTodo.parse(
      'BEGIN:VCALENDAR\nVERSION:2.0\n'
      'PRODID:-//Taches et memos//FR\n'
      'BEGIN:VTODO\nUID:$uid\nDTSTAMP:$stamp\nCREATED:$stamp\n'
      'LAST-MODIFIED:$stamp\nEND:VTODO\nEND:VCALENDAR',
    )!;
  }

  /// Indice de la propriété [name] de la tâche elle-même (pas celles de ses
  /// rappels), ou -1.
  int _find(String name) {
    var depth = 0;
    for (var i = _start + 1; i < _end; i++) {
      final l = _lines[i].toUpperCase();
      if (l.startsWith('BEGIN:')) {
        depth++;
      } else if (l.startsWith('END:')) {
        depth--;
      } else if (depth == 0 && _name(l) == name) {
        return i;
      }
    }
    return -1;
  }

  static String _name(String line) {
    final m = RegExp(r'^[^:;]*').firstMatch(line);
    return m![0]!.toUpperCase();
  }

  /// Séparateur entre nom (avec paramètres, parfois entre guillemets) et
  /// valeur.
  static int _colon(String line) {
    var quoted = false;
    for (var i = 0; i < line.length; i++) {
      if (line[i] == '"') quoted = !quoted;
      if (line[i] == ':' && !quoted) return i;
    }
    return line.length;
  }

  String? value(String name) {
    final i = _find(name);
    if (i < 0) return null;
    final c = _colon(_lines[i]);
    return c >= _lines[i].length ? '' : _lines[i].substring(c + 1);
  }

  /// Paramètres de la propriété, par exemple `;VALUE=DATE`.
  String params(String name) {
    final i = _find(name);
    if (i < 0) return '';
    return _lines[i].substring(name.length, _colon(_lines[i]));
  }

  void set(String name, String? value, {String params = ''}) {
    final i = _find(name);
    if (value == null) {
      if (i >= 0) {
        _lines.removeAt(i);
        _end--;
      }
      return;
    }
    final line = '$name$params:$value';
    if (i >= 0) {
      _lines[i] = line;
    } else {
      _lines.insert(_start + 1, line);
      _end++;
    }
  }

  static String escape(String s) => s
      .replaceAll(r'\', r'\\')
      .replaceAll('\r\n', '\n')
      .replaceAll('\n', r'\n')
      .replaceAll(',', r'\,')
      .replaceAll(';', r'\;');

  static String unescape(String s) => s.replaceAllMapped(
    RegExp(r'\\(.)'),
    (m) => m[1]!.toLowerCase() == 'n' ? '\n' : m[1]!,
  );

  String get uid => value('UID') ?? '';

  /// Tâche parente (sous-tâche : propriété RELATED-TO, type PARENT).
  String? get parent {
    for (var i = _start + 1; i < _end; i++) {
      final l = _lines[i];
      if (_name(l) != 'RELATED-TO') continue;
      final c = _colon(l);
      final p = l.substring(0, c).toUpperCase();
      if (p.contains('RELTYPE=') && !p.contains('RELTYPE=PARENT')) continue;
      final v = c < l.length ? l.substring(c + 1).trim() : '';
      if (v.isNotEmpty) return v;
    }
    return null;
  }

  bool get done => (value('STATUS') ?? '').toUpperCase() == 'COMPLETED';

  DateTime? get modified =>
      _parse(value('LAST-MODIFIED') ?? value('DTSTAMP'), '')?.toLocal();

  /// Échéance, en date locale.
  String? get due {
    final d = _parse(value('DUE'), params('DUE'));
    return d == null ? null : isoDay(d.toLocal());
  }

  /// 1 à 4 : haute ; 5 : normale ; 6 à 9 : basse (RFC 5545).
  Importance get importance {
    final p = int.tryParse(value('PRIORITY') ?? '') ?? 0;
    return p <= 0
        ? Importance.none
        : p < 5
        ? Importance.high
        : p == 5
        ? Importance.normal
        : Importance.low;
  }

  TaskData data(String list) => TaskData(
    title: unescape(value('SUMMARY') ?? '').trim(),
    body: unescape(value('DESCRIPTION') ?? '').trim(),
    done: done,
    due: due,
    importance: importance,
    list: list,
  );

  void setImportance(Importance i) => set('PRIORITY', switch (i) {
    Importance.none => null,
    Importance.low => '9',
    Importance.normal => '5',
    Importance.high => '1',
  });

  /// Change le jour de l'échéance ; une heure déjà choisie est gardée, et
  /// le début ([DTSTART]) est décalé d'autant pour rester avant.
  void setDue(String? day) {
    if (day == null) {
      set('DUE', null);
      // Une série doit garder son point de départ.
      return;
    }
    final target = DateTime.parse(day);
    final old = due;
    final days = old == null
        ? 0
        : DateTime.utc(target.year, target.month, target.day)
              .difference(
                DateTime.utc(
                  DateTime.parse(old).year,
                  DateTime.parse(old).month,
                  DateTime.parse(old).day,
                ),
              )
              .inDays;
    if (old == null) {
      set('DUE', _day(target), params: ';VALUE=DATE');
      // DUE et DTSTART doivent être du même type, DUE après DTSTART.
      if (value('RRULE') == null) set('DTSTART', null);
    } else {
      _shift('DUE', days);
      _shift('DTSTART', days);
    }
  }

  void _shift(String name, int days) {
    final v = value(name);
    if (v == null || days == 0) return;
    final m = RegExp(r'^(\d{4})(\d{2})(\d{2})(T(\d{2})(\d{2})(\d{2})(Z?))?$')
        .firstMatch(v.trim());
    if (m == null) return;
    int n(int g) => int.parse(m[g]!);
    if (m[8] == 'Z') {
      // Même heure locale, y compris au changement d'heure.
      final l = DateTime.utc(n(1), n(2), n(3), n(5), n(6), n(7)).toLocal();
      final s = DateTime(
        l.year,
        l.month,
        l.day + days,
        l.hour,
        l.minute,
        l.second,
      );
      set(name, _utc(s), params: params(name));
    } else {
      final d = DateTime.utc(n(1), n(2), n(3) + days);
      set(name, '${_day(d)}${m[4] ?? ''}', params: params(name));
    }
  }

  void setDone(bool v, DateTime now) {
    if (v && _advance()) return;
    if (v) {
      set('STATUS', 'COMPLETED');
      set('COMPLETED', _utc(now));
      set('PERCENT-COMPLETE', '100');
    } else {
      set('STATUS', 'NEEDS-ACTION');
      set('COMPLETED', null);
      set('PERCENT-COMPLETE', null);
    }
  }

  /// Tâche récurrente terminée : passe à la fois suivante au lieu de
  /// terminer toute la série. Seules les règles simples (tous les n jours,
  /// semaines, mois, ans) sont comprises ; `false` sinon.
  bool _advance() {
    final rule = value('RRULE');
    final day = due;
    if (rule == null || day == null) return false;
    final parts = {
      for (final p in rule.toUpperCase().split(';'))
        if (p.contains('=')) p.split('=').first: p.split('=').last,
    };
    final d = DateTime.parse(day);
    // Une seule précision qui répète la date elle-même ne change rien.
    const days = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'];
    final simple = parts.entries.every(
      (e) => switch (e.key) {
        'FREQ' || 'INTERVAL' || 'COUNT' || 'UNTIL' || 'WKST' => true,
        'BYDAY' => parts['FREQ'] == 'WEEKLY' && e.value == days[d.weekday - 1],
        'BYMONTHDAY' => e.value == '${d.day}',
        'BYMONTH' => parts['FREQ'] == 'YEARLY' && e.value == '${d.month}',
        _ => false,
      },
    );
    if (!simple) return false;
    final n = int.tryParse(parts['INTERVAL'] ?? '1') ?? 1;
    DateTime? next;
    switch (parts['FREQ']) {
      case 'DAILY':
        next = DateTime(d.year, d.month, d.day + n);
      case 'WEEKLY':
        next = DateTime(d.year, d.month, d.day + 7 * n);
      case 'MONTHLY' || 'YEARLY':
        final step = parts['FREQ'] == 'MONTHLY' ? n : 12 * n;
        // Un mois sans ce jour (31, 29 février) est sauté (RFC 5545).
        for (var k = 1; k <= 60 && next == null; k++) {
          final c = DateTime(d.year, d.month + step * k, d.day);
          if (c.day == d.day) next = c;
        }
    }
    if (next == null || n < 1) return false;
    final count = int.tryParse(parts['COUNT'] ?? '');
    if (count != null && count <= 1) return false;
    final until = RegExp(r'^(\d{8})').firstMatch(parts['UNTIL'] ?? '');
    if (until != null && _day(next).compareTo(until[1]!) > 0) return false;
    setDue(isoDay(next));
    if (count != null) {
      set(
        'RRULE',
        rule.replaceFirst(
          RegExp(r'COUNT=\d+', caseSensitive: false),
          'COUNT=${count - 1}',
        ),
      );
    }
    set('STATUS', 'NEEDS-ACTION');
    return true;
  }

  void setParent(String uid) => set('RELATED-TO', uid);

  void touch(DateTime now) {
    set('LAST-MODIFIED', _utc(now));
    set('DTSTAMP', _utc(now));
    set('SEQUENCE', '${(int.tryParse(value('SEQUENCE') ?? '') ?? 0) + 1}');
  }

  /// Fichier complet, lignes repliées à 75 octets.
  String build() {
    final b = StringBuffer();
    for (final l in _lines) {
      var width = 0;
      for (final r in l.runes) {
        final ch = String.fromCharCode(r);
        final n = utf8.encode(ch).length;
        if (width + n > 74) {
          b.write('\r\n ');
          width = 1;
        }
        b.write(ch);
        width += n;
      }
      b.write('\r\n');
    }
    return b.toString();
  }

  static String _day(DateTime d) => isoDay(d).replaceAll('-', '');

  static String _utc(DateTime d) {
    final u = d.toUtc();
    String p(int v) => v.toString().padLeft(2, '0');
    return '${_day(u)}T${p(u.hour)}${p(u.minute)}${p(u.second)}Z';
  }

  /// Date (`AAAAMMJJ`) ou date et heure. Avec un fuseau nommé (TZID) ou sans
  /// fuseau, la date écrite est gardée telle quelle.
  static DateTime? _parse(String? v, String params) {
    if (v == null) return null;
    final m = RegExp(r'^(\d{4})(\d{2})(\d{2})(?:T(\d{2})(\d{2})(\d{2})(Z?))?')
        .firstMatch(v.trim());
    if (m == null) return null;
    int n(int g) => int.parse(m[g] ?? '0');
    return m[7] == 'Z'
        ? DateTime.utc(n(1), n(2), n(3), n(4), n(5), n(6))
        : DateTime(n(1), n(2), n(3), n(4), n(5), n(6));
  }
}
