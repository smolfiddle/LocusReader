import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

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

class _ReaderScreenState extends State<ReaderScreen> {
  // D116/AC-146: ~3 s idle timeout; D121/D135: 150 ms quiet fades.
  static const Duration _autoHideDelay = Duration(seconds: 3);
  static const Duration _fadeDuration = Duration(milliseconds: 150);
  // D160/DC-19: one shared toolbar height for PinstripeHeader and content
  // clearance (2 x 48dp rows + 8dp row gap + 8dp vertical inset).
  static const double _toolbarHeight = 120.0;
  static const double _pageInset = 24.0;
  // 24dp text margin minus 3dp card bevel and 12dp card padding.
  static const double _cardOuterInset = _pageInset - 13.0;
  static const double _minZoom = 1.0;
  static const double _maxZoom = 4.0;
  static const double _zoomStep = 0.5;
  static const double _tapBandLeft = 0.28;
  static const double _tapBandRight = 0.72;
  static const double _swipeSlop = 24.0;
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

  // D182/D189/D222: fine-grained EPUB scroll + CFI state.
  double _epubFraction = 0.0;
  String _currentCfi = '';
  double _currentProgress = 0.0;
  Timer? _epubProgressTimer;
  DateTime? _lastEpubScrollUi;
  bool _epubAppendInFlight = false;
  final Map<int, String> _chapterCfiCache = <int, String>{};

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
  bool get _isEpub => widget.openResult.format.toLowerCase() == 'epub';
  bool get _zoomEnabled =>
      !_isEpub &&
      _zoomableFormats.contains(widget.openResult.format.toLowerCase());
  double get _displayProgress =>
      (_isEpub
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
    _zoomController.addListener(_onZoomChanged);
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
    await _loadPage(index);
    // §3.14.11/AC-317: restore intra-chapter fraction encoded in a fine CFI.
    final restored = _isEpub ? _fractionFromFineCfi(open.locator) : null;
    if (restored == null || !mounted) return;
    setState(() {
      _epubFraction = restored.clamp(0.0, 1.0);
      _currentCfi = open.locator;
      _currentProgress = _epubProgress(
        index,
        _epubFraction,
        widget.openResult.pageCount,
      );
    });
  }

