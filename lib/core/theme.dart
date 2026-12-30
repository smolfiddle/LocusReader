import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// D383: Light is the launch default; stored Dark, Light, and Sepia values persist.
enum ReadingTheme { dark, light, sepia }

/// D323/D355: two reading interaction modes; the preference is global and persisted.
enum LocusReadingMode { horizontal, vertical }

/// D355: map canonical and legacy stored/bridge values to the renamed modes.
LocusReadingMode? parseLocusReadingMode(String? raw) {
  final value = raw?.trim().toLowerCase();
  return switch (value) {
    'horizontal' || 'tap' => LocusReadingMode.horizontal,
    'vertical' || 'scrollswipe' => LocusReadingMode.vertical,
    _ => null,
  };
}

/// D148/D159: four curated, WCAG-AA-safe accent swatches (global preference).
enum LocusAccent { ice, slateBlue, mutedLavender, warmBronze }

/// D100/D159: one global accent swatch with verified per-surface-role shades.
extension LocusAccentShades on LocusAccent {
  String get darkHex => switch (this) {
    LocusAccent.ice => '#B9C9D6',
    LocusAccent.slateBlue => '#8FC2E8',
    LocusAccent.mutedLavender => '#BDB4E8',
    LocusAccent.warmBronze => '#E0B58A',
  };
  String get bodyHex => switch (this) {
    LocusAccent.ice => '#2E4D63',
    LocusAccent.slateBlue => '#1F4E75',
    LocusAccent.mutedLavender => '#544785',
    LocusAccent.warmBronze => '#6B421C',
  };
  String get lightHeaderHex => switch (this) {
    LocusAccent.ice => '#D9E7F2',
    LocusAccent.slateBlue => '#C7E2F7',
    LocusAccent.mutedLavender => '#E0D9F7',
    LocusAccent.warmBronze => '#F3DEC2',
  };
  String get sepiaHeaderHex => switch (this) {
    LocusAccent.ice => '#1F3A4D',
    LocusAccent.slateBlue => '#1A3E5E',
    LocusAccent.mutedLavender => '#3D3363',
    LocusAccent.warmBronze => '#5A3616',
  };
}

/// D104/D123/D124/D132/D138/D149/D150/D155/D159: exact theme tokens.
class LocusTokens {
  const LocusTokens({
    required this.theme,
    required this.accent,
    required this.chrome,
    required this.page,
    required this.headerStart,
    required this.headerEnd,
    required this.onChrome,
    required this.onPage,
    required this.onHeader,
    required this.accentOnSurface,
    required this.accentOnHeader,
    required this.outline,
    required this.bevelLight,
    required this.bevelDark,
    required this.separation,
    required this.progressTrack,
    required this.confirm,
    required this.onConfirm,
    required this.destructive,
    required this.onDestructive,
    required this.isDark,
  });

  final ReadingTheme theme;
  final LocusAccent accent;
  final Color chrome;
  final Color page;
  final Color headerStart;
  final Color headerEnd;
  final Color onChrome;
  final Color onPage;
  final Color onHeader;
  final Color accentOnSurface;
  final Color accentOnHeader;
  final Color outline;
  final Color bevelLight;
  final Color bevelDark;
  final Color separation;
  final Color progressTrack;
  final Color confirm;
  final Color onConfirm;
  final Color destructive;
  final Color onDestructive;
  final bool isDark;

  /// Header boundary token; >=3:1 against headerEnd in every theme.
  /// D149: dark uses bevelLight #8A9AA8 (4.00:1 against headerEnd, 6.31:1 against page).
  Color get headerBorder => switch (theme) {
    ReadingTheme.dark => bevelLight,
    ReadingTheme.light => onHeader,
    ReadingTheme.sepia => outline,
  };
}

Color _hex(String value) => Color(int.parse(value.replaceFirst('#', '0xFF')));

/// Square 1px bevel outline with raised light top/left and sunken dark bottom/right.
class BevelBorder extends ShapeBorder {
  const BevelBorder({required this.light, required this.dark, this.width = 1});

  final Color light;
  final Color dark;
  final double width;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.all(width);

