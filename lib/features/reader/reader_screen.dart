import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app.dart';
import '../../core/contracts.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../picker_recent/locus_message_cards.dart';
import 'reader_sheets.dart';

/// D24/D41/D47/D68: page view with edge taps, swipes, and sheet-based tools.
class ReaderScreen extends StatefulWidget {
  const ReaderScreen({super.key, required this.openResult, required this.uri});

  final OpenResult openResult;
  final String uri;

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

/// UX-08/AC-105: optional persisted-bookmark read capabilities.
/// LocusController and LocusBridge are harness-owned; seeding activates once
/// one of these exposes isBookmarked(sessionId, locator).
abstract interface class BookmarkQueryController {
  bool isBookmarked(String sessionId, String locator);
}

abstract interface class AsyncBookmarkQueryController {
  Future<bool> isBookmarked(String sessionId, String locator);
}

abstract interface class BookmarkQueryBridge {
  Future<bool> isBookmarked(String sessionId, String locator);
}

class _ReaderScreenState extends State<ReaderScreen> {
  late int _pageIndex;
  PageResult? _page;
  Uint8List? _imageBytes;
  bool _toolbarVisible = true;
  bool _loading = false;
  bool _bookmarked = false;
  bool _useNativeEpubView = true;
  LocusUiError? _error;
  LocusNotice? _notice;
  int _epoch = 0;
  LocusController? _boundController;
  bool _reloadDialogShown = false;
  MethodChannel? _epubViewChannel;

  LocusController get _controller => _boundController ?? LocusScope.of(context);
  String get _sessionId => widget.openResult.sessionId;
  bool get _isEpub => widget.openResult.format.toLowerCase() == 'epub';

  int _progressIndex(OpenResult open) {
    final count = open.pageCount;
    if (count <= 0) return 0;
    return (open.progress * (count - 1)).round().clamp(0, count - 1);
  }

  /// D20/D71: OPEN's mapped pageIndex wins, then pageForLocator, then progress.
  Future<int> _resolveInitialIndex(OpenResult open) async {
    final mapped = open.pageIndex;
    if (mapped != null &&
        mapped >= 0 &&
        (open.pageCount <= 0 || mapped < open.pageCount)) {
      return mapped;
    }
    if (open.locator.isNotEmpty) {
      try {
        final index = await _controller.bridge.pageForLocator(
          open.sessionId,
          open.locator,
        );
        if (index >= 0 && (open.pageCount <= 0 || index < open.pageCount)) {
          return index;
        }
      } on Object catch (error) {
        _controller.log.failure(error, context: 'pageForLocator');
      }
    }
    return _progressIndex(open);
  }

  @override
  void initState() {
    super.initState();
    _pageIndex = _progressIndex(widget.openResult);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_boundController != null) return;
    final controller = LocusScope.of(context);
    _boundController = controller;
    _epoch = controller.reloadEpoch;
    _notice = controller.notice;
    controller.addListener(_onControllerChanged);
    unawaited(_loadInitialPage(widget.openResult));
  }

  Future<void> _loadInitialPage(OpenResult open) async {
    final index = await _resolveInitialIndex(open);
    if (!mounted) return;
    _pageIndex = index;
    await _loadPage(index);
  }

