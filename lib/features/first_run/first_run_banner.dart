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
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 8),
          child: BevelFrame(
            tokens: t,
            raised: false,
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'A quiet place to read',
                        style: TextStyle(
                          fontFamily: 'serif',
                          fontFamilyFallback: const <String>[
                            'Noto Serif',
                            'Georgia',
                          ],
                          fontWeight: FontWeight.w600,
                          color: t.onChrome,
                        ),
                      ),
                      const SizedBox(height: 8),
                      // D114/AC-137: framed 1px bevel with gentle glass shine.
                      RetroNoticeCard(
                        message: guidance,
                        tokens: t,
                        glass: true,
                      ),
                    ],
                  ),
                ),
                Semantics(
                  explicitChildNodes: true,
                  button: true,
                  label: 'Dismiss first-run notice',
                  onTap: onDismiss,
                  child: ExcludeSemantics(
                    child: SizedBox(
                      width: 48,
                      height: 48,
                      child: IconButton(
                        tooltip: 'Dismiss first-run notice',
                        icon: RetroIcon(Icons.close, tokens: t),
                        onPressed: onDismiss,
                      ),
                    ),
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
