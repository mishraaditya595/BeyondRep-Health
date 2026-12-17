import 'package:flutter/material.dart';

class BeyondRepPalette {
  const BeyondRepPalette._();

  static const copper = Color(0xFFE49160);
  static const darkCanvas = Color(0xFF171513);
  static const darkSurface = Color(0xFF23211F);
  static const darkSoft = Color(0xFF2D2A27);
  static const darkInk = Color(0xFFF5F3F0);
  static const darkMuted = Color(0xFFB5AA9F);
  static const darkBorder = Color(0xFF383431);
  static const lightCanvas = Color(0xFFF5F0EA);
  static const lightSurface = Color(0xFFFFFFFF);
  static const lightSoft = Color(0xFFF4EEE7);
  static const lightInk = Color(0xFF2A1F18);
  static const lightMuted = Color(0xFF6F5F54);
  static const lightBorder = Color(0xFFE6DACD);
  static const lightPrimary = Color(0xFFA05228);
  static const accentTextLight = Color(0xFF8F4A24);
  static const sleepDark = Color(0xFFC1A9FF);
  static const sleepLight = Color(0xFF6650AB);
  static const sleepSoftDark = Color(0xFF2D2546);
  static const sleepSoftLight = Color(0xFFEEE8FB);
  static const accentSoftDark = Color(0xFF382C25);
  static const accentSoftLight = Color(0xFFFAEBDF);
  static const heroDark = Color(0xFF1E1713);
  static const heroLight = Color(0xFF2A1F18);
  static const heroBorder = Color(0xFF4A3B30);
  static const amberDark = Color(0xFFFFD18B);
  static const amberLight = Color(0xFF896123);
  static const amberSoftDark = Color(0xFF473625);
  static const amberSoftLight = Color(0xFFFFF2DB);
  static const redDark = Color(0xFFFF8587);
  static const redLight = Color(0xFF9F3041);
  static const redSoftDark = Color(0xFF47262A);
  static const redSoftLight = Color(0xFFFBE4E6);

  // Fatigue levels on the muscle body map (see core/design/metric_colors.dart).
  static const fatigueLightDark = Color(0xFFE8C8A0);
  static const fatigueModerateDark = Color(0xFFE49160);
  static const fatigueHeavyDark = Color(0xFFDF5A42);
  static const fatigueLightLight = Color(0xFFE3BE8E);
  static const fatigueModerateLight = Color(0xFFC0763F);
  static const fatigueHeavyLight = Color(0xFFA3361F);

  // Metric colours (see core/design/metric_colors.dart).
  static const trainingDark = Color(0xFFE49160);
  static const trainingLight = Color(0xFFA05228);
  // Training chart ramp; the high step is trainingDark / trainingLight.
  static const trainingLowDark = Color(0xFF7A533C);
  static const trainingMidDark = Color(0xFFA76E4C);
  static const trainingLowLight = Color(0xFFE9CDB8);
  static const trainingMidLight = Color(0xFFC98A63);
  static const timeDark = Color(0xFFFFD54A);
  static const timeLight = Color(0xFF8A6400);
  static const distanceDark = Color(0xFF5CC8FF);
  static const distanceLight = Color(0xFF0B6BA8);
  static const heartDark = Color(0xFFFF6B6B);
  static const heartLight = Color(0xFFC0282D);
  static const energyDark = Color(0xFF4EE6B0);
  static const energyLight = Color(0xFF0A7A58);
  static const activityDark = Color(0xFF9BD27E);
  static const activityLight = Color(0xFF3F7A22);
  static const bodyDark = Color(0xFFFF8AC2);
  static const bodyLight = Color(0xFFA8327A);

  // Line chart series, up to four lines on one chart (see
  // core/design/metric_colors.dart `seriesColor`). The first is training.
  static const seriesSandDark = Color(0xFFE8C8A0);
  static const seriesRoseDark = Color(0xFFC97B6B);
  static const seriesTaupeDark = Color(0xFF9C8B78);
  static const seriesSandLight = Color(0xFFA87420);
  static const seriesRoseLight = Color(0xFFB5524A);
  static const seriesTaupeLight = Color(0xFF7D6B58);

