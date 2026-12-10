import 'package:flutter/foundation.dart';
import 'package:taches_memos/l10n/tr.dart';
import 'package:material_ui/material_ui.dart';

/// Vrai sur Windows, Linux et macOS : densité d'une appli de bureau.
bool get isDesktopPlatform =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.macOS);

/// Couleur d'accent, au choix dans Paramètres › Apparence.
enum AccentChoice {
  vert(
    'Vert',
    light: Color(0xFF1A9467),
    lightSoft: Color(0xFFE8F6EF),
    dark: Color(0xFF4CC38A),
    darkSoft: Color(0xFF16302A),
    markTop: Color(0xFF34C08A),
    markBottom: Color(0xFF168060),
  ),
  bleu(
    'Bleu',
    light: Color(0xFF2563EB),
    lightSoft: Color(0xFFEDF3FE),
    dark: Color(0xFF6AA6FF),
    darkSoft: Color(0xFF182A45),
    markTop: Color(0xFF5B8DEF),
    markBottom: Color(0xFF1D4FD0),
  );

  const AccentChoice(
    this._label, {
    required this.light,
    required this.lightSoft,
    required this.dark,
    required this.darkSoft,
    required this.markTop,
    required this.markBottom,
  });

  final String _label;
  String get label => tr(_label);
  final Color light;
  final Color lightSoft;
  final Color dark;
  final Color darkSoft;

  /// Dégradé du logo.
  final Color markTop;
  final Color markBottom;

  static const fallback = AccentChoice.vert;

  static AccentChoice byNameOr(String? name) => AccentChoice.values.firstWhere(
    (a) => a.name == name,
    orElse: () => fallback,
  );
}

/// Couleurs de l'interface.
///
/// Inspirées des applis de tâches et de notes les plus soignées (Things,
/// Linear, Apple Notes) : des gris légèrement chauds, beaucoup de blanc,
/// une seule couleur d'accent pour la sélection, les cases cochées et les
/// actions principales. Les listes n'ont pas de couleur.
class Palette extends ThemeExtension<Palette> {
  const Palette._({
    required this.background,
    required this.sidebar,
    required this.card,
    required this.text,
    required this.muted,
    required this.faint,
    required this.line,
    required this.hover,
    required this.tile,
    required this.tileHover,
    required this.selected,
    required this.accent,
    required this.accentSoft,
    required this.onAccent,
    required this.danger,
    required this.markTop,
    required this.markBottom,
  });

  factory Palette.build(Brightness brightness, AccentChoice a) =>
      brightness == Brightness.dark
      ? Palette._(
          background: const Color(0xFF19191B),
          sidebar: const Color(0xFF131315),
          card: const Color(0xFF202023),
          text: const Color(0xFFEDEDEF),
          muted: const Color(0xFF9A9AA2),
          faint: const Color(0xFF66666E),
          line: const Color(0xFF2A2A2E),
          hover: const Color(0xFF232326),
          tile: const Color(0xFF222225),
          tileHover: const Color(0xFF2A2A2E),
          selected: const Color(0xFF2A2A2F),
          accent: a.dark,
          accentSoft: a.darkSoft,
          onAccent: const Color(0xFF111114),
          danger: const Color(0xFFF0776D),
          markTop: a.markTop,
          markBottom: a.markBottom,
        )
      : Palette._(
          background: const Color(0xFFFFFFFF),
          sidebar: const Color(0xFFF7F7F5),
          card: const Color(0xFFFFFFFF),
          text: const Color(0xFF1D1D1F),
          muted: const Color(0xFF6E6E73),
          faint: const Color(0xFFA1A1A6),
          line: const Color(0xFFEAEAE7),
          hover: const Color(0xFFF2F2EF),
          tile: const Color(0xFFF5F5F2),
          tileHover: const Color(0xFFEDEDE9),
          selected: const Color(0xFFEBEBE7),
          accent: a.light,
          accentSoft: a.lightSoft,
          onAccent: const Color(0xFFFFFFFF),
          danger: const Color(0xFFD1453B),
          markTop: a.markTop,
          markBottom: a.markBottom,
        );