  @override
  ShapeBorder scale(double t) =>
      BevelBorder(light: light, dark: dark, width: width * t);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRect(rect.deflate(width));

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRect(rect);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    final highlight = Paint()
      ..color = light
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    final shadow = Paint()
      ..color = dark
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    canvas.drawLine(
      rect.topLeft + Offset(width / 2, width / 2),
      rect.topRight + Offset(-width / 2, width / 2),
      highlight,
    );
    canvas.drawLine(
      rect.topLeft + Offset(width / 2, width / 2),
      rect.bottomLeft + Offset(width / 2, -width / 2),
      highlight,
    );
    canvas.drawLine(
      rect.bottomLeft + Offset(width / 2, -width / 2),
      rect.bottomRight + Offset(-width / 2, -width / 2),
      shadow,
    );
    canvas.drawLine(
      rect.topRight + Offset(-width / 2, width / 2),
      rect.bottomRight + Offset(-width / 2, -width / 2),
      shadow,
    );
  }

  @override
  void paintInterior(
    Canvas canvas,
    Rect rect,
    Paint paint, {
    TextDirection? textDirection,
  }) => canvas.drawRect(rect, paint);

  @override
  bool get preferPaintInterior => true;
}

/// Resolve all Platinum-first tokens for a theme + global accent swatch.
LocusTokens resolveLocusTokens(ReadingTheme theme, LocusAccent accent) {
  switch (theme) {
    case ReadingTheme.dark:
      // D104/D132/D143/D149/D150/D159: midnight chrome, charcoal page,
      // #6E8291 separation border (4.57:1 against both dark surfaces).
      return LocusTokens(
        theme: theme,
        accent: accent,
        chrome: _hex('#121212'),
        page: _hex('#161514'),
        headerStart: _hex('#0A246A'),
        headerEnd: _hex('#153A63'),
        onChrome: _hex('#E6EDF2'),
        onPage: _hex('#ECEAE4'),
        onHeader: _hex('#EDF4FA'),
        accentOnSurface: _hex(accent.darkHex),
        accentOnHeader: _hex(accent.darkHex),
        outline: _hex('#6E8291'),
        bevelLight: _hex('#8A9AA8'),
        bevelDark: _hex('#050A10'),
        separation: _hex('#6E8291'),
        // 3.04:1 vs chrome/page and >=3.10:1 vs every D159 accent fill.
        progressTrack: _hex('#4E667A'),
        confirm: _hex('#2E7D32'),
        onConfirm: _hex('#FFFFFF'),
        destructive: _hex('#B3261E'),
        onDestructive: _hex('#FFFFFF'),
        isDark: true,
      );
    case ReadingTheme.light:
      // D123/D137/D155/D159: Platinum silver/white + navy gradient header.
      return LocusTokens(
        theme: theme,
        accent: accent,
        chrome: _hex('#E6E9ED'),
        page: _hex('#F5F7FA'),
        headerStart: _hex('#0A246A'),
        headerEnd: _hex('#1F5E9C'),
        onChrome: _hex('#17212B'),
        onPage: _hex('#1C2228'),
        onHeader: _hex('#F5F8FC'),
        accentOnSurface: _hex(accent.bodyHex),
        accentOnHeader: _hex(accent.lightHeaderHex),
        outline: _hex('#6B7B8A'),
        bevelLight: _hex('#FFFFFF'),
        // 3.57:1 vs chrome and 4.06:1 vs page for the structural bevel edge.
        bevelDark: _hex('#6B7B8A'),
        // AA disabled text: 4.68:1 on chrome and 5.31:1 on page.
        separation: _hex('#5B6876'),
        progressTrack: _hex('#CBD4DC'),
        confirm: _hex('#2E7D32'),
        onConfirm: _hex('#FFFFFF'),
        destructive: _hex('#B3261E'),
        onDestructive: _hex('#FFFFFF'),
        isDark: false,
      );
    case ReadingTheme.sepia:
      // D124/D138/D150/D155/D159: warm parchment with 1px bronze bevels.
      return LocusTokens(
        theme: theme,
        accent: accent,
        chrome: _hex('#E8D9BE'),
        page: _hex('#F3E7D1'),
        headerStart: _hex('#D9C3A0'),
        headerEnd: _hex('#D9C3A0'),
        onChrome: _hex('#2A2118'),
        onPage: _hex('#2B2218'),
        onHeader: _hex('#2A2118'),
        accentOnSurface: _hex(accent.bodyHex),
        accentOnHeader: _hex(accent.sepiaHeaderHex),
        outline: _hex('#8A5A2B'),
        bevelLight: _hex('#FFF6E5'),
        // D138 bronze bevel: 4.22:1 on chrome, 3.43:1 on the sepia header.
        bevelDark: _hex('#8A5A2B'),
        // AA disabled text: 4.69:1 on chrome and 5.33:1 on page.
        separation: _hex('#825328'),
        progressTrack: _hex('#D4C09F'),
        confirm: _hex('#2E7D32'),
        onConfirm: _hex('#FFFFFF'),
        destructive: _hex('#B3261E'),
        onDestructive: _hex('#FFFFFF'),
        isDark: false,
      );
  }
}

