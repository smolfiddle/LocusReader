import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/chrome.dart';
import '../../core/icons.dart';
import '../../core/theme.dart';
import 'theme_labels.dart';

/// D120/D134/AC-154: classic beveled radio control inside a matte 1px panel.
class SettingsBevelRadio<T> extends StatelessWidget {
  const SettingsBevelRadio({
    super.key,
    required this.semanticsLabel,
    required this.title,
    required this.value,
    required this.groupValue,
    required this.tokens,
    required this.onTap,
    this.subtitle,
  });

  final String semanticsLabel;
  final String title;
  final T value;
  final T groupValue;
  final LocusTokens tokens;
  final VoidCallback onTap;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final selected = value == groupValue;
    return Semantics(
      label: semanticsLabel,
      checked: selected,
      inMutuallyExclusiveGroup: true,
      onTap: onTap,
      child: ExcludeSemantics(
        // D121/D136/AC-168: GestureDetector avoids Material's click sound.
        child: GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            curve: Curves.easeOut,
            child: BevelFrame(
              tokens: tokens,
              raised: !selected,
              background: selected
                  ? tokens.progressTrack.withValues(alpha: 0.25)
                  : tokens.chrome,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              child: Row(
                children: <Widget>[
                  _BevelRadioMark(selected: selected, tokens: tokens),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          title,
                          style: TextStyle(
                            fontFamily: 'sans-serif',
                            fontSize: 16,
                            // D161: weight stays uniform; selection reads via the bevel.
                            fontWeight: FontWeight.w600,
                            color: tokens.onChrome,
                          ),
                        ),
                        if (subtitle != null) ...<Widget>[
                          const SizedBox(height: 4),
                          Text(
                            subtitle!,
                            style: TextStyle(
                              fontFamily: 'sans-serif',
                              fontSize: LocusChromeMetrics.helperSize,
                              color: tokens.onChrome,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BevelRadioMark extends StatelessWidget {
  const _BevelRadioMark({required this.selected, required this.tokens});

  final bool selected;
  final LocusTokens tokens;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 28,
      height: 28,
      child: BevelFrame(
        tokens: tokens,
        raised: !selected,
        background: selected ? tokens.accentOnSurface : tokens.page,
        child: Center(
          child: selected
              ? Container(
                  width: 8,
                  height: 8,
                  color: _contrastingInk(tokens.accentOnSurface, tokens),
                )
              : null,
        ),
      ),
    );
  }
}

/// D145/D148/D159/AC-160/AC-161: one of four AA-safe accent swatches, shown
/// with all four per-surface-role shades inside the Reading theme area.
class SettingsAccentSwatch extends StatelessWidget {
  const SettingsAccentSwatch({
    super.key,
    required this.accent,
    required this.selected,
    required this.tokens,
    required this.onTap,
  });

  final LocusAccent accent;
  final bool selected;
  final LocusTokens tokens;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shades = locusAccentShades(accent);
    final content = Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              // D395: reserve the check slot so labels align across tiles.
              SizedBox(
                width: 26,
                child: selected
                    ? RetroIcon(Icons.check, tokens: tokens, size: 20)
                    : null,
              ),
              Expanded(
                child: Text(
                  locusAccentLabel(accent),
                  style: TextStyle(
                    fontFamily: 'sans-serif',
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: tokens.onChrome,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              for (var i = 0; i < shades.length; i++) ...<Widget>[
                // D162: 4dp spacers only between shade chips.
                if (i > 0) const SizedBox(width: 4),
                Container(
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    color: _hex(shades[i]),
                    border: Border.all(
                      color: _contrastingInk(_hex(shades[i]), tokens),
                      width: 1,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
    return Semantics(
      button: true,
      checked: selected,
      inMutuallyExclusiveGroup: true,
      // D42/AC-75/AC-161: human-readable selected state; no raw hex in speech.
      label:
          'Accent: ${locusAccentLabel(accent)} '
          '${selected ? 'selected' : 'not selected'}',
      onTap: onTap,
      child: ExcludeSemantics(
        // D121/D136/AC-168: GestureDetector avoids Material's click sound.
        child: GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            curve: Curves.easeOut,
            // D162: reserve 2px on every tile so selection never shifts
            // the column; D159 uses the AA-safe accent shade when selected.
            decoration: BoxDecoration(
              border: Border.all(
                color: selected ? tokens.accentOnSurface : Colors.transparent,
                width: 2,
              ),
            ),
            child: selected
                // D162: suppress BevelFrame's outer outline on the
                // selected tile so only one border draws.
                ? DecoratedBox(
                    decoration: BoxDecoration(
                      color: tokens.progressTrack.withValues(alpha: 0.25),
                    ),
                    child: content,
                  )
                : BevelFrame(
                    tokens: tokens,
                    background: tokens.chrome,
                    child: content,
                  ),
          ),
        ),
      ),
    );
  }
}

Color _hex(String value) => Color(int.parse(value.replaceFirst('#', '0xFF')));

double _luminance(Color color) {
  double channel(double value) => value <= 0.03928
      ? value / 12.92
      : math.pow((value + 0.055) / 1.055, 2.4).toDouble();

  return 0.2126 * channel(color.r) +
      0.7152 * channel(color.g) +
      0.0722 * channel(color.b);
}

double _contrastRatio(Color a, Color b) {
  final la = _luminance(a);
  final lb = _luminance(b);
  final light = la > lb ? la : lb;
  final dark = la > lb ? lb : la;
  return (light + 0.05) / (dark + 0.05);
}

/// Pick the ink with the greater WCAG contrast against [background], using
/// theme tokens instead of hardcoded near-white / near-black literals (D161).
Color _contrastingInk(Color background, LocusTokens tokens) {
  final light = tokens.isDark ? tokens.onChrome : tokens.bevelLight;
  final dark = tokens.isDark ? tokens.bevelDark : tokens.onChrome;
  return _contrastRatio(background, light) >= _contrastRatio(background, dark)
      ? light
      : dark;
}

/// D332/D348: Platinum square bevel switch with raised square thumb and a
/// visible ON/OFF state; the parent row owns the TalkBack toggled node.
class SettingsBevelSwitch extends StatelessWidget {
  const SettingsBevelSwitch({
    super.key,
    required this.tokens,
    required this.value,
    required this.onTap,
  });

  final LocusTokens tokens;
  final bool value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            SizedBox(
              width: 52,
              height: 30,
              child: BevelFrame(
                tokens: tokens,
                raised: false,
                padding: const EdgeInsets.all(3),
                background: value
                    ? tokens.accentOnSurface.withValues(alpha: 0.35)
                    : tokens.progressTrack,
                child: AnimatedAlign(
                  duration: const Duration(milliseconds: 150),
                  curve: Curves.easeOut,
                  alignment: value
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: BevelFrame(
                      tokens: tokens,
                      raised: true,
                      background: value ? tokens.accentOnSurface : tokens.page,
                      child: Center(
                        child: Icon(
                          value ? Icons.check : Icons.close,
                          size: 12,
                          color: value
                              ? _contrastingInk(tokens.accentOnSurface, tokens)
                              : tokens.onPage,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            SizedBox(
              width: 26,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  value ? 'ON' : 'OFF',
                  style: TextStyle(
                    fontFamily: 'sans-serif',
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: tokens.onChrome,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// D332/D348: three equal square bevel Reading theme tiles that wrap on
/// narrow screens with selected state exposed to TalkBack.
class SettingsThemeTiles extends StatelessWidget {
  const SettingsThemeTiles({
    super.key,
    required this.tokens,
    required this.value,
    required this.onTap,
    this.accent = LocusAccent.ice,
  });

  final LocusTokens tokens;
  final ReadingTheme value;
  final LocusAccent accent;
  final ValueChanged<ReadingTheme> onTap;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        const gap = 8.0;
        final available = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 280.0;
        final tileWidth = ((available - gap * 2) / 3).clamp(64.0, 200.0);
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: <Widget>[
            for (final mode in ReadingTheme.values)
              SizedBox(
                width: tileWidth,
                child: _ThemeTile(
                  mode: mode,
                  selected: mode == value,
                  accent: accent,
                  tokens: tokens,
                  onTap: () => onTap(mode),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ThemeTile extends StatelessWidget {
  const _ThemeTile({
    required this.mode,
    required this.selected,
    required this.accent,
    required this.tokens,
    required this.onTap,
  });

  final ReadingTheme mode;
  final bool selected;
  final LocusAccent accent;
  final LocusTokens tokens;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final preview = resolveLocusTokens(mode, accent);
    final label = locusReadingThemeLabel(mode);
    return Semantics(
      button: true,
      checked: selected,
      inMutuallyExclusiveGroup: true,
      label: 'Reading theme: $label',
      onTap: onTap,
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: BevelFrame(
            tokens: tokens,
            raised: !selected,
            background: selected
                ? tokens.progressTrack.withValues(alpha: 0.25)
                : tokens.chrome,
            padding: const EdgeInsets.all(8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: preview.page,
                    border: Border.all(
                      color: selected ? tokens.accentOnSurface : tokens.outline,
                      width: selected ? 2 : 1,
                    ),
                  ),
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: Container(height: 8, color: preview.headerStart),
                  ),
                ),
                const SizedBox(height: 6),
                SizedBox(
                  height: MediaQuery.textScalerOf(context).scale(13) * 1.3 * 2,
                  child: Center(
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'sans-serif',
                        fontSize: 13,
                        height: 1.3,
                        fontWeight: FontWeight.w600,
                        color: tokens.onChrome,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                SizedBox(
                  height: 18,
                  child: selected
                      ? Center(
                          child: RetroIcon(
                            Icons.check,
                            tokens: tokens,
                            size: 16,
                          ),
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
