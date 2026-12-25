import 'package:flutter/material.dart';

/// D8/D63/D64: one-time, dismissible banner shown until setBannerDismissed.
class FirstRunBanner extends StatelessWidget {
  const FirstRunBanner({super.key, required this.onDismiss});

  final Future<void> Function() onDismiss;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    // D42: explicitChildNodes prevents ListView IndexedSemantics from merging
    // the dismiss action into the whole banner row.
    return Semantics(
      explicitChildNodes: true,
      container: true,
      child: Container(
        margin: const EdgeInsets.fromLTRB(24, 12, 24, 8),
        padding: const EdgeInsets.fromLTRB(20, 16, 8, 16),
        decoration: BoxDecoration(
          color: scheme.primaryContainer,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'A quiet place to read',
                    style: text.titleMedium?.copyWith(
                      color: scheme.onPrimaryContainer,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Open books, comics, and image folders in place. '
                    'No copies are stored, and nothing leaves your device.',
                    style: text.bodyMedium?.copyWith(
                      color: scheme.onPrimaryContainer,
                    ),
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
                    icon: const Icon(Icons.close),
                    onPressed: onDismiss,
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
