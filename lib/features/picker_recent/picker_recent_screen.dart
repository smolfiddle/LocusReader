import 'dart:async';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/chrome.dart';
import '../../core/contracts.dart';
import '../../core/errors.dart';
import '../../core/icons.dart';
import '../../core/message_cards.dart';
import '../../core/theme.dart';
import '../first_run/first_run_banner.dart';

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

  /// D34/D37/D79/D85: active session id, matching the controller's own identity.
  String? _activeSessionUuid(LocusController controller) {
    final id = controller.openResult?.sessionId;
    return id == null || id.isEmpty ? null : id;
  }

  bool _canRunErrorAction(
    LocusErrorAction action,
    LocusController controller,
  ) =>
      !(_picking || controller.busy) &&
      (action != LocusErrorAction.reload ||
          _activeSessionUuid(controller) != null);

  void _handleErrorAction(LocusErrorAction action, LocusController controller) {
    if (!_canRunErrorAction(action, controller)) return;
    switch (action) {
      case LocusErrorAction.repick:
        // D34/D83/D88/D90/AC-91: resolve the failed URI (or active session)
        // first, then recorded stale UUIDs; never link an unrelated recent row.
        final matched = controller.matchedRepickSessionUuid(
          uri: controller.errorUri,
        );
        final staleUuid =
            matched != null &&
                (_staleUuids.contains(matched) ||
                    _activeSessionUuid(controller) == matched)
            ? matched
            : controller.recents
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
        if (_activeSessionUuid(controller) != null) {
          unawaited(controller.confirmReload());
        }
      case LocusErrorAction.closeBook:
        unawaited(controller.closeReader());
      case LocusErrorAction.none:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = LocusScope.of(context);
    final tokens = resolveLocusTokens(
      controller.readingTheme,
      controller.accent,
    );
    final recents = controller.recents;
    final disabled = _picking || controller.busy;

    // D106/D109/D132: flat bevel-framed backdrop with 2px raised outer chrome.
    return BevelFrame(
      tokens: tokens,
      thick: true,
      raised: true,
      background: tokens.chrome,
      child: Scaffold(
        appBar: PreferredSize(
          // D113/D150/AC-175: PinstripeHeader adds the top safe inset inside
          // its 64dp bar, so declare the full height to avoid under-reporting.
          preferredSize: Size.fromHeight(
            LocusChromeMetrics.appBarHeight + MediaQuery.paddingOf(context).top,
          ),
          child: PinstripeHeader(
            tokens: tokens,
            height: LocusChromeMetrics.appBarHeight,
            child: SizedBox(
              width: double.infinity,
              child: Row(
                children: <Widget>[
                  const Expanded(child: Text('Locus Reader')),
                  Semantics(
                    button: true,
                    label: 'Settings',
                    onTap: controller.openSettings,
                    child: ExcludeSemantics(
                      child: SizedBox(
                        width: 48,
                        height: 48,
                        child: IconButton(
                          icon: RetroIcon(
                            Icons.settings_outlined,
                            tokens: tokens,
                          ),
                          onPressed: controller.openSettings,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        // D106/D109: no second bevel frame inside the outer chrome backdrop.
        body: SafeArea(
          child: RefreshIndicator(
            onRefresh: controller.refresh,
            child: ListView(
              padding: const EdgeInsets.only(bottom: 32),
              children: <Widget>[
                // DC-5: keep the labeled busy indicator while a pick is in flight.
                if (controller.busy || _picking)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
                    child: BevelFrame(
                      tokens: tokens,
                      raised: false,
                      padding: const EdgeInsets.all(2),
                      background: tokens.progressTrack,
                      child: LinearProgressIndicator(
                        color: tokens.accentOnSurface,
                        backgroundColor: tokens.progressTrack,
                        semanticsLabel: 'Opening book',
                      ),
                    ),
                  ),
                if (controller.loaded && !controller.bannerDismissed)
                  FirstRunBanner(
                    guidance: controller.firstRunGuidance,
                    onDismiss: controller.dismissBanner,
                    tokens: tokens,
                  ),
                if (controller.error != null)
                  LocusErrorCard(
                    error: controller.error!,
                    // D37/D79/D85: never expose a Reload action without an
                    // active reader session to reload.
                    onAction:
                        _canRunErrorAction(controller.error!.action, controller)
                        ? () => _handleErrorAction(
                            controller.error!.action,
                            controller,
                          )
                        : null,
                    onDismiss: !disabled ? controller.dismissError : null,
                  ),
                if (controller.notice != null && !controller.notice!.isEmpty)
                  LocusNoticeCard(
                    notice: controller.notice!,
                    onConfirm: !disabled && controller.hasPendingRepick
                        ? controller.confirmPendingRepick
                        : null,
                    onDismiss: !disabled ? controller.dismissNotice : null,
                  ),
                const SizedBox(height: LocusChromeMetrics.betweenSections),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text(
                    'Open a book',
                    style: TextStyle(
                      fontFamily: 'serif',
                      fontFamilyFallback: const <String>[
                        'Noto Serif',
                        'Georgia',
                      ],
                      fontWeight: FontWeight.w600,
                      fontSize: LocusChromeMetrics.sectionTitleSize,
                      color: tokens.onChrome,
                    ),
                  ),
                ),
                const SizedBox(height: LocusChromeMetrics.headingToContent),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  // D42: one TalkBack node with the full action label; the
                  // visible 1px bevel button keeps its short "Pick a file" text.
                  child: Semantics(
                    button: true,
                    enabled: !disabled,
                    label: 'Pick a file from your device',
                    onTap: disabled ? null : _pickFile,
                    child: ExcludeSemantics(
                      child: BevelButton(
                        label: 'Pick a file',
                        icon: Icons.folder_open_outlined,
                        primary: true,
                        onPressed: disabled ? null : _pickFile,
                        tokens: tokens,
                      ),
                    ),
                  ),
                ),
                // D64/AC-60: only show folder entry when a tree grant exists.
                if (controller.hasTreeGrant) ...<Widget>[
                  const SizedBox(height: LocusChromeMetrics.betweenRows),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Semantics(
                      button: true,
                      enabled: !disabled,
                      label: 'Open image folder from granted storage',
                      onTap: disabled ? null : _openImageFolder,
                      child: ExcludeSemantics(
                        child: BevelButton(
                          label: 'Open image folder',
                          icon: Icons.photo_library_outlined,
                          onPressed: disabled ? null : _openImageFolder,
                          tokens: tokens,
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: LocusChromeMetrics.betweenSections),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text(
                    'Recently read',
                    style: TextStyle(
                      fontFamily: 'serif',
                      fontFamilyFallback: const <String>[
                        'Noto Serif',
                        'Georgia',
                      ],
                      fontWeight: FontWeight.w600,
                      fontSize: LocusChromeMetrics.sectionTitleSize,
                      color: tokens.onChrome,
                    ),
                  ),
                ),
                const SizedBox(height: LocusChromeMetrics.headingToContent),
                if (!controller.loaded)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                // D110/D127: bokeh is confined to the empty state only.
                if (controller.loaded && recents.isEmpty)
                  EmptyStateBokeh(
                    tokens: tokens,
                    child: _EmptyState(tokens: tokens),
                  ),
                for (final book in recents)
                  _RecentRow(
                    book: book,
                    stale:
                        _looksStale(book) ||
                        _staleUuids.contains(book.sessionUuid),
                    disabled: disabled,
                    tokens: tokens,
                    onOpen: disabled
                        ? null
                        : () => unawaited(_openRecent(book)),
                    onRepick: disabled
                        ? null
                        : () => unawaited(_repick(book.sessionUuid)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// D30/D65/D66/D115: metadata only — title, format badge, progress; never a path.
class _RecentRow extends StatelessWidget {
  const _RecentRow({
    required this.book,
    required this.stale,
    required this.disabled,
    required this.tokens,
    required this.onOpen,
    required this.onRepick,
  });

  final BookRecord book;
  final bool stale;
  final bool disabled;
  final LocusTokens tokens;
  final VoidCallback? onOpen;
  final VoidCallback? onRepick;

  @override
  Widget build(BuildContext context) {
    final percent = (book.progress.clamp(0.0, 1.0) * 100).round();
    final format = book.format.toUpperCase();
    // D88/D90/AC-29: an incomplete row owns the "Re-pick file" button; a stale
    // row re-picks through the row itself under an honest action label. One
    // actionable TalkBack node per row, never nested row + button actions.
    final showRepickButton = book.id == null && !stale;
    final semanticLabel = stale
        ? 'Re-pick file for ${book.title}, $format, $percent percent read'
        : 'Open ${book.title}, $format, $percent percent read';

    return Semantics(
      container: true,
      explicitChildNodes: true,
      button: !showRepickButton,
      enabled: showRepickButton ? null : !disabled,
      label: semanticLabel,
      onTap: showRepickButton || disabled
          ? null
          : stale
          ? onRepick
          : onOpen,
      // D121/D136/AC-168: GestureDetector avoids Material's click sound.
      child: GestureDetector(
        onTap: showRepickButton || disabled
            ? null
            : stale
            ? onRepick
            : onOpen,
        child: Padding(
          // D160/D161: 24dp aligned left column and 12dp between framed rows.
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
          // D115/AC-148/AC-176: inset well with 1px bevel separators.
          child: InsetWell(
            tokens: tokens,
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    FormatBadge(format: format, tokens: tokens),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        book.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'serif',
                          fontFamilyFallback: const <String>[
                            'Noto Serif',
                            'Georgia',
                          ],
                          fontWeight: FontWeight.w600,
                          fontSize: 16,
                          color: tokens.onPage,
                        ),
                      ),
                    ),
                    if (showRepickButton)
                      TextButton(
                        onPressed: disabled ? null : onRepick,
                        child: const Text('Re-pick file'),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '$format · $percent% read',
                  style: TextStyle(
                    fontFamily: 'sans-serif',
                    fontSize: LocusChromeMetrics.helperSize,
                    height: LocusChromeMetrics.helperHeight,
                    color: tokens.onPage,
                  ),
                ),
                const SizedBox(height: 8),
                FramedProgress(
                  progress: book.progress.clamp(0.0, 1.0),
                  tokens: tokens,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// D36/D62/AC-112: file-manager hint with no library chrome; bokeh sits behind.
class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.tokens});

  final LocusTokens tokens;

  @override
  Widget build(BuildContext context) {
    // D121/D135: quiet 150 ms fade-in, no spring.
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 150),
      curve: Curves.easeOut,
      builder: (BuildContext context, double value, Widget? child) =>
          Opacity(opacity: value, child: child),
      child: Padding(
        // D160/D161: 12dp top padding after the section heading, 24dp left column.
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            RetroIcon(Icons.menu_book_outlined, tokens: tokens, size: 40),
            // D160/D161: 16dp icon→title, 8dp title→body.
            const SizedBox(height: 16),
            Text(
              'Nothing open yet',
              style: TextStyle(
                fontFamily: 'serif',
                fontFamilyFallback: const <String>['Noto Serif', 'Georgia'],
                fontWeight: FontWeight.w600,
                fontSize: LocusChromeMetrics.sectionTitleSize,
                color: tokens.onChrome,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Find a book or comic with your device file manager, then choose "Pick a file" above or share the document with Locus Reader. Files open in place; no copies are kept.',
              style: TextStyle(
                fontFamily: 'sans-serif',
                fontSize: LocusChromeMetrics.helperSize,
                height: LocusChromeMetrics.helperHeight,
                color: tokens.onChrome,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
