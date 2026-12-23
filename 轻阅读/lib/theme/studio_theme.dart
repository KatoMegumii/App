import 'dart:io';
import 'package:flutter/material.dart';

/// 轻阅读视觉色板：暗色与浅色表面均融入当前主题色的克制微调（告别千篇一律发黄或死板纯灰）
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

  static StudioPalette fromAccent({
    required Brightness brightness,
    required Color accent,
  }) {
    final isDark = brightness == Brightness.dark;
    if (isDark) {
      // 深色底融合 5%~11% 当前主题色，形成克制有氛围的深色书房质感（如午夜蓝黑 / 松墨黑 / 绯炭黑）
      final bg = Color.alphaBlend(
        accent.withValues(alpha: 0.055),
        const Color(0xFF0F1013),
      );
      final sidebar = Color.alphaBlend(
        accent.withValues(alpha: 0.075),
        const Color(0xFF141519),
      );
      final surface = Color.alphaBlend(
        accent.withValues(alpha: 0.095),
        const Color(0xFF1A1C21),
      );
      final surfaceSoft = Color.alphaBlend(
        accent.withValues(alpha: 0.125),
        const Color(0xFF21242A),
      );
      final ink = Color.alphaBlend(
        accent.withValues(alpha: 0.04),
        const Color(0xFFF1F3F6),
      );
      final ink2 = Color.alphaBlend(
        accent.withValues(alpha: 0.06),
        const Color(0xFFA2A8B4),
      );
      final ink3 = Color.alphaBlend(
        accent.withValues(alpha: 0.06),
        const Color(0xFF6E7584),
      );
      return StudioPalette(
        bg: bg,
        sidebar: sidebar,
        surface: surface,
        surfaceSoft: surfaceSoft,
        ink: ink,
        ink2: ink2,
        ink3: ink3,
        border: ink.withValues(alpha: 0.095),
        accent: accent,
        accentSoft: accent.withValues(alpha: 0.22),
        sage: const Color(0xFF5FA68B),
        sageSoft: const Color(0x265FA68B),
        danger: const Color(0xFFE56B6F),
      );
    }

    // 浅色底融合 3%~5.5% 当前主题色，保持通透纸感同时与主题色自然呼应
    final bg = Color.alphaBlend(
      accent.withValues(alpha: 0.032),
      const Color(0xFFFAFAFA),
    );
    final sidebar = Color.alphaBlend(
      accent.withValues(alpha: 0.058),
      const Color(0xFFF3F3F5),
    );
    final surfaceSoft = Color.alphaBlend(
      accent.withValues(alpha: 0.055),
      const Color(0xFFF4F4F6),
    );
    final ink = Color.alphaBlend(
      accent.withValues(alpha: 0.04),
      const Color(0xFF1A1B1E),
    );
    final ink2 = Color.alphaBlend(
      accent.withValues(alpha: 0.05),
      const Color(0xFF5D616A),
    );
    final ink3 = Color.alphaBlend(
      accent.withValues(alpha: 0.05),
      const Color(0xFF8E939D),
    );
    return StudioPalette(
      bg: bg,
      sidebar: sidebar,
      surface: const Color(0xFFFFFFFF),
      surfaceSoft: surfaceSoft,
      ink: ink,
      ink2: ink2,
      ink3: ink3,
      border: ink.withValues(alpha: 0.085),
      accent: accent,
      accentSoft: accent.withValues(alpha: 0.12),
      sage: const Color(0xFF3B6B58),
      sageSoft: const Color(0x1F3B6B58),
      danger: const Color(0xFFC0453E),
    );
  }

  static StudioPalette of(BuildContext context) {
    final theme = Theme.of(context);
    return fromAccent(
      brightness: theme.brightness,
      accent: theme.colorScheme.primary,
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
    final rawSeed = useDefaultPaperAccent
        ? const Color(0xFF9E5436)
        : accentColor;

    final seeded = ColorScheme.fromSeed(
      seedColor: rawSeed,
      brightness: brightness,
    );

    final primaryTone = isDark
        ? (useDefaultPaperAccent ? const Color(0xFFD68A65) : seeded.primary)
        : rawSeed;

    final base = StudioPalette.fromAccent(
      brightness: brightness,
      accent: primaryTone,
    );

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
      scrollbarTheme: ScrollbarThemeData(
        thickness: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.hovered) ? 7.0 : 5.0,
        ),
        radius: const Radius.circular(99),
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.dragged)) {
            return primaryTone.withValues(alpha: 0.65);
          }
          if (states.contains(WidgetState.hovered)) {
            return base.ink3.withValues(alpha: 0.55);
          }
          return base.ink3.withValues(alpha: 0.28);
        }),
        trackVisibility: const WidgetStatePropertyAll(false),
        interactive: true,
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.windows: FadeUpwardsPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
        },
      ),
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
