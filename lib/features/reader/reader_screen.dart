import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app.dart';
import '../../core/chrome.dart';
import '../../core/contracts.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import 'reader_bevel_button.dart';
import 'reader_progress.dart';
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
  // D116/AC-146: ~3 s idle timeout; D121/D135: 150 ms quiet fades.
  static const Duration _autoHideDelay = Duration(seconds: 3);
  static const Duration _fadeDuration = Duration(milliseconds: 150);
  // D160/DC-19: one shared toolbar height for PinstripeHeader and content
  // clearance (2 x 48dp rows + 8dp row gap + 8dp vertical inset).
  static const double _toolbarHeight = 120.0;
  static const double _pageInset = 24.0;
  // 24dp text margin minus 3dp card bevel and 12dp card padding.
  static const double _cardOuterInset = _pageInset - 15.0;

  late int _pageIndex;
  PageResult? _page;
  Uint8List? _imageBytes;
  bool _toolbarVisible = true;
  bool _loading = false;
  bool _bookmarked = false;
  bool _useNativeEpubView = true;
  double _readingFontSize = 16;
  bool _sheetOpen = false;
  Timer? _autoHideTimer;
  LocusUiError? _error;
  LocusNotice? _notice;
  int _epoch = 0;
  LocusController? _boundController;
  bool _reloadDialogShown = false;
  bool _reloadConfirmed = false;
  NavigatorState? _dialogNavigator;
  Route<void>? _reloadDialogRoute;
  bool _tocLoading = false;
  MethodChannel? _epubViewChannel;

  LocusController get _controller => _boundController ?? LocusScope.of(context);
  LocusTokens get _tokens =>
      resolveLocusTokens(_controller.readingTheme, _controller.accent);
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
    _restartAutoHide();
  }

  Future<void> _loadInitialPage(OpenResult open) async {
    final index = await _resolveInitialIndex(open);
    if (!mounted) return;
    _pageIndex = index;
    await _loadPage(index);
  }

  @override
  void dispose() {
    _autoHideTimer?.cancel();
    _dismissReloadDialog();
    _epubViewChannel = null;
    _boundController?.removeListener(_onControllerChanged);
    super.dispose();
  }

  /// D37/D85/AC-42: a reload prompt belongs to the active Reader surface; pop
  /// it on disposal or surface change so no orphan dialog holds reloadPending.
  void _dismissReloadDialog() {
    final route = _reloadDialogRoute;
    final navigator = _dialogNavigator;
    if (route != null && navigator != null && route.navigator == navigator) {
      navigator.removeRoute(route);
    }
    _reloadDialogRoute = null;
    _dialogNavigator = null;
    _reloadDialogShown = false;
  }

  /// D116/AC-146: reset the idle countdown on interaction; never hide while a
  /// sheet is open or the toolbar is already hidden.
  void _restartAutoHide() {
    _autoHideTimer?.cancel();
    if (_sheetOpen || !_toolbarVisible) return;
    _autoHideTimer = Timer(_autoHideDelay, () {
      if (!mounted || _sheetOpen) return;
      setState(() => _toolbarVisible = false);
    });
  }

  Future<void> _presentSheet(Future<void> Function() open) async {
    _sheetOpen = true;
    _autoHideTimer?.cancel();
    try {
      await open();
    } finally {
      if (mounted) {
        _sheetOpen = false;
        _restartAutoHide();
      }
    }
  }

  void _onControllerChanged() {
    if (!mounted) return;
    if (_controller.surface != LocusSurface.reader) {
      _dismissReloadDialog();
      return;
    }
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
    // D37/D85/AC-42: reload requires explicit user confirmation; dismissal
    // (back, route removal, or surface change) cancels the pending reload.
    if (_controller.reloadPending && !_reloadDialogShown) {
      _reloadDialogShown = true;
      _reloadConfirmed = false;
      final navigator = Navigator.maybeOf(context, rootNavigator: true);
      if (navigator == null) {
        _reloadDialogShown = false;
        return;
      }
      _dialogNavigator = navigator;
      final route = DialogRoute<void>(
        context: context,
        barrierDismissible: false,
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
                _reloadConfirmed = true;
                Navigator.of(dialogContext).pop();
                unawaited(_controller.confirmReload());
              },
              child: const Text('Reload now'),
            ),
          ],
        ),
      );
      _reloadDialogRoute = route;
      navigator.push<void>(route).whenComplete(() {
        final confirmed = _reloadConfirmed;
        _reloadDialogShown = false;
        _reloadDialogRoute = null;
        _dialogNavigator = null;
        if (!confirmed) _boundController?.cancelReload();
      });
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

  /// AC-105: seed the toolbar bookmark state from persisted bookmarks.
  Future<void> _seedBookmarked() async {
    final locator = _page?.locator ?? widget.openResult.locator;
    if (locator.isEmpty) return;
    try {
      final saved = await _controller.bridge.isBookmarked(_sessionId, locator);
      if (mounted) setState(() => _bookmarked = saved);
    } on Object catch (error) {
      _controller.log.failure(error, context: 'isBookmarked');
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

  /// D116/AC-147: center tap toggles tools and resets the idle countdown.
  void _toggleToolbar() {
    setState(() => _toolbarVisible = !_toolbarVisible);
    if (_toolbarVisible) {
      _restartAutoHide();
    } else {
      _autoHideTimer?.cancel();
    }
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
      _restartAutoHide();
    } else if (fraction > 0.72) {
      _turnPage(1);
      _restartAutoHide();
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
    _restartAutoHide();
  }

  void _handleErrorAction(LocusErrorAction action) {
    _restartAutoHide();
    switch (action) {
      case LocusErrorAction.reload:
        unawaited(_controller.reloadReader());
      case LocusErrorAction.repick || LocusErrorAction.pickFile:
        final activeUuid = _controller.matchedRepickSessionUuid(
          uri: widget.uri,
        );
        if (activeUuid != null && activeUuid.isNotEmpty) {
          unawaited(_controller.repickSession(activeUuid));
        } else {
          unawaited(_controller.pickFileAndOpen());
        }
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

  Future<void> _openToc() => _presentSheet(() async {
    if (_tocLoading) return;
    if (mounted) setState(() => _tocLoading = true);
    try {
      final entries = await _controller.bridge.getToc(_sessionId);
      if (!mounted) return;
      await showTocSheet(context, entries, _jumpToLocator, tokens: _tokens);
    } on Object catch (error) {
      _controller.log.failure(error, context: 'getToc');
      if (mounted) setState(() => _error = LocusUiError.from(error));
    } finally {
      if (mounted) setState(() => _tocLoading = false);
    }
  });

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

  Future<void> _openAnnotations() => _presentSheet(
    () => showAnnotationSheet(
      context,
      tokens: _tokens,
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
    ),
  );

  Future<void> _openThemeSheet() => _presentSheet(
    () => showReadingThemeSheet(
      context,
      _controller.readingTheme,
      (ReadingTheme mode) => unawaited(_controller.setReadingTheme(mode)),
      tokens: _tokens,
    ),
  );

  Future<void> _openReaderSettingsSheet() => _presentSheet(
    () => showReaderSettingsSheet(
      context,
      tokens: _tokens,
      progress: _page?.progress ?? widget.openResult.progress,
      isEpub: _isEpub,
      nativeEpubView: _useNativeEpubView,
      readingFontSizeVisible: !_embedEpubView,
      readingFontSize: _readingFontSize,
      onReadingFontSizeChange: (double size) =>
          setState(() => _readingFontSize = size),
      onNativeEpubViewChange: (bool value) => setState(() {
        _useNativeEpubView = value;
        if (!value) _epubViewChannel = null;
      }),
      onReload: () => unawaited(_controller.reloadReader()),
    ),
  );

  /// D18/DC-2/DC-3/AC-17: EPUB uses the native WebView whenever enabled, even
  /// though getPage returns a non-empty XHTML payload for the current spine item.
  bool get _embedEpubView =>
      Platform.isAndroid && _useNativeEpubView && _isEpub;

  @override
  Widget build(BuildContext context) {
    final tokens = _tokens;
    final media = MediaQuery.of(context);
    // D160/DC-19: share _toolbarHeight with the pinstriped header and keep
    // >=24dp below the status bar in both toolbar states.
    final scale = media.textScaler.scale(1.0);
    final toolbarHeight = _toolbarHeight * scale;
    final topPadding = _toolbarVisible
        ? media.padding.top + toolbarHeight + 20 * scale
        : media.padding.top + 32 * scale;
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

    // D8/D41/§3.7.2: single Reader back handler; root LocusApp does not handle
    // the Reader branch.
    return PopScope<void>(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (!didPop) unawaited(_controller.closeReader());
      },
      child: Scaffold(
        // D143/D124/AC-130/AC-157: reading paper distinct from navy chrome.
        backgroundColor: tokens.page,
        body: Stack(
          children: <Widget>[
            Positioned.fill(
              child: Stack(
                children: <Widget>[
                  LayoutBuilder(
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
                        child: AnimatedPadding(
                          duration: _fadeDuration,
                          curve: Curves.linear,
                          padding: pagePadding,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              if (_notice != null && !_notice!.isEmpty)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: _cardOuterInset,
                                  ),
                                  child: RetroNoticeCard(
                                    message: _notice!.message,
                                    tokens: tokens,
                                    actionLabel: _notice!.actionLabel,
                                    onAction: _notice!.actionLabel == null
                                        ? null
                                        : () => unawaited(
                                            _controller.reloadReader(),
                                          ),
                                  ),
                                ),
                              if (_error != null) ...<Widget>[
                                const SizedBox(height: 8),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: _cardOuterInset,
                                  ),
                                  child: _ReaderErrorCard(
                                    error: _error!,
                                    tokens: tokens,
                                    onAction: () =>
                                        _handleErrorAction(_error!.action),
                                  ),
                                ),
                              ],
                              // DC-19/D160: 12dp between notices and reading text.
                              const SizedBox(height: 12),
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: _pageInset,
                                  ),
                                  // D127/D141/AC-139: plain paper; no bokeh or ornament.
                                  child: _buildPage(tokens),
                                ),
                              ),
                              if (_loading)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: _cardOuterInset,
                                  ),
                                  child: Semantics(
                                    label: 'Loading page',
                                    child: ReaderFramedProgress(
                                      progress: progress,
                                      tokens: tokens,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                  // D42/DC-4/DC-5: TalkBack page-turn and reveal targets stay
                  // on the page layer regardless of toolbar visibility. These
                  // semantics-only 48dp boxes do not intercept pointer taps.
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Semantics(
                      button: true,
                      label: 'Previous page',
                      onTap: () => _turnPage(-1),
                      child: const SizedBox(width: 48, height: 48),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Semantics(
                      button: true,
                      label: 'Next page',
                      onTap: () => _turnPage(1),
                      child: const SizedBox(width: 48, height: 48),
                    ),
                  ),
                  if (!_toolbarVisible)
                    Center(
                      child: Semantics(
                        button: true,
                        label: 'Show reader controls',
                        onTap: _toggleToolbar,
                        child: const SizedBox(width: 48, height: 48),
                      ),
                    ),
                ],
              ),
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: AnimatedOpacity(
                opacity: _toolbarVisible ? 1 : 0,
                duration: _fadeDuration,
                curve: Curves.linear,
                child: IgnorePointer(
                  ignoring: !_toolbarVisible,
                  child: ExcludeSemantics(
                    excluding: !_toolbarVisible,
                    child: _buildToolbar(tokens, progress, scale),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// D109/D117/D118/D143/D149/D150: 2px raised bevel frame around a pinstriped
  /// navy (or sepia parchment) header; 1px separation border meets the page.
  /// SafeArea sits outside PinstripeHeader so stripes cover its full height.
  Widget _buildToolbar(LocusTokens tokens, double progress, double scale) {
    final titleStyle = Theme.of(context).textTheme.titleLarge?.copyWith(
      fontSize: LocusChromeMetrics.appBarTitleSize,
      color: tokens.onHeader,
    );
    return BevelFrame(
      tokens: tokens,
      raised: true,
      thick: true,
      child: SafeArea(
        bottom: false,
        child: PinstripeHeader(
          tokens: tokens,
          height: _toolbarHeight * scale,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  ReaderBevelButton(
                    icon: Icons.arrow_back,
                    label: 'Close book',
                    tokens: tokens,
                    background: tokens.headerStart,
                    onPressed: () => unawaited(_controller.closeReader()),
                  ),
                  // D160: 12dp between back button and left-aligned title.
                  const SizedBox(width: 12),
                  // AC-175/DC-19: left-aligned 20sp serif w600 title.
                  Expanded(
                    child: Text(
                      widget.openResult.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: titleStyle,
                    ),
                  ),
                  // D162: empty first column of the right-hand 3x48dp grid.
                  const SizedBox(width: 48),
                  const SizedBox(width: 8),
                  ReaderBevelButton(
                    icon: Icons.palette_outlined,
                    label: 'Reading theme',
                    tokens: tokens,
                    background: tokens.headerStart,
                    onPressed: () => unawaited(_openThemeSheet()),
                  ),
                  const SizedBox(width: 8),
                  ReaderBevelButton(
                    icon: Icons.tune,
                    label: 'Reader settings',
                    tokens: tokens,
                    background: tokens.headerStart,
                    onPressed: () => unawaited(_openReaderSettingsSheet()),
                  ),
                ],
              ),
              // D160/D162: 8dp between toolbar rows.
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  Expanded(
                    child: Semantics(
                      label: 'Reading progress',
                      value: '${(progress * 100).round()}%',
                      child: ReaderFramedProgress(
                        progress: progress,
                        tokens: tokens,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ReaderBevelButton(
                    icon: _tocLoading ? Icons.hourglass_empty : Icons.list_alt,
                    label: _tocLoading
                        ? 'Loading table of contents'
                        : 'Table of contents',
                    tokens: tokens,
                    background: tokens.headerStart,
                    onPressed: _tocLoading ? null : () => unawaited(_openToc()),
                  ),
                  const SizedBox(width: 8),
                  ReaderBevelButton(
                    icon: _bookmarked ? Icons.bookmark : Icons.bookmark_border,
                    label: _bookmarked ? 'Remove bookmark' : 'Add bookmark',
                    tokens: tokens,
                    background: tokens.headerStart,
                    onPressed: () => unawaited(_toggleBookmark()),
                  ),
                  const SizedBox(width: 8),
                  ReaderBevelButton(
                    icon: Icons.edit_note,
                    label: 'Highlight and note',
                    tokens: tokens,
                    background: tokens.headerStart,
                    onPressed: () => unawaited(_openAnnotations()),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPage(LocusTokens tokens) {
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
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: tokens.onPage),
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
    // D112/AC-142/AC-174: adjustable serif book face on plain paper.
    return SingleChildScrollView(
      child: Semantics(
        label: 'Page ${_pageIndex + 1} text',
        child: SelectableText(
          page.data,
          style: text.bodyLarge?.copyWith(
            fontFamily: 'serif',
            fontFamilyFallback: const <String>['Noto Serif', 'Georgia'],
            fontSize: _readingFontSize,
            // D161/DC-19: airier 16sp/1.55 serif book face.
            height: 1.55,
            color: tokens.onPage,
          ),
        ),
      ),
    );
  }
}

/// D160: matte 1px bevel error card whose text aligns with the 24dp page
/// text margin; the recovery button keeps LocusUiError.buttonLabel semantics.
class _ReaderErrorCard extends StatelessWidget {
  const _ReaderErrorCard({
    required this.error,
    required this.tokens,
    required this.onAction,
  });

  final LocusUiError error;
  final LocusTokens tokens;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final label = error.buttonLabel;
    return BevelFrame(
      tokens: tokens,
      raised: false,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            error.message,
            style: TextStyle(
              fontFamily: 'sans-serif',
              fontSize: LocusChromeMetrics.helperSize,
              height: LocusChromeMetrics.helperHeight,
              color: tokens.onChrome,
            ),
          ),
          if (label != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(onPressed: onAction, child: Text(label)),
            ),
        ],
      ),
    );
  }
}
