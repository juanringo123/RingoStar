import 'package:flutter/material.dart';

/// Palet warna dan tema sinematik khusus layar Android TV (jarak pandang jauh).
class AppTheme {
  AppTheme._();

  static const Color background = Color(0xFF090C14);
  static const Color surface = Color(0xFF121826);
  static const Color surfaceElevated = Color(0xFF1B2438);
  static const Color surfaceHover = Color(0xFF23304A);

  static const Color accentGold = Color(0xFFF59E0B);
  static const Color accentGoldBright = Color(0xFFFBBF24);
  static const Color accentCyan = Color(0xFF38BDF8);

  static const Color focusBorder = Color(0xFFFBBF24);
  static const Color borderSubtle = Color(0xFF243047);

  static const Color textPrimary = Color(0xFFF8FAFC);
  static const Color textSecondary = Color(0xFF94A3B8);
  static const Color textMuted = Color(0xFF64748B);

  static const Color success = Color(0xFF22C55E);
  static const Color danger = Color(0xFFEF4444);
  static const Color warning = Color(0xFFF97316);

  static ThemeData get darkTheme {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: background,
      canvasColor: surface,
      colorScheme: const ColorScheme.dark(
        primary: accentGold,
        secondary: accentCyan,
        surface: surface,
        error: danger,
        onPrimary: background,
        onSecondary: background,
        onSurface: textPrimary,
        onError: textPrimary,
      ),
      fontFamily: 'Roboto',
      textTheme: const TextTheme(
        displaySmall: TextStyle(
          fontSize: 32,
          fontWeight: FontWeight.w700,
          color: textPrimary,
          letterSpacing: -0.5,
        ),
        headlineMedium: TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.w700,
          color: textPrimary,
        ),
        titleLarge: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w600,
          color: textPrimary,
        ),
        titleMedium: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: textPrimary,
        ),
        bodyLarge: TextStyle(
          fontSize: 16,
          color: textPrimary,
        ),
        bodyMedium: TextStyle(
          fontSize: 14,
          color: textSecondary,
        ),
        labelLarge: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: textPrimary,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surfaceElevated,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: borderSubtle),
        ),
      ),
      dividerColor: borderSubtle,
    );
  }
}
