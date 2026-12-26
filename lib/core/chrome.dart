import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import 'icons.dart';
import 'theme.dart';

/// D106/D109/D152/D162: one border per frame — 2px outer outline on thick
/// chrome, 1px bevel on inner frames, buttons, and matte panels.
class BevelFrame extends StatelessWidget {
  const BevelFrame({
    super.key,
    required this.child,
    required this.tokens,
    this.raised = true,
    this.thick = false,
    this.padding,
    this.background,
  });

  final Widget child;
  final LocusTokens tokens;
  final bool raised;
  final bool thick;
  final EdgeInsetsGeometry? padding;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    final leading = raised ? tokens.bevelLight : tokens.bevelDark;
    final trailing = raised ? tokens.bevelDark : tokens.bevelLight;
    final decoration = thick
        ? BoxDecoration(
            color: background ?? tokens.chrome,
            border: Border.all(color: tokens.outline, width: 2),
          )
        : BoxDecoration(
            color: background ?? tokens.chrome,
            border: Border(
              top: BorderSide(color: leading, width: 1),
              left: BorderSide(color: leading, width: 1),
              bottom: BorderSide(color: trailing, width: 1),
              right: BorderSide(color: trailing, width: 1),
            ),
          );
    return Container(padding: padding, decoration: decoration, child: child);
  }
}

/// D108/D134/D42: 1px bevel rectangle with pressed inversion and one TalkBack button node.
class BevelButton extends StatelessWidget {
  const BevelButton({
    super.key,
    required this.label,
    required this.onPressed,
    required this.tokens,
    this.icon,
    this.primary = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final LocusTokens tokens;
  final Object? icon;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: label,
      onTap: onPressed,
      child: ExcludeSemantics(
        child: _BevelButtonBody(
          label: label,
          onPressed: onPressed,
          tokens: tokens,
          icon: icon,
          primary: primary,
        ),
      ),
    );
  }
}

class _BevelButtonBody extends StatefulWidget {
  const _BevelButtonBody({
    required this.label,
    required this.onPressed,
    required this.tokens,
    required this.icon,
    required this.primary,
  });

  final String label;
  final VoidCallback? onPressed;
  final LocusTokens tokens;
  final Object? icon;
  final bool primary;

  @override
  State<_BevelButtonBody> createState() => _BevelButtonBodyState();
}

