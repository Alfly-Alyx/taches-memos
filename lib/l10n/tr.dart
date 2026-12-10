import 'dart:ui' show PlatformDispatcher;

import 'en.dart';

/// Langue de l'interface : celle du système (français ou anglais ; toute
/// autre langue → anglais, sauf le français et ses variantes).
///
/// Le texte français sert de clé : `tr('Annuler')` renvoie « Cancel » en
/// anglais. Les valeurs variables s'écrivent `{nom}` :
/// `tr('{n} tâches', {'n': 3})`.
class AppLanguage {
  AppLanguage._();

  static String _code = _fromSystem();

  /// `fr` ou `en`.
  static String get code => _code;
  static bool get isEnglish => _code == 'en';

  /// Pour les dates (intl).
  static String get intlLocale => isEnglish ? 'en_US' : 'fr_FR';

  static String _fromSystem() {
    final l = PlatformDispatcher.instance.locale.languageCode;
    return l == 'fr' ? 'fr' : 'en';
  }

  /// Relit la langue du système (appelé quand elle change).
  static bool refresh() {
    final c = _fromSystem();
    if (c == _code) return false;
    _code = c;
    return true;
  }

  /// Pour les tests.
  static void set(String code) => _code = code == 'fr' ? 'fr' : 'en';
}

final _placeholder = RegExp(r'\{(\w+)\}');

String tr(String fr, [Map<String, Object?> args = const {}]) {
  final text = AppLanguage.isEnglish ? (enStrings[fr] ?? fr) : fr;
  if (args.isEmpty) return text;
  return text.replaceAllMapped(
    _placeholder,
    (m) => args.containsKey(m[1]) ? '${args[m[1]]}' : m[0]!,
  );
}

/// Accord simple : `plural(n, '{n} tâche', '{n} tâches')`.
String plural(int n, String one, String many) =>
    tr(n == 1 || (n == 0 && !AppLanguage.isEnglish) ? one : many, {'n': n});
