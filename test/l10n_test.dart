import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:taches_memos/l10n/en.dart';
import 'package:taches_memos/l10n/tr.dart';
import 'package:taches_memos/model/models.dart';

/// Textes passés à tr(...) ou plural(...) dans le code.
Set<String> _keysInCode() {
  final keys = <String>{};
  final lit = RegExp(
    r"""(?:\btr\(|plural\([^,]+,)\s*(['"])((?:\\.|(?!\1).)*)\1""",
  );
  final lit2 = RegExp(
    r"""plural\([^,]+,\s*(['"])(?:\\.|(?!\1).)*\1\s*,\s*(['"])((?:\\.|(?!\2).)*)\2""",
  );
  String unescape(String s) => s
      .replaceAll(r"\'", "'")
      .replaceAll(r'\"', '"')
      .replaceAll(r'\n', '\n')
      .replaceAll(r'\$', r'$');
  for (final f in Directory('lib').listSync(recursive: true)) {
    if (f is! File || !f.path.endsWith('.dart') || f.path.contains('l10n')) {
      continue;
    }
    final src = f.readAsStringSync().replaceAll(RegExp(r'\s*\n\s*'), ' ');
    for (final m in lit.allMatches(src)) {
      keys.add(unescape(m[2]!));
    }
    for (final m in lit2.allMatches(src)) {
      keys.add(unescape(m[3]!));
    }
  }
  return keys;
}

void main() {
  tearDown(() => AppLanguage.set('fr'));

  test('chaque texte de l\'interface a sa traduction anglaise', () {
    final keys = _keysInCode();
    expect(keys.length, greaterThan(300));
    final missing = keys.where((k) => !enStrings.containsKey(k)).toList();
    expect(missing, isEmpty);
  });

  test('mêmes valeurs variables en français et en anglais', () {
    final ph = RegExp(r'\{(\w+)\}');
    for (final e in enStrings.entries) {
      final a = ph.allMatches(e.key).map((m) => m[1]).toSet();
      final b = ph.allMatches(e.value).map((m) => m[1]).toSet();
      expect(b, a, reason: e.key);
    }
  });

  test('tr et plural suivent la langue', () {
    AppLanguage.set('fr');
    expect(tr('Annuler'), 'Annuler');
    expect(plural(2, '{n} lien', '{n} liens'), '2 liens');
    expect(Importance.high.label, 'Haute');
    AppLanguage.set('en');
    expect(tr('Annuler'), 'Cancel');
    expect(tr('Tâches ({length})', {'length': 3}), 'Tasks (3)');
    expect(plural(1, '{n} lien', '{n} liens'), '1 link');
    expect(plural(0, '{n} lien', '{n} liens'), '0 links');
    expect(Importance.high.label, 'High');
    expect(AppLanguage.intlLocale, 'en_US');
  });
}
