import 'package:flutter/material.dart';

import 'elexis_brand.dart';

/// Tema global E-Lexis (Material 3, identidad verde/naranja del splash).
class AppTheme {
  AppTheme._();

  static ThemeData light() {
    final cs = ColorScheme.fromSeed(
      seedColor: ElexisBrand.green,
      brightness: Brightness.light,
      primary: ElexisBrand.green,
      secondary: ElexisBrand.orange,
      tertiary: ElexisBrand.greenLight,
    );
    return _base(cs, Brightness.light);
  }

  static ThemeData dark() {
    final cs = ColorScheme.fromSeed(
      seedColor: ElexisBrand.greenLight,
      brightness: Brightness.dark,
      primary: ElexisBrand.greenSoft,
      secondary: ElexisBrand.orangeLight,
    );
    return _base(cs, Brightness.dark);
  }

  /// Tema suave por defecto para docentes de educación infantil.
  static ThemeData pastel() {
    const cs = ColorScheme(
      brightness: Brightness.light,
      primary: ElexisBrand.green,
      onPrimary: Colors.white,
      primaryContainer: Color(0xFFD4EDE4),
      onPrimaryContainer: Color(0xFF1A3D32),
      secondary: ElexisBrand.orange,
      onSecondary: Colors.white,
      secondaryContainer: Color(0xFFFFE8DC),
      onSecondaryContainer: Color(0xFF5A2E18),
      tertiary: ElexisBrand.sectionCalendar,
      onTertiary: Colors.white,
      tertiaryContainer: Color(0xFFEDE4FF),
      onTertiaryContainer: Color(0xFF352A52),
      error: Color(0xFFBA1A1A),
      onError: Colors.white,
      surface: Color(0xFFF8FCFA),
      onSurface: Color(0xFF243530),
      surfaceContainerHighest: Color(0xFFE8F5F0),
      onSurfaceVariant: Color(0xFF4F635C),
      outline: Color(0xFFB8CFC6),
      outlineVariant: Color(0xFFDCEAE5),
      shadow: Color(0x22000000),
      scrim: Color(0x66000000),
      inverseSurface: Color(0xFF2E3A36),
      onInverseSurface: Color(0xFFEEF6F3),
      inversePrimary: Color(0xFF9AD4BE),
      errorContainer: Color(0xFFFFDAD6),
      onErrorContainer: Color(0xFF410002),
      surfaceDim: Color(0xFFDCEAE5),
      surfaceBright: Color(0xFFF8FCFA),
      surfaceContainerLow: Color(0xFFF2FAF7),
      surfaceContainer: Color(0xFFECF6F2),
      surfaceContainerHigh: Color(0xFFE6F2ED),
      surfaceContainerLowest: Color(0xFFFFFFFF),
    );
    return _base(cs, Brightness.light);
  }

  static ThemeData _base(ColorScheme cs, Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    return ThemeData(
      useMaterial3: true,
      colorScheme: cs,
      brightness: brightness,
      scaffoldBackgroundColor: Colors.transparent,
      appBarTheme: AppBarTheme(
        centerTitle: true,
        elevation: 0,
        scrolledUnderElevation: 1,
        backgroundColor: Colors.transparent,
        foregroundColor: cs.onSurface,
        titleTextStyle: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: cs.onSurface,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        color: isDark
            ? cs.surfaceContainerHigh.withValues(alpha: 0.5)
            : cs.surface.withValues(alpha: 0.88),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 72,
        elevation: 3,
        indicatorColor: cs.primaryContainer,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        backgroundColor: cs.surfaceContainer,
      ),
      dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: cs.surfaceContainerHighest.withValues(alpha: 0.65),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        elevation: 2,
        highlightElevation: 4,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    );
  }
}
