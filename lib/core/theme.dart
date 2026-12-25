import 'package:flutter/material.dart';

/// D25/DC-3: system day/night is the default; sepia is selectable.
enum ReadingTheme { system, day, night, sepia }

extension ReadingThemeLabel on ReadingTheme {
  String get label => switch (this) {
    ReadingTheme.system => 'Follow system',
    ReadingTheme.day => 'Day',
    ReadingTheme.night => 'Night',
    ReadingTheme.sepia => 'Sepia',
  };
}

@immutable
class _LocusPalette {
  const _LocusPalette({
    required this.brightness,
    required this.canvas,
    required this.surface,
    required this.surfaceLow,
    required this.onSurface,
    required this.muted,
    required this.primary,
    required this.onPrimary,
    required this.primaryContainer,
    required this.onPrimaryContainer,
    required this.outline,
    required this.outlineVariant,
    required this.error,
    required this.onError,
  });

  final Brightness brightness;
  final Color canvas;
  final Color surface;
  final Color surfaceLow;
  final Color onSurface;
  final Color muted;
  final Color primary;
  final Color onPrimary;
  final Color primaryContainer;
  final Color onPrimaryContainer;
  final Color outline;
  final Color outlineVariant;
  final Color error;
  final Color onError;

  static _LocusPalette forMode(ReadingTheme mode, Brightness system) {
    final effective = mode == ReadingTheme.system
        ? (system == Brightness.dark ? ReadingTheme.night : ReadingTheme.day)
        : mode;
    return switch (effective) {
      ReadingTheme.night => const _LocusPalette(
        brightness: Brightness.dark,
        canvas: Color(0xFF141413),
        surface: Color(0xFF1E1D1B),
        surfaceLow: Color(0xFF272521),
        onSurface: Color(0xFFEAE5DA),
        muted: Color(0xFFC3BBA9),
        primary: Color(0xFFD8C69E),
        onPrimary: Color(0xFF1C1810),
        primaryContainer: Color(0xFF332E24),
        onPrimaryContainer: Color(0xFFF0E4C8),
        outline: Color(0xFF6E675B),
        outlineVariant: Color(0xFF3C3831),
        error: Color(0xFFFFB4AB),
        onError: Color(0xFF4E1714),
      ),
      ReadingTheme.sepia => const _LocusPalette(
        brightness: Brightness.light,
        canvas: Color(0xFFF3E7D1),
        surface: Color(0xFFFAF1E1),
        surfaceLow: Color(0xFFEADBC0),
        onSurface: Color(0xFF36291C),
        muted: Color(0xFF5C4A37),
        primary: Color(0xFF68482C),
        onPrimary: Color(0xFFFFF8EE),
        primaryContainer: Color(0xFFE4D2B6),
        onPrimaryContainer: Color(0xFF3C2A19),
        // DC-3/V-10: 3.88:1 against #F3E7D1 canvas (>=3:1 non-text contrast).
        outline: Color(0xFF8A6E4E),
        outlineVariant: Color(0xFFD3C0A4),
        error: Color(0xFF8E2B22),
        onError: Color(0xFFFFF8EE),
      ),
      ReadingTheme.day || ReadingTheme.system => const _LocusPalette(
        brightness: Brightness.light,
        canvas: Color(0xFFFBF9F4),
        surface: Color(0xFFFFFFFF),
        surfaceLow: Color(0xFFF2EEE6),
        onSurface: Color(0xFF1B1916),
        muted: Color(0xFF554F46),
        primary: Color(0xFF4A4337),
        onPrimary: Color(0xFFFFFFFF),
        primaryContainer: Color(0xFFE9E3D7),
        onPrimaryContainer: Color(0xFF2B251C),
        outline: Color(0xFF8F877B),
        outlineVariant: Color(0xFFD8D2C7),
        error: Color(0xFF9B2C2C),
        onError: Color(0xFFFFFFFF),
      ),
    };
  }
}

/// DC-2/V-01: genuine bookish serif for Latin text, with Android/Desktop fallbacks.
const String _bookSerif = 'serif';
const List<String> _serifFallback = <String>['Noto Serif', 'Georgia', 'serif'];

