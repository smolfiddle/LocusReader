import '../../core/theme.dart';

/// D100/D101/D102/D146/D383: system-follow is retired; Light is the launch default.
String locusReadingThemeLabel(ReadingTheme mode) => switch (mode) {
  ReadingTheme.dark => 'Dark',
  ReadingTheme.light => 'Light',
  ReadingTheme.sepia => 'Sepia',
};

/// D148/D159: names for the four AA-safe accent swatches.
String locusAccentLabel(LocusAccent accent) => switch (accent) {
  LocusAccent.ice => 'Ice',
  LocusAccent.slateBlue => 'Slate Blue',
  LocusAccent.mutedLavender => 'Muted Lavender',
  LocusAccent.warmBronze => 'Warm Bronze',
};

/// D159: all four per-surface-role shades for a swatch, in display order.
List<String> locusAccentShades(LocusAccent accent) => <String>[
  accent.darkHex,
  accent.bodyHex,
  accent.lightHeaderHex,
  accent.sepiaHeaderHex,
];

/// D323: labels for the two reading interaction modes.
String locusReadingModeLabel(LocusReadingMode mode) => switch (mode) {
  LocusReadingMode.horizontal => 'Horizontal',
  LocusReadingMode.vertical => 'Vertical',
};
