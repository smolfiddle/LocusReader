import 'package:flutter/material.dart';

import 'theme.dart';

/// D125/D139: custom 2-tone glossy skeuomorphic badge with 1px outline around the glyph.
class RetroIcon extends StatelessWidget {
  const RetroIcon(this.icon, {super.key, required this.tokens, this.size = 24});

  final IconData icon;
  final LocusTokens tokens;
  final double size;

  @override
  Widget build(BuildContext context) {
    final glyphSize = size * 0.65;
    return ExcludeSemantics(
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _RetroBadgePainter(tokens: tokens),
          child: Center(
            child: Stack(
              alignment: Alignment.center,
              children: <Widget>[
                Transform.translate(
                  offset: const Offset(0, 0.75),
                  child: Icon(
                    icon,
                    size: glyphSize,
                    color: tokens.bevelDark.withValues(alpha: 0.6),
                  ),
                ),
                Icon(icon, size: glyphSize, color: tokens.accentOnSurface),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RetroBadgePainter extends CustomPainter {
  const _RetroBadgePainter({required this.tokens});

  final LocusTokens tokens;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final radius = const Radius.circular(2);
    final outer = RRect.fromRectAndRadius(rect, radius);
    canvas.drawRRect(
      outer,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            tokens.bevelLight.withValues(alpha: 0.28),
            tokens.chrome,
            tokens.bevelDark.withValues(alpha: 0.18),
          ],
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
        ..color = tokens.outline,
    );
  }

  @override
  bool shouldRepaint(_RetroBadgePainter oldDelegate) =>
      oldDelegate.tokens != tokens;
}
