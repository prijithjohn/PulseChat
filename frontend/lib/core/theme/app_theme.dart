import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Light palette — the original PulseChat brand colours.
class AppColors {
  AppColors._();

  static const Color primary = Color(0xFF00236F);
  static const Color primaryContainer = Color(0xFF1E3A8A);
  static const Color secondary = Color(0xFF0051D5);
  static const Color secondaryContainer = Color(0xFF316BF3);
  static const Color tertiary = Color(0xFF004A31);
  static const Color tertiaryFixedDim = Color(0xFF4EDEA3);
  static const Color tertiaryContainer = Color(0xFF00311F);

  static const Color surface = Color(0xFFFAF8FF);
  static const Color surfaceContainerLowest = Color(0xFFFFFFFF);
  static const Color surfaceContainerLow = Color(0xFFF2F3FF);
  static const Color surfaceContainer = Color(0xFFEAEDFF);
  static const Color surfaceContainerHigh = Color(0xFFE2E7FF);
  static const Color surfaceContainerHighest = Color(0xFFDAE2FD);

  static const Color onSurface = Color(0xFF131B2E);
  static const Color onSurfaceVariant = Color(0xFF444651);
  static const Color onPrimary = Color(0xFFFFFFFF);
  static const Color onSecondary = Color(0xFFFFFFFF);

  static const Color outline = Color(0xFF757682);
  static const Color outlineVariant = Color(0xFFC5C5D3);

  static const Color error = Color(0xFFBA1A1A);
  static const Color errorContainer = Color(0xFFFFDAD6);
  static const Color onErrorContainer = Color(0xFF93000A);

  /// Warning colour for "close to the limit" states.
  static const Color warning = Color(0xFF8A5100);
}

/// Dark palette — the same brand hues adjusted for dark surfaces.
class AppColorsDark {
  AppColorsDark._();

  static const Color primary = Color(0xFFB3C5FF);
  static const Color primaryContainer = Color(0xFF1E3A8A);
  static const Color secondary = Color(0xFFB2C5FF);
  static const Color secondaryContainer = Color(0xFF00429B);
  static const Color tertiary = Color(0xFF4EDEA3);
  static const Color tertiaryFixedDim = Color(0xFF006B4C);
  static const Color tertiaryContainer = Color(0xFF005138);

  static const Color surface = Color(0xFF111318);
  static const Color surfaceContainerLowest = Color(0xFF0C0E13);
  static const Color surfaceContainerLow = Color(0xFF191C22);
  static const Color surfaceContainer = Color(0xFF1D2027);
  static const Color surfaceContainerHigh = Color(0xFF282A31);
  static const Color surfaceContainerHighest = Color(0xFF33353C);

  static const Color onSurface = Color(0xFFE3E2E9);
  static const Color onSurfaceVariant = Color(0xFFC4C6D0);
  static const Color onPrimary = Color(0xFF00287B);
  static const Color onSecondary = Color(0xFF00287B);

  static const Color outline = Color(0xFF8E9099);
  static const Color outlineVariant = Color(0xFF44464F);

  static const Color error = Color(0xFFFFB4AB);
  static const Color errorContainer = Color(0xFF93000A);
  static const Color onErrorContainer = Color(0xFFFFDAD6);

  /// Warning colour for "close to the limit" states.
  static const Color warning = Color(0xFFFFB871);
}

/// Central theme configuration.
///
/// The design tokens exposed here ([AppTheme.onSurface], [AppTheme.primary],
/// …) resolve against the theme that is currently applied to the app, so the
/// existing screens automatically follow the light/dark selection without
/// duplicating colour literals. The active theme is bound by the app root
/// (`PulseChatApp`) whenever it rebuilds.
class AppTheme {
  AppTheme._();

  static ThemeData? _activeTheme;

  /// Binds the theme that is currently applied by the app.
  static void bindTheme(ThemeData theme) {
    _activeTheme = theme;
  }

  /// The theme currently applied by the app (light theme as fallback).
  static ThemeData get activeTheme => _activeTheme ?? lightTheme;