  // Floating navigation bar and navigation indicator.
  static const navBackgroundDark = Color(0xE023211F);
  static const navBackgroundLight = Color(0xE3FAF6F1);
  static const navBorderDark = Color(0x33C9B8A8);
  static const navBorderLight = Color(0x218A6A50);
  static const navInactiveDark = Color(0xFFA89C91);
  static const navIndicatorLight = Color(0xFFF3DFCF);
  static const navActiveBackgroundLight = Color(0xFFF3DFCF);
  static const navActiveAlphaDark = 0.15;
  static const navActiveLight = Color(0xFF8F4A24);
  static const navShadow = Color(0xFF000000);

  // Route map (features/progress).
  static const mapLandLight = Color(0xFFF5F4F0);
  static const mapLandDark = Color(0xFF171513);
  static const mapRouteLight = Color(0xFFA05228);
  static const mapRouteDark = Color(0xFFE49160);
  static const mapRouteOutlineLight = Color(0xFFFFFFFF);
  static const mapRouteOutlineDark = Color(0xFF171513);
  static const mapMarkerInk = Color(0xFF171513);
  static const mapMarkerWhite = Color(0xFFFFFFFF);
  // Route pace line, fast to slow; the same in light and dark.
  static const paceFast = Color(0xFF3DDC84);
  static const paceSteady = Color(0xFFE8C8A0);
  static const paceEasy = Color(0xFFFFC83D);
  static const paceSlow = Color(0xFFFF8A3D);
}

class BeyondRepTheme {
  const BeyondRepTheme._();

  static OutlineInputBorder _fieldBorder(Color color, {double width = 1}) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: color == Colors.transparent
            ? BorderSide.none
            : BorderSide(color: color, width: width),
      );

  static ThemeData build(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final canvas = dark
        ? BeyondRepPalette.darkCanvas
        : BeyondRepPalette.lightCanvas;
    final surface = dark
        ? BeyondRepPalette.darkSurface
        : BeyondRepPalette.lightSurface;
    final ink = dark ? BeyondRepPalette.darkInk : BeyondRepPalette.lightInk;
    final accent = dark
        ? BeyondRepPalette.copper
        : BeyondRepPalette.lightPrimary;
    final muted = dark
        ? BeyondRepPalette.darkMuted
        : BeyondRepPalette.lightMuted;
    final border = dark
        ? BeyondRepPalette.darkBorder
        : BeyondRepPalette.lightBorder;
    final soft = dark ? BeyondRepPalette.darkSoft : BeyondRepPalette.lightSoft;
    final scheme =
        ColorScheme.fromSeed(
          seedColor: accent,
          brightness: brightness,
          surface: surface,
        ).copyWith(
          primary: accent,
          onPrimary: dark ? BeyondRepPalette.darkCanvas : Colors.white,
          onSurface: ink,
          outline: border,
        );
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      scaffoldBackgroundColor: canvas,
      colorScheme: scheme,
      textTheme: const TextTheme(
        headlineLarge: TextStyle(
          fontSize: 34,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.8,
        ),
        titleLarge: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.5,
        ),
        titleMedium: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        bodyMedium: TextStyle(fontSize: 15),
        bodySmall: TextStyle(fontSize: 13),
        labelSmall: TextStyle(fontSize: 12),
        labelMedium: TextStyle(fontSize: 13),
      ).apply(bodyColor: ink, displayColor: ink),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          side: BorderSide.none,
          borderRadius: BorderRadius.circular(22),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: soft,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        labelStyle: TextStyle(color: muted),
        floatingLabelStyle: TextStyle(
          color: accent,
          fontWeight: FontWeight.w700,
        ),
        hintStyle: TextStyle(color: muted),
        border: _fieldBorder(Colors.transparent),
        enabledBorder: _fieldBorder(Colors.transparent),
        disabledBorder: _fieldBorder(Colors.transparent),
        focusedBorder: _fieldBorder(accent, width: 1.5),
        errorBorder: _fieldBorder(scheme.error),
        focusedErrorBorder: _fieldBorder(scheme.error, width: 1.5),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
          side: BorderSide(color: border),
        ),
        titleTextStyle: TextStyle(
          color: ink,
          fontSize: 20,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.6,
        ),
        contentTextStyle: TextStyle(color: muted, fontSize: 14, height: 1.45),
      ),
      // Transparent: the kit's sheets draw their own glass surface and handle.
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        showDragHandle: false,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: surface,
        selectedColor: dark
            ? BeyondRepPalette.accentSoftDark
            : BeyondRepPalette.accentSoftLight,
        side: BorderSide(color: border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        labelStyle: TextStyle(color: ink, fontWeight: FontWeight.w700),
        showCheckmark: false,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? scheme.onPrimary : muted,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? scheme.primary : soft,
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? scheme.primary : border,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: dark
            ? BeyondRepPalette.darkSoft
            : BeyondRepPalette.heroLight,
        contentTextStyle: const TextStyle(color: Colors.white),
        // The bar is dark in both modes, so the action uses the copper accent.
        actionTextColor: BeyondRepPalette.copper,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: border),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 46),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(15),
          ),
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: ink,
          minimumSize: const Size(0, 46),
          side: BorderSide(color: border),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(15),
          ),
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: ink,
          minimumSize: const Size(44, 44),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: canvas,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        toolbarHeight: 64,
        leadingWidth: 68,
        titleTextStyle: TextStyle(
          color: ink,
          fontSize: 21,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.9,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: surface,
        indicatorColor: dark
            ? BeyondRepPalette.accentSoftDark
            : BeyondRepPalette.navIndicatorLight,
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: surface,
        indicatorColor: dark
            ? BeyondRepPalette.accentSoftDark
            : BeyondRepPalette.navIndicatorLight,
      ),
      dividerColor: border,
      extensions: <ThemeExtension<dynamic>>[
        BeyondRepColors(muted: muted, border: border),
      ],
    );
  }
}

