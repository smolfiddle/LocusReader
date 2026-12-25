import 'package:flutter/material.dart';

/// D8/D63/§3.4.6: session-dismissible banner shown until the first successful
/// open; guidance names both "Pick a file" and the file-manager VIEW entry.
class FirstRunBanner extends StatelessWidget {
  const FirstRunBanner({
    super.key,
    required this.guidance,
    required this.onDismiss,
  });

  final String guidance;
  final Future<void> Function() onDismiss;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    // D42: explicitChildNodes prevents ListView IndexedSemantics from merging
    // the dismiss action into the whole banner row; onTap is the TalkBack action.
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
                    guidance,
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
                    tooltip: 'Dismiss first-run notice',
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
