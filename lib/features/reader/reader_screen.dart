import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show Factory;
import 'package:flutter/gestures.dart';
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

/// D217/D222: optional controller-side route for native `epubEvent` pushes on
/// `locus/bridge`. Harness owns [LocusController]; implementing this interface
/// lets the reader listen without replacing the intent listener's channel handler.
abstract interface class EpubEventStreamSource {
  Stream<Map<String, dynamic>> get epubEvents;
}

/// D217/D222: optional bridge methods matching the frozen `epubAppend` schema.
abstract interface class EpubAppendBridge {
  Future<bool> epubAppend(int viewId, String html);
}

/// D217/D222: optional bridge methods matching the frozen `epubJumpCfi` schema.
abstract interface class EpubJumpCfiBridge {
  Future<bool> epubJumpCfi(int viewId, String cfi);
}

/// D182/D189/§3.14.11: tick count used by EpubRenderer.cfiAtScroll (10_000).
const int _fineFractionTicks = 10000;

/// D325/D340: bounded in-memory page cache entry; book bytes never touch disk.
class _CachedPage {
  const _CachedPage(this.page, this.bytes);
  final PageResult page;
  final Uint8List? bytes;
}

/// D187/D222: deterministic gesture arbitration for the Reader page layer.
/// Precedence is pinch > scrubber drag > pan > page turn.
enum ReaderGesture { none, pinch, scrubberDrag, pan, pageTurn }

@visibleForTesting
ReaderGesture resolveReaderGesture({
  required bool multiTouch,
  required bool scrubberDragging,
  required bool zoomEnabled,
  required double zoomScale,
  required bool horizontalDrag,
}) {
  if (multiTouch) return ReaderGesture.pinch;
  if (scrubberDragging) return ReaderGesture.scrubberDrag;
  if (zoomEnabled && zoomScale > 1.0) return ReaderGesture.pan;
  if (horizontalDrag) return ReaderGesture.pageTurn;
  return ReaderGesture.none;
}

/// D24/D41/D47/D68/D182/D185-D195/D199/D217-D222: page view with edge taps,
/// swipes, interactive scrubber, fixed-viewport overlay, bounded zoom, and
/// continuous EPUB scroll.
class ReaderScreen extends StatefulWidget {
  const ReaderScreen({super.key, required this.openResult, required this.uri});

