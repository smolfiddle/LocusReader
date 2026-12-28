import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/chrome.dart';
import '../../core/theme.dart';

/// D118/D160/D162/D185/D202/D199/D221: 24dp framed progress bar inside the
/// framed percentage badge. With [onChanged] set, the bar becomes an
/// interactive scrubber inside a 48dp invisible hit/semantics envelope; with
/// [onChanged] null it stays display-only and calls exclude their own Semantics.
///
/// Track, fill, and thumb states use only [LocusTokens] shades: dark track
/// #4E667A is 3.04:1 vs chrome and >=3.10:1 vs every accent fill; light/sepia
/// tracks use `separation` borders (>=3.79:1 vs track and >=4.68:1 vs chrome)
/// so the groove boundary stays >=3:1 in every theme and accent.
class ReaderFramedProgress extends StatefulWidget {
  const ReaderFramedProgress({
    super.key,
    required this.progress,
    required this.tokens,
    this.onChanged,
    this.semanticsLabel = 'Reading progress',
    this.valueText,
    this.step = 0.01,
    this.enabled = true,
  });

  final double progress;
  final LocusTokens tokens;
  final ValueChanged<double>? onChanged;
  final String semanticsLabel;

  /// Spoken slider value text; defaults to the rounded percentage.
  /// Flutter 3.41 maps [Semantics.value] to Android `valueText`.
  final String? valueText;

  /// Fraction moved by one TalkBack increase/decrease action.
  final double step;
  final bool enabled;

  @override
  State<ReaderFramedProgress> createState() => _ReaderFramedProgressState();
}

class _ReaderFramedProgressState extends State<ReaderFramedProgress> {
  bool _dragging = false;

  double _fractionAt(Offset local, double barWidth) {
    if (barWidth <= 2) return widget.progress.clamp(0.0, 1.0);
    return ((local.dx - 1) / (barWidth - 2)).clamp(0.0, 1.0);
  }

  void _emit(double next) {
    if (widget.onChanged == null || !widget.enabled) return;
    widget.onChanged!(next.clamp(0.0, 1.0));
  }

  @override
  Widget build(BuildContext context) {
    final interactive = widget.onChanged != null;
    final active = interactive && widget.enabled;
    final tokens = widget.tokens;
    final scale = MediaQuery.textScalerOf(context).scale(1.0);
    final badgeHeight = 24.0 * scale;
    // D42/D199/§3.14.16: 48dp invisible hit envelope around the 24dp badge,
    // growing with the badge at 2x/3x dynamic type.
    final envelopeHeight = math.max(48.0, badgeHeight);
    final value = widget.progress.clamp(0.0, 1.0);
    final percent = (value * 100).round();
    final step = widget.step.clamp(0.0, 1.0);
    // D126/D127/D221: one AA-safe groove boundary per theme, no opacity dimming.
    // VC-04/AC-357/AC-358: >=3:1 track and thumb edges in every theme and state.
    final trackBorder = tokens.isDark ? tokens.outline : tokens.separation;
    final fillColor = active ? tokens.accentOnSurface : tokens.onChrome;
    final fillEdge = tokens.isDark ? tokens.bevelDark : tokens.separation;
    final thumbFill = _dragging ? tokens.onChrome : fillColor;
    // Light/sepia disabled thumb fill itself exceeds 3:1 against the track;
    // dark uses bevelDark for a visible edge.
    final thumbEdge = thumbFill == tokens.onChrome
        ? (tokens.isDark ? tokens.bevelDark : tokens.onChrome)
        : fillEdge;

    final visual = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        Expanded(
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final barWidth = constraints.maxWidth;
              final fillWidth = barWidth.isFinite ? barWidth * value : 0.0;
              final thumbWidth = math.min(10.0 * scale, 20.0);
              final thumbHeight = math.max(10.0, badgeHeight - 6.0 * scale);
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: active
                    ? (TapDownDetails details) =>
                          _emit(_fractionAt(details.localPosition, barWidth))
                    : null,
                onHorizontalDragStart: active
                    ? (DragStartDetails details) {
                        setState(() => _dragging = true);
                        _emit(_fractionAt(details.localPosition, barWidth));
                      }
                    : null,
                onHorizontalDragUpdate: active
                    ? (DragUpdateDetails details) =>
                          _emit(_fractionAt(details.localPosition, barWidth))
                    : null,
                onHorizontalDragEnd: active
                    ? (DragEndDetails details) =>
                          setState(() => _dragging = false)
                    : null,
                onHorizontalDragCancel: active
                    ? () => setState(() => _dragging = false)
                    : null,
                child: SizedBox(
                  height: envelopeHeight,
                  child: Center(
                    child: SizedBox(
                      height: badgeHeight,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: tokens.progressTrack,
                          border: Border.all(color: trackBorder, width: 1),
                        ),
                        child: Stack(
                          alignment: Alignment.centerLeft,
                          children: <Widget>[
                            if (fillWidth > 0)
                              Align(
                                alignment: Alignment.centerLeft,
                                child: SizedBox(
                                  width: fillWidth,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: fillColor,
                                      border: Border(
                                        right: BorderSide(
                                          color: fillEdge,
                                          width: 1,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            if (barWidth >= thumbWidth)
                              Positioned(
                                left: (fillWidth - thumbWidth / 2).clamp(
                                  0.0,
                                  barWidth - thumbWidth,
                                ),
                                child: SizedBox(
                                  width: thumbWidth,
                                  height: thumbHeight,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: thumbFill,
                                      border: Border.all(
                                        color: thumbEdge,
                                        width: 1,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        SizedBox(width: math.min(8 * scale, 14)),
        ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: math.max(44, MediaQuery.sizeOf(context).width * 0.22),
          ),
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: math.min(8 * scale, 12)),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: tokens.chrome,
              border: Border.all(color: trackBorder, width: 1),
            ),
            // 24dp framed badge total height = (badgeHeight - 2) + 1px border
            // top and bottom, with FittedBox guarding 3x dynamic type width.
            child: SizedBox(
              height: badgeHeight - 2,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '$percent%',
                  style: TextStyle(
                    fontFamily: 'sans-serif',
                    fontSize: LocusChromeMetrics.badgeSize,
                    fontWeight: FontWeight.w600,
                    // D221: AA-safe disabled text (>=4.57:1 on chrome).
                    color: active || !interactive
                        ? tokens.onChrome
                        : tokens.separation,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );

    if (!interactive) return ExcludeSemantics(child: visual);
    return Semantics(
      container: true,
      slider: true,
      enabled: active,
      label: widget.semanticsLabel,
      // D199/§3.14.17: valueText (Semantics.value on Android) plus
      // increase/decrease actions and 0%-100% slider bounds.
      value: widget.valueText ?? '$percent%',
      minValue: '0%',
      maxValue: '100%',
      increasedValue: '${((value + step).clamp(0.0, 1.0) * 100).round()}%',
      decreasedValue: '${((value - step).clamp(0.0, 1.0) * 100).round()}%',
      onIncrease: active ? () => _emit(value + step) : null,
      onDecrease: active ? () => _emit(value - step) : null,
      child: visual,
    );
  }
}