  /// Fond de la zone principale.
  final Color background;

  /// Volet de navigation.
  final Color sidebar;

  /// Surfaces posées sur le fond : cartes, champs, menus, panneau détail.
  final Color card;
  final Color text;
  final Color muted;

  /// Texte tertiaire : indications, compteurs.
  final Color faint;
  final Color line;
  final Color hover;

  /// Carte d'une tâche ou d'un mémo dans une liste (fond légèrement
  /// teinté) et la même au survol.
  final Color tile;
  final Color tileHover;

  /// Entrée sélectionnée du volet de navigation.
  final Color selected;
  final Color accent;

  /// Fond teinté d'accent : élément ouvert dans le panneau détail.
  final Color accentSoft;
  final Color onAccent;

  /// Échéance dépassée (toujours doublée par le texte en gras).
  final Color danger;

  /// Dégradé du logo.
  final Color markTop;
  final Color markBottom;

  static Palette of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<Palette>() ??
        Palette.build(theme.brightness, AccentChoice.fallback);
  }

  @override
  Palette copyWith() => this;

  @override
  Palette lerp(Palette? other, double t) =>
      other == null || t < 0.5 ? this : other;
}

/// Police du texte et des titres (fournie avec l'appli).
const appFont = 'Inter';
const displayFont = 'InterDisplay';

