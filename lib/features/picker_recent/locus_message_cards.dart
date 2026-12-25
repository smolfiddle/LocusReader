import 'package:flutter/material.dart';

import '../../core/errors.dart';

/// DC-2/DC-5: one card geometry for error and notice messages on Picker and Settings.
abstract final class LocusMessageCardStyle {
  static const EdgeInsets margin = EdgeInsets.fromLTRB(24, 8, 24, 4);
  static const EdgeInsets padding = EdgeInsets.fromLTRB(20, 16, 20, 8);
  static const double radius = 12;
}

/// DC-10/UX-13: error card carries the recovery TextButton's own TalkBack label.
class LocusErrorCard extends StatelessWidget {
  const LocusErrorCard({
    super.key,
    required this.error,
    required this.onAction,
  });

  final LocusUiError error;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final label = error.buttonLabel;
    return Container(
      margin: LocusMessageCardStyle.margin,
      padding: LocusMessageCardStyle.padding,
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(LocusMessageCardStyle.radius),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            error.message,
            style: text.bodyMedium?.copyWith(color: scheme.onErrorContainer),
          ),
          if (label != null && onAction != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(onPressed: onAction, child: Text(label)),
            ),
        ],
      ),
    );
  }
}

/// DC-5/UX-13: notice card with an optional recovery/confirmation TextButton.
class LocusNoticeCard extends StatelessWidget {
  const LocusNoticeCard({super.key, required this.notice, this.onConfirm});

  final LocusNotice notice;
  final VoidCallback? onConfirm;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Container(
      margin: LocusMessageCardStyle.margin,
      padding: LocusMessageCardStyle.padding,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(LocusMessageCardStyle.radius),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(notice.message, style: text.bodyMedium),
          if (onConfirm != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: onConfirm,
                child: const Text('Confirm re-pick match'),
              ),
            ),
        ],
      ),
    );
  }
}
