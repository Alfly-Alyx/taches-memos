import 'package:material_ui/material_ui.dart';

/// Thème sans couleurs d'accent : uniquement des nuances de gris, en mode
/// clair comme en mode sombre. Aucune information ne repose sur la couleur.
ThemeData buildTheme(Brightness brightness) {
  final scheme = ColorScheme.fromSeed(
    seedColor: Colors.grey,
    brightness: brightness,
    dynamicSchemeVariant: DynamicSchemeVariant.monochrome,
  );
  return ThemeData(
    colorScheme: scheme,
    visualDensity: VisualDensity.standard,
    dividerTheme: const DividerThemeData(space: 1, thickness: 1),
    listTileTheme: const ListTileThemeData(
      contentPadding: EdgeInsets.symmetric(horizontal: 16),
    ),
  );
}