  final OpenResult openResult;
  final String uri;

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen>
    with WidgetsBindingObserver {
  // D116/AC-146: ~3 s idle timeout; D121/D135: 150 ms quiet fades.
  static const Duration _autoHideDelay = Duration(seconds: 3);
  static const Duration _fadeDuration = Duration(milliseconds: 150);
  // D160/DC-19: one shared toolbar height for PinstripeHeader and content
  // clearance (2 x 48dp rows + 8dp row gap + 8dp vertical inset).
  static const double _toolbarHeight = 120.0;
  static const double _pageInset = 24.0;
  // D384: text clears the status bar/cutout and keeps a 16dp top rhythm.
  static const double _textTopGap = 16.0;
  // 24dp text margin minus 3dp card bevel and 12dp card padding.
  static const double _cardOuterInset = _pageInset - 13.0;
  static const double _minZoom = 1.0;
  static const double _maxZoom = 4.0;
  static const double _zoomStep = 0.5;
  static const double _tapBandLeft = 0.28;
  static const double _tapBandRight = 0.72;
  static const double _swipeSlop = 24.0;
  static const double _tapSlop = 18.0;
  static const double _doubleTapSlop = 48.0;
  static const Set<String> _zoomableFormats = <String>{
    'cbz',
    'cbr',
    'pdf',
    'image_folder',
  };
  static const Duration _doubleTapTimeout = Duration(milliseconds: 300);
  static const Duration _epubScrollFlushDelay = Duration(milliseconds: 250);
  static const Duration _zoomRenderDebounce = Duration(milliseconds: 300);
  static const Duration _scrubberJumpDebounce = Duration(milliseconds: 120);
  static const Duration _boundaryAnnouncementDuration = Duration(seconds: 2);
  // D385: inline Base64 replies stay under the 512 KiB raw payload cap;
  // larger chapter bodies travel through the virtual asset resolver instead.
  static const int _maxInlineChannelBytes = 512 * 1024;
  // Compatibility bound for platform views that do not emit pageFinished yet.
  static const Duration _epubRestoreFallbackDelay = Duration(milliseconds: 180);

  late int _pageIndex;
  PageResult? _page;
  Uint8List? _imageBytes;
  bool _toolbarVisible = true;
  bool _loading = false;
  bool _bookmarked = false;
  bool _useNativeEpubView = true;
  String _lastTypographySignature = '';
  int _sheetDepth = 0;
  bool get _sheetOpen => _sheetDepth > 0;
  Timer? _autoHideTimer;
  LocusUiError? _error;
  LocusNotice? _notice;
  int _epoch = 0;
  // D308/§3.15.14: monotonic load epoch plus latest-wins pending target.
  int _loadEpoch = 0;
  int? _pendingPageIndex;
  bool _pendingAppend = false;
  LocusController? _boundController;
  bool _reloadDialogShown = false;
  bool _reloadConfirmed = false;
  NavigatorState? _dialogNavigator;
  Route<void>? _reloadDialogRoute;
  bool _tocLoading = false;
  MethodChannel? _epubViewChannel;
  int? _epubViewId;
  StreamSubscription<Map<String, dynamic>>? _epubEventSub;
  final MethodChannel _bridgeChannel = const MethodChannel(
    LocusMethods.channel,
  );

  // D187/D188/D222: per-session zoom state, reset on page turn / format change.
  final TransformationController _zoomController = TransformationController();
  double _zoomScale = _minZoom;
  double _renderedScale = _minZoom;
  Uint8List? _zoomImageBytes;
  int _zoomRenderEpoch = 0;
  Timer? _zoomRenderTimer;
  String? _zoomBoundaryMessage;
  Timer? _zoomBoundaryTimer;

  // D323/D325/D340: reading mode, bounded Tap prefetch cache, continuous list.
  static const int _prefetchLimit = 3;
  final Map<int, _CachedPage> _prefetched = <int, _CachedPage>{};
  final Set<int> _prefetching = <int>{};
  final Map<int, _CachedPage> _continuousEntries = <int, _CachedPage>{};
  final Set<int> _continuousRequested = <int>{};
  final Set<int> _continuousDesired = <int>{};
  final Set<int> _continuousFailed = <int>{};
  int _continuousCenter = 0;
  int? _continuousInFlight;
  int _continuousGeneration = 0;
  bool _continuousPumpScheduled = false;
  final Map<int, double> _continuousHeights = <int, double>{};
  final ScrollController _continuousScroll = ScrollController();
  bool _continuousJumpPending = false;
  bool _continuousSyncScheduled = false;
  double _pendingContinuousFraction = 0.0;
  bool _singleMoved = false;
  LocusReadingMode? _lastViewReadingMode;

  // D182/D189/D222: fine-grained EPUB scroll + CFI state.
  double _epubFraction = 0.0;
  String _currentCfi = '';
  double _currentProgress = 0.0;
  Timer? _epubProgressTimer;
  DateTime? _lastEpubScrollUi;
  bool _epubAppendInFlight = false;
  final Map<int, String> _chapterCfiCache = <int, String>{};
  // D303/§3.15.12: fine CFI restored only after the target data-spine exists.
  String? _pendingRestoreCfi;
  Timer? _epubRestoreFallbackTimer;
  Completer<void>? _pageFinishedCompleter;
  ReadingTheme? _lastViewTheme;
  LocusAccent? _lastViewAccent;
  final List<ChapterBookmark> _chapterBookmarks = <ChapterBookmark>[];

  // D187/D222: deterministic pointer / gesture arbitration state.
  final Map<int, Offset> _activePointers = <int, Offset>{};
  final Set<int> _overlayPointers = <int>{};
  int? _singlePointerId;
  Offset? _singleStart;
  double _singleStartDx = 0;
  bool _pinchActive = false;
  bool _panActive = false;
  bool _swipeActive = false;
  bool _scrubberDragging = false;
  bool _scrubberJumpInFlight = false;
  Timer? _scrubberJumpTimer;
  double? _scrubberPending;
  DateTime? _lastTapAt;
  Offset? _lastTapPosition;
  Timer? _pendingTapTimer;
  Size _viewportSize = Size.zero;

  // D42/D222: pause auto-hide while accessibility focus is inside the toolbar.
  int _toolbarA11yFocusCount = 0;

  LocusController get _controller => _boundController ?? LocusScope.of(context);
  LocusTokens get _tokens =>
      resolveLocusTokens(_controller.readingTheme, _controller.accent);
  String get _sessionId => widget.openResult.sessionId;
  String get _format => widget.openResult.format.toLowerCase();
  bool get _isEpub => _format == 'epub';
  bool get _readingModeVertical =>
      _controller.readingMode == LocusReadingMode.vertical;

  /// D393: Horizontal image pages follow the active reading theme token.
  Color _readingBackground(LocusTokens tokens) => tokens.page;
  bool get _isImageFormat => const <String>{
    'pdf',
    'cbz',
    'cbr',
    'image_folder',
    'images',
    'folder',
  }.contains(_format);
  bool get _isTextFormat =>
      const <String>{'txt', 'html', 'markdown'}.contains(_format);
  bool get _zoomEnabled => !_isEpub && _zoomableFormats.contains(_format);
  double get _displayProgress =>
      (_isEpub || _readingModeVertical
              ? _currentProgress
              : (_page?.progress ?? widget.openResult.progress))
          .clamp(0.0, 1.0);
  String get _zoomBoundState {
    if (_zoomScale <= _minZoom) return 'Minimum zoom 1x';
    if (_zoomScale >= _maxZoom) return 'Maximum zoom 4x';
    return 'Zoom ${_zoomScale.toStringAsFixed(1)} times';
  }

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
    _currentProgress = widget.openResult.progress.clamp(0.0, 1.0);
    if (widget.openResult.format.toLowerCase() != 'epub') {
      final at = widget.openResult.locator.lastIndexOf('@');
      if (at >= 0) {
        final parsed = double.tryParse(
          widget.openResult.locator.substring(at + 1),
        );
        _pendingContinuousFraction = (parsed ?? 0.0).clamp(0.0, 1.0);
      }
    }
    _zoomController.addListener(_onZoomChanged);
    _continuousScroll.addListener(_onContinuousScroll);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(_flushProgress());
    }
  }

  /// D359: persist the exact reading position before closing or backgrounding.
  bool _closing = false;

  Future<void> _closeBook() async {
    if (_closing) return;
    _closing = true;
    await _flushProgress();
    if (mounted) await _controller.closeReader();
  }

  String _locatorWithFraction(String base, double fraction) {
    if (base.isEmpty) return base;
    final safe = fraction.clamp(0.0, 1.0);
    if (safe <= 0.0005) return base;
    return '$base@${safe.toStringAsFixed(4)}';
  }

  ({int index, double fraction}) _continuousLocation(double offset) {
    var acc = 0.0;
    var index = 0;
    for (var i = 0; i < _pageCount; i++) {
      final height = math.max(1.0, _continuousHeightFor(i, null));
      if (offset < acc + height || i == _pageCount - 1) {
        index = i;
        return (
          index: index,
          fraction: ((offset - acc) / height).clamp(0.0, 1.0),
        );
      }
      acc += height;
    }
    return (index: index, fraction: 0.0);
  }

  double _continuousProgress(int index, double fraction) {
    if (_pageCount <= 1) {
      return (index > 0 || fraction > 0) ? 1.0 : 0.0;
    }
    return ((index + fraction) / (_pageCount - 1)).clamp(0.0, 1.0);
  }

  Future<void> _flushProgress() async {
    _epubProgressTimer?.cancel();
    _epubProgressTimer = null;
    if (!mounted) return;
    try {
      if (_isEpub) {
        if (_currentCfi.isEmpty ||
            _fractionFromFineCfi(_currentCfi) == null ||
            _pendingRestoreCfi != null) {
          return;
        }
        await _controller.bridge.updateProgress(
          _sessionId,
          _currentProgress.clamp(0.0, 1.0),
          _currentCfi,
        );
        return;
      }
      if (_readingModeVertical &&
          (_isImageFormat || _isTextFormat) &&
          _continuousScroll.hasClients &&
          _continuousEntries.isNotEmpty) {
        final loc = _continuousLocation(_continuousScroll.position.pixels);
        final entry = _continuousEntries[loc.index];
        final base =
            entry?.page.locator ??
            (loc.index == _pageIndex ? (_page?.locator ?? '') : '');
        if (base.isEmpty) return;
        final locator = _locatorWithFraction(base, loc.fraction);
        final progress = _continuousProgress(loc.index, loc.fraction);
        _currentProgress = progress;
        await _controller.bridge.updateProgress(_sessionId, progress, locator);
        return;
      }
      final locator = _page?.locator ?? widget.openResult.locator;
      if (locator.isEmpty && _page == null) return;
      await _controller.bridge.updateProgress(
        _sessionId,
        _currentProgress.clamp(0.0, 1.0),
        locator,
      );
    } on Object catch (error) {
      _controller.log.failure(error, context: 'updateProgress');
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_boundController != null) return;
    final controller = LocusScope.of(context);
    _boundController = controller;
    _epoch = controller.reloadEpoch;
    _notice = controller.notice;
    _lastTypographySignature = _typographySignature(controller);
    controller.addListener(_onControllerChanged);
    if (controller is EpubEventStreamSource) {
      _epubEventSub = (controller as EpubEventStreamSource).epubEvents.listen(
        _onControllerEpubEvent,
      );
    }
    unawaited(_loadInitialPage(widget.openResult));
    _restartAutoHide();
  }

  Future<void> _loadInitialPage(OpenResult open) async {
    final index = await _resolveInitialIndex(open);
    if (!mounted) return;
    _pageIndex = index;
    _pendingContinuousFraction = 0.0;
    if (!_isEpub) {
      final at = open.locator.lastIndexOf('@');
      if (at >= 0) {
        final parsed = double.tryParse(open.locator.substring(at + 1));
        _pendingContinuousFraction = (parsed ?? 0.0).clamp(0.0, 1.0);
      }
    }
    // §3.15.12/D303: defer fine-CFI restore until the target section is loaded;
    // getPage's chapter-start CFI must never overwrite library.db progress.
    final savedFraction = _isEpub ? _fractionFromFineCfi(open.locator) : null;
    // f00000 is a chapter-start CFI: never restore/write it as progress on open.
    final fine = savedFraction != null && savedFraction > 0
        ? open.locator
        : null;
    if (fine != null && _chapterOrdinalFromCfi(fine) == index) {
      _pendingRestoreCfi = fine;
    }
    await _loadPage(index);
    if (fine != null && !_embedEpubView && mounted) {
      await _applyNativeCfiRestore(fine, index);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _autoHideTimer?.cancel();
    _epubProgressTimer?.cancel();
    _epubRestoreFallbackTimer?.cancel();
    final pageFinished = _pageFinishedCompleter;
    _pageFinishedCompleter = null;
    if (pageFinished != null && !pageFinished.isCompleted) {
      pageFinished.complete();
    }
    _zoomRenderTimer?.cancel();
    _zoomBoundaryTimer?.cancel();
    _scrubberJumpTimer?.cancel();
    _pendingTapTimer?.cancel();
    _epubEventSub?.cancel();
    _epubViewChannel?.setMethodCallHandler(null);
    _epubViewChannel = null;
    _continuousScroll.removeListener(_onContinuousScroll);
    _continuousScroll.dispose();
    _prefetched.clear();
    _prefetching.clear();
    _continuousEntries.clear();
    _continuousHeights.clear();
    _zoomController.removeListener(_onZoomChanged);
    _zoomController.dispose();
    _dismissReloadDialog();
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

  /// D116/AC-146/§3.14.17: reset idle countdown on interaction; pause while a
  /// sheet is open or accessibility focus is inside the toolbar.
  void _restartAutoHide() {
    _autoHideTimer?.cancel();
    if (_sheetOpen || !_toolbarVisible || _toolbarA11yFocusCount > 0) return;
    _autoHideTimer = Timer(_autoHideDelay, () {
      if (!mounted || _sheetOpen || _toolbarA11yFocusCount > 0) return;
      setState(() => _toolbarVisible = false);
    });
  }

  Future<void> _presentSheet(Future<void> Function() open) async {
    _sheetDepth++;
    _autoHideTimer?.cancel();
    try {
      await open();
    } finally {
      if (mounted) {
        _sheetDepth = math.max(0, _sheetDepth - 1);
        _restartAutoHide();
      }
    }
  }

  double _textTopInset(BuildContext context) =>
      MediaQuery.viewPaddingOf(context).top + _textTopGap;

  String _typographySignature(LocusController controller) =>
      '${controller.readingFontSize}|${controller.readingLineHeight}|${controller.readingPadding}';

  void _onControllerChanged() {
    if (!mounted) return;
    if (_controller.surface != LocusSurface.reader) {
      _dismissReloadDialog();
      return;
    }
    final typography = _typographySignature(_controller);
    if (typography != _lastTypographySignature) {
      _lastTypographySignature = typography;
      if (mounted) setState(() {});
      unawaited(_applyEpubTypography());
    }
    if (_epoch != _controller.reloadEpoch) {
      _epoch = _controller.reloadEpoch;
      // D308: an in-flight load from the previous session must not clobber the reload.
      _loadEpoch++;
      _pendingPageIndex = null;
      _pendingAppend = false;
      _pendingRestoreCfi = null;
      _epubRestoreFallbackTimer?.cancel();
      final open = _controller.openResult;
      if (open != null) {
        _page = null;
        _imageBytes = null;
        _zoomImageBytes = null;
        _bookmarked = false;
        _chapterCfiCache.clear();
        _currentCfi = '';
        _epubFraction = 0.0;
        _currentProgress = open.progress.clamp(0.0, 1.0);
        _resetZoom();
        unawaited(_loadInitialPage(open));
      }
    }
    // D294/§3.15.16: theme and accent changes update the live WebView CSS vars.
    if (_embedEpubView &&
        (_lastViewTheme != _controller.readingTheme ||
            _lastViewAccent != _controller.accent)) {
      _lastViewTheme = _controller.readingTheme;
      _lastViewAccent = _controller.accent;
      unawaited(_applyEpubTheme());
    }
    if (_embedEpubView && _lastViewReadingMode != _controller.readingMode) {
      _lastViewReadingMode = _controller.readingMode;
      unawaited(_applyEpubReadingMode());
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
            SizedBox(
              width: double.maxFinite,
              child: LocusConfirmCancelBar(
                tokens: resolveLocusTokens(
                  _controller.readingTheme,
                  _controller.accent,
                ),
                cancelLabel: 'Cancel reload',
                confirmLabel: 'Reload now',
                onCancel: () {
                  Navigator.of(dialogContext).pop();
                  _controller.cancelReload();
                },
                onConfirm: () {
                  _reloadConfirmed = true;
                  Navigator.of(dialogContext).pop();
                  unawaited(_controller.confirmReload());
                },
              ),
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

  /// D12/D35/D77/D84/D195: keep the current page in a fixed-size viewport
  /// while the overlay loading indicator is shown; never resize/recenter it.
  /// D308/§3.15.14: latest-wins pending index and monotonic epoch; a target
  /// chapter request is never dropped while another load is in flight.
  Future<void> _loadPage(int index, {bool force = false}) async {
    if (!mounted) return;
    if (_loading && !force) {
      _pendingPageIndex = index;
      return;
    }
    final epoch = ++_loadEpoch;
    _pendingPageIndex = null;
    _epubRestoreFallbackTimer?.cancel();
    setState(() {
      _loading = true;
      _error = null;
      _zoomImageBytes = null;
      _renderedScale = _minZoom;
    });
    try {
      final page = await _controller.bridge.getPage(_sessionId, index);
      if (!mounted || epoch != _loadEpoch) return;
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
      final chapterStartCfi = _isEpub && page.locator.startsWith('epubcfi(');
      setState(() {
        if (!aborted) {
          _page = page;
          _pageIndex = index;
          _imageBytes = bytes;
          _error = decodeFailure;
          _currentCfi = page.locator;
          _epubFraction = 0.0;
          _currentProgress = page.progress.clamp(0.0, 1.0);
          if (page.locator.isNotEmpty) _chapterCfiCache[index] = page.locator;
        }
        _notice = notice.isEmpty ? _controller.notice : notice;
        // UXL-04: keep the fixed-viewport overlay until the native WebView has
        // received loadHtml, avoiding a blank initial EPUB page.
        _loading = _embedEpubView;
      });
      if (!aborted) {
        final pendingRestore = _pendingRestoreCfi;
        final restoreMatches =
            pendingRestore != null &&
            _chapterOrdinalFromCfi(pendingRestore) == index;
        if (!restoreMatches) _pendingRestoreCfi = null;
        // D272/§3.15.13: never overwrite library.db with a chapter-start CFI
        // from getPage; only explicit scroll or fine-CFI restore writes progress.
        if (!chapterStartCfi) {
          unawaited(
            _controller.bridge
                .updateProgress(_sessionId, page.progress, page.locator)
                .catchError((Object error) {
                  _controller.log.failure(error, context: 'updateProgress');
                }),
          );
        }
        unawaited(_seedBookmarked());
        if (_embedEpubView) {
          await _pushEpubHtml();
          if (!mounted || epoch != _loadEpoch) return;
          if (restoreMatches) {
            await _waitForPageFinishedAndRestore(epoch);
          } else {
            _clearLoading();
          }
        } else {
          _clearLoading();
          if (restoreMatches) {
            await _applyNativeCfiRestore(pendingRestore, index);
          }
        }
        if (!_isEpub &&
            page.kind == 'image' &&
            bytes != null &&
            !_readingModeVertical) {
          _cachePrefetched(index, _CachedPage(page, bytes));
          _prefetchAdjacent();
        }
        if (_readingModeVertical &&
            !_isEpub &&
            (_isImageFormat || _isTextFormat)) {
          _continuousEntries[index] = _CachedPage(page, bytes);
          _continuousHeights[index] = _continuousHeightFor(index, page);
        }
        if (_zoomScale > _minZoom) _scheduleZoomRender();
      } else {
        _clearLoading();
      }
    } on Object catch (error) {
      if (!mounted || epoch != _loadEpoch) return;
      _controller.log.failure(error, context: 'getPage');
      setState(() => _error = LocusUiError.from(error));
      _clearLoading();
    }
  }

  /// D308/§3.15.14: clearing the loading state flushes the latest-wins pending
  /// target chapter and any deferred spine append.
  void _clearLoading() {
    if (!mounted) return;
    final pending = _pendingPageIndex;
    final append = _pendingAppend;
    _pendingPageIndex = null;
    _pendingAppend = false;
    setState(() => _loading = false);
    if (pending != null) {
      unawaited(_loadPage(pending));
    } else if (append) {
      unawaited(_appendEpubSpine());
    }
  }

  /// D303/§3.15.12: jump to the fine CFI only after onPageFinished, targeting
  /// the real section[data-spine="N"] emitted by loadHtml's chapterOrdinal.
  Future<void> _waitForPageFinishedAndRestore(int epoch) async {
    if (!mounted || epoch != _loadEpoch) return;
    final completer = Completer<void>();
    _pageFinishedCompleter = completer;
    _epubRestoreFallbackTimer = Timer(_epubRestoreFallbackDelay, () {
      _epubRestoreFallbackTimer = null;
      if (!completer.isCompleted) completer.complete();
    });
    await completer.future;
    if (identical(_pageFinishedCompleter, completer)) {
      _pageFinishedCompleter = null;
    }
    _epubRestoreFallbackTimer?.cancel();
    _epubRestoreFallbackTimer = null;
    if (!mounted || epoch != _loadEpoch) return;
    await _flushPendingCfiRestore();
  }

  Future<void> _flushPendingCfiRestore() async {
    final cfi = _pendingRestoreCfi;
    final viewId = _epubViewId;
    if (cfi == null || cfi.isEmpty || viewId == null || !mounted) {
      _clearLoading();
      return;
    }
    final ordinal = _chapterOrdinalFromCfi(cfi);
    if (ordinal != null && ordinal != _pageIndex) {
      _clearLoading();
      return;
    }
    _pendingRestoreCfi = null;
    _epubRestoreFallbackTimer?.cancel();
    _epubRestoreFallbackTimer = null;
    try {
      final ok = await _invokeEpubJumpCfi(viewId, cfi);
      if (!mounted) return;
      if (!ok) {
        setState(
          () => _notice = const LocusNotice(
            'This chapter position cannot be jumped to yet.',
            NoticeKind.generic,
          ),
        );
        return;
      }
      final fraction = _fractionFromFineCfi(cfi) ?? 0.0;
      final count = widget.openResult.pageCount;
      final progress = _epubProgress(_pageIndex, fraction, count);
      setState(() {
        _epubFraction = fraction;
        _currentCfi = cfi;
        _currentProgress = progress;
      });
      await _controller.bridge.updateProgress(_sessionId, progress, cfi);
    } on Object catch (error) {
      _controller.log.failure(error, context: 'epubJumpCfi');
      if (mounted) {
        setState(
          () => _notice = const LocusNotice(
            'This chapter position cannot be jumped to yet.',
            NoticeKind.generic,
          ),
        );
      }
    } finally {
      _clearLoading();
    }
  }

  /// Native (non-WebView) EPUB fallback: apply the fine CFI without a channel jump.
  Future<void> _applyNativeCfiRestore(String cfi, int index) async {
    final fraction = (_fractionFromFineCfi(cfi) ?? 0.0).clamp(0.0, 1.0);
    final progress = _epubProgress(
      index,
      fraction,
      widget.openResult.pageCount,
    );
    _pendingRestoreCfi = null;
    if (!mounted) return;
    setState(() {
      _epubFraction = fraction;
      _currentCfi = cfi;
      _currentProgress = progress;
    });
    try {
      await _controller.bridge.updateProgress(_sessionId, progress, cfi);
    } on Object catch (error) {
      _controller.log.failure(error, context: 'updateProgress');
    }
  }

  /// AC-105: seed the toolbar bookmark state from persisted bookmarks.
  Future<void> _seedBookmarked() async {
    if (_embedEpubView) {
      try {
        final saved = await _controller.bridge.getBookmarks(_sessionId);
        if (!mounted) return;
        setState(() {
          _chapterBookmarks
            ..clear()
            ..addAll(
              saved.map(
                (item) => ChapterBookmark(
                  locator: item.locator,
                  label: item.label.isEmpty
                      ? 'Chapter ${(_chapterOrdinalFromCfi(item.locator) ?? 0) + 1}'
                      : item.label,
                  chapterOrdinal: _chapterOrdinalFromCfi(item.locator) ?? 0,
                  fraction: _fractionFromFineCfi(item.locator) ?? 0.0,
                ),
              ),
            );
        });
      } on Object catch (error) {
        _controller.log.failure(error, context: 'getBookmarks');
      }
    }
    final locator = _currentCfi.isNotEmpty
        ? _currentCfi
        : (_page?.locator ?? widget.openResult.locator);
    if (locator.isEmpty) return;
    try {
      final saved = await _controller.bridge.isBookmarked(_sessionId, locator);
      if (mounted) setState(() => _bookmarked = saved);
    } on Object catch (error) {
      _controller.log.failure(error, context: 'isBookmarked');
    }
  }

  // --- D182/D217/D222: EPUB continuous scroll bridge ---------------------------

  /// D18/AC-17: feed the active spine XHTML to the native WebView's virtual
  /// asset loader channel once the platform view has an id.
  void _onEpubViewCreated(int id) {
    _epubViewId = id;
    _epubViewChannel = MethodChannel('locus/epubView/$id')
      ..setMethodCallHandler(_onEpubViewMethodCall);
    _lastViewTheme = _controller.readingTheme;
    _lastViewAccent = _controller.accent;
    unawaited(
      _pushEpubHtml().then((_) {
        if (_pendingRestoreCfi == null) _clearLoading();
      }),
    );
  }

  Future<dynamic> _onEpubViewMethodCall(MethodCall call) async {
    if (call.method != LocusMethods.epubEvent) return null;
    final args = call.arguments is Map
        ? Map<String, dynamic>.from(call.arguments as Map)
        : <String, dynamic>{};
    final viewId = (args[LocusMethods.argViewId] as num?)?.toInt();
    if (viewId != null && _epubViewId != null && viewId != _epubViewId) {
      return null;
    }
    _onEpubEvent(
      args[LocusMethods.argEvent] as String? ?? '',
      args[LocusMethods.argPayload],
    );
    return null;
  }

  void _onControllerEpubEvent(Map<String, dynamic> args) {
    final viewId = (args[LocusMethods.argViewId] as num?)?.toInt();
    if (viewId != null && _epubViewId != null && viewId != _epubViewId) return;
    _onEpubEvent(
      args[LocusMethods.argEvent] as String? ?? '',
      args[LocusMethods.argPayload],
    );
  }

  void _onEpubEvent(String event, Object? payload) {
    if (!_embedEpubView || !mounted) return;
    final map = payload is Map
        ? Map<String, dynamic>.from(payload)
        : <String, dynamic>{};
    switch (event) {
      case 'scroll':
        if (_loading || _scrubberJumpInFlight) return;
        final raw =
            map[LocusMethods.argFraction] ??
            map['scrollFraction'] ??
            map['fraction'];
        final fraction = raw is num ? raw.toDouble() : null;
        final cfi = map[LocusMethods.argCfi] as String?;
        _handleEpubScroll(fraction, cfi);
      case 'centerTap':
        // D184/§3.14.2: native forwards center taps; Dart tap handling on the
        // WebView is disabled so no competing toggle occurs.
        _toggleToolbar();
      case 'spineEnd':
        unawaited(_appendEpubSpine());
      case 'pageFinished':
        final completer = _pageFinishedCompleter;
        if (completer != null && !completer.isCompleted) {
          completer.complete();
        }
        unawaited(_flushPendingCfiRestore());
      case 'chapterLink':
      case 'internalLink':
        // D245/D250: internal EPUB links resolve to a spine ordinal + fine CFI.
        final ordinal = (map['chapterOrdinal'] as num?)?.toInt();
        final linkCfi = map[LocusMethods.argCfi] as String?;
        if (ordinal != null && linkCfi != null && linkCfi.isNotEmpty) {
          _pendingRestoreCfi = linkCfi;
          unawaited(_loadPage(ordinal, force: true));
        }
    }
  }

  /// D189/§3.14.11/D273: progress is chapter ordinal plus intra-chapter
  /// fraction on a continuous 0.0..1.0 scale; only a fine CFI is ever written.
  void _handleEpubScroll(double? fraction, String? cfi) {
    final resolved = fraction ?? _fractionFromFineCfi(cfi);
    if (resolved == null && (cfi == null || cfi.isEmpty)) return;
    final safeFraction = (resolved ?? 0.0).clamp(0.0, 1.0);
    final fineCfi =
        cfi != null && cfi.isNotEmpty && _fractionFromFineCfi(cfi) != null
        ? cfi
        : _composeFineCfi(
            cfi ?? _chapterCfiCache[_pageIndex] ?? _page?.locator,
            _pageIndex,
            safeFraction,
          );
    _epubFraction = safeFraction;
    _currentCfi = fineCfi;
    final count = widget.openResult.pageCount;
    _currentProgress = _epubProgress(
      _pageIndex,
      _epubFraction,
      count,
    ).clamp(0.0, 1.0);
    final now = DateTime.now();
    if (_lastEpubScrollUi == null ||
        now.difference(_lastEpubScrollUi!) >= _epubScrollFlushDelay) {
      _lastEpubScrollUi = now;
      if (mounted) setState(() {});
    }
    _epubProgressTimer?.cancel();
    _epubProgressTimer = Timer(_epubScrollFlushDelay, () {
      _epubProgressTimer = null;
      if (!mounted || _currentCfi.isEmpty) return;
      unawaited(
        _controller.bridge
            .updateProgress(_sessionId, _currentProgress, _currentCfi)
            .catchError((Object error) {
              _controller.log.failure(error, context: 'updateProgress');
            }),
      );
    });
  }

  /// D183/D249/D272/AC-216: append the next spine item to the continuous
  /// WebView document. Prefetch never writes progress to library.db.
  Future<void> _appendEpubSpine() async {
    if (!mounted || _epubAppendInFlight) return;
    if (_loading) {
      _pendingAppend = true;
      return;
    }
    final target = _pageIndex + 1;
    final count = widget.openResult.pageCount;
    if (count > 0 && target >= count) return;
    final viewId = _epubViewId;
    if (viewId == null) return;
    _epubAppendInFlight = true;
    setState(() => _loading = true);
    try {
      final page = await _controller.bridge.getPage(_sessionId, target);
      if (!mounted || !_embedEpubView) return;
      final html = _stripXmlProlog(page.data);
      if (html.isEmpty) return;
      final ok = await _invokeEpubAppend(
        viewId,
        html,
        largeChapter: utf8.encode(html).length > _maxInlineChannelBytes,
        chapterOrdinal: target,
      );
      if (!mounted) return;
      if (!ok) {
        setState(() {
          _error = const LocusUiError(
            'The next chapter could not be added. Reload to try again.',
            action: LocusErrorAction.reload,
            code: 'epub_append',
          );
        });
        return;
      }
      setState(() {
        _page = page;
        _pageIndex = target;
        _imageBytes = null;
        _currentCfi = page.locator;
        _epubFraction = 0.0;
        _currentProgress = _epubProgress(target, 0.0, count);
        _notice = LocusNotice.from(page.notice);
      });
      if (page.locator.isNotEmpty) _chapterCfiCache[target] = page.locator;
    } on Object catch (error) {
      if (!mounted) return;
      _controller.log.failure(error, context: 'epubAppend');
      setState(() {
        _error = const LocusUiError(
          'The next chapter could not be added. Reload to try again.',
          action: LocusErrorAction.reload,
          code: 'epub_append',
        );
      });
    } finally {
      _epubAppendInFlight = false;
      if (mounted) _clearLoading();
    }
  }

  Future<String?> _pushEpubHtmlRaw() async {
    final data = _page?.data;
    if (data == null || data.isEmpty) return null;
    return _stripXmlProlog(data);
  }

  /// D242/D261/D286/D309: loadHtml always carries the real chapterOrdinal;
  /// `index` is sent for Kotlin builds that still read the v1.1 argument name.
  /// D293/D311: chapter HTML is UTF-8, never Base64; large chapters carry an
  /// `assetPath` hint so Kotlin serves the body through VirtualAssetResolver.
  Future<void> _pushEpubHtml() async {
    final channel = _epubViewChannel;
    final html = await _pushEpubHtmlRaw();
    if (channel == null || html == null || html.isEmpty) return;
    try {
      final args = <String, dynamic>{
        'chapterOrdinal': _pageIndex,
        'index': _pageIndex,
      };
      if (utf8.encode(html).length <= _maxInlineChannelBytes) {
        args['html'] = html;
      } else {
        // D293/D311: no >768 KiB chapter HTML crosses Binder; Kotlin reads it from SeekableSource.
        args['assetPath'] = 'chapter/$_pageIndex';
      }
      await channel.invokeMethod<void>('loadHtml', args);
      await _applyEpubReadingMode(channel: channel);
      await _syncEpubViewStyle();
    } on Object catch (error) {
      _controller.log.failure(error, context: 'epubView.loadHtml');
      if (mounted) setState(() => _error = LocusUiError.from(error));
      _clearLoading();
    }
  }

  /// D323/D326: view-scoped reading gesture mode without chapter reload.
  Future<void> _applyEpubReadingMode({MethodChannel? channel}) async {
    final target = channel ?? _epubViewChannel;
    if (target == null || !_embedEpubView) return;
    try {
      await target.invokeMethod<void>('setReadingMode', <String, dynamic>{
        LocusMethods.argMode: _controller.readingMode.name,
      });
    } on Object catch (error) {
      _controller.log.failure(error, context: 'epubView.setReadingMode');
    }
  }

  /// D294/D295/D309: view-scoped theme and typography without chapter reload.
  Future<void> _syncEpubViewStyle() async {
    final channel = _epubViewChannel;
    if (channel == null) return;
    await _applyEpubTheme(channel: channel);
    await _applyEpubTypography(channel: channel);
  }

  String get _epubAccentHex => _controller.readingTheme == ReadingTheme.dark
      ? _controller.accent.darkHex
      : _controller.accent.bodyHex;

  Future<void> _applyEpubTheme({MethodChannel? channel}) async {
    final target = channel ?? _epubViewChannel;
    if (target == null || !_embedEpubView) return;
    try {
      await target.invokeMethod<void>('setReadingTheme', <String, dynamic>{
        'theme': _controller.readingTheme.name,
        'readingTheme': _controller.readingTheme.name,
        'accent': _epubAccentHex,
      });
    } on Object catch (error) {
      _controller.log.failure(error, context: 'epubView.setReadingTheme');
      if (mounted) setState(() => _error = LocusUiError.from(error));
    }
  }

  Future<void> _applyEpubTypography({MethodChannel? channel}) async {
    final target = channel ?? _epubViewChannel;
    if (target == null || !_embedEpubView) return;
    try {
      final scale = MediaQuery.textScalerOf(context).scale(1.0);
      await target.invokeMethod<void>('setTypography', <String, dynamic>{
        'fontSize': _controller.readingFontSize * scale,
        'lineHeight': _controller.readingLineHeight,
        'horizontalPadding': _controller.readingPadding,
      });
    } on Object catch (error) {
      _controller.log.failure(error, context: 'epubView.setTypography');
      if (mounted) setState(() => _error = LocusUiError.from(error));
    }
  }

  Future<bool> _invokeEpubAppend(
    int viewId,
    String html, {
    bool largeChapter = false,
    int chapterOrdinal = 0,
  }) async {
    final bridge = _controller.bridge;
    if (!largeChapter && bridge is EpubAppendBridge) {
      return (bridge as EpubAppendBridge).epubAppend(viewId, html);
    }
    final args = <String, dynamic>{
      LocusMethods.argViewId: viewId,
      'chapterOrdinal': chapterOrdinal,
    };
    if (largeChapter) {
      args['assetPath'] = 'chapter/$chapterOrdinal';
    } else {
      args['html'] = html;
    }
    final map = await _bridgeChannel.invokeMapMethod<String, dynamic>(
      LocusMethods.epubAppend,
      args,
    );
    return map?['ok'] as bool? ?? false;
  }

  Future<bool> _invokeEpubJumpCfi(int viewId, String cfi) async {
    final bridge = _controller.bridge;
    if (bridge is EpubJumpCfiBridge) {
      return (bridge as EpubJumpCfiBridge).epubJumpCfi(viewId, cfi);
    }
    final map = await _bridgeChannel.invokeMapMethod<String, dynamic>(
      LocusMethods.epubJumpCfi,
      <String, dynamic>{
        LocusMethods.argViewId: viewId,
        LocusMethods.argCfi: cfi,
      },
    );
    return map?['ok'] as bool? ?? false;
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

  // --- D323/D324/D325/D340: reading modes, prefetch cache, continuous list ---

  Future<void> _setReadingMode(LocusReadingMode mode) async {
    if (_controller.readingMode == mode) return;
    await _controller.setReadingMode(mode);
    if (!mounted) return;
    _resetPagedCaches();
    if (_embedEpubView) unawaited(_applyEpubReadingMode());
    setState(() {});
    _restartAutoHide();
  }

  void _resetPagedCaches() {
    _prefetched.clear();
    _prefetching.clear();
    _continuousGeneration++;
    _continuousEntries.clear();
    _continuousRequested.clear();
    _continuousDesired.clear();
    _continuousFailed.clear();
    _continuousCenter = 0;
    _continuousInFlight = null;
    _continuousPumpScheduled = false;
    _continuousHeights.clear();
    _continuousJumpPending = false;
    _pendingContinuousFraction = 0.0;
    if (_continuousScroll.hasClients) {
      runCatchingJump();
    }
  }

  void runCatchingJump() {
    try {
      _continuousScroll.jumpTo(0);
    } on Object {
      // Scroll position resets on next build when the list is reattached.
    }
  }

  void _cachePrefetched(int index, _CachedPage entry) {
    if (!_isImageFormat) return;
    _prefetched[index] = entry;
    while (_prefetched.length > _prefetchLimit) {
      int? victim;
      for (final key in _prefetched.keys) {
        if (key != _pageIndex && key != index) {
          victim = key;
          break;
        }
      }
      if (victim == null) break;
      _prefetched.remove(victim);
    }
  }

  void _prefetchAdjacent() {
    if (!_isImageFormat) return;
    final count = _pageCount;
    for (final target in <int>[_pageIndex - 1, _pageIndex + 1]) {
      if (target < 0 || (count > 0 && target >= count)) continue;
      if (_prefetched.containsKey(target) || _prefetching.contains(target)) {
        continue;
      }
      _prefetching.add(target);
      unawaited(() async {
        try {
          final page = await _controller.bridge.getPage(_sessionId, target);
          if (!mounted || !_isImageFormat) return;
          Uint8List? bytes;
          if (page.kind == 'image') {
            try {
              bytes = base64Decode(page.data);
            } on FormatException {
              bytes = null;
            }
          }
          _cachePrefetched(target, _CachedPage(page, bytes));
        } on Object {
          // Prefetch is best-effort; the visible page path reports real errors.
        } finally {
          _prefetching.remove(target);
        }
      }());
    }
  }

  void _applyCachedPage(int index, _CachedPage cached) {
    _loadEpoch++;
    _pendingPageIndex = null;
    _pendingAppend = false;
    _resetZoom();
    final page = cached.page;
    setState(() {
      _page = page;
      _pageIndex = index;
      _imageBytes = cached.bytes;
      _loading = false;
      _error = null;
      _currentCfi = page.locator;
      _epubFraction = 0.0;
      _currentProgress = page.progress.clamp(0.0, 1.0);
      if (page.locator.isNotEmpty) _chapterCfiCache[index] = page.locator;
    });
    _cachePrefetched(index, cached);
    unawaited(
      _controller.bridge
          .updateProgress(_sessionId, page.progress, page.locator)
          .catchError((Object error) {
            _controller.log.failure(error, context: 'updateProgress');
          }),
    );
    unawaited(_seedBookmarked());
    _prefetchAdjacent();
  }

  double get _continuousWidth {
    if (_viewportSize.width > 0) return _viewportSize.width;
    return math.max(1.0, MediaQuery.sizeOf(context).width);
  }

  double _continuousHeightFor(int index, PageResult? page) {
    final existing = _continuousHeights[index];
    if (page == null && existing != null) return existing;
    final width = _continuousWidth;
    final double height;
    if (page != null &&
        page.kind == 'image' &&
        page.width > 0 &&
        page.height > 0) {
      height = width * page.height / page.width;
    } else if (page != null) {
      height = math.max(width * 1.1, 520.0);
    } else {
      height = existing ?? width * 1.4;
    }
    _continuousHeights[index] = height;
    return height;
  }

  void _scheduleEnsureContinuous(int index) {
    if (index < 0 || (_pageCount > 0 && index >= _pageCount)) return;
    if (_continuousEntries.containsKey(index)) return;
    _continuousRequested.add(index);
    _scheduleContinuousPump();
  }

  void _scheduleContinuousPump() {
    if (_continuousPumpScheduled || _continuousInFlight != null) return;
    _continuousPumpScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _continuousPumpScheduled = false;
      if (mounted) _pumpContinuousPages();
    });
  }

  void _pumpContinuousPages() {
    if (!mounted ||
        _loading ||
        _page == null ||
        _continuousInFlight != null ||
        !_readingModeVertical ||
        !(_isImageFormat || _isTextFormat)) {
      return;
    }
    _continuousRequested.removeWhere(
      (int i) => (i - _continuousCenter).abs() > 4,
    );
    final candidates = <int>{..._continuousDesired, ..._continuousRequested};
    for (var i = _continuousCenter - 2; i <= _continuousCenter + 2; i++) {
      candidates.add(i);
    }
    final ordered =
        candidates
            .where(
              (int i) =>
                  i >= 0 &&
                  (_pageCount <= 0 || i < _pageCount) &&
                  !_continuousEntries.containsKey(i) &&
                  !_continuousFailed.contains(i),
            )
            .toList()
          ..sort((int a, int b) {
            final da = (a - _continuousCenter).abs();
            final db = (b - _continuousCenter).abs();
            if (da != db) return da.compareTo(db);
            return a.compareTo(b);
          });
    if (ordered.isEmpty) {
      _continuousRequested.removeWhere(
        (int i) => (i - _continuousCenter).abs() > 4,
      );
      return;
    }
    final index = ordered.first;
    _continuousRequested.remove(index);
    _continuousInFlight = index;
    unawaited(_loadContinuousPage(index));
  }

  Future<void> _loadContinuousPage(int index) async {
    final generation = _continuousGeneration;
    try {
      final page = await _controller.bridge.getPage(_sessionId, index);
      if (!mounted || generation != _continuousGeneration) return;
      if ((index - _continuousCenter).abs() > 3 &&
          !_continuousDesired.contains(index)) {
        return;
      }
      Uint8List? bytes;
      if (page.kind == 'image') {
        try {
          bytes = base64Decode(page.data);
        } on FormatException {
          bytes = null;
        }
      }
      if (!mounted || generation != _continuousGeneration) return;
      final entry = _CachedPage(page, bytes);
      _continuousFailed.remove(index);
      setState(() {
        _continuousEntries[index] = entry;
        _continuousHeights[index] = _continuousHeightFor(index, page);
        _evictContinuousEntries(keep: index);
      });
    } on Object catch (error) {
      if (mounted) {
        _continuousFailed.add(index);
        _controller.log.failure(error, context: 'getPage');
      }
    } finally {
      if (_continuousInFlight == index) _continuousInFlight = null;
      if (mounted && generation == _continuousGeneration) {
        _scheduleContinuousPump();
      }
    }
  }

  void _evictContinuousEntries({int? keep}) {
    if (_continuousEntries.length <= 10) return;
    final protected = <int>{
      ?keep,
      ..._continuousDesired,
      _pageIndex,
      _continuousCenter,
      _continuousCenter - 1,
      _continuousCenter + 1,
      _continuousCenter - 2,
      _continuousCenter + 2,
    };
    final candidates =
        _continuousEntries.keys
            .where((int k) => !protected.contains(k))
            .toList()
          ..sort(
            (int a, int b) => (b - _continuousCenter).abs().compareTo(
              (a - _continuousCenter).abs(),
            ),
          );
    for (final key in candidates) {
      if (_continuousEntries.length <= 10) break;
      _continuousEntries.remove(key);
    }
  }

  void _onContinuousScroll() {
    if (!_readingModeVertical || !_continuousScroll.hasClients) return;
    if (_continuousSyncScheduled || _pageCount <= 0) return;
    _continuousSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _continuousSyncScheduled = false;
      if (mounted) _syncContinuousVisibility();
    });
  }

  void _syncContinuousVisibility() {
    if (!mounted || !_continuousScroll.hasClients || _pageCount <= 0) return;
    final position = _continuousScroll.position;
    final offset = position.pixels;
    final loc = _continuousLocation(offset);
    final centerLoc = _continuousLocation(
      offset + position.viewportDimension * 0.5,
    );
    final index = loc.index;
    if (_continuousCenter != centerLoc.index) {
      _continuousFailed.removeWhere((int i) => (i - centerLoc.index).abs() > 3);
    }
    _continuousCenter = centerLoc.index;
    _continuousDesired
      ..clear()
      ..addAll(<int>[
        for (var i = _continuousCenter - 2; i <= _continuousCenter + 2; i++)
          if (i >= 0 && i < _pageCount) i,
      ]);
    _continuousRequested.removeWhere(
      (int i) => (i - _continuousCenter).abs() > 4,
    );
    final entry = _continuousEntries[index];
    final page = entry?.page;
    final progress = _continuousProgress(index, loc.fraction);
    final changed =
        index != _pageIndex ||
        (page != null && _page?.locator != page.locator) ||
        (progress - _currentProgress).abs() > 0.0005;
    if (changed) {
      setState(() {
        _pageIndex = index;
        _currentProgress = progress;
        if (page != null) {
          _page = page;
          _imageBytes = entry?.bytes;
          _currentCfi = page.locator;
          if (page.locator.isNotEmpty) _chapterCfiCache[index] = page.locator;
        }
      });
      final locator = page == null
          ? ''
          : _locatorWithFraction(page.locator, loc.fraction);
      if (locator.isNotEmpty) {
        unawaited(
          _controller.bridge
              .updateProgress(_sessionId, progress, locator)
              .catchError((Object error) {
                _controller.log.failure(error, context: 'updateProgress');
              }),
        );
        unawaited(_seedBookmarked());
      }
    }
    _scheduleContinuousPump();
  }

  void _scrollContinuousToPage(int target, {double fraction = 0.0}) {
    if (!mounted || _pageCount <= 0) return;
    final safeTarget = target.clamp(0, _pageCount - 1);
    final safeFraction = fraction.clamp(0.0, 1.0);
    var offset = 0.0;
    for (var i = 0; i < safeTarget; i++) {
      offset += _continuousHeightFor(i, null);
    }
    offset += safeFraction * _continuousHeightFor(safeTarget, null);
    _continuousCenter = safeTarget;
    _continuousDesired
      ..clear()
      ..addAll(<int>[
        for (var i = safeTarget - 2; i <= safeTarget + 2; i++)
          if (i >= 0 && i < _pageCount) i,
      ]);
    _scheduleEnsureContinuous(safeTarget);
    if (_continuousScroll.hasClients) {
      final max = _continuousScroll.position.maxScrollExtent;
      final targetOffset = offset.clamp(0.0, max > 0 ? max : offset);
      _continuousScroll.jumpTo(targetOffset);
    }
    final entry = _continuousEntries[safeTarget];
    final progress = _continuousProgress(safeTarget, safeFraction);
    setState(() {
      _pageIndex = safeTarget;
      _currentProgress = progress;
      if (entry != null) {
        _page = entry.page;
        _imageBytes = entry.bytes;
        _currentCfi = entry.page.locator;
        if (entry.page.locator.isNotEmpty) {
          _chapterCfiCache[safeTarget] = entry.page.locator;
        }
      }
    });
    if (entry != null) {
      final locator = _locatorWithFraction(entry.page.locator, safeFraction);
      unawaited(
        _controller.bridge
            .updateProgress(_sessionId, progress, locator)
            .catchError((Object error) {
              _controller.log.failure(error, context: 'updateProgress');
            }),
      );
      unawaited(_seedBookmarked());
    }
    _scheduleContinuousPump();
  }

  void _scrollContinuousScreenful(int delta) {
    if (!_continuousScroll.hasClients) return;
    final position = _continuousScroll.position;
    final target = (position.pixels + delta * position.viewportDimension).clamp(
      0.0,
      position.maxScrollExtent,
    );
    position.jumpTo(target);
  }

  Widget _buildContinuousContent(LocusTokens tokens) {
    final count = _pageCount;
    if (count <= 0) {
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
    if (!_continuousJumpPending && _continuousEntries.containsKey(_pageIndex)) {
      _continuousJumpPending = true;
      final restoreFraction = _pendingContinuousFraction;
      _pendingContinuousFraction = 0.0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _scrollContinuousToPage(_pageIndex, fraction: restoreFraction);
        }
      });
    }
    final textStyle =
        Theme.of(context).textTheme.bodyLarge?.copyWith(
          fontFamily: 'serif',
          fontFamilyFallback: const <String>['Noto Serif', 'Georgia'],
          fontSize: _controller.readingFontSize,
          height: _controller.readingLineHeight,
          color: tokens.onPage,
        ) ??
        TextStyle(
          fontFamily: 'serif',
          fontSize: _controller.readingFontSize,
          height: _controller.readingLineHeight,
          color: tokens.onPage,
        );
    final continuousList = ListView.builder(
      controller: _continuousScroll,
      physics: const AlwaysScrollableScrollPhysics(),
      cacheExtent: 900,
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewPaddingOf(context).bottom + 16,
      ),
      itemCount: count,
      itemBuilder: (BuildContext context, int index) {
        final entry = _continuousEntries[index];
        if (entry == null) {
          _scheduleEnsureContinuous(index);
          return SizedBox(
            height: _continuousHeightFor(index, null),
            child: Center(
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: tokens.accentOnSurface,
                  backgroundColor: tokens.progressTrack,
                ),
              ),
            ),
          );
        }
        if (entry.page.kind == 'image' && entry.bytes != null) {
          return SizedBox(
            width: double.infinity,
            height: _continuousHeightFor(index, entry.page),
            child: Image.memory(
              entry.bytes!,
              fit: BoxFit.fitWidth,
              width: double.infinity,
              height: double.infinity,
              gaplessPlayback: true,
              semanticLabel: 'Page ${index + 1}',
            ),
          );
        }
        return Padding(
          padding: EdgeInsets.fromLTRB(
            _controller.readingPadding,
            16,
            _controller.readingPadding,
            4,
          ),
          child: Semantics(
            label: 'Page ${index + 1} text',
            child: SelectableText(entry.page.data, style: textStyle),
          ),
        );
      },
    );
    if (!_isTextFormat) return continuousList;
    // D384: keep the status-bar gutter sticky outside the list; the first
    // item's 16dp top padding completes the inset plus 16dp text clearance.
    return Padding(
      padding: EdgeInsets.only(top: MediaQuery.viewPaddingOf(context).top),
      child: continuousList,
    );
  }

  // --- D187/D222: zoom, pan, and deterministic gesture arbitration -----------

  void _onZoomChanged() {
    if (!mounted) return;
    final scale = _zoomController.value.getMaxScaleOnAxis().clamp(
      _minZoom,
      _maxZoom,
    );
    final previous = _zoomScale;
    _zoomScale = scale;
    if (scale <= _minZoom) {
      _zoomImageBytes = null;
      _renderedScale = _minZoom;
    }
    if (scale >= _maxZoom && previous < _maxZoom) {
      _announceZoomBoundary('Maximum zoom 4x');
    } else if (scale <= _minZoom && previous > _minZoom) {
      _announceZoomBoundary('Minimum zoom 1x');
    }
    _scheduleZoomRender();
    setState(() {});
  }

  void _announceZoomBoundary(String message) {
    setState(() => _zoomBoundaryMessage = message);
    _zoomBoundaryTimer?.cancel();
    _zoomBoundaryTimer = Timer(_boundaryAnnouncementDuration, () {
      _zoomBoundaryTimer = null;
      if (!mounted) return;
      setState(() => _zoomBoundaryMessage = null);
    });
  }

  /// D187/D188: reset pan offset and zoom on page turn or format change.
  void _resetZoom({bool announce = false}) {
    _zoomRenderTimer?.cancel();
    _zoomRenderEpoch++;
    _zoomController.value = Matrix4.identity();
    _zoomScale = _minZoom;
    _renderedScale = _minZoom;
    _zoomImageBytes = null;
    _panActive = false;
    if (announce) _announceZoomBoundary('Zoom reset to 1x');
  }

  void _setZoom(double next) {
    if (!_zoomEnabled) return;
    final scale = next.clamp(_minZoom, _maxZoom);
    final previous = _zoomScale;
    final translation = _zoomController.value.storage;
    final ratio = previous > 0 ? scale / previous : 1.0;
    _zoomController.value = _zoomMatrix(
      scale,
      tx: translation[12] * ratio,
      ty: translation[13] * ratio,
    );
    if (scale >= _maxZoom && previous < _maxZoom) {
      _announceZoomBoundary('Maximum zoom 4x');
    } else if (scale <= _minZoom && previous > _minZoom) {
      _announceZoomBoundary('Minimum zoom 1x');
    }
  }

  Matrix4 _zoomMatrix(double scale, {double tx = 0, double ty = 0}) =>
      Matrix4.fromList(<double>[
        scale, 0, 0, 0, //
        0, scale, 0, 0, //
        0, 0, 1, 0, //
        tx, ty, 0, 1, //
      ]);

  /// §3.14.17/AC-362: TalkBack pan actions move the zoomed page content.
  void _panByContent(double dx, double dy) {
    if (!_zoomEnabled || _zoomScale <= _minZoom) return;
    final storage = _zoomController.value.storage;
    final maxX = (_viewportSize.width * (_zoomScale - 1.0) / 2).clamp(0.0, 1e6);
    final maxY = (_viewportSize.height * (_zoomScale - 1.0) / 2).clamp(
      0.0,
      1e6,
    );
    final x = (storage[12] + dx).clamp(-maxX, maxX);
    final y = (storage[13] + dy).clamp(-maxY, maxY);
    _zoomController.value = _zoomMatrix(_zoomScale, tx: x, ty: y);
  }

  void _scheduleZoomRender() {
    if (!_zoomEnabled || _zoomScale <= 1.01 || _page == null) return;
    if ((_renderedScale - _zoomScale).abs() < 0.15) return;
    _zoomRenderTimer?.cancel();
    _zoomRenderTimer = Timer(_zoomRenderDebounce, () {
      _zoomRenderTimer = null;
      unawaited(_requestZoomRender());
    });
  }

  /// D188/D222/AC-236..238: on-demand bounded re-render via
  /// LocusMethods.pageAtScale; decoded bytes stay in memory only.
  Future<void> _requestZoomRender() async {
    if (!_zoomEnabled || !mounted || _loading || _zoomScale <= _minZoom) {
      return;
    }
    final epoch = _zoomRenderEpoch;
    final scale = _zoomScale.clamp(_minZoom, _maxZoom);
    final pageIndex = _pageIndex;
    try {
      final page = await _controller.bridge.getPageAtScale(
        _sessionId,
        pageIndex,
        scale,
      );
      if (!mounted || epoch != _zoomRenderEpoch || pageIndex != _pageIndex) {
        return;
      }
      if (page.kind != 'image' || page.data.isEmpty) return;
      // D293/D311: a large zoomed bitmap must arrive via a native texture or
      // ashmem/shared buffer, never as a large Base64 MethodChannel reply.
      if (page.data.length > (_maxInlineChannelBytes * 4) ~/ 3 + 8) {
        throw const LocusBridgeException(
          'Higher-resolution page exceeded the safe channel limit.',
          code: 'PAYLOAD_TOO_LARGE',
        );
      }
      final bytes = base64Decode(page.data);
      if (!mounted || epoch != _zoomRenderEpoch) return;
      final notice = LocusNotice.from(page.notice);
      setState(() {
        _zoomImageBytes = bytes;
        _renderedScale = scale;
        _error = null;
        if (!notice.isEmpty) _notice = notice;
      });
    } on Object catch (error) {
      if (!mounted || epoch != _zoomRenderEpoch) return;
      _controller.log.failure(error, context: 'pageAtScale');
      // D34/§3.14.14: retry/reset copy never blames the user.
      setState(() {
        _error = const LocusUiError(
          'Higher-resolution page could not load. Retry zoom or reset to 1x.',
          action: LocusErrorAction.none,
          actionLabel: 'Reset zoom',
          code: 'zoom_decode',
        );
      });
    }
  }

  void _onPointerDown(PointerDownEvent event) {
    if (_overlayPointers.remove(event.pointer)) return;
    _activePointers[event.pointer] = event.localPosition;
    _pendingTapTimer?.cancel();
    if (_activePointers.length >= 2) {
      _pinchActive = true;
      _swipeActive = false;
      _singleStart = null;
      return;
    }
    _singlePointerId = event.pointer;
    _singleStart = event.localPosition;
    _singleStartDx = 0;
    _singleMoved = false;
    _swipeActive = false;
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (_overlayPointers.contains(event.pointer) ||
        !_activePointers.containsKey(event.pointer)) {
      return;
    }
    _activePointers[event.pointer] = event.localPosition;
    if (_pinchActive || _activePointers.length >= 2) return;
    final start = _singleStart;
    if (start == null || event.pointer != _singlePointerId) return;
    final dx = event.localPosition.dx - start.dx;
    final dy = event.localPosition.dy - start.dy;
    _singleStartDx = dx;
    if (dx.abs() > _tapSlop || dy.abs() > _tapSlop) _singleMoved = true;
    if (_zoomEnabled && _zoomScale > _minZoom) {
      // D396: only movement beyond touch slop is a pan, so a stationary
      // center tap still toggles the toolbar while zoomed.
      if (_singleMoved) _panActive = true;
      return;
    }
    if (dx.abs() > _swipeSlop && dx.abs() > dy.abs()) {
      _swipeActive = true;
    }
  }

  void _onPointerUp(PointerUpEvent event) {
    if (_overlayPointers.remove(event.pointer)) return;
    if (!_activePointers.containsKey(event.pointer)) return;
    final wasPinch = _pinchActive || _activePointers.length >= 2;
    final dx = _singleStartDx;
    final wasSwipe = _swipeActive;
    final wasPan = _panActive;
    final moved = _singleMoved;
    _activePointers.remove(event.pointer);
    if (_activePointers.isEmpty) {
      _pinchActive = false;
      _panActive = false;
      _swipeActive = false;
      _singleStart = null;
      _singlePointerId = null;
      _singleStartDx = 0;
      _singleMoved = false;
    }
    if (wasPinch) return;
    final decision = resolveReaderGesture(
      multiTouch: wasPinch,
      scrubberDragging: _scrubberDragging,
      zoomEnabled: _zoomEnabled,
      zoomScale: _zoomScale,
      horizontalDrag: wasSwipe,
    );
    if (decision == ReaderGesture.pageTurn) {
      _turnPage(dx < 0 ? 1 : -1);
      return;
    }
    // D396: pan arbitration blocks taps only when the pointer actually moved;
    // a stationary center tap still toggles the toolbar above 1x zoom.
    if (wasPan || moved) return;

    final now = DateTime.now();
    final position = event.localPosition;
    final isDouble =
        _zoomEnabled &&
        _zoomScale > _minZoom &&
        _lastTapAt != null &&
        now.difference(_lastTapAt!) <= _doubleTapTimeout &&
        _lastTapPosition != null &&
        (position - _lastTapPosition!).distance <= _doubleTapSlop;
    _pendingTapTimer?.cancel();
    if (isDouble) {
      _lastTapAt = null;
      _lastTapPosition = null;
      _resetZoom(announce: true);
      return;
    }
    _lastTapAt = now;
    _lastTapPosition = position;
    final width = _viewportSize.width;
    if (_zoomEnabled && _zoomScale > _minZoom) {
      _pendingTapTimer = Timer(_doubleTapTimeout, () {
        _pendingTapTimer = null;
        if (mounted) _handleTapUp(position, width);
      });
    } else {
      _handleTapUp(position, width);
    }
  }

  void _onPointerCancel(PointerCancelEvent event) {
    _overlayPointers.remove(event.pointer);
    _activePointers.remove(event.pointer);
    _pendingTapTimer?.cancel();
    if (_activePointers.isEmpty) {
      _pinchActive = false;
      _panActive = false;
      _swipeActive = false;
      _singleStart = null;
      _singlePointerId = null;
      _singleStartDx = 0;
      _singleMoved = false;
    }
  }

  /// D24/§3.14.2: edge taps and horizontal swipes turn pages at 1x; above 1x
  /// they pan, and on EPUB Dart tap/swipe handling is disabled (native forwards).
  void _handleTapUp(Offset localPosition, double width) {
    if (_embedEpubView || width <= 0) return;
    if (_zoomScale > _minZoom) {
      final fraction = localPosition.dx / width;
      if (fraction >= _tapBandLeft && fraction <= _tapBandRight) {
        _toggleToolbar();
      } else if (_zoomEnabled) {
        // AUD-12/AC-233: edge taps pan the zoomed page instead of turning it.
        final step = width * 0.25;
        _panByContent(fraction < _tapBandLeft ? step : -step, 0);
        _restartAutoHide();
      }
      return;
    }
    final fraction = localPosition.dx / width;
    if (fraction < _tapBandLeft) {
      if (!_readingModeVertical) {
        _turnPage(-1);
        _restartAutoHide();
      }
    } else if (fraction > _tapBandRight) {
      if (!_readingModeVertical) {
        _turnPage(1);
        _restartAutoHide();
      }
    } else {
      _toggleToolbar();
    }
  }

  void _turnPage(int delta) {
    if (_scrubberJumpInFlight || _embedEpubView) return;
    if (_zoomEnabled && _zoomScale > _minZoom) return;
    if (_readingModeVertical && _isTextFormat) {
      _scrollContinuousScreenful(delta);
      _restartAutoHide();
      return;
    }
    if (_readingModeVertical && _isImageFormat) {
      _scrollContinuousToPage((_pageIndex + delta).clamp(0, _pageCount - 1));
      _restartAutoHide();
      return;
    }
    final target = (_pendingPageIndex ?? _pageIndex) + delta;
    if (target < 0) return;
    final count = widget.openResult.pageCount;
    if (count > 0 && target >= count) return;
    _resetZoom();
    final cached = _isImageFormat ? _prefetched[target] : null;
    if (cached != null) {
      _applyCachedPage(target, cached);
      _restartAutoHide();
      return;
    }
    unawaited(_loadPage(target));
    _restartAutoHide();
  }

  int get _pageCount => widget.openResult.pageCount;

  // --- D185/D189/D199/D202/§3.14.11: scrubber -------------------------------

  void _onScrubberChanged(double value) {
    if (_loading || _scrubberJumpInFlight || !mounted) return;
    _restartAutoHide();
    _scrubberDragging = true;
    _scrubberPending = value.clamp(0.0, 1.0);
    _scrubberJumpTimer?.cancel();
    _scrubberJumpTimer = Timer(_scrubberJumpDebounce, () {
      _scrubberJumpTimer = null;
      _scrubberDragging = false;
      final pending = _scrubberPending;
      _scrubberPending = null;
      if (pending != null && mounted) unawaited(_seekProgress(pending));
    });
  }

  /// AC-335/336: scrubber jumps use the fixed-viewport overlay and block
  /// re-drag while in flight.
  Future<void> _seekProgress(double value) async {
    final target = value.clamp(0.0, 1.0);
    if (_isEpub) {
      await _jumpToEpubProgress(target);
      return;
    }
    final count = widget.openResult.pageCount;
    if (count <= 0) return;
    final index = (target * (count - 1)).round().clamp(0, count - 1);
    if (index == _pageIndex) return;
    _resetZoom();
    if (_readingModeVertical && (_isImageFormat || _isTextFormat)) {
      _scrollContinuousToPage(index);
      return;
    }
    await _loadPage(index);
  }

  /// D189/§3.14.11/D303/AC-318: map a drag position to chapter ordinal plus
  /// intra-chapter fraction and restore the fine CFI after the target section loads.
  Future<void> _jumpToEpubProgress(double target) async {
    if (_scrubberJumpInFlight || !mounted) return;
    final count = widget.openResult.pageCount;
    if (count <= 0) return;
    final position = target.clamp(0.0, 1.0) * count;
    final chapter = math.min(count - 1, position.floor());
    final fraction = (position - chapter).clamp(0.0, 1.0);
    var base = _chapterCfiCache[chapter];
    if (base == null && _embedEpubView) {
      // D303: obtain the canonical raw-itemref /6 step instead of guessing from linear ordinal.
      try {
        final target = await _controller.bridge.getPage(_sessionId, chapter);
        if (!mounted) return;
        if (target.locator.isNotEmpty) {
          base = target.locator;
          _chapterCfiCache[chapter] = target.locator;
        }
      } on Object catch (error) {
        if (!mounted) return;
        _controller.log.failure(error, context: 'epubJumpCfi');
        setState(
          () => _notice = const LocusNotice(
            'This chapter position cannot be jumped to yet.',
            NoticeKind.generic,
          ),
        );
        return;
      }
    }
    final cfi = _composeFineCfi(base ?? _page?.locator, chapter, fraction);
    final previousIndex = _pageIndex;
    final previousFraction = _epubFraction;
    final previousCfi = _currentCfi;
    final previousProgress = _currentProgress;
    setState(() => _scrubberJumpInFlight = true);
    _pendingRestoreCfi = cfi;
    try {
      final needsLoad = chapter != _pageIndex || _loading;
      if (needsLoad) {
        // UXL-05/D303: load the target spine so section[data-spine] exists
        // before epubJumpCfi targets it; never discard this chapter request.
        await _loadPage(chapter, force: true);
        if (!mounted) return;
      }
      if (_embedEpubView) {
        if (!needsLoad) {
          await _flushPendingCfiRestore();
        }
        // When needsLoad is true, _loadPage already waited for onPageFinished
        // and flushed the pending fine CFI.
      } else {
        await _applyNativeCfiRestore(cfi, chapter);
      }
      if (mounted) setState(() => _notice = null);
    } on Object catch (error) {
      if (!mounted) return;
      _controller.log.failure(error, context: 'epubJumpCfi');
      setState(() {
        _pageIndex = previousIndex;
        _epubFraction = previousFraction;
        _currentCfi = previousCfi;
        _currentProgress = previousProgress;
        _notice = const LocusNotice(
          'This chapter position cannot be jumped to yet.',
          NoticeKind.generic,
        );
      });
    } finally {
      _pendingRestoreCfi = null;
      if (mounted) {
        setState(() => _scrubberJumpInFlight = false);
        _clearLoading();
      }
    }
  }

  String _scrubberSemanticsLabel() {
    final count = widget.openResult.pageCount;
    if (_isEpub && count > 0) {
      return 'Reading progress, chapter ${_pageIndex + 1} of $count, '
          '${(_epubFraction * 100).round()}% in chapter';
    }
    if (count > 0) {
      return 'Reading progress, page ${_pageIndex + 1} of $count';
    }
    return 'Reading progress';
  }

  double _scrubberStep() {
    final count = widget.openResult.pageCount;
    if (_isEpub) return count > 0 ? 1.0 / count : 0.05;
    return count > 1 ? 1.0 / (count - 1) : 1.0;
  }

  void _handleErrorAction(LocusErrorAction action) {
    _restartAutoHide();
    if (_error?.code == 'zoom_decode') {
      _error = null;
      _resetZoom(announce: true);
      return;
    }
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

  /// D251/D252/D292: a per-chapter labeled bookmark carries its chapter ordinal
  /// and intra-chapter fraction in `note` and its fine CFI in `locator`.
  String _bookmarkLabel() => _isEpub
      ? 'Chapter ${_pageIndex + 1} · ${(_epubFraction * 100).round()}%'
      : 'Page ${_pageIndex + 1}';

  Future<void> _toggleBookmark() async {
    final rawLocator = _currentCfi.isNotEmpty
        ? _currentCfi
        : (_page?.locator ?? widget.openResult.locator);
    final locator = _isEpub
        ? _composeFineCfi(rawLocator, _pageIndex, _epubFraction)
        : rawLocator;
    final label = _bookmarkLabel();
    try {
      final saved = await _controller.bridge.toggleBookmark(
        _sessionId,
        locator,
        note: label,
      );
      if (!mounted) return;
      setState(() {
        _bookmarked = saved;
        if (_isEpub) {
          if (saved) {
            _chapterBookmarks.removeWhere((b) => b.locator == locator);
            _chapterBookmarks.add(
              ChapterBookmark(
                locator: locator,
                label: label,
                chapterOrdinal: _pageIndex,
                fraction: _epubFraction,
              ),
            );
          } else {
            _chapterBookmarks.removeWhere((b) => b.locator == locator);
          }
        }
      });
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
      for (final entry in entries) {
        final ordinal = _chapterOrdinalFromCfi(entry.locator);
        if (ordinal != null) _chapterCfiCache[ordinal] = entry.locator;
      }
      await showTocSheet(
        context,
        entries,
        _jumpToLocator,
        tokens: _tokens,
        bookmarks: List<ChapterBookmark>.unmodifiable(_chapterBookmarks),
        onSelectBookmark: _jumpToBookmark,
      );
    } on Object catch (error) {
      _controller.log.failure(error, context: 'getToc');
      if (mounted) setState(() => _error = LocusUiError.from(error));
    } finally {
      if (mounted) setState(() => _tocLoading = false);
    }
  });

  /// D252: labeled chapter bookmarks restore their exact fine CFI and fraction.
  Future<void> _jumpToBookmark(ChapterBookmark bookmark) async {
    final count = widget.openResult.pageCount;
    if (count > 0 && bookmark.chapterOrdinal >= count) return;
    await _jumpToEpubProgress(
      _epubProgress(bookmark.chapterOrdinal, bookmark.fraction, count),
    );
  }

  /// D20/D71/D272: page indices, CFIs and character offsets all resolve through
  /// the bridge; a TOC jump never overwrites progress with a chapter-start CFI.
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
      final fine = _isEpub && _fractionFromFineCfi(entry.locator) != null
          ? _composeFineCfi(
              entry.locator,
              index,
              _fractionFromFineCfi(entry.locator)!,
            )
          : null;
      if (fine != null && _chapterOrdinalFromCfi(fine) == index) {
        _pendingRestoreCfi = fine;
      }
      _resetZoom();
      await _loadPage(index);
      if (fine != null && !_embedEpubView && mounted) {
        await _applyNativeCfiRestore(fine, index);
      }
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
        final locator = _currentCfi.isNotEmpty
            ? _currentCfi
            : (_page?.locator ?? widget.openResult.locator);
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

  /// D251/D292: literal in-chapter search scoped to the active chapter's
  /// sanitized text; never queries other chapters or raw XHTML markup.
  String _activeChapterText() {
    final page = _page;
    if (page == null || page.kind == 'image') return '';
    if (_isEpub) {
      return parseEpubBlocks(page.data).map((b) => b.text).join('\n\n');
    }
    return page.data;
  }

  Future<void> _openChapterSearch() => _presentSheet(
    () => showChapterSearchSheet(
      context,
      chapterText: _activeChapterText(),
      tokens: _tokens,
      onQueryChanged: (query) {
        if (_embedEpubView) {
          unawaited(
            _epubViewChannel?.invokeMethod<void>(
              'setSearchQuery',
              <String, dynamic>{'query': query},
            ),
          );
        }
      },
    ),
  );

  Future<void> _openModeSheet() => _presentSheet(
    () => showReaderModeSheet(
      context,
      _controller.readingMode,
      (LocusReadingMode mode) => unawaited(_setReadingMode(mode)),
      tokens: _tokens,
    ),
  );

  Future<void> _openReaderSettingsSheet() => _presentSheet(
    () => showReaderSettingsSheet(
      context,
      tokens: _tokens,
      progress: _displayProgress,
      isEpub: _isEpub,
      nativeEpubView: _useNativeEpubView,
      readingFontSizeVisible: _isEpub || _isTextFormat,
      readingFontSize: _controller.readingFontSize,
      showEpubTypography: _isEpub || _isTextFormat,
      epubLineHeight: _controller.readingLineHeight,
      onEpubLineHeightChange: (double height) =>
          unawaited(_controller.setReadingLineHeight(height)),
      onReadingFontSizeChange: (double size) =>
          unawaited(_controller.setReadingFontSize(size)),
      readingPadding: _controller.readingPadding,
      onReadingPaddingChange: _isEpub || _isTextFormat
          ? (double padding) =>
                unawaited(_controller.setReadingPadding(padding))
          : null,
      onNativeEpubViewChange: (bool value) => setState(() {
        _useNativeEpubView = value;
        if (!value) {
          _epubViewChannel?.setMethodCallHandler(null);
          _epubViewChannel = null;
          _epubViewId = null;
        }
      }),
      onSearchChapter: _isEpub ? () => unawaited(_openChapterSearch()) : null,
      onScrub: _onScrubberChanged,
      zoom: _zoomEnabled ? _zoomScale : null,
      onZoomChange: _zoomEnabled ? _setZoom : null,
      onZoomReset: _zoomEnabled ? () => _resetZoom(announce: true) : null,
      minZoom: _minZoom,
      maxZoom: _maxZoom,
      zoomStep: _zoomStep,
      onPanLeft: _zoomEnabled
          ? () => _panByContent(_viewportSize.width * 0.25, 0)
          : null,
      onPanRight: _zoomEnabled
          ? () => _panByContent(-_viewportSize.width * 0.25, 0)
          : null,
      onPanUp: _zoomEnabled
          ? () => _panByContent(0, _viewportSize.height * 0.25)
          : null,
      onPanDown: _zoomEnabled
          ? () => _panByContent(0, -_viewportSize.height * 0.25)
          : null,
      onReload: () => unawaited(_controller.reloadReader()),
      readingMode: _controller.readingMode,
      onReadingModeChange: (LocusReadingMode mode) =>
          unawaited(_setReadingMode(mode)),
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
    // D395: toolbar height stays fixed at 120dp under large accessibility text.
    final toolbarHeight = _toolbarHeight;

    // D8/D41/§3.7.2: single Reader back handler; root LocusApp does not handle
    // the Reader branch.
    return PopScope<void>(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (!didPop) unawaited(_closeBook());
      },
      child: Scaffold(
        // D143/D124/AC-130/AC-157/D369: reading paper distinct from navy chrome.
        backgroundColor: _readingBackground(tokens),
        body: Stack(
          children: <Widget>[
            Positioned.fill(
              child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  return Listener(
                    behavior: _embedEpubView
                        ? HitTestBehavior.deferToChild
                        : HitTestBehavior.opaque,
                    onPointerDown: _embedEpubView ? null : _onPointerDown,
                    onPointerMove: _embedEpubView ? null : _onPointerMove,
                    onPointerUp: _embedEpubView ? null : _onPointerUp,
                    onPointerCancel: _embedEpubView ? null : _onPointerCancel,
                    child: SafeArea(
                      top: false,
                      bottom: true,
                      left: false,
                      right: false,
                      child: _buildPageViewport(tokens),
                    ),
                  );
                },
              ),
            ),
            if ((_notice != null && !_notice!.isEmpty) || _error != null)
              Positioned(
                top:
                    media.padding.top +
                    (_toolbarVisible ? toolbarHeight + 10 : 8),
                left: _cardOuterInset,
                right: _cardOuterInset,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    if (_notice != null && !_notice!.isEmpty)
                      RetroNoticeCard(
                        message: _notice!.message,
                        tokens: tokens,
                        actionLabel: _notice!.actionLabel,
                        onAction: _notice!.actionLabel == null
                            ? null
                            : () => unawaited(_controller.reloadReader()),
                      ),
                    if (_notice != null && !_notice!.isEmpty && _error != null)
                      const SizedBox(height: 8),
                    if (_error != null)
                      _ReaderErrorCard(
                        error: _error!,
                        tokens: tokens,
                        onAction: () => _handleErrorAction(_error!.action),
                      ),
                  ],
                ),
              ),
            // D42/§3.14.17/AC-363: TalkBack page-turn targets exist only at
            // 1x on paged formats; above 1x pan actions replace them.
            if (!_embedEpubView && _zoomScale <= _minZoom) ...<Widget>[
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
            ],
            if (_zoomEnabled && _zoomScale > _minZoom)
              Positioned(
                right: 12,
                // D395: clear the bottom progress strip while the toolbar is visible.
                bottom: (_toolbarVisible ? 72 : 24) + media.viewPadding.bottom,
                child: ReaderBevelButton(
                  icon: Icons.zoom_out_map,
                  label: 'Reset zoom to 1x',
                  semanticsValue: _zoomBoundState,
                  tokens: tokens,
                  background: tokens.chrome,
                  onPressed: () => _resetZoom(announce: true),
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
            if (_toolbarVisible)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: _buildBottomProgress(tokens),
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
                    child: Semantics(
                      container: true,
                      label: 'Reader toolbar',
                      onDidGainAccessibilityFocus: () {
                        _toolbarA11yFocusCount++;
                        _autoHideTimer?.cancel();
                      },
                      onDidLoseAccessibilityFocus: () {
                        _toolbarA11yFocusCount = math.max(
                          0,
                          _toolbarA11yFocusCount - 1,
                        );
                        if (_toolbarA11yFocusCount == 0) _restartAutoHide();
                      },
                      child: _buildToolbar(tokens),
                    ),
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
  Widget _buildBottomProgress(LocusTokens tokens) {
    return Semantics(
      container: true,
      label: 'Reading progress bar',
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tokens.chrome,
          border: Border(top: BorderSide(color: tokens.separation, width: 1)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: ReaderFramedProgress(
              progress: _displayProgress,
              tokens: tokens,
              semanticsLabel: _scrubberSemanticsLabel(),
              step: _scrubberStep(),
              enabled: !_loading && !_scrubberJumpInFlight,
              onChanged: _onScrubberChanged,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildToolbar(LocusTokens tokens) {
    final titleStyle = Theme.of(context).textTheme.titleLarge?.copyWith(
      fontSize: LocusChromeMetrics.appBarTitleSize,
      color: tokens.onHeader,
    );
    final mode = _controller.readingMode;
    return BevelFrame(
      tokens: tokens,
      raised: true,
      thick: true,
      child: SafeArea(
        bottom: false,
        child: PinstripeHeader(
          tokens: tokens,
          height: _toolbarHeight,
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
                    onPressed: () => unawaited(_closeBook()),
                  ),
                  // D160: 12dp between back button and left-aligned title.
                  const SizedBox(width: 12),
                  // AC-175/DC-19: left-aligned 20sp serif w600 title.
                  Expanded(
                    child: Text(
                      widget.openResult.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textScaler: TextScaler.noScaling,
                      style: titleStyle,
                    ),
                  ),
                  ReaderBevelButton(
                    icon: ReaderModeSelector.icon(mode),
                    label: 'Reading mode: ${ReaderModeSelector.label(mode)}',
                    semanticsValue: 'Opens reading mode selector',
                    tokens: tokens,
                    background: tokens.headerStart,
                    onPressed: () => unawaited(_openModeSheet()),
                  ),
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
              // D160/D162/D368: 8dp between toolbar rows; all actions stay up top.
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: <Widget>[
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

  /// D195/D222/D368: fixed-size viewport with zoom controls and boundary
  /// feedback that never resize the reading surface; loading bars are removed.
  Widget _buildPageViewport(LocusTokens tokens) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        _viewportSize = Size(constraints.maxWidth, constraints.maxHeight);
        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            _buildPageContent(tokens),
            if (_zoomBoundaryMessage != null)
              Positioned(
                top: 8,
                left: 8,
                right: 8,
                child: IgnorePointer(
                  child: Center(
                    child: Semantics(
                      liveRegion: true,
                      label: _zoomBoundaryMessage,
                      child: BevelFrame(
                        tokens: tokens,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        child: Text(
                          _zoomBoundaryMessage!,
                          style: TextStyle(
                            fontFamily: 'sans-serif',
                            fontSize: LocusChromeMetrics.helperSize,
                            color: tokens.onChrome,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  /// D296/§3.15.17: sanitized EPUB paragraphs with spacing and bounded image
  /// placeholders; Flutter text widgets never interpret XHTML markup.
  Widget _buildNativeEpubPage(LocusTokens tokens, String xhtml) {
    final blocks = parseEpubBlocks(xhtml);
    final style =
        Theme.of(context).textTheme.bodyLarge?.copyWith(
          fontFamily: 'serif',
          fontFamilyFallback: const <String>['Noto Serif', 'Georgia'],
          fontSize: _controller.readingFontSize,
          height: _controller.readingLineHeight,
          color: tokens.onPage,
        ) ??
        TextStyle(
          fontFamily: 'serif',
          fontSize: _controller.readingFontSize,
          height: _controller.readingLineHeight,
          color: tokens.onPage,
        );
    final gap = 12 * MediaQuery.textScalerOf(context).scale(1.0);
    return SingleChildScrollView(
      physics: _readingModeVertical
          ? null
          : const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        _controller.readingPadding,
        _textTopInset(context),
        _controller.readingPadding,
        MediaQuery.viewPaddingOf(context).bottom + 16,
      ),
      child: Semantics(
        label: 'Page ${_pageIndex + 1} text',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            for (final block in blocks) ...<Widget>[
              if (block.kind == EpubBlockKind.image)
                Semantics(
                  label: block.text == 'Illustration'
                      ? 'Image placeholder'
                      : 'Image placeholder: ${block.text}',
                  child: Container(
                    height: 96,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: tokens.progressTrack,
                      border: Border.all(color: tokens.separation, width: 1),
                    ),
                    child: Icon(
                      Icons.image_outlined,
                      size: 32,
                      color: tokens.onChrome,
                    ),
                  ),
                )
              else
                SelectableText(block.text, style: style),
              SizedBox(height: gap),
            ],
          ],
        ),
      ),
    );
  }

  Widget _wrapPagedStage(LocusTokens tokens, Widget content) {
    return KeyedSubtree(
      key: ValueKey<String>(
        '$_pageIndex:${_page?.locator ?? ''}:${_imageBytes?.length ?? 0}',
      ),
      child: content,
    );
  }

  Widget _buildPageContent(LocusTokens tokens) {
    if (_embedEpubView) {
      // D323/D326/D344: EPUB WebView hosted natively with reading mode.
      return Padding(
        padding: EdgeInsets.only(top: _textTopInset(context)),
        child: AndroidView(
          viewType: LocusMethods.epubViewType,
          onPlatformViewCreated: _onEpubViewCreated,
          gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
            Factory<EagerGestureRecognizer>(() => EagerGestureRecognizer()),
          },
          creationParams: <String, dynamic>{
            LocusMethods.argSessionId: _sessionId,
            LocusMethods.argUri: widget.uri,
            'readingTheme': _controller.readingTheme.name,
            'accent': _epubAccentHex,
            'fontSize': _controller.readingFontSize,
            'lineHeight': _controller.readingLineHeight,
            'horizontalPadding': _controller.readingPadding,
            'textScale': MediaQuery.textScalerOf(context).scale(1.0),
            'readingMode': _controller.readingMode.name,
          },
          creationParamsCodec: const StandardMessageCodec(),
        ),
      );
    }
    if (_readingModeVertical && (_isImageFormat || _isTextFormat)) {
      return _buildContinuousContent(tokens);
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
    final bytes = _zoomImageBytes ?? _imageBytes;
    if (bytes != null) {
      final image = Semantics(
        label: 'Page ${_pageIndex + 1} image',
        child: Image.memory(
          bytes,
          fit: BoxFit.contain,
          width: double.infinity,
          height: double.infinity,
          gaplessPlayback: true,
          semanticLabel: 'Page ${_pageIndex + 1}',
        ),
      );
      if (_zoomEnabled) {
        return _wrapPagedStage(
          tokens,
          InteractiveViewer(
            transformationController: _zoomController,
            minScale: _minZoom,
            maxScale: _maxZoom,
            constrained: true,
            onInteractionStart: (_) {
              _pendingTapTimer?.cancel();
            },
            onInteractionUpdate: (_) {
              // D396: _onPointerMove owns pan detection beyond touch slop.
            },
            onInteractionEnd: (_) {
              _panActive = false;
              _pinchActive = false;
              unawaited(_requestZoomRender());
            },
            child: SizedBox.expand(child: image),
          ),
        );
      }
      return _wrapPagedStage(tokens, image);
    }
    if (_isEpub) {
      return _wrapPagedStage(tokens, _buildNativeEpubPage(tokens, page.data));
    }
    final textContent = SingleChildScrollView(
      physics: _readingModeVertical
          ? null
          : const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        _controller.readingPadding,
        _textTopInset(context),
        _controller.readingPadding,
        MediaQuery.viewPaddingOf(context).bottom + 16,
      ),
      child: Semantics(
        label: 'Page ${_pageIndex + 1} text',
        child: SelectableText(
          page.data,
          style: text.bodyLarge?.copyWith(
            fontFamily: 'serif',
            fontFamilyFallback: const <String>['Noto Serif', 'Georgia'],
            fontSize: _controller.readingFontSize,
            height: _controller.readingLineHeight,
            color: tokens.onPage,
          ),
        ),
      ),
    );
    return _wrapPagedStage(tokens, textContent);
  }
}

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
              child: BevelButton(
                label: label,
                tokens: tokens,
                onPressed: onAction,
              ),
            ),
        ],
      ),
    );
  }
}

/// D18: native WebView expects XHTML without an XML prolog declaration.
String _stripXmlProlog(String data) =>
    data.replaceFirst(RegExp(r'^\s*<\?xml[^>]*\?>'), '').trimLeft();

/// D296/§3.15.17: one sanitized block of EPUB body content.
enum EpubBlockKind { paragraph, image }

@visibleForTesting
class EpubBlock {
  const EpubBlock({required this.kind, required this.text});

  final EpubBlockKind kind;
  final String text;
}

/// D296/§3.15.17: fail-closed XHTML-to-block-text sanitizer for the non-WebView
/// fallback. Strips prologs, DOCTYPEs, comments, scripts, styles, and every tag
/// before decoding a fixed entity allowlist once, leaving no raw markup.
@visibleForTesting
List<EpubBlock> parseEpubBlocks(String data) {
  const int maxBlocks = 400;
  const int maxChars = 200000;
  const String imageMarker = '\u0001IMG\u0001';
  var text = data.length > maxChars ? data.substring(0, maxChars) : data;
  // D239/§3.15.5: bounded linear prolog scan, no DOCTYPE or entity fetch.
  final head = text.length > 65536 ? text.substring(0, 65536) : text;
  final prolog = RegExp(
    r'^\s*(?:<\?xml[^>]*\?>\s*)?(?:<!DOCTYPE[^>]*>\s*)?',
    caseSensitive: false,
  ).firstMatch(head);
  if (prolog != null) text = text.substring(prolog.end);
  text = text
      .replaceAll(RegExp(r'<!--[\s\S]*?-->'), ' ')
      .replaceAll(
        RegExp(r'<(script|style)\b[^>]*>[\s\S]*?</\1>', caseSensitive: false),
        ' ',
      )
      .replaceAll(RegExp(r'</?head\b[^>]*>', caseSensitive: false), ' ')
      .replaceAllMapped(RegExp(r'<img\b[^>]*>', caseSensitive: false), (
        Match m,
      ) {
        final altMatch = RegExp(
          r"""\balt\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))""",
          caseSensitive: false,
        ).firstMatch(m.group(0) ?? '');
        final raw =
            altMatch?.group(1) ??
            altMatch?.group(2) ??
            altMatch?.group(3) ??
            '';
        return '\n\n$imageMarker${raw.trim()}\n\n';
      })
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<hr\s*/?>', caseSensitive: false), '\n\n')
      .replaceAll(
        RegExp(
          r'</(?:p|div|h[1-6]|li|blockquote|section|article|tr|table|figure|figcaption|pre|body)\s*>',
          caseSensitive: false,
        ),
        '\n\n',
      )
      .replaceAll(RegExp(r'<[^>]*>'), ' ');
  text = _decodeXmlEntities(text);
  final blocks = <EpubBlock>[];
  for (final chunk in text.split(RegExp(r'\n\s*\n'))) {
    final collapsed = chunk.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (collapsed.isEmpty) continue;
    if (collapsed.startsWith(imageMarker)) {
      final alt = collapsed.substring(imageMarker.length).trim();
      blocks.add(
        EpubBlock(
          kind: EpubBlockKind.image,
          text: alt.isEmpty ? 'Illustration' : alt,
        ),
      );
    } else {
      blocks.add(EpubBlock(kind: EpubBlockKind.paragraph, text: collapsed));
    }
    if (blocks.length >= maxBlocks) break;
  }
  return blocks;
}

/// §3.15.6: single left-to-right entity pass; no double decoding.
String _decodeXmlEntities(String text) => text.replaceAllMapped(
  RegExp(r'&(#[0-9]{1,7}|#x[0-9a-fA-F]{1,6}|amp|lt|gt|quot|apos|nbsp|copy);'),
  (Match m) {
    final token = m.group(1) ?? '';
    if (token.startsWith('#')) {
      final code = token.startsWith('#x') || token.startsWith('#X')
          ? int.tryParse(token.substring(2), radix: 16)
          : int.tryParse(token.substring(1));
      if (code == null || code < 0 || code > 0x10FFFF) return m.group(0) ?? '';
      return String.fromCharCode(code);
    }
    return switch (token) {
      'amp' => '&',
      'lt' => '<',
      'gt' => '>',
      'quot' => '"',
      'apos' => "'",
      'nbsp' => '\u00A0',
      'copy' => '\u00A9',
      _ => m.group(0) ?? '',
    };
  },
);

/// D303/§3.15.12: linear chapter ordinal encoded in a fine CFI.
int? _chapterOrdinalFromCfi(String? cfi) {
  if (cfi == null) return null;
  final match = RegExp(r'\[c(\d+):f\d+\]').firstMatch(cfi);
  if (match == null) return null;
  return int.tryParse(match.group(1) ?? '');
}

/// D182/D189/§3.14.11/AC-318: compose the fine-grained CFI grammar emitted by
/// EpubRenderer.cfiAtScroll (`epubcfi(/6/<step>[id]!/2[c<ordinal>:f<ticks>])`).
String _composeFineCfi(String? baseCfi, int chapterOrdinal, double fraction) {
  final ticks = (fraction.clamp(0.0, 1.0) * _fineFractionTicks).round().clamp(
    0,
    _fineFractionTicks,
  );
  final prefix = RegExp(
    r'^(epubcfi\(/6/\d+(?:\[[^\]]*\])?!/2)',
  ).firstMatch(baseCfi?.trim() ?? '')?.group(1);
  if (prefix == null) return '';
  return '$prefix[c$chapterOrdinal:f${ticks.toString().padLeft(5, '0')}])';
}

double? _fractionFromFineCfi(String? cfi) {
  if (cfi == null) return null;
  final match = RegExp(r'\[c\d+:f(\d+)\]').firstMatch(cfi);
  final raw = match?.group(1);
  final ticks = raw == null ? null : int.tryParse(raw);
  return ticks == null ? null : ticks / _fineFractionTicks;
}

/// §3.13.14/§3.14.11: continuous chapter ordinal + intra-chapter fraction.
double _epubProgress(int chapterOrdinal, double intraFraction, int count) {
  if (count <= 0) return 0.0;
  return ((chapterOrdinal + intraFraction.clamp(0.0, 1.0)) / count).clamp(
    0.0,
    1.0,
  );
}