ThemeData buildTheme(
  Brightness brightness, {
  bool? desktop,
  AccentChoice accent = AccentChoice.fallback,
}) {
  final isDesktop = desktop ?? isDesktopPlatform;
  final p = Palette.build(brightness, accent);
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
    surfaceContainerHighest: p.hover,
    outline: p.muted,
    outlineVariant: p.line,
    secondaryContainer: p.accentSoft,
    onSecondaryContainer: p.text,
    error: p.danger,
  );
  final radius = BorderRadius.circular(8);
  final shape = RoundedRectangleBorder(borderRadius: radius);
  final buttonShape = WidgetStatePropertyAll<OutlinedBorder>(shape);

  final typography = Typography.material2021(platform: defaultTargetPlatform);
  final baseText =
      (brightness == Brightness.dark ? typography.white : typography.black)
          .apply(fontFamily: appFont, bodyColor: p.text, displayColor: p.text);
  // Échelle resserrée, lettres légèrement rapprochées dans les titres.
  final textTheme = baseText.copyWith(
    headlineMedium: baseText.headlineMedium?.copyWith(
      fontFamily: displayFont,
      fontSize: 28,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.6,
      height: 1.15,
    ),
    headlineSmall: baseText.headlineSmall?.copyWith(
      fontFamily: displayFont,
      fontSize: 22,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.4,
    ),
    titleLarge: baseText.titleLarge?.copyWith(
      fontSize: 17,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.2,
    ),
    titleMedium: baseText.titleMedium?.copyWith(
      fontSize: 14,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.1,
    ),
    titleSmall: baseText.titleSmall?.copyWith(
      fontSize: 13,
      fontWeight: FontWeight.w600,
    ),
    bodyLarge: baseText.bodyLarge?.copyWith(
      fontSize: isDesktop ? 14 : 15.5,
      letterSpacing: -0.1,
      height: 1.4,
    ),
    bodyMedium: baseText.bodyMedium?.copyWith(
      fontSize: isDesktop ? 13 : 14,
      letterSpacing: -0.05,
      height: 1.4,
    ),
    bodySmall: baseText.bodySmall?.copyWith(
      fontSize: 12,
      letterSpacing: 0,
      color: p.muted,
    ),
    labelLarge: baseText.labelLarge?.copyWith(
      fontSize: 13,
      fontWeight: FontWeight.w500,
      letterSpacing: 0,
    ),
    labelMedium: baseText.labelMedium?.copyWith(
      fontSize: 12,
      fontWeight: FontWeight.w500,
      letterSpacing: 0,
    ),
    labelSmall: baseText.labelSmall?.copyWith(
      fontSize: 11,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.2,
    ),
  );

  return ThemeData(
    extensions: [p],
    colorScheme: scheme,
    fontFamily: appFont,
    textTheme: textTheme,
    scaffoldBackgroundColor: p.background,
    canvasColor: p.card,
    hoverColor: p.hover,
    highlightColor: Colors.transparent,
    splashFactory: isDesktop ? NoSplash.splashFactory : null,
    visualDensity: isDesktop ? VisualDensity.compact : VisualDensity.standard,
    dividerTheme: DividerThemeData(space: 1, thickness: 1, color: p.line),
    appBarTheme: AppBarTheme(
      backgroundColor: p.background,
      foregroundColor: p.text,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      elevation: 0,
      titleTextStyle: textTheme.titleLarge,
    ),
    drawerTheme: DrawerThemeData(
      backgroundColor: p.sidebar,
      shape: const RoundedRectangleBorder(),
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: p.text,
      unselectedLabelColor: p.muted,
      indicatorColor: p.accent,
      dividerColor: p.line,
      labelStyle: textTheme.titleSmall,
      unselectedLabelStyle: textTheme.titleSmall?.copyWith(
        fontWeight: FontWeight.w500,
      ),
    ),
    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      selectedColor: p.text,
      selectedTileColor: p.selected,
      iconColor: p.muted,
      titleTextStyle: textTheme.bodyLarge,
      subtitleTextStyle: textTheme.bodySmall,
      shape: shape,
    ),
    cardTheme: CardThemeData(
      color: p.card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: p.line),
      ),
    ),
    checkboxTheme: CheckboxThemeData(
      shape: const CircleBorder(),
      side: BorderSide(color: p.faint, width: 1.5),
      fillColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? p.accent : null,
      ),
      checkColor: WidgetStatePropertyAll(p.onAccent),
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: p.card,
      hintStyle: TextStyle(color: p.faint),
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
      style: ButtonStyle(
        shape: buttonShape,
        elevation: const WidgetStatePropertyAll(0),
        textStyle: WidgetStatePropertyAll(textTheme.labelLarge),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(
        shape: buttonShape,
        side: WidgetStatePropertyAll(BorderSide(color: p.line)),
        foregroundColor: WidgetStatePropertyAll(p.text),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
        shape: buttonShape,
        textStyle: WidgetStatePropertyAll(textTheme.labelLarge),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        shape: buttonShape,
        side: WidgetStatePropertyAll(BorderSide(color: p.line)),
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.accentSoft : null,
        ),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: p.muted, shape: shape),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: p.card,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shadowColor: Colors.black.withValues(alpha: 0.25),
      textStyle: textTheme.bodyMedium,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: p.line),
      ),
    ),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(p.card),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: p.line),
          ),
        ),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      titleTextStyle: textTheme.titleLarge,
    ),
    datePickerTheme: DatePickerThemeData(
      backgroundColor: p.card,
      surfaceTintColor: Colors.transparent,
      headerBackgroundColor: p.card,
      headerForegroundColor: p.text,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 500),
      decoration: BoxDecoration(
        color: brightness == Brightness.dark
            ? const Color(0xFF3A3A40)
            : const Color(0xFF2B2B2E),
        borderRadius: BorderRadius.circular(6),
      ),
      textStyle: const TextStyle(
        fontFamily: appFont,
        fontSize: 12,
        color: Colors.white,
      ),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thickness: const WidgetStatePropertyAll(6),
      radius: const Radius.circular(3),
      thumbColor: WidgetStatePropertyAll(p.faint.withValues(alpha: 0.5)),
    ),
  );
}
