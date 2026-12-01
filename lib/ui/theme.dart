import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Vrai sur Windows, Linux et macOS : densité et formes d'une appli de
/// bureau.
bool get isDesktopPlatform =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.macOS);

/// Couleurs de l'interface, proches de celles de Windows 11 : gris neutres
/// et une seule couleur d'accent (bleu Windows) pour la sélection, les
/// cases cochées et le bouton principal. Aucune information ne repose sur
/// la couleur (pas de listes colorées).
class Palette {
  const Palette._({
    required this.background,
    required this.sidebar,
    required this.card,
    required this.text,
    required this.muted,
    required this.line,
    required this.selected,
    required this.hover,
    required this.accent,
    required this.onAccent,
  });

  /// Fond de la fenêtre.
  final Color background;

  /// Volet de navigation.
  final Color sidebar;

  /// Zone de contenu (liste des tâches ou des mémos), cartes, champs.
  final Color card;
  final Color text;
  final Color muted;
  final Color line;

  /// Élément sélectionné.
  final Color selected;

  /// Survol.
  final Color hover;
  final Color accent;
  final Color onAccent;

  static const light = Palette._(
    background: Color(0xFFF3F3F3),
    sidebar: Color(0xFFF3F3F3),
    card: Color(0xFFFFFFFF),
    text: Color(0xFF1B1B1B),
    muted: Color(0xFF616161),
    line: Color(0xFFE5E5E5),
    selected: Color(0xFFE6E6E6),
    hover: Color(0xFFF0F0F0),
    accent: Color(0xFF005FB8),
    onAccent: Color(0xFFFFFFFF),
  );

  static const dark = Palette._(
    background: Color(0xFF202020),
    sidebar: Color(0xFF202020),
    card: Color(0xFF2B2B2B),
    text: Color(0xFFF2F2F2),
    muted: Color(0xFFB4B4B4),
    line: Color(0xFF3A3A3A),
    selected: Color(0xFF383838),
    hover: Color(0xFF323232),
    accent: Color(0xFF60CDFF),
    onAccent: Color(0xFF000000),
  );

  static Palette of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;
}

ThemeData buildTheme(Brightness brightness, {bool? desktop}) {
  final isDesktop = desktop ?? isDesktopPlatform;
  final p = brightness == Brightness.dark ? Palette.dark : Palette.light;
  final base = ColorScheme.fromSeed(
    seedColor: p.accent,
    brightness: brightness,
  );
  final scheme = base.copyWith(
    primary: p.accent,
    onPrimary: p.onAccent,
    surface: p.background,
    onSurface: p.text,
    onSurfaceVariant: p.muted,
    surfaceContainerLowest: p.card,
    surfaceContainerLow: p.card,
    surfaceContainer: p.card,
    surfaceContainerHigh: p.card,
    surfaceContainerHighest: p.selected,
    outline: p.muted,
    outlineVariant: p.line,
    secondaryContainer: p.selected,
    onSecondaryContainer: p.text,
  );
  // Formes peu arrondies, comme les contrôles Windows.
  final radius = BorderRadius.circular(isDesktop ? 4 : 8);
  final shape = RoundedRectangleBorder(borderRadius: radius);
  final buttonShape = WidgetStatePropertyAll<OutlinedBorder>(shape);
  final typography = Typography.material2021(platform: defaultTargetPlatform);
  var textTheme =
      (brightness == Brightness.dark ? typography.white : typography.black)
          .apply(bodyColor: p.text, displayColor: p.text);
  if (isDesktop) {
    // Tailles de texte d'une appli Windows (corps 14 px).
    textTheme = textTheme.copyWith(
      headlineSmall: textTheme.headlineSmall?.copyWith(fontSize: 22),
      titleLarge: textTheme.titleLarge?.copyWith(fontSize: 18),
      titleMedium: textTheme.titleMedium?.copyWith(fontSize: 15),
      bodyLarge: textTheme.bodyLarge?.copyWith(fontSize: 14, letterSpacing: 0),
      bodyMedium: textTheme.bodyMedium?.copyWith(
        fontSize: 13,
        letterSpacing: 0,
      ),
      bodySmall: textTheme.bodySmall?.copyWith(fontSize: 12, letterSpacing: 0),
      labelLarge: textTheme.labelLarge?.copyWith(fontSize: 13),
    );
  }
  return ThemeData(
    colorScheme: scheme,
    textTheme: textTheme,
    scaffoldBackgroundColor: p.background,
    canvasColor: p.card,
    hoverColor: p.hover,
    splashFactory: isDesktop ? NoSplash.splashFactory : null,
    visualDensity: isDesktop ? VisualDensity.compact : VisualDensity.standard,
    dividerTheme: DividerThemeData(space: 1, thickness: 1, color: p.line),
    appBarTheme: AppBarTheme(
      backgroundColor: p.background,
      foregroundColor: p.text,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      titleTextStyle: textTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.w600,
      ),
    ),
    drawerTheme: DrawerThemeData(
      backgroundColor: p.sidebar,
      shape: const RoundedRectangleBorder(),
    ),
    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      selectedColor: p.text,
      selectedTileColor: p.selected,
      shape: shape,
    ),
    cardTheme: CardThemeData(
      color: p.card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: shape.copyWith(side: BorderSide(color: p.line)),
    ),
    checkboxTheme: CheckboxThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(3)),
      side: BorderSide(color: p.muted, width: 1.2),
      fillColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? p.accent : null,
      ),
      checkColor: WidgetStatePropertyAll(p.onAccent),
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: p.card,
      border: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: p.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: p.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: p.accent, width: 1.5),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(shape: buttonShape),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(shape: buttonShape),
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(shape: buttonShape),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(shape: buttonShape),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: p.muted, shape: shape),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: p.card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: p.line),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    ),
    tooltipTheme: const TooltipThemeData(
      waitDuration: Duration(milliseconds: 600),
    ),
  );
}
