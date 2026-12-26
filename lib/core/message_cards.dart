import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../app.dart';
import 'chrome.dart';
import 'errors.dart';
import 'theme.dart';

/// DC-2/DC-5: one card geometry for error and notice messages on Picker and Settings.
abstract final class LocusMessageCardStyle {
  // D160: aligned 24dp column and generous spacing around framed rows.
  static const EdgeInsets margin = EdgeInsets.fromLTRB(24, 8, 24, 8);
  static const EdgeInsets padding = EdgeInsets.all(12);
}

/// D100/D159: resolve the active Platinum-first tokens without coupling to a
/// controller `tokens` getter; Picker, Reader and Settings share this geometry.
LocusTokens _tokensOf(BuildContext context) {
  final controller = LocusScope.of(context);
  return resolveLocusTokens(controller.readingTheme, controller.accent);
}

/// DC-10: error card carries the recovery TextButton's own TalkBack label.
class LocusErrorCard extends StatelessWidget {
  const LocusErrorCard({
    super.key,
    required this.error,
    this.onAction,
    this.onDismiss,
  });

  final LocusUiError error;
  final VoidCallback? onAction;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final t = _tokensOf(context);
    final label = error.buttonLabel;
    return Padding(
      padding: LocusMessageCardStyle.margin,
      // D107: matte 1px bevel panel for errors; glass is reserved for notices.
      child: BevelFrame(
        tokens: t,
        raised: false,
        padding: LocusMessageCardStyle.padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              error.message,
              style: TextStyle(
                fontFamily: 'sans-serif',
                fontSize: LocusChromeMetrics.helperSize,
                height: LocusChromeMetrics.helperHeight,
                color: t.onChrome,
              ),
            ),
            if (label != null && onAction != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: onAction,
                  child: Text(
                    label,
                    style: const TextStyle(
                      fontFamily: 'sans-serif',
                      fontSize: LocusChromeMetrics.controlTitleSize,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            if (onDismiss != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: onDismiss,
                  child: const Text(
                    'Dismiss error',
                    style: TextStyle(
                      fontFamily: 'sans-serif',
                      fontSize: LocusChromeMetrics.controlTitleSize,
                      fontWeight: FontWeight.w600,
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

/// DC-5: frosted-glass notice card with an optional confirmation button.
class LocusNoticeCard extends StatelessWidget {
  const LocusNoticeCard({
    super.key,
    required this.notice,
    this.onConfirm,
    this.onDismiss,
  });

  final LocusNotice notice;
  final VoidCallback? onConfirm;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final t = _tokensOf(context);
    final card = Padding(
      padding: LocusMessageCardStyle.margin,
      child: BevelFrame(
        tokens: t,
        raised: false,
        background: t.chrome.withValues(alpha: 0.9),
        padding: LocusMessageCardStyle.padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              notice.message,
              style: TextStyle(
                fontFamily: 'sans-serif',
                fontSize: LocusChromeMetrics.helperSize,
                height: LocusChromeMetrics.helperHeight,
                color: t.onChrome,
              ),
            ),
            if (onConfirm != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: onConfirm,
                  child: const Text(
                    'Confirm re-pick match',
                    style: TextStyle(
                      fontFamily: 'sans-serif',
                      fontSize: LocusChromeMetrics.controlTitleSize,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            if (onDismiss != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: onDismiss,
                  child: const Text(
                    'Dismiss notice',
                    style: TextStyle(
                      fontFamily: 'sans-serif',
                      fontSize: LocusChromeMetrics.controlTitleSize,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    // D107/D136: gentle glass shine on notices only; static, no animation.
    return ClipRRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                t.bevelLight.withValues(alpha: 0.12),
                t.bevelLight.withValues(alpha: 0),
              ],
            ),
          ),
          child: card,
        ),
      ),
    );
  }
}
