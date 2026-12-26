import 'package:flutter/material.dart';

import '../../core/chrome.dart';
import '../../core/theme.dart';

/// D118/D160/D162/VP-09: framed 24dp progress bar matching the 24dp framed
/// percentage badge, vertically centered with a single bevel per element.
class ReaderFramedProgress extends StatelessWidget {
  const ReaderFramedProgress({
    super.key,
    required this.progress,
    required this.tokens,
  });

  final double progress;
  final LocusTokens tokens;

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
            height: 24,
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
          height: 24,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: tokens.chrome,
            border: Border.all(color: tokens.outline, width: 1),
          ),
          child: Text(
            '$percent%',
            style: TextStyle(
              fontFamily: 'sans-serif',
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: tokens.onChrome,
            ),
          ),
        ),
      ],
    );
  }
}
