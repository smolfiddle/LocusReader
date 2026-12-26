import 'package:flutter/material.dart';

import 'chrome.dart';
import 'theme.dart';

/// D125/D139/D159: custom 2-tone glossy skeuomorphic badge with 1px outline
/// around the glyph; header glyphs use the header-surface-aware accent shade.
class RetroIcon extends StatelessWidget {
  const RetroIcon(
    this.icon, {
    super.key,
    required this.tokens,
    this.size = 24,
    this.disabled = false,
  });

  final IconData icon;
  final LocusTokens tokens;
  final double size;
  final bool disabled;

  @override
  Widget build(BuildContext context) {
    final onHeader = LocusHeaderScope.isInside(context);
    final glyphSize = size * 0.65;
    // VC-08/AC-347: disabled glyph uses an AA-safe token without gloss or shadow.
    if (disabled) {
      return ExcludeSemantics(
        child: SizedBox(
          width: size,
          height: size,
          child: Center(
            child: Icon(
              icon,
              size: glyphSize,
              color: tokens.isDark ? tokens.bevelDark : tokens.separation,
            ),
          ),
        ),
      );
    }
    final shadow = onHeader
        ? tokens.headerStart.withValues(alpha: 0.55)
        : tokens.bevelDark.withValues(alpha: 0.6);
    final glyph = onHeader ? tokens.accentOnHeader : tokens.accentOnSurface;
    return ExcludeSemantics(
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _RetroBadgePainter(tokens: tokens, onHeader: onHeader),
          child: Center(
            child: Stack(
              alignment: Alignment.center,
              children: <Widget>[
                Transform.translate(
                  offset: const Offset(0, 0.75),
                  child: Icon(icon, size: glyphSize, color: shadow),
                ),
                Icon(icon, size: glyphSize, color: glyph),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RetroBadgePainter extends CustomPainter {
  const _RetroBadgePainter({required this.tokens, required this.onHeader});

  final LocusTokens tokens;
  final bool onHeader;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final radius = const Radius.circular(2);
    final outer = RRect.fromRectAndRadius(rect, radius);
    final fill = onHeader
        ? <Color>[
            tokens.onHeader.withValues(alpha: 0.14),
            tokens.headerEnd,
            tokens.onHeader.withValues(alpha: 0.06),
          ]
        : <Color>[
            tokens.bevelLight.withValues(alpha: 0.28),
            tokens.chrome,
            tokens.bevelDark.withValues(alpha: 0.18),
          ];
    canvas.drawRRect(
      outer,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: fill,
        ).createShader(rect),
    );
    canvas.save();
    canvas.clipRRect(outer);
    canvas.drawRect(
      Rect.fromLTWH(1, 1, size.width - 2, size.height * 0.35),
      Paint()..color = tokens.bevelLight.withValues(alpha: 0.18),
    );
    canvas.restore();
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0.5, 0.5, size.width - 1, size.height - 1),
        radius,
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = onHeader ? tokens.headerBorder : tokens.outline,
    );
  }

  @override
  bool shouldRepaint(_RetroBadgePainter oldDelegate) =>
      oldDelegate.tokens != tokens || oldDelegate.onHeader != onHeader;
}
