import 'package:material_ui/material_ui.dart';

import '../state/app_state.dart';

/// Rend l'[AppState] accessible à tous les écrans et les reconstruit à
/// chaque changement.
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
    : super(notifier: state);

  static AppState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  /// Accès sans abonnement, pour les gestionnaires d'événements.
  static AppState read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