/// D395: status and navigation bar icons follow the active Locus header and chrome.
SystemUiOverlayStyle locusSystemUiOverlay(ReadingTheme theme) {
  final tokens = resolveLocusTokens(theme, LocusAccent.ice);
  final darkIcons = theme == ReadingTheme.sepia;
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: darkIcons ? Brightness.dark : Brightness.light,
    statusBarBrightness: darkIcons ? Brightness.light : Brightness.dark,
    systemNavigationBarColor: tokens.chrome,
    systemNavigationBarIconBrightness: tokens.isDark
        ? Brightness.light
        : Brightness.dark,
    systemNavigationBarDividerColor: Colors.transparent,
  );
}

/// D111/D112/D140: serif headings + humanist sans controls; AA contrast.
ThemeData buildLocusTheme(ReadingTheme theme, LocusAccent accent) {
  final t = resolveLocusTokens(theme, accent);
  final scheme = ColorScheme.fromSeed(
    seedColor: t.accentOnSurface,
    brightness: t.isDark ? Brightness.dark : Brightness.light,
    surface: t.chrome,
    onSurface: t.onChrome,
    primary: t.accentOnSurface,
    onPrimary: t.chrome,
  );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: t.chrome,
    canvasColor: t.chrome,
    brightness: t.isDark ? Brightness.dark : Brightness.light,
    visualDensity: VisualDensity.standard,
    splashFactory: NoSplash.splashFactory,
  );
  final serif = const TextStyle(
    fontFamily: 'serif',
    fontFamilyFallback: <String>['Noto Serif', 'Georgia'],
  );
  final textTheme = base.textTheme
      .copyWith(
        displayLarge: serif,
        displayMedium: serif,
        displaySmall: serif,
        headlineLarge: serif,
        headlineMedium: serif,
        headlineSmall: serif,
        titleLarge: serif.copyWith(fontWeight: FontWeight.w600),
        titleMedium: serif.copyWith(fontWeight: FontWeight.w600),
        bodyLarge: const TextStyle(fontFamily: 'sans-serif'),
        bodyMedium: const TextStyle(fontFamily: 'sans-serif'),
        labelLarge: const TextStyle(
          fontFamily: 'sans-serif',
          fontWeight: FontWeight.w600,
        ),
      )
      .apply(bodyColor: t.onChrome, displayColor: t.onChrome);
  return base.copyWith(
    textTheme: textTheme,
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      foregroundColor: t.onHeader,
      elevation: 0,
      titleTextStyle: textTheme.titleLarge?.copyWith(color: t.onHeader),
    ),
    dividerTheme: DividerThemeData(color: t.outline, thickness: 1, space: 1),
    dialogTheme: DialogThemeData(
      backgroundColor: t.chrome,
      elevation: 0,
      shape: BevelBorder(light: t.bevelLight, dark: t.bevelDark),
      titleTextStyle: textTheme.titleLarge?.copyWith(color: t.onChrome),
      contentTextStyle: textTheme.bodyMedium?.copyWith(color: t.onChrome),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStatePropertyAll<Color>(t.chrome),
        foregroundColor: WidgetStatePropertyAll<Color>(t.accentOnSurface),
        shape: WidgetStatePropertyAll<OutlinedBorder>(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.zero,
            side: BorderSide(color: t.outline, width: 1),
          ),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: t.accentOnSurface,
        shape: const RoundedRectangleBorder(),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: t.accentOnSurface,
        side: BorderSide(color: t.outline, width: 1),
        shape: const RoundedRectangleBorder(),
      ),
    ),
    checkboxTheme: CheckboxThemeData(
      side: BorderSide(color: t.outline, width: 2),
      fillColor: WidgetStateProperty.resolveWith<Color?>(
        (states) =>
            states.contains(WidgetState.selected) ? t.accentOnSurface : null,
      ),
      shape: const RoundedRectangleBorder(),
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith<Color?>(
        (states) => states.contains(WidgetState.selected)
            ? t.accentOnSurface
            : t.outline,
      ),
    ),
  );
}

/// D117/D119/D133: fine horizontal pinstripe texture for headers and toolbars.
List<BoxShadow> pinstripes(
  Color color, {
  double step = 4,
  double height = 56,
}) => List<BoxShadow>.generate(
  (height / step).ceil(),
  (index) => BoxShadow(
    color: color.withValues(alpha: 0.14),
    offset: Offset(0, index * step.toDouble()),
    blurRadius: 0,
    spreadRadius: 0,
  ),
);
