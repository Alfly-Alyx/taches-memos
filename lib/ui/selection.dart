import 'package:material_ui/material_ui.dart';

/// Élément ouvert dans le panneau de détail (PC).
///
/// Sur PC, la disposition principale place ce widget au-dessus des listes :
/// ouvrir un élément l'affiche alors dans le panneau de droite au lieu
/// d'une nouvelle page.
class DetailHost extends InheritedNotifier<ValueNotifier<String?>> {
  const DetailHost({
    super.key,
    required ValueNotifier<String?> selection,
    required super.child,
  }) : super(notifier: selection);

  static ValueNotifier<String?>? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DetailHost>()?.notifier;
}
