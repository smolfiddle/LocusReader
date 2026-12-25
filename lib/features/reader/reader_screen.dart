import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app.dart';
import '../../core/contracts.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import 'reader_sheets.dart';

/// D24/D41/D47/D68: page view with edge taps, swipes, and sheet-based tools.
class ReaderScreen extends StatefulWidget {
  const ReaderScreen({super.key, required this.openResult, required this.uri});

  final OpenResult openResult;
  final String uri;

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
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

  LocusController get _controller => _boundController ?? LocusScope.of(context);
  String get _sessionId => widget.openResult.sessionId;
  bool get _isEpub => widget.openResult.format.toLowerCase() == 'epub';

  int _progressIndex(OpenResult open) {
    final count = open.pageCount;
    if (count <= 0) return 0;
    return (open.progress * (count - 1)).round().clamp(0, count - 1);
  }

  /// D20/D71: stored CFI/offset/page locators win over progress; progress is the fallback.
  Future<int> _resolveInitialIndex(OpenResult open) async {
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
    _boundController?.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    if (!mounted || _epoch == _controller.reloadEpoch) return;
    _epoch = _controller.reloadEpoch;
    final open = _controller.openResult;
    if (open != null) {
      _page = null;
      _imageBytes = null;
      unawaited(_loadInitialPage(open));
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
    onNativeEpubViewChange: (bool value) =>
        setState(() => _useNativeEpubView = value),
    onReload: () => unawaited(_controller.reloadReader()),
  );

  bool get _embedEpubView =>
      Platform.isAndroid &&
      _useNativeEpubView &&
      _isEpub &&
      _page?.kind == 'html' &&
      (_page?.data.isEmpty ?? false);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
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
                    onHorizontalDragEnd: (DragEndDetails details) {
                      final velocity = details.primaryVelocity ?? 0;
                      if (velocity.abs() > 350) {
                        _turnPage(velocity < 0 ? 1 : -1);
                      }
                    },
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 120, 24, 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          if (_notice != null && !_notice!.isEmpty)
                            _NoticeBanner(
                              notice: _notice!,
                              onReload: () =>
                                  unawaited(_controller.reloadReader()),
                            ),
                          if (_error != null) ...<Widget>[
                            const SizedBox(height: 8),
                            _ErrorBanner(
                              error: _error!,
                              onAction: () =>
                                  _handleErrorAction(_error!.action),
                            ),
                          ],
                          const SizedBox(height: 8),
                          Expanded(child: _buildPage()),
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
    // D42: a single labeled button node; ExcludeSemantics avoids duplicate
    // unnamed IconButton nodes inside the accessibility tree.
    return Semantics(
      button: true,
      label: label,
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
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              notice.message,
              style: text.bodyMedium?.copyWith(
                color: scheme.onPrimaryContainer,
              ),
            ),
          ),
          if (notice.actionLabel != null)
            Semantics(
              button: true,
              label: notice.actionLabel!,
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

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.error, required this.onAction});

  final LocusUiError error;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              error.message,
              style: text.bodyMedium?.copyWith(color: scheme.onErrorContainer),
            ),
          ),
          if (error.buttonLabel != null)
            Semantics(
              button: true,
              label: error.buttonLabel!,
              child: TextButton(
                onPressed: onAction,
                child: Text(error.buttonLabel!),
              ),
            ),
        ],
      ),
    );
  }
}