  // Color shorthand delegates — screens reference AppTheme.colorName directly.
  static Color get primary => activeTheme.colorScheme.primary;
  static Color get primaryContainer => activeTheme.colorScheme.primaryContainer;
  static Color get secondary => activeTheme.colorScheme.secondary;
  static Color get secondaryContainer =>
      activeTheme.colorScheme.secondaryContainer;
  static Color get tertiary => activeTheme.colorScheme.tertiary;
  static Color get surface => activeTheme.colorScheme.surface;
  static Color get surfaceContainerLowest =>
      activeTheme.colorScheme.surfaceContainerLowest;
  static Color get surfaceContainerLow =>
      activeTheme.colorScheme.surfaceContainerLow;
  static Color get surfaceContainer => activeTheme.colorScheme.surfaceContainer;
  static Color get surfaceContainerHigh =>
      activeTheme.colorScheme.surfaceContainerHigh;
  static Color get surfaceContainerHighest =>
      activeTheme.colorScheme.surfaceContainerHighest;
  static Color get onSurface => activeTheme.colorScheme.onSurface;
  static Color get onSurfaceVariant => activeTheme.colorScheme.onSurfaceVariant;
  static Color get onPrimary => activeTheme.colorScheme.onPrimary;
  static Color get onSecondary => activeTheme.colorScheme.onSecondary;
  static Color get outline => activeTheme.colorScheme.outline;
  static Color get outlineVariant => activeTheme.colorScheme.outlineVariant;
  static Color get error => activeTheme.colorScheme.error;
  static Color get errorContainer => activeTheme.colorScheme.errorContainer;
  static Color get onErrorContainer => activeTheme.colorScheme.onErrorContainer;

  /// Warning token (used for "close to the limit" states).
  static Color get warning => activeTheme.brightness == Brightness.dark
      ? AppColorsDark.warning
      : AppColors.warning;

  static ThemeData get lightTheme => _buildTheme(_lightScheme);

  static ThemeData get darkTheme => _buildTheme(_darkScheme);

  static const ColorScheme _lightScheme = ColorScheme(
    brightness: Brightness.light,
    primary: AppColors.primary,
    onPrimary: AppColors.onPrimary,
    primaryContainer: AppColors.primaryContainer,
    onPrimaryContainer: Color(0xFF90A8FF),
    secondary: AppColors.secondary,
    onSecondary: AppColors.onSecondary,
    secondaryContainer: AppColors.secondaryContainer,
    onSecondaryContainer: Color(0xFFFEFCFF),
    tertiary: AppColors.tertiary,
    onTertiary: Colors.white,
    tertiaryContainer: AppColors.tertiaryContainer,
    onTertiaryContainer: Color(0xFF27C38A),
    error: AppColors.error,
    onError: Colors.white,
    errorContainer: AppColors.errorContainer,
    onErrorContainer: AppColors.onErrorContainer,
    surface: AppColors.surface,
    onSurface: AppColors.onSurface,
    onSurfaceVariant: AppColors.onSurfaceVariant,
    surfaceContainerLowest: AppColors.surfaceContainerLowest,
    surfaceContainerLow: AppColors.surfaceContainerLow,
    surfaceContainer: AppColors.surfaceContainer,
    surfaceContainerHigh: AppColors.surfaceContainerHigh,
    surfaceContainerHighest: AppColors.surfaceContainerHighest,
    outline: AppColors.outline,
    outlineVariant: AppColors.outlineVariant,
  );

