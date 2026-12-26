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
                            fontWeight: selected
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: tokens.onChrome,
                          ),
                        ),
                        if (subtitle != null) ...<Widget>[
                          const SizedBox(height: 2),
                          Text(
                            subtitle!,
                            style: TextStyle(
                              fontFamily: 'sans-serif',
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
                  color: _contrastingInk(
                    tokens.accentOnSurface,
                    const Color(0xFFF5F7FA),
                    const Color(0xFF0B1622),
                  ),
                )
              : null,
        ),
      ),
    );
  }
}

/// D120/D134: beveled checkbox badge paired with the SwitchListTile backing.
class SettingsBevelCheckbox extends StatelessWidget {
  const SettingsBevelCheckbox({
    super.key,
    required this.checked,
    required this.tokens,
  });

  final bool checked;
  final LocusTokens tokens;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(
        width: 26,
        height: 26,
        child: BevelFrame(
          tokens: tokens,
          raised: !checked,
          background: checked ? tokens.accentOnSurface : tokens.page,
          child: Center(
            child: checked
                ? Icon(
                    Icons.check,
                    size: 14,
                    color: _contrastingInk(
                      tokens.accentOnSurface,
                      const Color(0xFFF5F7FA),
                      const Color(0xFF0B1622),
                    ),
                  )
                : null,
          ),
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
    return Semantics(
      button: true,
      label: 'Accent: ${locusAccentLabel(accent)} ${shades.join(' ')}',
      onTap: onTap,
      child: ExcludeSemantics(
        // D121/D136/AC-168: GestureDetector avoids Material's click sound.
        child: GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            curve: Curves.easeOut,
            constraints: const BoxConstraints(minHeight: 56),
            // D159: selected outline uses the AA-safe accent shade (>= 3:1).
            decoration: BoxDecoration(
              border: selected
                  ? Border.all(color: tokens.accentOnSurface, width: 2)
                  : null,
            ),
            child: BevelFrame(
              tokens: tokens,
              raised: !selected,
              background: selected
                  ? tokens.progressTrack.withValues(alpha: 0.25)
                  : tokens.chrome,
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      if (selected) ...<Widget>[
                        RetroIcon(Icons.check, tokens: tokens, size: 20),
                        const SizedBox(width: 6),
                      ],
                      Text(
                        locusAccentLabel(accent),
                        style: TextStyle(
                          fontFamily: 'sans-serif',
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: tokens.onChrome,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      for (final hex in shades) ...<Widget>[
                        Container(
                          width: 18,
                          height: 18,
                          decoration: BoxDecoration(
                            color: _hex(hex),
                            border: Border.all(
                              color: _contrastingInk(
                                _hex(hex),
                                const Color(0xFFF5F7FA),
                                const Color(0xFF0B1622),
                              ),
                              width: 1,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                      ],
                    ],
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

/// Pick the ink with the greater WCAG contrast against [background].
Color _contrastingInk(Color background, Color light, Color dark) =>
    _contrastRatio(background, light) >= _contrastRatio(background, dark)
    ? light
    : dark;
