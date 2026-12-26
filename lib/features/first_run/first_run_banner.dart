import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../core/chrome.dart';
import '../../core/icons.dart';
import '../../core/theme.dart';

/// D8/D63/§3.4.6/D114: session-dismissible framed glass notice shown until the
/// first successful open; guidance names both "Pick a file" and "Open with".
class FirstRunBanner extends StatelessWidget {
  const FirstRunBanner({
    super.key,
    required this.guidance,
    required this.onDismiss,
    this.tokens,
  });

  final String guidance;
  final Future<void> Function() onDismiss;
  final LocusTokens? tokens;

  @override
  Widget build(BuildContext context) {
    // D100: dark/ice is the launch fallback when no controller tokens are passed.
    final t = tokens ?? resolveLocusTokens(ReadingTheme.dark, LocusAccent.ice);
    // D42: explicitChildNodes prevents ListView IndexedSemantics from merging
    // the dismiss action into the whole banner row; onTap is the TalkBack action.
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 150),
      curve: Curves.easeOut,
      builder: (BuildContext context, double value, Widget? child) =>
          Opacity(opacity: value, child: child),
      child: Semantics(
        explicitChildNodes: true,
        container: true,
        child: Padding(
          // D160/D161: 12dp outer margin + 1dp frame + 11dp inner padding
          // aligns the text column with the shared 24dp heading column.
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          child: ClipRRect(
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
                child: BevelFrame(
                  tokens: t,
                  raised: false,
                  padding: const EdgeInsets.all(11),
                  background: t.chrome.withValues(alpha: 0.9),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              'A quiet place to read',
                              style: TextStyle(
                                fontFamily: 'serif',
                                fontFamilyFallback: const <String>[
                                  'Noto Serif',
                                  'Georgia',
                                ],
                                fontWeight: FontWeight.w600,
                                fontSize: LocusChromeMetrics.sectionTitleSize,
                                color: t.onChrome,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          // D42/AC-75/AC-76: square 48x48dp single-border close
                          // control; the row grows with text scale, no overflow.
                          SizedBox(
                            width: 48,
                            height: 48,
                            child: Semantics(
                              explicitChildNodes: true,
                              button: true,
                              label: 'Dismiss first-run notice',
                              onTap: onDismiss,
                              child: ExcludeSemantics(
                                child: GestureDetector(
                                  onTap: onDismiss,
                                  behavior: HitTestBehavior.opaque,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      border: Border.all(
                                        color: t.outline,
                                        width: 1,
                                      ),
                                    ),
                                    child: Center(
                                      child: RetroIcon(
                                        Icons.close,
                                        tokens: t,
                                        size: 24,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Divider(color: t.outline, height: 1, thickness: 1),
                      const SizedBox(height: 12),
                      Text(
                        guidance,
                        style: TextStyle(
                          fontFamily: 'sans-serif',
                          fontSize: LocusChromeMetrics.helperSize,
                          height: LocusChromeMetrics.helperHeight,
                          color: t.onChrome,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