  static const ColorScheme _darkScheme = ColorScheme(
    brightness: Brightness.dark,
    primary: AppColorsDark.primary,
    onPrimary: AppColorsDark.onPrimary,
    primaryContainer: AppColorsDark.primaryContainer,
    onPrimaryContainer: Color(0xFFD9E2FF),
    secondary: AppColorsDark.secondary,
    onSecondary: AppColorsDark.onSecondary,
    secondaryContainer: AppColorsDark.secondaryContainer,
    onSecondaryContainer: Color(0xFFD9E2FF),
    tertiary: AppColorsDark.tertiary,
    onTertiary: Color(0xFF003824),
    tertiaryContainer: AppColorsDark.tertiaryContainer,
    onTertiaryContainer: Color(0xFF6FFBC0),
    error: AppColorsDark.error,
    onError: Color(0xFF690005),
    errorContainer: AppColorsDark.errorContainer,
    onErrorContainer: AppColorsDark.onErrorContainer,
    surface: AppColorsDark.surface,
    onSurface: AppColorsDark.onSurface,
    onSurfaceVariant: AppColorsDark.onSurfaceVariant,
    surfaceContainerLowest: AppColorsDark.surfaceContainerLowest,
    surfaceContainerLow: AppColorsDark.surfaceContainerLow,
    surfaceContainer: AppColorsDark.surfaceContainer,
    surfaceContainerHigh: AppColorsDark.surfaceContainerHigh,
    surfaceContainerHighest: AppColorsDark.surfaceContainerHighest,
    outline: AppColorsDark.outline,
    outlineVariant: AppColorsDark.outlineVariant,
  );

  static ThemeData _buildTheme(ColorScheme scheme) {
    final baseTextTheme = GoogleFonts.interTextTheme();
    final onSurface = scheme.onSurface;
    final onSurfaceVariant = scheme.onSurfaceVariant;

    return ThemeData(
      useMaterial3: true,
      brightness: scheme.brightness,
      scaffoldBackgroundColor: scheme.surface,
      colorScheme: scheme,
      textTheme: baseTextTheme.copyWith(
        displayLarge: GoogleFonts.inter(
          fontSize: 36,
          fontWeight: FontWeight.bold,
          color: onSurface,
          letterSpacing: -0.02,
        ),
        headlineLarge: GoogleFonts.inter(
          fontSize: 28,
          fontWeight: FontWeight.bold,
          color: onSurface,
          letterSpacing: -0.015,
        ),
        headlineMedium: GoogleFonts.inter(
          fontSize: 20,
          fontWeight: FontWeight.w600,
          color: onSurface,
          letterSpacing: -0.01,
        ),
        headlineSmall: GoogleFonts.inter(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: onSurface,
        ),
        bodyLarge: GoogleFonts.inter(
          fontSize: 16,
          fontWeight: FontWeight.normal,
          color: onSurface,
        ),
        bodyMedium: GoogleFonts.inter(
          fontSize: 14,
          fontWeight: FontWeight.normal,
          color: onSurface,
        ),
        bodySmall: GoogleFonts.inter(
          fontSize: 12,
          fontWeight: FontWeight.normal,
          color: onSurfaceVariant,
        ),
        labelLarge: GoogleFonts.inter(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: onSurface,
        ),
        labelMedium: GoogleFonts.inter(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: onSurface,
        ),
        labelSmall: GoogleFonts.inter(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: onSurfaceVariant,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.brightness == Brightness.dark
            ? scheme.surfaceContainer
            : scheme.surfaceContainerLowest,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: scheme.secondary, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: scheme.error, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: scheme.secondary,
          foregroundColor: scheme.onSecondary,
          minimumSize: const Size.fromHeight(48),
          shape: const StadiumBorder(),
          textStyle: GoogleFonts.inter(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
          elevation: 0,
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: onSurface,
        elevation: 0,
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        thickness: 1,
        space: 1,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: TextStyle(color: scheme.onInverseSurface),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
      ),
      listTileTheme: ListTileThemeData(
        iconColor: onSurfaceVariant,
        textColor: onSurface,
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return scheme.secondary;
          return onSurfaceVariant;
        }),
      ),
    );
  }
}

/// Accent colour for success / completed states.
///
/// The light palette keeps its fixed-dimension green; the dark palette uses the
/// brighter tertiary tone so the accent stays legible on dark surfaces.
Color successAccentFor(ColorScheme scheme) =>
    scheme.brightness == Brightness.dark
    ? scheme.tertiary
    : AppColors.tertiaryFixedDim;