  @override
  void dispose() {
    _epubViewChannel = null;
    _boundController?.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    if (!mounted) return;
    if (_epoch != _controller.reloadEpoch) {
      _epoch = _controller.reloadEpoch;
      final open = _controller.openResult;
      if (open != null) {
        _page = null;
        _imageBytes = null;
        _bookmarked = false;
        unawaited(_loadInitialPage(open));
      }
    }
    // D79: an onExternalEdit push changes controller.notice without a reload epoch.
    final controllerNotice = _controller.notice;
    if (controllerNotice != null &&
        !controllerNotice.isEmpty &&
        (controllerNotice.message != _notice?.message ||
            controllerNotice.kind != _notice?.kind)) {
      setState(() => _notice = controllerNotice);
    }
    // D37/D85/AC-42: reload requires explicit user confirmation.
    if (_controller.reloadPending && !_reloadDialogShown) {
      _reloadDialogShown = true;
      showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Reload this book?'),
          content: const Text(
            'The source file changed on your device. Reloading updates '
            'your position, bookmarks, and notes.',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
                _controller.cancelReload();
              },
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
                unawaited(_controller.confirmReload());
              },
              child: const Text('Reload now'),
            ),
          ],
        ),
      ).whenComplete(() => _reloadDialogShown = false);
    }
  }

  /// D12/D35/D77/D84: keep the current page rendered while buffering or after a cap abort.
  Future<void> _loadPage(int index) async {
    if (_loading || !mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await _controller.bridge.getPage(_sessionId, index);
      if (!mounted) return;
      Uint8List? bytes;
      LocusUiError? decodeFailure;
      if (page.kind == 'image') {
        try {
          bytes = base64Decode(page.data);
        } on FormatException {
          decodeFailure = const LocusUiError(
            'Page image could not be decoded. Reload source to try again.',
            action: LocusErrorAction.reload,
            code: 'image_decode',
          );
        }
      }
      final notice = LocusNotice.from(page.notice);
      // D77/D84/D22: a notice-only beyond-cap abort must not replace the displayed
      // page or persist the aborted index's progress.
      final aborted =
          page.data.isEmpty &&
          (page.notice != null && page.notice!.trim().isNotEmpty);
      setState(() {
        if (!aborted) {
          _page = page;
          _pageIndex = index;
          _imageBytes = bytes;
          _error = decodeFailure;
        }
        _notice = notice.isEmpty ? _controller.notice : notice;
        _loading = false;
      });
      if (!aborted) {
        unawaited(
          _controller.bridge
              .updateProgress(_sessionId, page.progress, page.locator)
              .catchError((Object error) {
                _controller.log.failure(error, context: 'updateProgress');
              }),
        );
        unawaited(_seedBookmarked());
        unawaited(_pushEpubHtml());
      }
    } on Object catch (error) {
      if (!mounted) return;
      _controller.log.failure(error, context: 'getPage');
      setState(() {
        _loading = false;
        _error = LocusUiError.from(error);
      });
    }
  }

  /// UX-08/AC-105: seed the toolbar bookmark state from persisted bookmarks.
  Future<void> _seedBookmarked() async {
    final locator = _page?.locator ?? widget.openResult.locator;
    if (locator.isEmpty) return;
    final controller = _controller;
    final bridge = controller.bridge;
    final bool? saved;
    if (controller is BookmarkQueryController) {
      saved = (controller as BookmarkQueryController).isBookmarked(
        _sessionId,
        locator,
      );
    } else if (controller is AsyncBookmarkQueryController) {
      saved = await (controller as AsyncBookmarkQueryController).isBookmarked(
        _sessionId,
        locator,
      );
    } else if (bridge is BookmarkQueryBridge) {
      saved = await (bridge as BookmarkQueryBridge).isBookmarked(
        _sessionId,
        locator,
      );
    } else {
      saved = await _seedBookmarkedFromMetadata(locator);
    }
    if (saved != null && mounted) {
      setState(() => _bookmarked = saved == true);
    }
  }

  /// UX-08/AC-105: metadata-only fallback until LocusBridge/Controller exposes
  /// isBookmarked(sessionId, locator); exportMetadata carries bookmarks (D29).
  Future<bool?> _seedBookmarkedFromMetadata(String locator) async {
    try {
      final decoded = jsonDecode(await _controller.bridge.exportMetadata());
      if (decoded is! Map<String, dynamic>) return null;
      final books = decoded['books'];
      if (books is! List<dynamic>) return null;
      for (final entry in books) {
        if (entry is! Map<String, dynamic>) continue;
        final sameSession = entry['sessionUuid'] == _sessionId;
        final sameUri = widget.uri.isNotEmpty && entry['lastUri'] == widget.uri;
        if (!sameSession && !sameUri) continue;
        final marks = entry['bookmarks'];
        if (marks is! List<dynamic>) continue;
        return marks.any(
          (mark) => mark is Map<String, dynamic> && mark['locator'] == locator,
        );
      }
      return false;
    } on Object catch (error) {
      _controller.log.failure(error, context: 'exportMetadata.bookmarks');
      return null;
    }
  }

  /// D18/AC-17: feed the active spine XHTML to the native WebView's virtual
  /// asset loader channel once the platform view has an id.
  void _onEpubViewCreated(int id) {
    _epubViewChannel = MethodChannel('locus/epubView/$id');
    unawaited(_pushEpubHtml());
  }

  Future<void> _pushEpubHtml() async {
    final channel = _epubViewChannel;
    final data = _page?.data;
    if (channel == null || data == null || data.isEmpty) return;
    final html = data
        .replaceFirst(RegExp(r'^\s*<\?xml[^>]*\?>'), '')
        .trimLeft();
    try {
      await channel.invokeMethod<void>('loadHtml', <String, dynamic>{
        'html': html,
      });
    } on Object catch (error) {
      _controller.log.failure(error, context: 'epubView.loadHtml');
      if (mounted) setState(() => _error = LocusUiError.from(error));
    }
  }

  void _toggleToolbar() {
    setState(() => _toolbarVisible = !_toolbarVisible);
  }

  /// D24: edge taps and horizontal swipes turn pages; center tap toggles tools.
  void _handleTapUp(Offset localPosition, double width) {
    if (width <= 0) {
      _toggleToolbar();
      return;
    }
    final fraction = localPosition.dx / width;
    if (fraction < 0.28) {
      _turnPage(-1);
    } else if (fraction > 0.72) {
      _turnPage(1);
    } else {
      _toggleToolbar();
    }
  }

  void _turnPage(int delta) {
    if (_loading) return;
    final target = _pageIndex + delta;
    if (target < 0) return;
    final count = widget.openResult.pageCount;
    if (count > 0 && target >= count) return;
    unawaited(_loadPage(target));
  }

  void _handleErrorAction(LocusErrorAction action) {
    switch (action) {
      case LocusErrorAction.reload:
        unawaited(_controller.reloadReader());
      case LocusErrorAction.repick || LocusErrorAction.pickFile:
        unawaited(_controller.pickFileAndOpen());
      case LocusErrorAction.closeBook:
        unawaited(_controller.closeReader());
      case LocusErrorAction.none:
        unawaited(_loadPage(_pageIndex));
    }
  }

  Future<void> _toggleBookmark() async {
    final locator = _page?.locator ?? widget.openResult.locator;
    try {
      final saved = await _controller.bridge.toggleBookmark(
        _sessionId,
        locator,
      );
      if (!mounted) return;
      setState(() => _bookmarked = saved);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(saved ? 'Bookmark saved' : 'Bookmark removed')),
      );
    } on Object catch (error) {
      _controller.log.failure(error, context: 'toggleBookmark');
      if (mounted) {
        setState(() => _error = LocusUiError.from(error));
      }
    }
  }

  Future<void> _openToc() async {
    try {
      final entries = await _controller.bridge.getToc(_sessionId);
      if (!mounted) return;
      await showTocSheet(context, entries, _jumpToLocator);
    } on Object catch (error) {
      _controller.log.failure(error, context: 'getToc');
      if (mounted) setState(() => _error = LocusUiError.from(error));
    }
  }

  /// D20/D71: page indices, CFIs and character offsets all resolve through the bridge.
  Future<void> _jumpToLocator(TocEntry entry) async {
    try {
      final index = await _controller.bridge.pageForLocator(
        _sessionId,
        entry.locator,
      );
      if (!mounted) return;
      final count = widget.openResult.pageCount;
      if (index < 0 || (count > 0 && index >= count)) {
        setState(
          () => _notice = const LocusNotice(
            'This chapter position cannot be jumped to yet.',
            NoticeKind.generic,
          ),
        );
        return;
      }
      await _loadPage(index);
    } on Object catch (error) {
      _controller.log.failure(error, context: 'pageForLocator');
      if (!mounted) return;
      setState(
        () => _notice = const LocusNotice(
          'This chapter position cannot be jumped to yet.',
          NoticeKind.generic,
        ),
      );
    }
  }

  Future<void> _openAnnotations() async {
    await showAnnotationSheet(
      context,
      loadAnnotations: () => _controller.bridge.getAnnotations(_sessionId),
      onSave: (String highlight, String note) async {
        final locator = _page?.locator ?? widget.openResult.locator;
        await _controller.bridge.addAnnotation(
          _sessionId,
          locator,
          highlight,
          note: note,
        );
      },
    );
  }

  Future<void> _openThemeSheet() => showReadingThemeSheet(
    context,
    _controller.readingTheme,
    (ReadingTheme mode) => unawaited(_controller.setReadingTheme(mode)),
  );

  Future<void> _openReaderSettingsSheet() => showReaderSettingsSheet(
    context,
    progress: _page?.progress ?? widget.openResult.progress,
    isEpub: _isEpub,
    nativeEpubView: _useNativeEpubView,
    onNativeEpubViewChange: (bool value) => setState(() {
      _useNativeEpubView = value;
      if (!value) _epubViewChannel = null;
    }),
    onReload: () => unawaited(_controller.reloadReader()),
  );

  /// D18/DC-2/DC-3/AC-17: EPUB uses the native WebView whenever enabled, even
  /// though getPage returns a non-empty XHTML payload for the current spine item.
  bool get _embedEpubView =>
      Platform.isAndroid && _useNativeEpubView && _isEpub;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final media = MediaQuery.of(context);
    // V-05: reserve toolbar height (scaled for dynamic type) and bottom
    // viewPadding so content clears system bars without reading size in build.
    final scale = media.textScaler.scale(1.0);
    final topPadding = _toolbarVisible
        ? media.padding.top + 112.0 * scale
        : media.padding.top + 16.0;
    final pagePadding = EdgeInsets.fromLTRB(
      0,
      topPadding,
      0,
      24 + media.viewPadding.bottom,
    );
    final progress = (_page?.progress ?? widget.openResult.progress).clamp(
      0.0,
      1.0,
    );

    return PopScope<void>(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (!didPop) unawaited(_controller.closeReader());
      },
      child: Scaffold(
        body: Stack(
          children: <Widget>[
            Positioned.fill(
              child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (TapUpDetails details) => _handleTapUp(
                      details.localPosition,
                      constraints.maxWidth,
                    ),
                    // D24/AC-68: any deliberate horizontal swipe turns pages.
                    onHorizontalDragEnd: (DragEndDetails details) {
                      final velocity = details.primaryVelocity;
                      if (velocity == null || velocity == 0) return;
                      _turnPage(velocity < 0 ? 1 : -1);
                    },
                    child: Padding(
                      padding: pagePadding,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          if (_notice != null && !_notice!.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 24,
                              ),
                              child: _NoticeBanner(
                                notice: _notice!,
                                onReload: () =>
                                    unawaited(_controller.reloadReader()),
                              ),
                            ),
                          if (_error != null) ...<Widget>[
                            const SizedBox(height: 8),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 24,
                              ),
                              child: LocusErrorCard(
                                error: _error!,
                                onAction: () =>
                                    _handleErrorAction(_error!.action),
                              ),
                            ),
                          ],
                          const SizedBox(height: 8),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 24,
                              ),
                              child: _buildPage(),
                            ),
                          ),
                          if (_loading)
                            const LinearProgressIndicator(
                              semanticsLabel: 'Loading page',
                              value: null,
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            if (_toolbarVisible)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: Container(
                  color: scheme.surface,
                  child: SafeArea(
                    bottom: false,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            _ReaderAction(
                              icon: Icons.arrow_back,
                              label: 'Close book',
                              onPressed: () =>
                                  unawaited(_controller.closeReader()),
                            ),
                            Expanded(
                              child: Text(
                                widget.openResult.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                            _ReaderAction(
                              icon: Icons.palette_outlined,
                              label: 'Reading theme',
                              onPressed: () => unawaited(_openThemeSheet()),
                            ),
                            _ReaderAction(
                              icon: Icons.tune,
                              label: 'Reader settings',
                              onPressed: () =>
                                  unawaited(_openReaderSettingsSheet()),
                            ),
                          ],
                        ),
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                ),
                                child: LinearProgressIndicator(
                                  value: progress,
                                  semanticsLabel: 'Reading progress',
                                  semanticsValue: '${(progress * 100).round()}',
                                ),
                              ),
                            ),
                            Text(
                              '${(progress * 100).round()}%',
                              style: Theme.of(context).textTheme.labelMedium,
                            ),
                            _ReaderAction(
                              icon: Icons.list_alt,
                              label: 'Table of contents',
                              onPressed: () => unawaited(_openToc()),
                            ),
                            _ReaderAction(
                              icon: _bookmarked
                                  ? Icons.bookmark
                                  : Icons.bookmark_border,
                              label: _bookmarked
                                  ? 'Remove bookmark'
                                  : 'Add bookmark',
                              onPressed: () => unawaited(_toggleBookmark()),
                            ),
                            _ReaderAction(
                              icon: Icons.edit_note,
                              label: 'Highlight and note',
                              onPressed: () => unawaited(_openAnnotations()),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildPage() {
    if (_embedEpubView) {
      // D18/D41: EPUB WebView hosted natively over SeekableSource.
      return AndroidView(
        viewType: LocusMethods.epubViewType,
        onPlatformViewCreated: _onEpubViewCreated,
        creationParams: <String, dynamic>{
          LocusMethods.argSessionId: _sessionId,
          LocusMethods.argUri: widget.uri,
        },
        creationParamsCodec: const StandardMessageCodec(),
      );
    }
    final page = _page;
    if (page == null) {
      return Center(
        child: Text(
          _loading ? 'Loading page…' : 'No page available yet.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      );
    }
    final text = Theme.of(context).textTheme;
    if (_imageBytes != null) {
      return Semantics(
        label: 'Page ${_pageIndex + 1} image',
        child: Image.memory(
          _imageBytes!,
          fit: BoxFit.contain,
          semanticLabel: 'Page ${_pageIndex + 1}',
        ),
      );
    }
    return SingleChildScrollView(
      child: Semantics(
        label: 'Page ${_pageIndex + 1} text',
        child: SelectableText(
          page.data,
          style: text.bodyLarge?.copyWith(height: 1.6),
        ),
      ),
    );
  }
}

class _ReaderAction extends StatelessWidget {
  const _ReaderAction({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    // D42/AC-75: a single labeled button node with a TalkBack tap action;
    // ExcludeSemantics avoids duplicate unnamed IconButton nodes.
    return Semantics(
      button: true,
      label: label,
      onTap: onPressed,
      child: ExcludeSemantics(
        child: SizedBox(
          width: 48,
          height: 48,
          child: IconButton(icon: Icon(icon), onPressed: onPressed),
        ),
      ),
    );
  }
}

class _NoticeBanner extends StatelessWidget {
  const _NoticeBanner({required this.notice, required this.onReload});

  final LocusNotice notice;
  final VoidCallback onReload;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    // DC-2: shared card geometry; reader-specific reload action label differs
    // from LocusNoticeCard's re-pick confirmation label.
    return Container(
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
          if (notice.actionLabel != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: onReload,
                child: Text(notice.actionLabel!),
              ),
            ),
        ],
      ),
    );
  }
}
