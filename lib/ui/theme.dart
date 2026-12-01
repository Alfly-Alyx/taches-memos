import 'package:material_ui/material_ui.dart';

/// Couleurs de l'interface : gris neutres seulement, en clair comme en
/// sombre. Aucune information ne repose sur la couleur (pas de listes
/// colorées) ; la hiérarchie vient des surfaces, des espacements et du
/// texte.
class Palette {
  const Palette._({
    required this.background,
    required this.sidebar,
    required this.card,
    required this.text,
    required this.muted,
    required this.line,
    required this.selected,
  });

  final Color background;
  final Color sidebar;
  final Color card;
  final Color text;
  final Color muted;
  final Color line;
  final Color selected;

  static const light = Palette._(
    background: Color(0xFFF3F3F1),
    sidebar: Color(0xFFE9E9E6),
    card: Color(0xFFFFFFFF),
    text: Color(0xFF1E1E1E),
    muted: Color(0xFF66666A),
    line: Color(0xFFDCDCD8),
    selected: Color(0xFFD6D6D2),
  );

  static const dark = Palette._(
    background: Color(0xFF151515),
    sidebar: Color(0xFF1C1C1C),
    card: Color(0xFF242424),
    text: Color(0xFFEDEDED),
    muted: Color(0xFFA0A0A4),
    line: Color(0xFF333333),
    selected: Color(0xFF34343A),
  );

  static Palette of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;
}

ThemeData buildTheme(Brightness brightness) {
  final p = brightness == Brightness.dark ? Palette.dark : Palette.light;
  final base = ColorScheme.fromSeed(
    seedColor: Colors.grey,
    brightness: brightness,
    dynamicSchemeVariant: DynamicSchemeVariant.monochrome,
  );
  final scheme = base.copyWith(
    primary: p.text,
    onPrimary: p.card,
    surface: p.background,
    onSurface: p.text,
    onSurfaceVariant: p.muted,
    surfaceContainerLowest: p.card,
    surfaceContainerLow: p.card,
    surfaceContainer: p.sidebar,
    surfaceContainerHigh: p.selected,
    outline: p.muted,
    outlineVariant: p.line,
    secondaryContainer: p.selected,
    onSecondaryContainer: p.text,
  );
  final card = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: p.background,
    visualDensity: VisualDensity.standard,
    dividerTheme: DividerThemeData(space: 1, thickness: 1, color: p.line),
    appBarTheme: AppBarTheme(
      backgroundColor: p.background,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
    ),
    drawerTheme: DrawerThemeData(backgroundColor: p.sidebar),
    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      selectedColor: p.text,
      selectedTileColor: p.selected,
      shape: card,
    ),
    cardTheme: CardThemeData(
      color: p.card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: card.copyWith(side: BorderSide(color: p.line)),
    ),
    checkboxTheme: CheckboxThemeData(
      shape: const CircleBorder(),
      side: BorderSide(color: p.muted, width: 1.5),
    ),
    inputDecorationTheme: const InputDecorationTheme(isDense: true),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: p.muted),
    ),
    tooltipTheme: const TooltipThemeData(
      waitDuration: Duration(milliseconds: 600),
    ),
  );
}
