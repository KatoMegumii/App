import 'dart:io';
import 'package:flutter/material.dart';

/// 轻阅读「温润纸感书房」设计系统色板
class StudioPalette {
  final Color bg;
  final Color sidebar;
  final Color surface;
  final Color surfaceSoft;
  final Color ink;
  final Color ink2;
  final Color ink3;
  final Color border;
  final Color accent;
  final Color accentSoft;
  final Color sage;
  final Color sageSoft;
  final Color danger;

  const StudioPalette({
    required this.bg,
    required this.sidebar,
    required this.surface,
    required this.surfaceSoft,
    required this.ink,
    required this.ink2,
    required this.ink3,
    required this.border,
    required this.accent,
    required this.accentSoft,
    required this.sage,
    required this.sageSoft,
    required this.danger,
  });

  static const light = StudioPalette(
    bg: Color(0xFFFAF7F2),
    sidebar: Color(0xFFF2EDE4),
    surface: Color(0xFFFFFFFF),
    surfaceSoft: Color(0xFFF5F0E7),
    ink: Color(0xFF1F1B18),
    ink2: Color(0xFF625A52),
    ink3: Color(0xFF968D83),
    border: Color(0x161F1B18),
    accent: Color(0xFF9E5436),
    accentSoft: Color(0x1C9E5436),
    sage: Color(0xFF3B6B58),
    sageSoft: Color(0x1F3B6B58),
    danger: Color(0xFFB8423B),
  );

  static const dark = StudioPalette(
    bg: Color(0xFF141210),
    sidebar: Color(0xFF1A1714),
    surface: Color(0xFF201D1A),
    surfaceSoft: Color(0xFF27231F),
    ink: Color(0xFFEDE7DD),
    ink2: Color(0xFFA49B90),
    ink3: Color(0xFF6F675E),
    border: Color(0x16EDE7DD),
    accent: Color(0xFFD68A65),
    accentSoft: Color(0x26D68A65),
    sage: Color(0xFF69A88E),
    sageSoft: Color(0x2669A88E),
    danger: Color(0xFFE06B64),
  );

  static StudioPalette of(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }
}

class StudioTheme {
  static ThemeData build({
    required Brightness brightness,
    required Color accentColor,
    required bool useDefaultPaperAccent,
  }) {
    final isDark = brightness == Brightness.dark;
    final p = isDark ? StudioPalette.dark : StudioPalette.light;
    final effectiveAccent = useDefaultPaperAccent ? p.accent : accentColor;

    final baseScheme = ColorScheme.fromSeed(
      seedColor: effectiveAccent,
      brightness: brightness,
    );

    final colorScheme = baseScheme.copyWith(
      primary: effectiveAccent,
      onPrimary: isDark ? const Color(0xFF1B1512) : Colors.white,
      primaryContainer: effectiveAccent.withValues(alpha: isDark ? 0.24 : 0.13),
      onPrimaryContainer: effectiveAccent,
      secondary: p.sage,
      onSecondary: isDark ? const Color(0xFF101A15) : Colors.white,
      secondaryContainer: p.sageSoft,
      onSecondaryContainer: p.sage,
      surface: p.bg,
      surfaceContainerLowest: p.surface,
      surfaceContainerLow: p.surface,
      surfaceContainer: p.surfaceSoft,
      surfaceContainerHigh: p.sidebar,
      surfaceContainerHighest: p.surfaceSoft,
      onSurface: p.ink,
      onSurfaceVariant: p.ink2,
      outline: p.border,
      outlineVariant: p.border,
      error: p.danger,
    );

    final isWin = Platform.isWindows;
    final winFont = isWin ? 'Microsoft YaHei UI' : null;
    final winFallback =
        isWin ? const ['Microsoft YaHei UI', 'Microsoft YaHei', 'SimSun'] : null;

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: p.bg,
      fontFamily: winFont,
      fontFamilyFallback: winFallback,
      appBarTheme: AppBarTheme(
        backgroundColor: p.bg,
        foregroundColor: p.ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: winFont,
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: p.ink,
          letterSpacing: 0.3,
        ),
      ),
      cardTheme: CardThemeData(
        color: p.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: p.border),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: p.border),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        indicatorColor: effectiveAccent.withValues(alpha: isDark ? 0.22 : 0.12),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final active = states.contains(WidgetState.selected);
          return IconThemeData(
            color: active ? effectiveAccent : p.ink3,
            size: 23,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final active = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11.5,
            fontWeight: active ? FontWeight.w600 : FontWeight.w500,
            color: active ? effectiveAccent : p.ink3,
          );
        }),
      ),
      dividerTheme: DividerThemeData(color: p.border, thickness: 1, space: 1),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.surfaceSoft,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: p.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: p.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: effectiveAccent, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: effectiveAccent,
          foregroundColor: isDark ? const Color(0xFF1B1512) : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(11),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.ink,
          side: BorderSide(color: p.border),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(11),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: p.surfaceSoft,
        selectedColor: p.ink,
        side: BorderSide(color: p.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(99)),
        labelStyle: TextStyle(fontSize: 12.5, color: p.ink2),
        secondaryLabelStyle: TextStyle(fontSize: 12.5, color: p.bg, fontWeight: FontWeight.w600),
      ),
    );
  }
}
