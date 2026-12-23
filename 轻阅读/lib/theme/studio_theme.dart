import 'dart:io';
import 'package:flutter/material.dart';

/// 轻阅读视觉色板（深色纯净中性不发黄，主强调色动态跟随用户所选主题色）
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

  static const lightPaper = StudioPalette(
    bg: Color(0xFFFAF8F5),
    sidebar: Color(0xFFF3EFEA),
    surface: Color(0xFFFFFFFF),
    surfaceSoft: Color(0xFFF4F1EC),
    ink: Color(0xFF1E1C1A),
    ink2: Color(0xFF605B55),
    ink3: Color(0xFF918B84),
    border: Color(0x141E1C1A),
    accent: Color(0xFF9E5436),
    accentSoft: Color(0x1C9E5436),
    sage: Color(0xFF3B6B58),
    sageSoft: Color(0x1F3B6B58),
    danger: Color(0xFFC0453E),
  );

  static const lightNeutral = StudioPalette(
    bg: Color(0xFFF7F8FA),
    sidebar: Color(0xFFF0F2F5),
    surface: Color(0xFFFFFFFF),
    surfaceSoft: Color(0xFFF1F3F6),
    ink: Color(0xFF181A1F),
    ink2: Color(0xFF5A606B),
    ink3: Color(0xFF8B929E),
    border: Color(0x14181A1F),
    accent: Color(0xFF3F51B5),
    accentSoft: Color(0x1C3F51B5),
    sage: Color(0xFF34735C),
    sageSoft: Color(0x1F34735C),
    danger: Color(0xFFC94646),
  );

  /// 纯净中性炭黑（彻底去除发黄/偏棕感，适配 OLED 与所有主题色）
  static const darkNeutral = StudioPalette(
    bg: Color(0xFF111214),
    sidebar: Color(0xFF16181B),
    surface: Color(0xFF1C1E22),
    surfaceSoft: Color(0xFF23262B),
    ink: Color(0xFFF0F2F5),
    ink2: Color(0xFFA2A8B3),
    ink3: Color(0xFF6E7582),
    border: Color(0x18F0F2F5),
    accent: Color(0xFFD68A65),
    accentSoft: Color(0x26D68A65),
    sage: Color(0xFF5FA68B),
    sageSoft: Color(0x265FA68B),
    danger: Color(0xFFE56B6F),
  );

  /// 动态从当前 Theme 读取主色，确保切换任意主题色时全站所有高亮同步变色
  static StudioPalette of(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final cs = theme.colorScheme;
    final isPaperLight = !isDark &&
        theme.scaffoldBackgroundColor.toARGB32() == lightPaper.bg.toARGB32();
    final base = isDark
        ? darkNeutral
        : (isPaperLight ? lightPaper : lightNeutral);
    return StudioPalette(
      bg: base.bg,
      sidebar: base.sidebar,
      surface: base.surface,
      surfaceSoft: base.surfaceSoft,
      ink: base.ink,
      ink2: base.ink2,
      ink3: base.ink3,
      border: base.border,
      accent: cs.primary,
      accentSoft: cs.primary.withValues(alpha: isDark ? 0.22 : 0.12),
      sage: base.sage,
      sageSoft: base.sageSoft,
      danger: cs.error,
    );
  }
}

class StudioTheme {
  static ThemeData build({
    required Brightness brightness,
    required Color accentColor,
    required bool useDefaultPaperAccent,
  }) {
    final isDark = brightness == Brightness.dark;
    final base = isDark
        ? StudioPalette.darkNeutral
        : (useDefaultPaperAccent
            ? StudioPalette.lightPaper
            : StudioPalette.lightNeutral);

    final effectiveAccent = isDark && useDefaultPaperAccent
        ? const Color(0xFFD68A65)
        : (useDefaultPaperAccent ? StudioPalette.lightPaper.accent : accentColor);

    final seeded = ColorScheme.fromSeed(
      seedColor: effectiveAccent,
      brightness: brightness,
    );

    final primaryTone = isDark ? seeded.primary : effectiveAccent;

    final colorScheme = seeded.copyWith(
      primary: primaryTone,
      onPrimary: isDark
          ? (primaryTone.computeLuminance() > 0.45
              ? const Color(0xFF111214)
              : Colors.white)
          : Colors.white,
      primaryContainer: primaryTone.withValues(alpha: isDark ? 0.22 : 0.13),
      onPrimaryContainer: primaryTone,
      surface: base.bg,
      surfaceContainerLowest: base.surface,
      surfaceContainerLow: base.surface,
      surfaceContainer: base.surfaceSoft,
      surfaceContainerHigh: base.sidebar,
      surfaceContainerHighest: base.surfaceSoft,
      onSurface: base.ink,
      onSurfaceVariant: base.ink2,
      outline: base.border,
      outlineVariant: base.border,
      error: base.danger,
    );

    final isWin = Platform.isWindows;
    final winFont = isWin ? 'Microsoft YaHei UI' : null;
    final winFallback =
        isWin ? const ['Microsoft YaHei UI', 'Microsoft YaHei', 'SimSun'] : null;

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: base.bg,
      fontFamily: winFont,
      fontFamilyFallback: winFallback,
      appBarTheme: AppBarTheme(
        backgroundColor: base.bg,
        foregroundColor: base.ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: winFont,
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: base.ink,
          letterSpacing: 0.3,
        ),
      ),
      cardTheme: CardThemeData(
        color: base.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: base.border),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: base.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: base.border),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: base.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: base.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        indicatorColor: primaryTone.withValues(alpha: isDark ? 0.22 : 0.13),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final active = states.contains(WidgetState.selected);
          return IconThemeData(
            color: active ? primaryTone : base.ink3,
            size: 23,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final active = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11.5,
            fontWeight: active ? FontWeight.w600 : FontWeight.w500,
            color: active ? primaryTone : base.ink3,
          );
        }),
      ),
      dividerTheme: DividerThemeData(color: base.border, thickness: 1, space: 1),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: base.surfaceSoft,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: base.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: base.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: primaryTone, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primaryTone,
          foregroundColor: colorScheme.onPrimary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(11),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: base.ink,
          side: BorderSide(color: base.border),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(11),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: base.surfaceSoft,
        selectedColor: primaryTone,
        side: BorderSide(color: base.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(99)),
        labelStyle: TextStyle(fontSize: 12.5, color: base.ink2),
        secondaryLabelStyle: TextStyle(
          fontSize: 12.5,
          color: colorScheme.onPrimary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