  @override
  void dispose() {
    _autoHideTimer?.cancel();
    _epubProgressTimer?.cancel();
    _zoomRenderTimer?.cancel();
    _zoomBoundaryTimer?.cancel();
    _scrubberJumpTimer?.cancel();
    _pendingTapTimer?.cancel();
    _epubEventSub?.cancel();
    _epubViewChannel?.setMethodCallHandler(null);
    _epubViewChannel = null;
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
            BevelButton(
              label: 'Cancel',
              tokens: resolveLocusTokens(
                _controller.readingTheme,
                _controller.accent,
              ),
              onPressed: () {
                Navigator.of(dialogContext).pop();
                _controller.cancelReload();
              },
            ),
            BevelButton(
              label: 'Reload now',
              tokens: resolveLocusTokens(
                _controller.readingTheme,
                _controller.accent,
              ),
              onPressed: () {
                _reloadConfirmed = true;
                Navigator.of(dialogContext).pop();
                unawaited(_controller.confirmReload());
              },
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
  Future<void> _loadPage(int index) async {
    if (_loading || !mounted) return;
    setState(() {
      _loading = true;
      _error = null;
      _zoomImageBytes = null;
      _renderedScale = _minZoom;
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
        unawaited(
          _controller.bridge
              .updateProgress(_sessionId, page.progress, page.locator)
              .catchError((Object error) {
                _controller.log.failure(error, context: 'updateProgress');
              }),
        );
        unawaited(_seedBookmarked());
        if (_embedEpubView) {
          await _pushEpubHtml();
          if (!mounted) return;
          // UXL-07: restore the saved intra-chapter fine CFI after the spine loads.
          final restored = _currentCfi;
          final viewId = _epubViewId;
          if (viewId != null && restored.isNotEmpty && _epubFraction > 0) {
            await _invokeEpubJumpCfi(viewId, restored);
          }
          if (mounted) setState(() => _loading = false);
        } else {
          unawaited(_pushEpubHtml());
        }
        if (_zoomScale > _minZoom) _scheduleZoomRender();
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
    unawaited(_pushEpubHtml());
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
    }
  }

  /// D189/§3.14.11: progress is chapter ordinal plus intra-chapter fraction on
  /// a continuous 0.0..1.0 scale; flush throttled updates to library.db.
  void _handleEpubScroll(double? fraction, String? cfi) {
    final resolved = fraction ?? _fractionFromFineCfi(cfi);
    if (resolved == null && (cfi == null || cfi.isEmpty)) return;
    if (resolved != null) _epubFraction = resolved.clamp(0.0, 1.0);
    if (cfi != null && cfi.isNotEmpty) _currentCfi = cfi;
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

  /// D183/AC-216: append the next spine item to the continuous WebView document.
  Future<void> _appendEpubSpine() async {
    if (_loading || _epubAppendInFlight || !mounted) return;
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
      final ok = await _invokeEpubAppend(viewId, html);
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
      unawaited(
        _controller.bridge
            .updateProgress(_sessionId, _currentProgress, _currentCfi)
            .catchError((Object error) {
              _controller.log.failure(error, context: 'updateProgress');
            }),
      );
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
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<String?> _pushEpubHtmlRaw() async {
    final data = _page?.data;
    if (data == null || data.isEmpty) return null;
    return _stripXmlProlog(data);
  }

  Future<void> _pushEpubHtml() async {
    final channel = _epubViewChannel;
    final html = await _pushEpubHtmlRaw();
    if (channel == null || html == null || html.isEmpty) return;
    try {
      await channel.invokeMethod<void>('loadHtml', <String, dynamic>{
        'html': html,
      });
    } on Object catch (error) {
      _controller.log.failure(error, context: 'epubView.loadHtml');
      if (mounted) setState(() => _error = LocusUiError.from(error));
    }
  }

  Future<bool> _invokeEpubAppend(int viewId, String html) async {
    final bridge = _controller.bridge;
    if (bridge is EpubAppendBridge) {
      return (bridge as EpubAppendBridge).epubAppend(viewId, html);
    }
    final map = await _bridgeChannel.invokeMapMethod<String, dynamic>(
      LocusMethods.epubAppend,
      <String, dynamic>{LocusMethods.argViewId: viewId, 'html': html},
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
    if (!_zoomEnabled || !mounted || _loading) return;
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
    if (_zoomEnabled && _zoomScale > _minZoom) {
      _panActive = true;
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
    _activePointers.remove(event.pointer);
    if (_activePointers.isEmpty) {
      _pinchActive = false;
      _panActive = false;
      _swipeActive = false;
      _singleStart = null;
      _singlePointerId = null;
      _singleStartDx = 0;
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
    if (decision == ReaderGesture.pan || wasPan) return;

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
      _turnPage(-1);
      _restartAutoHide();
    } else if (fraction > _tapBandRight) {
      _turnPage(1);
      _restartAutoHide();
    } else {
      _toggleToolbar();
    }
  }

  void _turnPage(int delta) {
    if (_loading || _scrubberJumpInFlight || _embedEpubView) return;
    if (_zoomEnabled && _zoomScale > _minZoom) return;
    final target = _pageIndex + delta;
    if (target < 0) return;
    final count = widget.openResult.pageCount;
    if (count > 0 && target >= count) return;
    _resetZoom();
    unawaited(_loadPage(target));
    _restartAutoHide();
  }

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
    await _loadPage(index);
  }

  /// D189/§3.14.11/AC-318: map a drag position to chapter ordinal plus
  /// intra-chapter fraction and jump through the frozen CFI grammar.
  Future<void> _jumpToEpubProgress(double target) async {
    if (_loading || _scrubberJumpInFlight || !mounted) return;
    final count = widget.openResult.pageCount;
    if (count <= 0) return;
    final position = target.clamp(0.0, 1.0) * count;
    final chapter = math.min(count - 1, position.floor());
    final fraction = (position - chapter).clamp(0.0, 1.0);
    final cfi = _composeFineCfi(
      _chapterCfiCache[chapter] ?? _page?.locator,
      chapter,
      fraction,
    );
    final previousIndex = _pageIndex;
    final previousFraction = _epubFraction;
    final previousCfi = _currentCfi;
    final previousProgress = _currentProgress;
    setState(() {
      _loading = true;
      _scrubberJumpInFlight = true;
    });
    try {
      final viewId = _epubViewId;
      if (viewId != null && _embedEpubView && chapter != _pageIndex) {
        // UXL-05: load the target spine before jumping so section[data-spine] exists.
        await _loadPage(chapter);
        if (!mounted) return;
        setState(() => _loading = true);
      }
      final ok = viewId == null ? true : await _invokeEpubJumpCfi(viewId, cfi);
      if (!mounted) return;
      if (!ok) {
        setState(() {
          _notice = const LocusNotice(
            'This chapter position cannot be jumped to yet.',
            NoticeKind.generic,
          );
        });
        return;
      }
      final progress = _epubProgress(chapter, fraction, count);
      setState(() {
        _pageIndex = chapter;
        _epubFraction = fraction;
        _currentCfi = cfi;
        _currentProgress = progress;
        _notice = null;
      });
      unawaited(
        _controller.bridge.updateProgress(_sessionId, progress, cfi).catchError(
          (Object error) {
            _controller.log.failure(error, context: 'updateProgress');
          },
        ),
      );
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
      if (mounted) {
        setState(() {
          _loading = false;
          _scrubberJumpInFlight = false;
        });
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

  Future<void> _toggleBookmark() async {
    final locator = _currentCfi.isNotEmpty
        ? _currentCfi
        : (_page?.locator ?? widget.openResult.locator);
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
      _resetZoom();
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

  Future<void> _openReaderSettingsSheet() => _presentSheet(
    () => showReaderSettingsSheet(
      context,
      tokens: _tokens,
      progress: _displayProgress,
      isEpub: _isEpub,
      nativeEpubView: _useNativeEpubView,
      readingFontSizeVisible: !_embedEpubView,
      readingFontSize: _readingFontSize,
      onReadingFontSizeChange: (double size) =>
          setState(() => _readingFontSize = size),
      onNativeEpubViewChange: (bool value) => setState(() {
        _useNativeEpubView = value;
        if (!value) {
          _epubViewChannel?.setMethodCallHandler(null);
          _epubViewChannel = null;
          _epubViewId = null;
        }
      }),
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
    final progress = _displayProgress;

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
                      return Listener(
                        behavior: HitTestBehavior.opaque,
                        onPointerDown: _onPointerDown,
                        onPointerMove: _onPointerMove,
                        onPointerUp: _onPointerUp,
                        onPointerCancel: _onPointerCancel,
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
                                  child: _buildPageViewport(tokens),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                  // D42/§3.14.17/AC-363: TalkBack page-turn targets exist only
                  // at 1x on paged formats; above 1x pan actions replace them.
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
                  if (_zoomEnabled)
                    Positioned(
                      right: _pageInset + 8,
                      bottom: 24 + media.viewPadding.bottom + 8,
                      child: _buildZoomControls(tokens),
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
                    child: Semantics(
                      container: true,
                      label: 'Reader toolbar',
                      // §3.14.17/AC-367: accessibility focus inside the toolbar
                      // pauses the idle auto-hide countdown.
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
                      child: _buildToolbar(tokens, progress, scale),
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
                  // D162/§3.14.17/AC-365: zoom-reset slot in the 3x48dp grid.
                  SizedBox(
                    width: 48,
                    child: ReaderZoomResetButton(
                      zoom: _zoomScale,
                      tokens: tokens,
                      background: tokens.headerStart,
                      onPressed: () => _resetZoom(announce: true),
                    ),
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
              // D160/D162: 8dp between toolbar rows.
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  Expanded(
                    child: ReaderFramedProgress(
                      progress: progress,
                      tokens: tokens,
                      semanticsLabel: _scrubberSemanticsLabel(),
                      step: _scrubberStep(),
                      enabled: !_loading && !_scrubberJumpInFlight,
                      onChanged: _onScrubberChanged,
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

  /// D195/D222: fixed-size viewport with an overlay loading indicator, zoom
  /// controls, and boundary feedback that never resize the reading surface.
  Widget _buildPageViewport(LocusTokens tokens) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        _viewportSize = Size(constraints.maxWidth, constraints.maxHeight);
        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            _buildPageContent(tokens),
            if (_loading)
              Positioned(
                left: _cardOuterInset,
                right: _cardOuterInset,
                bottom: 8,
                child: Semantics(
                  label: 'Loading page',
                  liveRegion: true,
                  child: ReaderFramedProgress(
                    progress: _displayProgress,
                    tokens: tokens,
                  ),
                ),
              ),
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

  /// §3.14.17/AC-360..366: ≥48dp zoom controls with level, bound, and reset
  /// semantics; pan actions live on the zoomed page semantics node.
  Widget _buildZoomControls(LocusTokens tokens) =>
      // D187/§3.14.20: overlay controls own their pointers so page-layer
      // tap/swipe arbitration never fires when a zoom button is pressed.
      Listener(
        onPointerDown: (PointerDownEvent event) =>
            _overlayPointers.add(event.pointer),
        onPointerUp: (PointerUpEvent event) =>
            _overlayPointers.remove(event.pointer),
        onPointerCancel: (PointerCancelEvent event) =>
            _overlayPointers.remove(event.pointer),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 260),
          child: ReaderZoomControls(
            tokens: tokens,
            zoom: _zoomScale,
            onZoomChange: _setZoom,
            onZoomReset: () => _resetZoom(announce: true),
            minZoom: _minZoom,
            maxZoom: _maxZoom,
            zoomStep: _zoomStep,
          ),
        ),
      );

  Widget _buildPageContent(LocusTokens tokens) {
    final Widget content;
    if (_embedEpubView) {
      // D18/D41: EPUB WebView hosted natively over SeekableSource.
      content = AndroidView(
        viewType: LocusMethods.epubViewType,
        onPlatformViewCreated: _onEpubViewCreated,
        creationParams: <String, dynamic>{
          LocusMethods.argSessionId: _sessionId,
          LocusMethods.argUri: widget.uri,
          'readingTheme': _controller.readingTheme.name,
          'fontSize': _readingFontSize,
          'textScale': MediaQuery.textScalerOf(context).scale(1.0),
        },
        creationParamsCodec: const StandardMessageCodec(),
      );
    } else {
      final page = _page;
      if (page == null) {
        content = Center(
          child: Text(
            _loading ? 'Loading page…' : 'No page available yet.',
            textAlign: TextAlign.center,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: tokens.onPage),
          ),
        );
      } else {
        final text = Theme.of(context).textTheme;
        final bytes = _zoomImageBytes ?? _imageBytes;
        if (bytes != null) {
          final image = Semantics(
            label: 'Page ${_pageIndex + 1} image',
            child: Image.memory(
              bytes,
              fit: BoxFit.contain,
              gaplessPlayback: true,
              semanticLabel: 'Page ${_pageIndex + 1}',
            ),
          );
          content = _zoomEnabled
              ? InteractiveViewer(
                  transformationController: _zoomController,
                  minScale: _minZoom,
                  maxScale: _maxZoom,
                  constrained: true,
                  onInteractionStart: (_) {
                    _pendingTapTimer?.cancel();
                    _panActive = _zoomScale > _minZoom;
                  },
                  onInteractionUpdate: (_) {
                    _panActive = _zoomScale > _minZoom;
                  },
                  onInteractionEnd: (_) {
                    _panActive = false;
                    _pinchActive = false;
                    unawaited(_requestZoomRender());
                  },
                  child: Center(child: image),
                )
              : Center(child: image);
        } else {
          // D112/AC-142/AC-174: adjustable serif book face on plain paper.
          content = SingleChildScrollView(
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
    }
    if (!_zoomEnabled || _zoomScale <= _minZoom) return content;
    final stepX = _viewportSize.width * 0.25;
    final stepY = _viewportSize.height * 0.25;
    return Semantics(
      label: 'Zoomed page',
      value: _zoomBoundState,
      onScrollLeft: () => _panByContent(stepX, 0),
      onScrollRight: () => _panByContent(-stepX, 0),
      onScrollUp: () => _panByContent(0, stepY),
      onScrollDown: () => _panByContent(0, -stepY),
      child: content,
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

/// D182/D189/§3.14.11/AC-318: compose the fine-grained CFI grammar emitted by
/// EpubRenderer.cfiAtScroll (`epubcfi(/6/<step>[id]!/2[c<ordinal>:f<ticks>])`).
String _composeFineCfi(String? baseCfi, int chapterOrdinal, double fraction) {
  final ticks = (fraction.clamp(0.0, 1.0) * _fineFractionTicks).round().clamp(
    0,
    _fineFractionTicks,
  );
  final prefix =
      RegExp(
        r'^(epubcfi\(/6/\d+(?:\[[^\]]*\])?!/2)',
      ).firstMatch(baseCfi?.trim() ?? '')?.group(1) ??
      'epubcfi(/6/${2 * (chapterOrdinal + 1)}!/2)';
  return '$prefix[c$chapterOrdinal:f$ticks])';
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
