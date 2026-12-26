import 'package:flutter/material.dart';

import '../../core/chrome.dart';
import '../../core/theme.dart';

/// D42/D108/D121/D135/D139: 48dp 1px bevel rectangular icon button with
/// pressed-bevel inversion, a quiet 150ms fade, and one TalkBack button node.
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
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final LocusTokens tokens;
  final Color? background;
  final double iconSize;
  final Widget Function(LocusTokens tokens)? iconBuilder;

  @override
  State<ReaderBevelButton> createState() => _ReaderBevelButtonState();
}

class _ReaderBevelButtonState extends State<ReaderBevelButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final fill = widget.background ?? widget.tokens.chrome;
    final enabled = widget.onPressed != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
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
                tokens: widget.tokens,
                // D121/D135: pressed-bevel inversion, quiet fade only, no spring.
                raised: !_pressed,
                background: _pressed ? widget.tokens.progressTrack : fill,
                // D125/D139: 2-tone glossy badge built from box decorations;
                // BevelFrame supplies the single 1px outline around the button.
                child: Opacity(
                  opacity: enabled ? 1 : 0.5,
                  child: Center(
                    child: widget.iconBuilder != null
                        ? widget.iconBuilder!(widget.tokens)
                        : DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: <Color>[
                                  widget.tokens.bevelLight.withValues(
                                    alpha: 0.28,
                                  ),
                                  widget.tokens.chrome,
                                  widget.tokens.bevelDark.withValues(
                                    alpha: 0.18,
                                  ),
                                ],
                              ),
                            ),
                            child: SizedBox(
                              width: widget.iconSize,
                              height: widget.iconSize,
                              child: Stack(
                                alignment: Alignment.center,
                                children: <Widget>[
                                  Transform.translate(
                                    offset: const Offset(0, 0.75),
                                    child: Icon(
                                      widget.icon,
                                      size: widget.iconSize * 0.65,
                                      color: widget.tokens.bevelDark.withValues(
                                        alpha: 0.6,
                                      ),
                                    ),
                                  ),
                                  Icon(
                                    widget.icon,
                                    size: widget.iconSize * 0.65,
                                    color: widget.tokens.accentOnSurface,
                                  ),
                                ],
                              ),
                            ),
                          ),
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