class _BevelButtonBodyState extends State<_BevelButtonBody> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final foreground = !enabled
        ? widget.tokens.separation
        : widget.primary
        ? widget.tokens.accentOnSurface
        : widget.tokens.onChrome;
    final fill = widget.primary ? widget.tokens.page : widget.tokens.chrome;
    return GestureDetector(
      onTap: widget.onPressed,
      onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
      onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
      onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
        constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
        child: BevelFrame(
          // D121/D135: pressed-bevel inversion, quiet fade only, no spring.
          raised: !_pressed,
          tokens: widget.tokens,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          background: _pressed ? widget.tokens.progressTrack : fill,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              if (widget.icon != null) ...<Widget>[
                if (widget.icon is Widget)
                  widget.icon! as Widget
                else if (widget.icon is IconData)
                  RetroIcon(
                    widget.icon! as IconData,
                    tokens: widget.tokens,
                    size: 22,
                  ),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(
                  widget.label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'sans-serif',
                    fontSize: LocusChromeMetrics.controlTitleSize,
                    fontWeight: FontWeight.w600,
                    color: foreground,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// D160/D161: shared chrome insets, section rhythm, and type scale.
abstract final class LocusChromeMetrics {
  static const double appBarHeight = 64;
  static const double appBarInset = 24;
  static const double sectionInset = 16;
  static const double headingToContent = 12;
  static const double betweenSections = 24;
  static const double betweenRows = 12;
  static const double appBarTitleSize = 20;
  static const double sectionTitleSize = 18;
  static const double controlTitleSize = 16;
  static const double badgeSize = 13;
  static const double helperSize = 13;
  static const double helperHeight = 1.4;
}

/// Marks the subtree inside a [PinstripeHeader] so header glyphs use their
/// header-surface-aware accent shade (D159).
class LocusHeaderScope extends InheritedWidget {
  const LocusHeaderScope({super.key, required super.child});

  static bool isInside(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LocusHeaderScope>() != null;

  @override
  bool updateShouldNotify(LocusHeaderScope oldWidget) => false;
}

/// D113/D117/D150: navy gradient or sepia parchment with fine pinstripes and left title.
class PinstripeHeader extends StatelessWidget {
  const PinstripeHeader({
    super.key,
    required this.child,
    required this.tokens,
    this.height = 56,
  });

  final Widget child;
  final LocusTokens tokens;
  final double height;

  @override
  Widget build(BuildContext context) {
    final sepia = tokens.theme == ReadingTheme.sepia;
    final stripe = sepia ? tokens.outline : tokens.onHeader;
    return ConstrainedBox(
      constraints: BoxConstraints(minWidth: double.infinity, minHeight: height),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[tokens.headerStart, tokens.headerEnd],
          ),
          border: Border(
            top: sepia
                ? BorderSide(color: tokens.headerBorder, width: 1)
                : BorderSide.none,
            bottom: BorderSide(color: tokens.headerBorder, width: 1),
          ),
        ),
        child: LocusHeaderScope(
          child: IconTheme(
            data: IconTheme.of(context).copyWith(color: tokens.accentOnHeader),
            child: Stack(
              children: <Widget>[
                // D117: a 1px shadow source turns pinstripes() into fine horizontal lines.
                Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: double.infinity,
                    height: 1,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        boxShadow: pinstripes(stripe, height: height),
                      ),
                    ),
                  ),
                ),
                Padding(
                  // D160/D161: app bars share a 24dp left inset with body headings;
                  // section bars stay at 16dp to align with their inner content.
                  padding: EdgeInsets.symmetric(
                    horizontal: height >= 56
                        ? LocusChromeMetrics.appBarInset
                        : LocusChromeMetrics.sectionInset,
                    vertical: 8,
                  ),
                  child: DefaultTextStyle(
                    style: TextStyle(
                      fontFamily: 'serif',
                      fontFamilyFallback: const <String>[
                        'Noto Serif',
                        'Georgia',
                      ],
                      fontWeight: FontWeight.w600,
                      // D161: 20sp app-bar headings, 18sp section-bar headings.
                      fontSize: height >= 56
                          ? LocusChromeMetrics.appBarTitleSize
                          : LocusChromeMetrics.sectionTitleSize,
                      color: tokens.onHeader,
                    ),
                    textAlign: TextAlign.left,
                    // D160: keep the 48dp leading control clear of the status bar.
                    child: height >= 56
                        ? SafeArea(
                            bottom: false,
                            left: false,
                            right: false,
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: child,
                            ),
                          )
                        : Align(alignment: Alignment.centerLeft, child: child),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// D115: recessed panel with 1px bevel separators.
class InsetWell extends StatelessWidget {
  const InsetWell({
    super.key,
    required this.child,
    required this.tokens,
    this.padding,
  });

  final Widget child;
  final LocusTokens tokens;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return BevelFrame(
      raised: false,
      tokens: tokens,
      padding: padding ?? const EdgeInsets.all(12),
      background: tokens.page,
      child: child,
    );
  }
}

/// D115: small framed format badge with AA-safe accent outline.
class FormatBadge extends StatelessWidget {
  const FormatBadge({super.key, required this.format, required this.tokens});

  final String format;
  final LocusTokens tokens;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: tokens.chrome,
        border: Border.all(color: tokens.accentOnSurface, width: 1),
      ),
      child: Text(
        format,
        style: TextStyle(
          fontFamily: 'sans-serif',
          fontSize: LocusChromeMetrics.badgeSize,
          fontWeight: FontWeight.w600,
          color: tokens.accentOnSurface,
        ),
      ),
    );
  }
}

/// D118/D160/D162: one beveled progress bar and percentage badge sharing the
/// same [height] (24dp), so Picker and Reader use the same framed progress widget.
class FramedProgress extends StatelessWidget {
  const FramedProgress({
    super.key,
    required this.progress,
    required this.tokens,
    this.height = 24,
    this.background,
  });

  final double progress;
  final LocusTokens tokens;

  /// Shared outer height of the bar and the framed badge in logical pixels.
  final double height;

  /// Badge fill; defaults to [LocusTokens.chrome].
  final Color? background;

  @override
  Widget build(BuildContext context) {
    final value = progress.clamp(0.0, 1.0);
    final percent = (value * 100).round();
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        Expanded(
          child: SizedBox(
            height: height,
            child: BevelFrame(
              raised: false,
              tokens: tokens,
              background: tokens.progressTrack,
              child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  final fillWidth = constraints.maxWidth.isFinite
                      ? constraints.maxWidth * value
                      : 0.0;
                  return Align(
                    alignment: Alignment.centerLeft,
                    child: SizedBox(
                      width: fillWidth,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: tokens.accentOnSurface,
                          border: Border(
                            right: BorderSide(
                              color: tokens.bevelLight,
                              width: 1,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Container(
          height: height,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: background ?? tokens.chrome,
            border: Border.all(color: tokens.outline, width: 1),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              '$percent%',
              style: TextStyle(
                fontFamily: 'sans-serif',
                fontSize: LocusChromeMetrics.badgeSize,
                fontWeight: FontWeight.w600,
                color: tokens.onChrome,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// D107/D114: frosted glass notice with 1px bevel; only the action owns button Semantics.
class RetroNoticeCard extends StatelessWidget {
  const RetroNoticeCard({
    super.key,
    required this.message,
    required this.tokens,
    this.actionLabel,
    this.onAction,
    this.glass = true,
  });

  final String message;
  final LocusTokens tokens;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool glass;

  @override
  Widget build(BuildContext context) {
    final card = BevelFrame(
      padding: const EdgeInsets.all(12),
      tokens: tokens,
      background: glass ? tokens.chrome.withValues(alpha: 0.9) : tokens.chrome,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            message,
            style: TextStyle(
              fontFamily: 'sans-serif',
              fontSize: LocusChromeMetrics.helperSize,
              height: LocusChromeMetrics.helperHeight,
              color: tokens.onChrome,
            ),
          ),
          if (actionLabel != null && onAction != null) ...<Widget>[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: BevelButton(
                label: actionLabel!,
                onPressed: onAction!,
                tokens: tokens,
              ),
            ),
          ],
        ],
      ),
    );
    if (!glass) return card;
    return ClipRRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                tokens.bevelLight.withValues(alpha: 0.12),
                tokens.bevelLight.withValues(alpha: 0),
              ],
            ),
          ),
          child: card,
        ),
      ),
    );
  }
}

/// D110/D127/AC-138: static bokeh orbs behind the empty state only, no assets or motion.
class EmptyStateBokeh extends StatelessWidget {
  const EmptyStateBokeh({super.key, required this.child, required this.tokens});

  final Widget child;
  final LocusTokens tokens;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: <Widget>[
        Positioned.fill(
          child: CustomPaint(painter: _BokehPainter(tokens: tokens)),
        ),
        child,
      ],
    );
  }
}

class _BokehOrb {
  const _BokehOrb(this.dx, this.dy, this.radiusFactor, this.alpha, this.accent);

  final double dx;
  final double dy;
  final double radiusFactor;
  final double alpha;
  final bool accent;
}

class _BokehPainter extends CustomPainter {
  const _BokehPainter({required this.tokens});

  static const List<_BokehOrb> _orbs = <_BokehOrb>[
    _BokehOrb(0.14, 0.20, 0.22, 0.08, true),
    _BokehOrb(0.86, 0.28, 0.28, 0.06, false),
    _BokehOrb(0.72, 0.78, 0.24, 0.07, true),
    _BokehOrb(0.26, 0.84, 0.18, 0.05, false),
    _BokehOrb(0.52, 0.12, 0.15, 0.05, true),
  ];

  final LocusTokens tokens;

  @override
  void paint(Canvas canvas, Size size) {
    final minSide = size.width < size.height ? size.width : size.height;
    for (final orb in _orbs) {
      final center = Offset(orb.dx * size.width, orb.dy * size.height);
      final radius = orb.radiusFactor * minSide;
      final color = orb.accent ? tokens.accentOnSurface : tokens.bevelLight;
      final shader = RadialGradient(
        colors: <Color>[
          color.withValues(alpha: orb.alpha),
          color.withValues(alpha: 0),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, Paint()..shader = shader);
    }
  }

  @override
  bool shouldRepaint(_BokehPainter oldDelegate) => oldDelegate.tokens != tokens;
}
