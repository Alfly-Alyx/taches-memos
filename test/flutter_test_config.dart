import 'dart:async';

import 'package:taches_memos/l10n/tr.dart';

/// Les tests vérifient les textes français (la machine de test est en
/// anglais) ; ceux de la traduction anglaise choisissent l'anglais.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  AppLanguage.set('fr');
  await testMain();
}
