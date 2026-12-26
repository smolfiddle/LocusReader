import 'package:flutter/material.dart';

import '../../core/chrome.dart';
import '../../core/theme.dart';

/// D42/D108/D121/D135/D139/D221/D368/D369: 48dp 1px bevel rectangular icon
/// button with pressed-bevel inversion, a quiet 150ms fade, and one TalkBack
/// button node. Glyphs resolve via [LocusHeaderScope]-aware `accentOnHeader`
/// inside headers; disabled state uses AA-safe token shades instead of opacity.
class ReaderBevelButton extends StatefulWidget {
  const ReaderBevelButton({
    super.key,
    required this.icon,
    required this.label,
    required this.tokens,
    this.onPressed,
    this.background,
    this.iconSize = 30,
    this.iconBuilder,
    this.semanticsValue,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final LocusTokens tokens;
  final Color? background;
  final double iconSize;
  final Widget Function(LocusTokens tokens)? iconBuilder;

  /// Optional spoken state such as zoom level or bound announcement.
  final String? semanticsValue;

  @override
  State<ReaderBevelButton> createState() => _ReaderBevelButtonState();
}

class _ReaderBevelButtonState extends State<ReaderBevelButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final tokens = widget.tokens;
    final enabled = widget.onPressed != null;
    final onHeader = LocusHeaderScope.isInside(context);
    final scale = MediaQuery.textScalerOf(context).scale(1.0);
    final badgeSize = (widget.iconSize * scale).clamp(28.0, 40.0);
    final glyphSize = (widget.iconSize * 0.65 * scale).clamp(16.0, 36.0);
    final fill =
        widget.background ?? (onHeader ? tokens.headerStart : tokens.chrome);
    // D221/AC-369: solid AA-safe disabled shades; >=4.68:1 (separation on
    // chrome) and >=6.28:1 (onHeader on every header gradient), no opacity fade.
    final glyphColor = !enabled
        ? (onHeader ? tokens.onHeader : tokens.separation)
        : (onHeader ? tokens.accentOnHeader : tokens.accentOnSurface);
    final disabledFill = onHeader ? tokens.headerEnd : tokens.page;
    // Pressed inversion keeps glyph contrast >=3:1 on every header and chrome.
    final pressedFill = !enabled
        ? disabledFill
        : onHeader
        ? tokens.theme == ReadingTheme.sepia
              ? tokens.page
              : tokens.isDark
              ? tokens.headerEnd
              : tokens.headerStart
        : tokens.progressTrack;
    final active = enabled && _pressed;

    Widget iconContent(LocusTokens t) {
      if (widget.iconBuilder != null) return widget.iconBuilder!(t);
      final gloss = !enabled
          ? <Color>[disabledFill, disabledFill, disabledFill]
          : onHeader
          ? <Color>[
              t.onHeader.withValues(alpha: 0.14),
              t.headerEnd,
              t.onHeader.withValues(alpha: 0.06),
            ]
          : <Color>[
              t.bevelLight.withValues(alpha: 0.28),
              t.chrome,
              t.bevelDark.withValues(alpha: 0.18),
            ];
      return DecoratedBox(
        decoration: BoxDecoration(
          gradient: enabled
              ? LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: gloss,
                )
              : null,
          color: enabled ? null : disabledFill,
        ),
        child: SizedBox(
          width: badgeSize,
          height: badgeSize,
          child: Center(
            child: SizedBox(
              width: glyphSize,
              height: glyphSize,
              child: Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  if (enabled)
                    Transform.translate(
                      offset: const Offset(0, 0.75),
                      child: Icon(
                        widget.icon,
                        size: glyphSize,
                        color: onHeader ? t.headerStart : t.bevelDark,
                      ),
                    ),
                  Icon(widget.icon, size: glyphSize, color: glyphColor),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
      value: widget.semanticsValue,
      onTap: widget.onPressed,
      child: ExcludeSemantics(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOut,
          child: GestureDetector(
            onTap: widget.onPressed,
            onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
            onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
            onTapCancel: enabled
                ? () => setState(() => _pressed = false)
                : null,
            child: SizedBox(
              width: 48,
              height: 48,
              child: BevelFrame(
                tokens: tokens,
                // D121/D135: pressed-bevel inversion, quiet fade only, no spring.
                raised: !active,
                background: active
                    ? pressedFill
                    : (enabled ? fill : disabledFill),
                // D125/D139: 2-tone glossy badge built from box decorations;
                // BevelFrame supplies the single 1px outline around the button.
                child: Center(child: iconContent(tokens)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// D187/D199/§3.14.17: explicit >=48dp zoom-reset bevel control that stays
/// visible while zoom > 1x and provides a TalkBack reset path independent of
/// double-tap. Returns an empty box at 1x so toolbars can place it unconditionally.
class ReaderZoomResetButton extends StatelessWidget {
  const ReaderZoomResetButton({
    super.key,
    required this.tokens,
    required this.onPressed,
    this.zoom = 1.0,
    this.background,
  });

  final LocusTokens tokens;
  final VoidCallback onPressed;
  final double zoom;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    if (zoom <= 1.0) return const SizedBox.shrink();
    return ReaderBevelButton(
      icon: Icons.zoom_out_map,
      label: 'Reset zoom to 1x',
      semanticsValue: 'Current zoom ${zoom.toStringAsFixed(1)}x',
      tokens: tokens,
      background: background,
      onPressed: onPressed,
    );
  }
}
