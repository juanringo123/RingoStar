import 'package:flutter/material.dart';

/// Palet warna flat dark-slate / charcoal gelap bergaya TiviMate untuk layar Android TV.
class AppTheme {
  AppTheme._();

  // Palet utama TiviMate
  static const Color background = Color(0xFF0F141A);
  static const Color surface = Color(0xFF141B23);
  static const Color surfacePanel = Color(0xFF18202A);
  static const Color surfaceElevated = Color(0xFF1F2A37);
  static const Color surfaceHover = Color(0xFF253242);

  static const Color accentBlue = Color(0xFF2979FF);
  static const Color accentBlueBright = Color(0xFF5393FF);
  static const Color focusBorder = Color(0xFF2979FF);
  static const Color focusHighlight = Color(0xFFFFFFFF);
  static const Color borderSubtle = Color(0xFF232E3C);

  // Alias kompatibilitas yang diselaraskan ke palet TiviMate
  static const Color accentGold = accentBlue;
  static const Color accentGoldBright = accentBlueBright;
  static const Color accentCyan = Color(0xFF64B5F6);

  static const Color textPrimary = Color(0xFFF3F6FA);
  static const Color textSecondary = Color(0xFF9AA7B8);
  static const Color textMuted = Color(0xFF647387);

  static const Color success = Color(0xFF22C55E);
  static const Color danger = Color(0xFFEF4444);
  static const Color warning = Color(0xFFF59E0B);

  static ThemeData get darkTheme {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: background,
      canvasColor: surface,
      colorScheme: const ColorScheme.dark(
        primary: accentBlue,
        secondary: accentBlueBright,
        surface: surfacePanel,
        error: danger,
        onPrimary: Colors.white,
        onSecondary: background,
        onSurface: textPrimary,
        onError: textPrimary,
      ),
      fontFamily: 'Roboto',
      textTheme: const TextTheme(
        displaySmall: TextStyle(
          fontSize: 28,
          fontWeight: FontWeight.w700,
          color: textPrimary,
          letterSpacing: -0.3,
        ),
        headlineMedium: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w700,
          color: textPrimary,
        ),
        titleLarge: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: textPrimary,
        ),
        titleMedium: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: textPrimary,
        ),
        bodyLarge: TextStyle(
          fontSize: 15,
          color: textPrimary,
        ),
        bodyMedium: TextStyle(
          fontSize: 13,
          color: textSecondary,
        ),
        labelLarge: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: textPrimary,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surfacePanel,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: const BorderSide(color: borderSubtle),
        ),
      ),
      dividerColor: borderSubtle,
    );
  }
}
