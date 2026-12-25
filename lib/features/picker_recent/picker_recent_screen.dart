import 'dart:async';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/contracts.dart';
import '../../core/errors.dart';
import '../first_run/first_run_banner.dart';
import 'locus_message_cards.dart';

/// D8/D36/D41: launcher surface with file pick, granted image folder, and recents.
class PickerRecentScreen extends StatefulWidget {
  const PickerRecentScreen({super.key});

  @override
  State<PickerRecentScreen> createState() => _PickerRecentScreenState();
}

class _PickerRecentScreenState extends State<PickerRecentScreen> {
  final Set<String> _staleUuids = <String>{};
  bool _picking = false;

  bool _looksStale(BookRecord book) =>
      book.lastUri.trim().isEmpty || !book.lastUri.startsWith('content://');

  bool _isStaleError(LocusUiError error) =>
      error.code == 'source_unavailable' ||
      error.message.toLowerCase().contains('source unavailable') ||
      error.message.toLowerCase().contains('grant');

  Future<void> _pickFile() async {
    setState(() => _picking = true);
    try {
      await LocusScope.of(context).pickFileAndOpen();
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _openImageFolder() async {
    setState(() => _picking = true);
    try {
      await LocusScope.of(context).openImageFolder();
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _openRecent(BookRecord book) async {
    final controller = LocusScope.of(context);
    if (_looksStale(book) || _staleUuids.contains(book.sessionUuid)) {
      await _repick(book.sessionUuid);
      return;
    }
    await controller.openUri(book.lastUri, treeGrant: book.folderGrant);
    if (mounted &&
        controller.error != null &&
        _isStaleError(controller.error!)) {
      setState(() => _staleUuids.add(book.sessionUuid));
    }
  }

  Future<void> _repick(String sessionUuid) =>
      LocusScope.of(context).repickSession(sessionUuid);

  void _handleErrorAction(LocusErrorAction action, LocusController controller) {
    switch (action) {
      case LocusErrorAction.repick:
        // D83/D90/AC-91: only a recorded stale session UUID may be re-picked;
        // never fall back to recents.first and link an unrelated book.
        final staleUuid = controller.recents
            .map((book) => book.sessionUuid)
            .firstWhere(_staleUuids.contains, orElse: () => '');
        if (staleUuid.isNotEmpty) {
          unawaited(_repick(staleUuid));
        } else {
          unawaited(_pickFile());
        }
      case LocusErrorAction.pickFile:
        unawaited(_pickFile());
      case LocusErrorAction.reload:
        unawaited(controller.confirmReload());
      case LocusErrorAction.closeBook:
        unawaited(controller.closeReader());
      case LocusErrorAction.none:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = LocusScope.of(context);
    final text = Theme.of(context).textTheme;
    final recents = controller.recents;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Locus Reader'),
        actions: <Widget>[
          SizedBox(
            width: 48,
            height: 48,
            child: Semantics(
              button: true,
              label: 'Settings',
              onTap: controller.openSettings,
              child: ExcludeSemantics(
                child: IconButton(
                  icon: const Icon(Icons.settings_outlined),
                  onPressed: controller.openSettings,
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: controller.refresh,
          child: ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: <Widget>[
              if (controller.busy || _picking)
                const Padding(
                  padding: EdgeInsets.fromLTRB(24, 8, 24, 0),
                  child: LinearProgressIndicator(
                    semanticsLabel: 'Opening book',
                  ),
                ),
              if (controller.loaded && !controller.bannerDismissed)
                FirstRunBanner(
                  guidance: controller.firstRunGuidance,
                  onDismiss: controller.dismissBanner,
                ),
              if (controller.error != null)
                LocusErrorCard(
                  error: controller.error!,
                  onAction: () =>
                      _handleErrorAction(controller.error!.action, controller),
                ),
              if (controller.notice != null && !controller.notice!.isEmpty)
                LocusNoticeCard(
                  notice: controller.notice!,
                  onConfirm: controller.hasPendingRepick
                      ? () => unawaited(controller.confirmPendingRepick())
                      : null,
                ),
              const SizedBox(height: 20),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text('Open a book', style: text.titleLarge),
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Semantics(
                  button: true,
                  label: 'Pick a file from your device',
                  onTap: _picking || controller.busy ? null : _pickFile,
                  child: FilledButton.icon(
                    onPressed: _picking || controller.busy ? null : _pickFile,
                    icon: const Icon(Icons.folder_open_outlined),
                    label: const Text('Pick a file'),
                  ),
                ),
              ),
              // D64/AC-60: only show folder entry when a tree grant exists.
              if (controller.hasTreeGrant) ...<Widget>[
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Semantics(
                    button: true,
                    label: 'Open image folder from granted storage',
                    onTap: _picking || controller.busy
                        ? null
                        : _openImageFolder,
                    child: OutlinedButton.icon(
                      onPressed: _picking || controller.busy
                          ? null
                          : _openImageFolder,
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('Open image folder'),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 28),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text('Recently read', style: text.titleLarge),
              ),
              const SizedBox(height: 8),
              if (!controller.loaded)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                ),
              if (controller.loaded && recents.isEmpty) const _EmptyState(),
              for (final book in recents)
                _RecentRow(
                  book: book,
                  stale:
                      _looksStale(book) ||
                      _staleUuids.contains(book.sessionUuid),
                  onOpen: () => unawaited(_openRecent(book)),
                  onRepick: () => unawaited(_repick(book.sessionUuid)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// D30/D65/D66: metadata only — title, format, progress; never a file path.
class _RecentRow extends StatelessWidget {
  const _RecentRow({
    required this.book,
    required this.stale,
    required this.onOpen,
    required this.onRepick,
  });

  final BookRecord book;
  final bool stale;
  final VoidCallback onOpen;
  final VoidCallback onRepick;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final percent = (book.progress.clamp(0.0, 1.0) * 100).round();
    final format = book.format.toUpperCase();
    final semanticLabel = stale
        ? 'Re-pick file for ${book.title}, $format, $percent percent read'
        : 'Open ${book.title}, $format, $percent percent read';

    return Semantics(
      container: true,
      explicitChildNodes: true,
      button: true,
      label: semanticLabel,
      onTap: stale ? onRepick : onOpen,
      child: InkWell(
        onTap: stale ? onRepick : onOpen,
        child: Container(
          constraints: const BoxConstraints(minHeight: 88),
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      book.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleMedium,
                    ),
                  ),
                  if (stale || book.id == null)
                    TextButton(
                      onPressed: onRepick,
                      child: const Text('Re-pick file'),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                [
                  format,
                  '$percent% read',
                ].where((part) => part.isNotEmpty).join(' · '),
                style: text.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              LinearProgressIndicator(
                value: book.progress.clamp(0.0, 1.0),
                semanticsLabel: 'Reading progress for ${book.title}',
                semanticsValue: '$percent',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// D36/D62/AC-112: file-manager hint with no library chrome.
class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(Icons.menu_book_outlined, size: 40, color: scheme.primary),
          const SizedBox(height: 16),
          Text('Nothing open yet', style: text.titleMedium),
          const SizedBox(height: 8),
          Text(
            'Find a book or comic with your device file manager, then choose "Pick a file" above or share the document with Locus Reader. Files open in place; no copies are kept.',
            style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
