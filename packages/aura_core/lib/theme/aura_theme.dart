import 'package:flutter/material.dart';

class AuraColors {
  static const Color cobalt = Color(0xFF2563EB);
  static const Color blueDark = Color(0xFF3B82F6);
  static const Color cyan = Color(0xFF38BDF8);
  static const Color emerald = Color(0xFF10B981);
  static const Color emeraldDark = Color(0xFF34D399);
  static const Color danger = Color(0xFFEF4444);

  // Light (Pearl)
  static const Color lightBg = Color(0xFFEEF3FA);
  static const Color lightSurface = Color(0xD9FFFFFF);
  static const Color lightSidebar = Color(0xC2F1F5FB);
  static const Color lightText = Color(0xFF0F172A);
  static const Color lightSubtext = Color(0xFF475569);

  // Dark (Obsidian)
  static const Color darkBg = Color(0xFF070B14);
  static const Color darkSurface = Color(0xB8111827);
  static const Color darkSidebar = Color(0xC80D1320);
  static const Color darkText = Color(0xFFF8FAFC);
  static const Color darkSubtext = Color(0xFF94A3B8);
}

class AuraMotion {
  static const Curve springPop = Cubic(0.34, 1.56, 0.64, 1.0);
  static const Curve fluidOut = Cubic(0.22, 1.0, 0.36, 1.0);
  static const Duration fast = Duration(milliseconds: 180);
  static const Duration medium = Duration(milliseconds: 340);
  static const Duration slow = Duration(milliseconds: 480);
}

ThemeData buildAuraTheme(Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    scaffoldBackgroundColor: isDark ? AuraColors.darkBg : AuraColors.lightBg,
    colorScheme: ColorScheme.fromSeed(
      seedColor: AuraColors.cobalt,
      brightness: brightness,
      primary: isDark ? AuraColors.blueDark : AuraColors.cobalt,
      secondary: AuraColors.cyan,
    ),
    fontFamily: 'Inter',
    textTheme: TextTheme(
      headlineMedium: TextStyle(
        fontSize: 32,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.8,
        color: isDark ? AuraColors.darkText : AuraColors.lightText,
      ),
      titleMedium: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
        color: isDark ? AuraColors.darkText : AuraColors.lightText,
      ),
      bodyMedium: TextStyle(
        fontSize: 13,
        color: isDark ? AuraColors.darkSubtext : AuraColors.lightSubtext,
      ),
    ),
  );
}
