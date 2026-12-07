import 'package:flutter/material.dart';

import 'app_icons.dart';

/// The Fluenca look: near-black surfaces, cards one step brighter than the
/// page, and green reserved for the main action and the current selection.
abstract final class AppTheme {
  static const fontFamily = 'AtkinsonHyperlegible';

  /// Used everywhere outside an open book, whatever the system brightness.
  static final ThemeData dark = _build(
    ColorScheme.fromSeed(
      seedColor: const Color(0xFF1ED760),
      brightness: Brightness.dark,
    ).copyWith(
      primary: const Color(0xFF1ED760),
      onPrimary: const Color(0xFF08180E),
      primaryContainer: const Color(0xFF1C3A28),
      onPrimaryContainer: const Color(0xFFD6F8E1),
      secondary: const Color(0xFF9CCFAE),
      onSecondary: const Color(0xFF08180E),
      error: const Color(0xFFFF6369),
      onError: const Color(0xFF2A0507),
      surface: const Color(0xFF1E1E1E),
      onSurface: const Color(0xFFF2F5F1),
      onSurfaceVariant: const Color(0xFFB3B3B3),
      surfaceContainerLowest: const Color(0xFF121212),
      surfaceContainerLow: const Color(0xFF181818),
      surfaceContainer: const Color(0xFF1E1E1E),
      surfaceContainerHigh: const Color(0xFF282828),
      surfaceContainerHighest: const Color(0xFF333333),
      surfaceTint: Colors.transparent,
      outline: const Color(0xFF5A5A5A),
      outlineVariant: const Color(0xFF303030),
    ),
  );

  /// Reading themes. They only apply inside an open book.
  static final ThemeData light = _build(
    ColorScheme.fromSeed(seedColor: const Color(0xFF1ED760)).copyWith(
      primary: const Color(0xFF0B7A33),
      onPrimary: Colors.white,
      secondary: const Color(0xFF3F6B4F),
      surface: Colors.white,
      onSurface: const Color(0xFF202020),
      onSurfaceVariant: const Color(0xFF606060),
      surfaceContainerLowest: const Color(0xFFFCFCFC),
      surfaceContainerHigh: const Color(0xFFF0F0F0),
      surfaceContainerHighest: const Color(0xFFE4E4E4),
      surfaceTint: Colors.transparent,
      outline: const Color(0xFF808080),
      outlineVariant: const Color(0xFFD8D8D8),
    ),
  );

  static final ThemeData paper = _build(
    ColorScheme.fromSeed(seedColor: const Color(0xFF1ED760)).copyWith(
      primary: const Color(0xFF2E6B3A),
      onPrimary: Colors.white,
      secondary: const Color(0xFF5B6B4B),
      surface: const Color(0xFFFBF5E6),
      onSurface: const Color(0xFF3A3126),
      onSurfaceVariant: const Color(0xFF6B5F4E),
      surfaceContainerLowest: const Color(0xFFF5EDDA),
      surfaceContainerHigh: const Color(0xFFEDE3CC),
      surfaceContainerHighest: const Color(0xFFE2D6BB),
      surfaceTint: Colors.transparent,
      outline: const Color(0xFF8F8168),
      outlineVariant: const Color(0xFFDDD0B4),
    ),
  );

  static ThemeData _build(ColorScheme scheme) {
    final base = ThemeData(brightness: scheme.brightness).textTheme;
    TextStyle style(TextStyle? from, double size, {bool bold = false}) =>
        from!.copyWith(
          fontSize: size,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
          letterSpacing: 0,
        );
    final textTheme = base
        .copyWith(
          headlineSmall: style(base.headlineSmall, 24, bold: true),
          titleLarge: style(base.titleLarge, 20, bold: true),
          titleMedium: style(base.titleMedium, 16, bold: true),
          titleSmall: style(base.titleSmall, 14, bold: true),
          bodyLarge: style(base.bodyLarge, 16),
          bodyMedium: style(base.bodyMedium, 14),
          bodySmall: style(base.bodySmall, 12),
          labelLarge: style(base.labelLarge, 14),
          labelMedium: style(base.labelMedium, 12),
          labelSmall: style(base.labelSmall, 12),
        )
        .apply(
          fontFamily: fontFamily,
          bodyColor: scheme.onSurface,
          displayColor: scheme.onSurface,
        );
    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
    );

    return ThemeData(
      colorScheme: scheme,
      fontFamily: fontFamily,
      scaffoldBackgroundColor: scheme.surfaceContainerLowest,
      canvasColor: scheme.surfaceContainerLowest,
      textTheme: textTheme,
      iconTheme: IconThemeData(color: scheme.onSurfaceVariant),
      actionIconTheme: ActionIconThemeData(
        backButtonIconBuilder: (_) => const Icon(AppIcons.back),
        closeButtonIconBuilder: (_) => const Icon(AppIcons.close),
      ),
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: Colors.transparent,
        foregroundColor: scheme.onSurface,
        titleTextStyle: textTheme.titleLarge,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          textStyle: textTheme.titleMedium,
          minimumSize: const Size(64, 44),
          shape: buttonShape,
        ),
      ),
      cardTheme: CardThemeData(
        color: scheme.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        shape: const CircleBorder(),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: scheme.outlineVariant,
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 4,
        activeTrackColor: scheme.primary,
        inactiveTrackColor: scheme.surfaceContainerHighest,
        thumbColor: scheme.primary,
        overlayColor: scheme.primary.withValues(alpha: 0.12),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        thickness: 0.7,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHigh,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.surfaceContainerHighest,
        contentTextStyle: textTheme.bodyMedium,
        shape: buttonShape,
      ),
    );
  }
}