extension BeyondRepThemeData on ThemeData {
  /// Secondary text colour; falls back to the scheme when the BeyondRep theme
  /// extension is not installed (plain test themes, embedded previews).
  Color get mutedColor =>
      extension<BeyondRepColors>()?.muted ?? colorScheme.onSurfaceVariant;

  /// Warm notice colour (warm-up, watch notices).
  Color get cautionColor => brightness == Brightness.dark
      ? BeyondRepPalette.amberDark
      : BeyondRepPalette.amberLight;

  /// Soft accent fill (done sets, glyph boxes).
  Color get accentSoftColor => brightness == Brightness.dark
      ? BeyondRepPalette.accentSoftDark
      : BeyondRepPalette.accentSoftLight;

  /// Frosted glass fill (copper-tinted surface), its thin border and the
  /// unlit dot of a dot-matrix number.
  Color get glassTintColor => Color.alphaBlend(
    colorScheme.primary.withValues(alpha: .07),
    colorScheme.surface.withValues(
      alpha: brightness == Brightness.dark ? .62 : .88,
    ),
  );
  Color get glassBorderColor => colorScheme.onSurface.withValues(
    alpha: brightness == Brightness.dark ? .14 : .10,
  );
  Color get dotOffColor => colorScheme.onSurface.withValues(alpha: .10);

  /// Inline bold span.
  TextStyle get strongSpan => const TextStyle(fontWeight: FontWeight.w700);

  /// The 9 pt, muted map credit line (deliberately below the type minimums),
  /// with a surface-coloured halo like a map label so it stays legible over
  /// the map's own labels.
  TextStyle? get mapCreditStyle => textTheme.labelSmall?.copyWith(
    fontSize: 9,
    color: mutedColor,
    shadows: [
      for (final (dx, dy) in const [
        (-1.0, 0.0),
        (1.0, 0.0),
        (0.0, -1.0),
        (0.0, 1.0),
        (-1.0, -1.0),
        (1.0, -1.0),
        (-1.0, 1.0),
        (1.0, 1.0),
      ])
        Shadow(
          color: colorScheme.surface,
          offset: Offset(dx, dy),
          blurRadius: 2,
        ),
    ],
  );
}

@immutable
class BeyondRepColors extends ThemeExtension<BeyondRepColors> {
  const BeyondRepColors({required this.muted, required this.border});

  final Color muted;
  final Color border;

  @override
  BeyondRepColors copyWith({Color? muted, Color? border}) => BeyondRepColors(
    muted: muted ?? this.muted,
    border: border ?? this.border,
  );

  @override
  BeyondRepColors lerp(ThemeExtension<BeyondRepColors>? other, double t) {
    if (other is! BeyondRepColors) return this;
    return BeyondRepColors(
      muted: Color.lerp(muted, other.muted, t) ?? muted,
      border: Color.lerp(border, other.border, t) ?? border,
    );
  }
}
