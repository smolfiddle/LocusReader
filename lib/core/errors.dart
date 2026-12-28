import 'package:flutter/foundation.dart';

import 'contracts.dart';

/// DC-10: every error names a recovery action and never blames the user.
enum LocusErrorAction { none, repick, pickFile, reload, closeBook }

@immutable
class LocusUiError {
  const LocusUiError(
    this.message, {
    this.action = LocusErrorAction.none,
    this.actionLabel,
    this.code = 'unknown',
  });

  final String message;
  final LocusErrorAction action;
  final String? actionLabel;
  final String code;

  String? get buttonLabel => switch (action) {
    LocusErrorAction.repick => actionLabel ?? 'Re-pick file',
    LocusErrorAction.pickFile => actionLabel ?? 'Pick a file',
    LocusErrorAction.reload => actionLabel ?? 'Reload',
    LocusErrorAction.closeBook => actionLabel ?? 'Close book',
    LocusErrorAction.none => actionLabel,
  };

  factory LocusUiError.from(Object error) {
    if (error is LocusUiError) return error;
    if (error is LocusBridgeException) {
      return LocusUiError.fromMessage(error.message, code: error.code);
    }
    return LocusUiError.fromMessage(error.toString());
  }

  factory LocusUiError.fromMessage(String raw, {String code = 'unknown'}) {
    final text = raw.toLowerCase();
    if (text.contains('cache cap') || text.contains('beyond cap')) {
      return const LocusUiError(
        'Page beyond cache cap. Return to a buffered page or close this book.',
        action: LocusErrorAction.closeBook,
        code: 'cache_cap',
      );
    }
    if (text.contains('stream interrupted') || text.contains('stall')) {
      return const LocusUiError(
        'Stream interrupted. Pick a file to start reading again.',
        action: LocusErrorAction.pickFile,
        code: 'stream_interrupted',
      );
    }
    if (text.contains('grant') ||
        text.contains('stale') ||
        text.contains('unrecoverable') ||
        text.contains('deleted') ||
        text.contains('unavailable')) {
      return const LocusUiError(
        'Source unavailable. Re-pick file to continue.',
        action: LocusErrorAction.repick,
        code: 'source_unavailable',
      );
    }
    if (text.contains('too large') ||
        text.contains('payload_too_large') ||
        text.contains('display limit')) {
      return const LocusUiError(
        'This page is too large to display. Reduce zoom or reload the book.',
        action: LocusErrorAction.reload,
        code: 'payload_too_large',
      );
    }
    if (text.contains('chapter could not be opened') ||
        text.contains('chapter_append')) {
      return LocusUiError(
        'This chapter could not be opened. Reload to try again.',
        action: LocusErrorAction.reload,
        code: code == 'unknown' ? 'epub_chapter' : code,
      );
    }
    if (text.contains('reload') || text.contains('changed')) {
      return const LocusUiError(
        'This book changed on your device. Reload to continue.',
        action: LocusErrorAction.reload,
        code: 'source_changed',
      );
    }
    if (text.contains('unsupported') ||
        text.contains('disabled') ||
        text.contains('drm') ||
        text.contains('format')) {
      return const LocusUiError(
        'Unsupported format. Pick a supported file or enable its format handler in Settings.',
        action: LocusErrorAction.pickFile,
        code: 'unsupported_format',
      );
    }
    return LocusUiError(
      'Could not read this file. Re-pick file or try another document.',
      action: LocusErrorAction.repick,
      code: code,
    );
  }

  @override
  String toString() => '$runtimeType($code): $message';
}

enum NoticeKind { cacheCap, sourceUnavailable, reload, generic }

/// D35/D40/D79: inline notices that keep the current page readable.
@immutable
class LocusNotice {
  const LocusNotice(this.message, this.kind);

  final String message;
  final NoticeKind kind;

  factory LocusNotice.from(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return const LocusNotice('', NoticeKind.generic);
    }
    final text = raw.toLowerCase();
    if (text.contains('changed') ||
        text.contains('reload') ||
        text.contains('edited')) {
      return const LocusNotice(
        'This book changed on your device. Reload to update your position.',
        NoticeKind.reload,
      );
    }
    if (text.contains('cap') ||
        text.contains('bounded') ||
        text.contains('cache')) {
      return const LocusNotice(
        'Storage limit reached. Pages already buffered stay available.',
        NoticeKind.cacheCap,
      );
    }
    if (text.contains('unavailable') || text.contains('deleted')) {
      return const LocusNotice(
        'Source unavailable. Buffered pages stay readable.',
        NoticeKind.sourceUnavailable,
      );
    }
    return LocusNotice(raw, NoticeKind.generic);
  }

  bool get isEmpty => message.isEmpty;

  String? get actionLabel => kind == NoticeKind.reload ? 'Reload' : null;
}