TextStyle? _bookStyle(
  TextStyle? style,
  Color color, {
  FontWeight? fontWeight,
}) => style?.copyWith(
  color: color,
  fontFamily: _bookSerif,
  fontFamilyFallback: _serifFallback,
  fontWeight: fontWeight ?? style.fontWeight,
);

/// DC-2/DC-4/D42: high-contrast typography, generous margins, 48dp controls.
ThemeData buildLocusTheme(ReadingTheme mode, Brightness systemBrightness) {
  final palette = _LocusPalette.forMode(mode, systemBrightness);
  final isDark = palette.brightness == Brightness.dark;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: palette.primary,
        brightness: palette.brightness,
      ).copyWith(
        primary: palette.primary,
        onPrimary: palette.onPrimary,
        primaryContainer: palette.primaryContainer,
        onPrimaryContainer: palette.onPrimaryContainer,
        secondary: palette.muted,
        onSecondary: palette.onPrimary,
        surface: palette.surface,
        onSurface: palette.onSurface,
        surfaceContainerLowest: palette.canvas,
        surfaceContainerLow: palette.surfaceLow,
        surfaceContainerHigh: palette.surfaceLow,
        surfaceContainerHighest: palette.surfaceLow,
        onSurfaceVariant: palette.muted,
        outline: palette.outline,
        outlineVariant: palette.outlineVariant,
        error: palette.error,
        onError: palette.onError,
        inverseSurface: palette.onSurface,
        onInverseSurface: palette.canvas,
      );

  final base = isDark
      ? Typography.whiteMountainView
      : Typography.blackMountainView;
  final textTheme = base.copyWith(
    displayLarge: _bookStyle(base.displayLarge, scheme.onSurface),
    displayMedium: _bookStyle(base.displayMedium, scheme.onSurface),
    displaySmall: _bookStyle(base.displaySmall, scheme.onSurface),
    headlineLarge: _bookStyle(base.headlineLarge, scheme.onSurface),
    headlineMedium: _bookStyle(base.headlineMedium, scheme.onSurface),
    headlineSmall: _bookStyle(base.headlineSmall, scheme.onSurface),
    titleLarge: _bookStyle(
      base.titleLarge,
      scheme.onSurface,
      fontWeight: FontWeight.w600,
    ),
    titleMedium: _bookStyle(
      base.titleMedium,
      scheme.onSurface,
      fontWeight: FontWeight.w600,
    ),
    titleSmall: _bookStyle(base.titleSmall, scheme.onSurface),
    bodyLarge: _bookStyle(base.bodyLarge, scheme.onSurface),
    bodyMedium: _bookStyle(base.bodyMedium, scheme.onSurface),
    bodySmall: _bookStyle(base.bodySmall, scheme.onSurface),
    labelLarge: _bookStyle(
      base.labelLarge,
      scheme.onSurface,
      fontWeight: FontWeight.w600,
    ),
    labelMedium: _bookStyle(base.labelMedium, scheme.onSurface),
    labelSmall: _bookStyle(base.labelSmall, scheme.onSurface),
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: palette.canvas,
    textTheme: textTheme,
    appBarTheme: AppBarTheme(
      backgroundColor: palette.canvas,
      foregroundColor: scheme.onSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: textTheme.titleLarge,
    ),
    iconTheme: IconThemeData(color: scheme.onSurface, size: 24),
    dividerTheme: DividerThemeData(
      color: scheme.outlineVariant,
      space: 1,
      thickness: 1,
    ),
    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
      minVerticalPadding: 12,
      iconColor: scheme.primary,
      titleTextStyle: textTheme.titleMedium,
      subtitleTextStyle: textTheme.bodyMedium?.copyWith(
        color: scheme.onSurfaceVariant,
      ),
    ),
    cardTheme: CardThemeData(
      color: palette.surface,
      elevation: 0,
      margin: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: scheme.outlineVariant),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
        textStyle: textTheme.labelLarge,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
        side: BorderSide(color: palette.outline),
        textStyle: textTheme.labelLarge,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        textStyle: textTheme.labelLarge,
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: palette.surface,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 720),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: palette.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: scheme.inverseSurface,
      contentTextStyle: textTheme.bodyMedium?.copyWith(
        color: scheme.onInverseSurface,
      ),
      behavior: SnackBarBehavior.floating,
    ),
    visualDensity: VisualDensity.standard,
  );
}
