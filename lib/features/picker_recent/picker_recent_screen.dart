import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui show Image, ImmutableBuffer, TargetImageSize;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app.dart';
import '../../core/chrome.dart';
import '../../core/contracts.dart';
import '../../core/errors.dart';
import '../../core/icons.dart';
import '../../core/message_cards.dart';
import '../../core/theme.dart';
import '../first_run/first_run_banner.dart';

const String _kFormatHandlersSetting = 'Settings → Format handlers';
const String _kGrantRecovery =
    'Grant folder access in Settings → SD card access, then tap Retry, or choose another folder.';

typedef _BrowserFolderState = ({String? uri, String? label, String? rootUri});

/// D15/D217-D222: single-channel client for the frozen v1.1 SAF browser,
/// pin, and cover methods. Accepts both the bare-list shape in
/// docs/V11-INTERFACES.md and the wrapped `roots`/`children` map shape emitted
/// by MethodChannelLocusBridge. Harness should fold this into LocusBridge.
class _V11BrowserClient {
  const _V11BrowserClient();

  static const MethodChannel _channel = MethodChannel(LocusMethods.channel);

  Future<List<PinEntry>> browserRoots() async {
    final raw = await _channel.invokeMethod<dynamic>(LocusMethods.browserRoots);
    return _listOfMaps(
      raw,
      key: 'roots',
    ).map(PinEntry.fromMap).toList(growable: false);
  }

  Future<List<BrowserEntry>> browserChildren(String uri) async {
    final raw = await _channel.invokeMethod<dynamic>(
      LocusMethods.browserChildren,
      <String, dynamic>{LocusMethods.argUri: uri},
    );
    return _listOfMaps(
      raw,
      key: 'children',
    ).map(BrowserEntry.fromMap).toList(growable: false);
  }

  Future<bool> pinTree(String uri) async {
    final map = await _channel.invokeMapMethod<String, dynamic>(
      LocusMethods.pinTree,
      <String, dynamic>{LocusMethods.argUri: uri},
    );
    return map?['pinned'] as bool? ?? false;
  }

  Future<bool> unpinTree(String uri) async {
    final map = await _channel.invokeMapMethod<String, dynamic>(
      LocusMethods.unpinTree,
      <String, dynamic>{LocusMethods.argUri: uri},
    );
    return map?['pinned'] as bool? ?? false;
  }

  Future<CoverResult?> cover(String uri, {String? format}) async {
    try {
      final map = await _channel.invokeMapMethod<String, dynamic>(
        LocusMethods.cover,
        <String, dynamic>{
          LocusMethods.argUri: uri,
          if (format != null && format.isNotEmpty)
            LocusMethods.resFormat: format,
        },
      );
      if (map == null || (map['data'] as String? ?? '').isEmpty) return null;
      return CoverResult.fromMap(map);
    } on PlatformException catch (error) {
      if (error.code == 'COVER_UNAVAILABLE') return null;
      rethrow;
    }
  }

  static List<Map<dynamic, dynamic>> _listOfMaps(
    Object? raw, {
    required String key,
  }) {
    final dynamic source = raw is Map ? raw[key] : raw;
    if (source is! List) return const <Map<dynamic, dynamic>>[];
    return source.whereType<Map<dynamic, dynamic>>().toList(growable: false);
  }
}

/// D8/D36/D41/D175/D203/D222: launcher surface with in-app SAF browser,
/// pinned folder row, and recents with in-memory cover thumbnails.
class PickerRecentScreen extends StatefulWidget {
  const PickerRecentScreen({super.key});

  @override
  State<PickerRecentScreen> createState() => _PickerRecentScreenState();
}

class _PickerRecentScreenState extends State<PickerRecentScreen> {
  final _V11BrowserClient _v11 = const _V11BrowserClient();
  final Set<String> _staleUuids = <String>{};

  // D180/D193/D207/D222: decoded cover ui.Image objects live only here;
  // RawImage paints them directly, bypassing Flutter's ImageCache entirely.
  final Map<String, ui.Image> _covers = <String, ui.Image>{};
  final Set<String> _coverUnavailable = <String>{};
  final Set<String> _coverPending = <String>{};

  List<PinEntry> _pins = const <PinEntry>[];
  bool _pinsLoading = false;
  String? _pinsError;

  bool _browserOpen = false;
  String? _browserUri;
  String? _browserLabel;
  String? _browserRootUri;
  final List<_BrowserFolderState> _browserTrail = <_BrowserFolderState>[];
  List<BrowserEntry> _children = const <BrowserEntry>[];
  bool _browserLoading = false;
  String? _browserError;
  String? _browserErrorRecovery;
  int _browserGeneration = 0;
  bool _busyAction = false;
  String _announcement = '';

  LocusController? _controller;

  static const Duration _coverDeadline = Duration(milliseconds: 250);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final controller = LocusScope.of(context);
    if (!identical(controller, _controller)) {
      _controller?.removeListener(_onControllerChanged);
      _controller = controller..addListener(_onControllerChanged);
      // Warm the pinned row quietly; explicit loading/error states belong
      // to the in-app browser when the user enters it.
      unawaited(_loadPins(silent: true));
      _onControllerChanged();
    }
  }

  final List<Timer> _coverTimers = <Timer>[];

  /// D207: deadline with an explicit cancellable Timer so widget disposal
  /// never leaves a pending test timer behind.
  Future<T> _withCoverDeadline<T>(Future<T> future) {
    final completer = Completer<T>();
    late final Timer timer;
    void finish(void Function() action) {
      if (completer.isCompleted) return;
      timer.cancel();
      _coverTimers.remove(timer);
      action();
    }

    timer = Timer(_coverDeadline, () {
      _coverTimers.remove(timer);
      if (!completer.isCompleted) {
        completer.completeError(TimeoutException('Cover decode timed out'));
      }
    });
    _coverTimers.add(timer);
    future.then(
      (value) => finish(() => completer.complete(value)),
      onError: (Object error, StackTrace stack) =>
          finish(() => completer.completeError(error, stack)),
    );
    return completer.future;
  }

  @override
  void dispose() {
    for (final timer in _coverTimers) {
      timer.cancel();
    }
    _coverTimers.clear();
    _controller?.removeListener(_onControllerChanged);
    for (final image in _covers.values) {
      image.dispose();
    }
    _covers.clear();
    super.dispose();
  }

  void _onControllerChanged() {
    final controller = _controller;
    if (controller == null) return;
    if (controller.recents.isNotEmpty) {
      unawaited(_loadCovers(controller.recents));
    }
  }

  void _announce(String message) {
    if (!mounted || message == _announcement) return;
    setState(() => _announcement = message);
  }

  bool _looksStale(BookRecord book) =>
      book.lastUri.trim().isEmpty || !book.lastUri.startsWith('content://');

  bool _isStaleError(LocusUiError error) =>
      error.code == 'source_unavailable' ||
      error.message.toLowerCase().contains('source unavailable') ||
      error.message.toLowerCase().contains('grant');

  bool _isGrantFailure(Object error) {
    final code = error is LocusBridgeException ? error.code.toLowerCase() : '';
    final text = error.toString().toLowerCase();
    return code == 'grant_missing' ||
        code == 'permission_denied' ||
        text.contains('grant') ||
        text.contains('permission');
  }

  bool _isImageEntry(BrowserEntry entry) {
    final format = (entry.format ?? '').toLowerCase();
    if (entry.isDir) {
      return format == 'image_folder' ||
          format == 'images' ||
          format == 'image-folder';
    }
    final mime = entry.mime.toLowerCase();
    return mime.startsWith('image/') ||
        format == 'images' ||
        const <String>[
          'jpg',
          'jpeg',
          'png',
          'webp',
          'gif',
          'bmp',
          'heic',
        ].contains(format);
  }

  bool get _hasImageChild =>
      _children.any((entry) => !entry.isDir && _isImageEntry(entry));

  Future<void> _loadPins({bool silent = false}) async {
    if (_controller == null || _pinsLoading) return;
    if (!silent) {
      setState(() {
        _pinsLoading = true;
        _pinsError = null;
        _announcement = 'Loading pinned folders';
      });
    }
    try {
      final pins = await _v11.browserRoots();
      if (!mounted) return;
      setState(() {
        _pins = pins.where((pin) => pin.uri.isNotEmpty).toList(growable: false);
        _pinsLoading = false;
        if (!silent) {
          _announcement = _pins.isEmpty
              ? 'No pinned folders'
              : '${_pins.length} pinned folders available';
        }
      });
    } on Object {
      if (!mounted || silent) return;
      setState(() {
        _pinsLoading = false;
        _pinsError =
            'Pinned folders could not be loaded. Tap Retry to load them again.';
        _announcement = 'Pinned folders could not be loaded';
      });
    }
  }

  /// D175/D202/D219: initial root comes from a pinned grant or
  /// ACTION_OPEN_DOCUMENT_TREE; never the system document picker.
  Future<void> _chooseFolder() async {
    final controller = _controller;
    if (controller == null || _busyAction) return;
    setState(() {
      _busyAction = true;
      _announcement = 'Choosing a folder to browse';
    });
    try {
      final grant = await controller.takeTreeGrant();
      if (!mounted || grant == null || grant.isEmpty) {
        _announce('No folder was selected');
        return;
      }
      await _v11.pinTree(grant);
      await _loadPins();
      if (!mounted) return;
      final label = _pins
          .firstWhere(
            (pin) => pin.uri == grant,
            orElse: () => PinEntry(uri: grant, label: 'Selected folder'),
          )
          .label;
      await _openPin(PinEntry(uri: grant, label: label));
    } on Object catch (error) {
      if (!mounted) return;
      final grantFailure = _isGrantFailure(error);
      setState(() {
        _browserOpen = true;
        _browserError = grantFailure
            ? 'This folder is no longer readable.'
            : 'Could not open the chosen folder.';
        _browserErrorRecovery = grantFailure
            ? _kGrantRecovery
            : 'Tap Retry to try again, or choose another pinned folder.';
        _announcement = _browserError!;
      });
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _enterBrowser() async {
    if (_busyAction) return;
    _browserGeneration++;
    setState(() {
      _browserOpen = true;
      _browserTrail.clear();
      _browserUri = null;
      _browserLabel = null;
      _browserRootUri = null;
      _children = const <BrowserEntry>[];
      _browserLoading = false;
      _browserError = null;
      _browserErrorRecovery = null;
      _announcement = 'Browsing pinned folders';
    });
    await _loadPins();
    if (!mounted || _pins.isEmpty) return;
    // AC-202: enter the first pinned tree directly as the initial browser root.
    await _openPin(_pins.first);
  }

  Future<void> _openPin(PinEntry pin) async {
    if (_busyAction) return;
    _browserGeneration++;
    setState(() {
      _browserOpen = true;
      _browserTrail.clear();
      _browserRootUri = pin.uri;
      _browserUri = pin.uri;
      _browserLabel = pin.label;
      _children = const <BrowserEntry>[];
      _browserError = null;
      _browserErrorRecovery = null;
    });
    await _loadChildren(pin.uri);
  }

  Future<void> _pinCurrentRoot() async {
    final controller = _controller;
    final uri = _browserRootUri;
    if (controller == null || uri == null || uri.isEmpty || _busyAction) return;
    setState(() => _busyAction = true);
    try {
      await _v11.pinTree(uri);
      await _loadPins();
      if (mounted) _announce('Pinned folder ${_browserLabel ?? ''}');
    } on Object catch (error) {
      if (!mounted) return;
      final grantFailure = _isGrantFailure(error);
      setState(() {
        _pinsError = grantFailure
            ? 'This folder could not be pinned. $_kGrantRecovery'
            : 'This folder could not be pinned. Tap Retry to reload pinned folders.';
        _announcement = 'Could not pin this folder';
      });
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _unpin(PinEntry pin) async {
    final controller = _controller;
    if (controller == null || _busyAction) return;
    setState(() => _busyAction = true);
    try {
      await _v11.unpinTree(pin.uri);
      if (!mounted) return;
      setState(() {
        _pins = _pins
            .where((item) => item.uri != pin.uri)
            .toList(growable: false);
        if (_browserRootUri == pin.uri) {
          _browserUri = null;
          _browserLabel = null;
          _browserRootUri = null;
          _browserTrail.clear();
          _children = const <BrowserEntry>[];
          _browserError = null;
          _browserErrorRecovery = null;
        }
        _announcement = 'Unpinned folder ${pin.label}';
      });
    } on Object catch (error) {
      if (!mounted) return;
      if (_isGrantFailure(error)) {
        // D201/AC-201: prune a revoked pin locally as well.
        setState(() {
          _pins = _pins
              .where((item) => item.uri != pin.uri)
              .toList(growable: false);
          _announcement = 'Removed revoked pin ${pin.label}';
        });
      } else {
        setState(() {
          _pinsError =
              'Could not unpin ${pin.label}. Tap Retry to reload pinned folders.';
          _announcement = 'Could not unpin ${pin.label}';
        });
      }
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _loadChildren(String uri) async {
    final controller = _controller;
    if (controller == null) return;
    final generation = ++_browserGeneration;
    setState(() {
      _browserLoading = true;
      _browserError = null;
      _browserErrorRecovery = null;
      _children = const <BrowserEntry>[];
      _announcement = 'Loading folder contents';
    });
    try {
      final children = await _v11.browserChildren(uri);
      if (!mounted || generation != _browserGeneration) return;
      final visible = children
          .where((entry) => entry.uri.isNotEmpty)
          .toList(growable: false);
      setState(() {
        _children = visible;
        _browserLoading = false;
        _announcement = visible.isEmpty
            ? 'Folder is empty'
            : _hasImageChild
            ? '${visible.length} items, image folder detected'
            : '${visible.length} items in ${_browserLabel ?? 'folder'}';
      });
    } on Object catch (error) {
      if (!mounted || generation != _browserGeneration) return;
      final grantFailure = _isGrantFailure(error);
      setState(() {
        _browserLoading = false;
        _browserError = grantFailure
            ? 'This folder is no longer readable.'
            : 'Could not load this folder.';
        _browserErrorRecovery = grantFailure
            ? _kGrantRecovery
            : 'Tap Retry to try again, or return to Recently read and choose another folder.';
        _announcement = _browserError!;
      });
    }
  }

  Future<void> _openDirectory(BrowserEntry entry) async {
    _browserTrail.add((
      uri: _browserUri,
      label: _browserLabel,
      rootUri: _browserRootUri,
    ));
    setState(() {
      _browserUri = entry.uri;
      _browserLabel = entry.name;
      _browserRootUri = _browserRootUri ?? entry.uri;
    });
    await _loadChildren(entry.uri);
  }

  Future<void> _browserBack() async {
    if (_browserTrail.isEmpty) {
      _browserGeneration++;
      setState(() {
        _browserOpen = false;
        _browserUri = null;
        _browserLabel = null;
        _browserRootUri = null;
        _children = const <BrowserEntry>[];
        _browserLoading = false;
        _browserError = null;
        _browserErrorRecovery = null;
        _announcement = 'Returned to Recently read';
      });
      return;
    }
    final previous = _browserTrail.removeLast();
    setState(() {
      _browserUri = previous.uri;
      _browserLabel = previous.label;
      _browserRootUri = previous.rootUri;
    });
    final uri = previous.uri;
    if (uri != null && uri.isNotEmpty) {
      await _loadChildren(uri);
    } else {
      setState(() {
        _children = const <BrowserEntry>[];
        _browserLoading = false;
        _browserError = null;
        _browserErrorRecovery = null;
        _announcement = 'Browsing pinned folders';
      });
    }
  }

  Future<void> _openBrowserFile(BrowserEntry entry) async {
    final controller = _controller;
    if (controller == null || !entry.enabled) return;
    if (controller.isBrowserPickPending) {
      // UXL-02: let the awaiting Re-pick/Pick flow consume this one-off grant.
      controller.completeBrowserPick(entry.uri);
      return;
    }
    await controller.openUri(entry.uri, treeGrant: _browserRootUri);
    if (mounted && controller.error != null) {
      _announce('Could not open ${entry.name}. ${controller.error!.message}');
    }
  }

  Future<void> _openCurrentAsImageFolder() async {
    final controller = _controller;
    final uri = _browserUri;
    if (controller == null || uri == null || uri.isEmpty) return;
    if (controller.isBrowserPickPending) {
      controller.completeBrowserPick(uri);
      return;
    }
    await controller.openUri(uri, treeGrant: _browserRootUri ?? uri);
  }

  Future<void> _openImageFolder(BrowserEntry entry) async {
    final controller = _controller;
    if (controller == null || entry.uri.isEmpty) return;
    if (controller.isBrowserPickPending) {
      controller.completeBrowserPick(entry.uri);
      return;
    }
    await controller.openUri(entry.uri, treeGrant: entry.uri);
    if (mounted && controller.error != null) {
      _announce('Could not open image folder. ${controller.error!.message}');
    }
  }

  /// D180/D193/D207/AC-206..AC-212: one bounded in-memory decode per recent
  /// row; failure or timeout skips the thumbnail without touching ImageCache.
  Future<void> _loadCovers(List<BookRecord> recents) async {
    final controller = _controller;
    if (controller == null) return;
    for (final book in recents) {
      if (_looksStale(book) ||
          _covers.containsKey(book.sessionUuid) ||
          _coverUnavailable.contains(book.sessionUuid) ||
          _coverPending.contains(book.sessionUuid)) {
        continue;
      }
      _coverPending.add(book.sessionUuid);
      Future<ui.Image>? decodeFuture;
      try {
        final result = await _withCoverDeadline(
          _v11.cover(
            book.lastUri,
            format: book.format.isEmpty ? null : book.format,
          ),
        );
        if (!mounted) return;
        if (result == null ||
            result.data.isEmpty ||
            result.width <= 0 ||
            result.height <= 0) {
          _coverUnavailable.add(book.sessionUuid);
          continue;
        }
        final bytes = base64Decode(result.data);
        decodeFuture = _decodeCoverThumb(bytes);
        final image = await _withCoverDeadline(decodeFuture);
        if (!mounted) {
          image.dispose();
          return;
        }
        setState(() {
          _covers[book.sessionUuid]?.dispose();
          _covers[book.sessionUuid] = image;
        });
      } on TimeoutException {
        // D207/AC-211: skip on deadline; dispose a late decode result.
        final pending = decodeFuture;
        if (pending != null) {
          unawaited(
            pending.then(
              (ui.Image late) => late.dispose(),
              onError: (Object _) {},
            ),
          );
        }
        if (mounted) _coverUnavailable.add(book.sessionUuid);
      } on Object {
        if (mounted) _coverUnavailable.add(book.sessionUuid);
      } finally {
        _coverPending.remove(book.sessionUuid);
      }
    }
  }

  Future<ui.Image> _decodeCoverThumb(Uint8List bytes) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final codec = await PaintingBinding.instance.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (int width, int height) {
        // VC-12: match the 48x64dp reserved slot at device pixel ratio.
        final targetPx = (64 * MediaQuery.devicePixelRatioOf(context)).clamp(
          64.0,
          2048.0,
        );
        final longest = width > height ? width : height;
        final scale = longest > 0 ? targetPx / longest : 1.0;
        return ui.TargetImageSize(
          width: (width * scale).round().clamp(1, 2048),
          height: (height * scale).round().clamp(1, 2048),
        );
      },
    );
    try {
      final frame = await codec.getNextFrame();
      return frame.image;
    } finally {
      codec.dispose();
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
      !(controller.busy || _busyAction) &&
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
          // UXL-12: select through the in-app browser so metadata can re-link.
          unawaited(() async {
            final uri = await controller.awaitBrowserPick();
            if (uri != null && uri.isNotEmpty && mounted) {
              await controller.openUri(uri);
            }
          }());
        }
      case LocusErrorAction.pickFile:
        unawaited(_enterBrowser());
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
    final disabled = controller.busy || _busyAction;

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
                  if (_browserOpen) ...<Widget>[
                    SizedBox(
                      width: 48,
                      height: 48,
                      child: Semantics(
                        button: true,
                        enabled: !disabled,
                        label: _browserTrail.isEmpty
                            ? 'Back to Recently read'
                            : 'Back to parent folder',
                        onTap: disabled ? null : _browserBack,
                        child: ExcludeSemantics(
                          child: GestureDetector(
                            onTap: disabled ? null : _browserBack,
                            behavior: HitTestBehavior.opaque,
                            child: Center(
                              child: RetroIcon(
                                Icons.arrow_back,
                                tokens: tokens,
                                size: 24,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Text(
                      _browserOpen
                          ? (_browserLabel ?? 'Browse files')
                          : 'Locus Reader',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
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
          child: PopScope<void>(
            // AC-338: explicit back behavior inside the in-place browser;
            // back from the root returns to Picker/Recents, not the launcher.
            canPop: !_browserOpen,
            onPopInvokedWithResult: (bool didPop, Object? result) {
              if (!didPop) unawaited(_browserBack());
            },
            child: RefreshIndicator(
              onRefresh: () async {
                await _loadPins();
                if (_browserOpen && _browserUri != null) {
                  await _loadChildren(_browserUri!);
                }
                await controller.refresh();
              },
              child: ListView(
                padding: EdgeInsets.only(
                  bottom: 32 + MediaQuery.viewPaddingOf(context).bottom,
                ),
                children: <Widget>[
                  Semantics(
                    liveRegion: true,
                    label: _announcement,
                    child: const SizedBox(width: 1, height: 1),
                  ),
                  // DC-5: keep the labeled busy indicator while work is in flight.
                  if (controller.busy || _busyAction)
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
                          semanticsLabel: 'Opening book or loading folders',
                        ),
                      ),
                    ),
                  if (controller.loaded &&
                      !controller.bannerDismissed &&
                      !_browserOpen)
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
                          _canRunErrorAction(
                            controller.error!.action,
                            controller,
                          )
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
                  if (_browserOpen)
                    _browserSection(controller, tokens, disabled)
                  else ...<Widget>[
                    const SizedBox(height: LocusChromeMetrics.betweenSections),
                    _PinnedRow(
                      pins: _pins,
                      loading: _pinsLoading,
                      error: _pinsError,
                      disabled: disabled,
                      tokens: tokens,
                      onOpen: _openPin,
                      onUnpin: _unpin,
                      onRetry: _loadPins,
                    ),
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
                      // visible 1px bevel button keeps its short label.
                      child: Semantics(
                        button: true,
                        enabled: !disabled,
                        label: 'Browse files in your pinned folders',
                        onTap: disabled ? null : _enterBrowser,
                        child: ExcludeSemantics(
                          child: BevelButton(
                            label: 'Browse files',
                            icon: Icons.folder_open_outlined,
                            primary: true,
                            onPressed: disabled ? null : _enterBrowser,
                            tokens: tokens,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: LocusChromeMetrics.betweenRows),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Semantics(
                        button: true,
                        enabled: !disabled,
                        label: 'Browse folders and grant folder access',
                        onTap: disabled ? null : _chooseFolder,
                        child: ExcludeSemantics(
                          child: BevelButton(
                            label: 'Browse folders',
                            icon: Icons.photo_library_outlined,
                            onPressed: disabled ? null : _chooseFolder,
                            tokens: tokens,
                          ),
                        ),
                      ),
                    ),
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
                      Padding(
                        padding: const EdgeInsets.all(24),
                        child: Center(
                          child: CircularProgressIndicator(
                            color: tokens.accentOnSurface,
                            backgroundColor: tokens.progressTrack,
                          ),
                        ),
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
                        cover: _covers[book.sessionUuid],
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
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// D175/D203/AC-337..AC-353: in-place Picker/Recents body for the SAF browser.
  Widget _browserSection(
    LocusController controller,
    LocusTokens tokens,
    bool disabled,
  ) {
    final actions = <Widget>[];
    if (_browserUri != null) {
      if (_hasImageChild) {
        actions.add(
          Semantics(
            button: true,
            enabled: !disabled,
            label: 'Open ${_browserLabel ?? 'this folder'} as an image folder',
            onTap: disabled ? null : _openCurrentAsImageFolder,
            child: ExcludeSemantics(
              child: BevelButton(
                label: 'Open image folder',
                icon: Icons.photo_library_outlined,
                onPressed: disabled ? null : _openCurrentAsImageFolder,
                tokens: tokens,
              ),
            ),
          ),
        );
      }
      if (_browserRootUri != null &&
          !_pins.any((pin) => pin.uri == _browserRootUri)) {
        actions.add(
          Semantics(
            button: true,
            enabled: !disabled,
            label: 'Pin this folder for quick access',
            onTap: disabled ? null : _pinCurrentRoot,
            child: ExcludeSemantics(
              child: BevelButton(
                label: 'Pin folder',
                icon: Icons.push_pin_outlined,
                onPressed: disabled ? null : _pinCurrentRoot,
                tokens: tokens,
              ),
            ),
          ),
        );
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SizedBox(height: LocusChromeMetrics.betweenSections),
        if (_browserUri != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: InsetWell(
              tokens: tokens,
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    _browserLabel ?? 'Folder',
                    style: TextStyle(
                      fontFamily: 'serif',
                      fontFamilyFallback: const <String>[
                        'Noto Serif',
                        'Georgia',
                      ],
                      fontWeight: FontWeight.w600,
                      fontSize: LocusChromeMetrics.sectionTitleSize,
                      color: tokens.onPage,
                    ),
                  ),
                  if (actions.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 12),
                    Wrap(spacing: 8, runSpacing: 8, children: actions),
                  ],
                ],
              ),
            ),
          ),
        if (_browserLoading)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: InsetWell(
              tokens: tokens,
              child: Row(
                children: <Widget>[
                  SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                      color: tokens.accentOnSurface,
                      backgroundColor: tokens.progressTrack,
                      strokeWidth: 2,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Loading folder contents',
                      style: TextStyle(
                        fontFamily: 'sans-serif',
                        fontSize: LocusChromeMetrics.helperSize,
                        height: LocusChromeMetrics.helperHeight,
                        color: tokens.onPage,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (!_browserLoading && _browserError != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: InsetWell(
              tokens: tokens,
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    _browserError!,
                    style: TextStyle(
                      fontFamily: 'serif',
                      fontFamilyFallback: const <String>[
                        'Noto Serif',
                        'Georgia',
                      ],
                      fontWeight: FontWeight.w600,
                      fontSize: LocusChromeMetrics.controlTitleSize,
                      color: tokens.onPage,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _browserErrorRecovery ?? '',
                    style: TextStyle(
                      fontFamily: 'sans-serif',
                      fontSize: LocusChromeMetrics.helperSize,
                      height: LocusChromeMetrics.helperHeight,
                      color: tokens.onPage,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      Semantics(
                        button: true,
                        enabled: !disabled,
                        label: 'Retry loading folder',
                        onTap: disabled
                            ? null
                            : () => unawaited(
                                _browserUri == null
                                    ? _loadPins()
                                    : _loadChildren(_browserUri!),
                              ),
                        child: ExcludeSemantics(
                          child: BevelButton(
                            label: 'Retry',
                            icon: Icons.refresh,
                            onPressed: disabled
                                ? null
                                : () => unawaited(
                                    _browserUri == null
                                        ? _loadPins()
                                        : _loadChildren(_browserUri!),
                                  ),
                            tokens: tokens,
                          ),
                        ),
                      ),
                      Semantics(
                        button: true,
                        enabled: !disabled,
                        label: 'Settings, SD card access',
                        onTap: disabled ? null : controller.openSettings,
                        child: ExcludeSemantics(
                          child: BevelButton(
                            label: 'Settings',
                            icon: Icons.settings_outlined,
                            onPressed: disabled
                                ? null
                                : controller.openSettings,
                            tokens: tokens,
                          ),
                        ),
                      ),
                      Semantics(
                        button: true,
                        enabled: !disabled,
                        label: 'Back to Recently read',
                        onTap: disabled ? null : _browserBack,
                        child: ExcludeSemantics(
                          child: BevelButton(
                            label: 'Back',
                            icon: Icons.arrow_back,
                            onPressed: disabled ? null : _browserBack,
                            tokens: tokens,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        if (!_browserLoading && _browserError == null) ...<Widget>[
          if (_pinsError != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
              child: InsetWell(
                tokens: tokens,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      _pinsError!,
                      style: TextStyle(
                        fontFamily: 'sans-serif',
                        fontSize: LocusChromeMetrics.helperSize,
                        color: tokens.onPage,
                      ),
                    ),
                    const SizedBox(height: 8),
                    BevelButton(
                      label: 'Retry loading pinned folders',
                      icon: Icons.refresh,
                      tokens: tokens,
                      onPressed: disabled ? null : _loadPins,
                    ),
                  ],
                ),
              ),
            ),
          if (_browserUri == null) ...<Widget>[
            if (_pinsLoading)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
                child: LinearProgressIndicator(
                  color: tokens.accentOnSurface,
                  backgroundColor: tokens.progressTrack,
                  semanticsLabel: 'Loading pinned folders',
                ),
              ),
            if (_pins.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
                child: InsetWell(
                  tokens: tokens,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'No pinned folders yet',
                        style: TextStyle(
                          fontFamily: 'serif',
                          fontFamilyFallback: const <String>[
                            'Noto Serif',
                            'Georgia',
                          ],
                          fontWeight: FontWeight.w600,
                          fontSize: LocusChromeMetrics.controlTitleSize,
                          color: tokens.onPage,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Choose a folder to browse and read in place, or open a folder shared with Locus Reader. No copies are kept.',
                        style: TextStyle(
                          fontFamily: 'sans-serif',
                          fontSize: LocusChromeMetrics.helperSize,
                          height: LocusChromeMetrics.helperHeight,
                          color: tokens.onPage,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            for (final pin in _pins)
              _BrowserRootRow(
                pin: pin,
                disabled: disabled,
                tokens: tokens,
                onOpen: () => unawaited(_openPin(pin)),
                onUnpin: () => unawaited(_unpin(pin)),
              ),
          ] else if (_children.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
              child: InsetWell(
                tokens: tokens,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'This folder is empty',
                      style: TextStyle(
                        fontFamily: 'serif',
                        fontFamilyFallback: const <String>[
                          'Noto Serif',
                          'Georgia',
                        ],
                        fontWeight: FontWeight.w600,
                        fontSize: LocusChromeMetrics.controlTitleSize,
                        color: tokens.onPage,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Choose another pinned folder or go back to Recently read.',
                      style: TextStyle(
                        fontFamily: 'sans-serif',
                        fontSize: LocusChromeMetrics.helperSize,
                        height: LocusChromeMetrics.helperHeight,
                        color: tokens.onPage,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Semantics(
                      button: true,
                      enabled: !disabled,
                      label: 'Back to Recently read',
                      onTap: disabled ? null : _browserBack,
                      child: ExcludeSemantics(
                        child: BevelButton(
                          label: 'Back',
                          icon: Icons.arrow_back,
                          onPressed: disabled ? null : _browserBack,
                          tokens: tokens,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            for (final entry in _children)
              _BrowserEntryRow(
                entry: entry,
                disabled: disabled,
                tokens: tokens,
                onOpenDirectory: () => unawaited(_openDirectory(entry)),
                onOpenImageFolder: () => unawaited(_openImageFolder(entry)),
                onOpenFile: () => unawaited(_openBrowserFile(entry)),
              ),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
          child: Semantics(
            button: true,
            enabled: !disabled,
            label: 'Browse folders and grant folder access',
            onTap: disabled ? null : _chooseFolder,
            child: ExcludeSemantics(
              child: BevelButton(
                label: 'Browse folders',
                icon: Icons.photo_library_outlined,
                onPressed: disabled ? null : _chooseFolder,
                tokens: tokens,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// D178/D204/AC-192: compact horizontally scrollable pinned folder row.
class _PinnedRow extends StatelessWidget {
  const _PinnedRow({
    required this.pins,
    required this.loading,
    required this.error,
    required this.disabled,
    required this.tokens,
    required this.onOpen,
    required this.onUnpin,
    required this.onRetry,
  });

  final List<PinEntry> pins;
  final bool loading;
  final String? error;
  final bool disabled;
  final LocusTokens tokens;
  final void Function(PinEntry) onOpen;
  final void Function(PinEntry) onUnpin;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    if (!loading && error == null && pins.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        24,
        0,
        24,
        LocusChromeMetrics.betweenSections,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (loading)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: LinearProgressIndicator(
                color: tokens.accentOnSurface,
                backgroundColor: tokens.progressTrack,
                semanticsLabel: 'Loading pinned folders',
              ),
            ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: InsetWell(
                tokens: tokens,
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      error!,
                      style: TextStyle(
                        fontFamily: 'sans-serif',
                        fontSize: LocusChromeMetrics.helperSize,
                        height: LocusChromeMetrics.helperHeight,
                        color: tokens.onPage,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Semantics(
                      button: true,
                      enabled: !disabled,
                      label: 'Retry loading pinned folders',
                      onTap: disabled ? null : onRetry,
                      child: ExcludeSemantics(
                        child: BevelButton(
                          label: 'Retry',
                          icon: Icons.refresh,
                          onPressed: disabled ? null : onRetry,
                          tokens: tokens,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (pins.isNotEmpty)
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 72),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: <Widget>[
                    for (final pin in pins) ...<Widget>[
                      _PinChip(
                        pin: pin,
                        disabled: disabled,
                        tokens: tokens,
                        onOpen: () => onOpen(pin),
                        onUnpin: () => onUnpin(pin),
                      ),
                      const SizedBox(width: 12),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// D42/D204/AC-345/AC-346: named TalkBack open/unpin nodes, each >=48dp.
class _PinChip extends StatelessWidget {
  const _PinChip({
    required this.pin,
    required this.disabled,
    required this.tokens,
    required this.onOpen,
    required this.onUnpin,
  });

  final PinEntry pin;
  final bool disabled;
  final LocusTokens tokens;
  final VoidCallback onOpen;
  final VoidCallback onUnpin;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 240,
      child: InsetWell(
        tokens: tokens,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Semantics(
                button: true,
                enabled: !disabled,
                label: 'Open pinned folder ${pin.label}',
                onTap: disabled ? null : onOpen,
                child: ExcludeSemantics(
                  child: GestureDetector(
                    onTap: disabled ? null : onOpen,
                    behavior: HitTestBehavior.opaque,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Row(
                        children: <Widget>[
                          RetroIcon(
                            Icons.folder_outlined,
                            tokens: tokens,
                            size: 24,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              pin.label.isEmpty ? 'Pinned folder' : pin.label,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'sans-serif',
                                fontSize: LocusChromeMetrics.controlTitleSize,
                                fontWeight: FontWeight.w600,
                                color: disabled
                                    ? tokens.separation
                                    : tokens.onPage,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 48,
              height: 48,
              child: Semantics(
                button: true,
                enabled: !disabled,
                label: 'Unpin folder ${pin.label}',
                onTap: disabled ? null : onUnpin,
                child: ExcludeSemantics(
                  child: GestureDetector(
                    onTap: disabled ? null : onUnpin,
                    behavior: HitTestBehavior.opaque,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(color: tokens.outline, width: 1),
                      ),
                      child: Center(
                        child: RetroIcon(Icons.close, tokens: tokens, size: 20),
                      ),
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
}

/// D203/AC-185/AC-186/AC-192: one selectable pinned root row in the browser.
class _BrowserRootRow extends StatelessWidget {
  const _BrowserRootRow({
    required this.pin,
    required this.disabled,
    required this.tokens,
    required this.onOpen,
    required this.onUnpin,
  });

  final PinEntry pin;
  final bool disabled;
  final LocusTokens tokens;
  final VoidCallback onOpen;
  final VoidCallback onUnpin;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
      child: InsetWell(
        tokens: tokens,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Semantics(
                button: true,
                enabled: !disabled,
                label: 'Open pinned folder ${pin.label}',
                onTap: disabled ? null : onOpen,
                child: ExcludeSemantics(
                  child: GestureDetector(
                    onTap: disabled ? null : onOpen,
                    behavior: HitTestBehavior.opaque,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Row(
                        children: <Widget>[
                          RetroIcon(
                            Icons.folder_outlined,
                            tokens: tokens,
                            size: 24,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              pin.label.isEmpty ? 'Pinned folder' : pin.label,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'serif',
                                fontFamilyFallback: const <String>[
                                  'Noto Serif',
                                  'Georgia',
                                ],
                                fontWeight: FontWeight.w600,
                                fontSize: LocusChromeMetrics.controlTitleSize,
                                color: disabled
                                    ? tokens.separation
                                    : tokens.onPage,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 48,
              height: 48,
              child: Semantics(
                button: true,
                enabled: !disabled,
                label: 'Unpin folder ${pin.label}',
                onTap: disabled ? null : onUnpin,
                child: ExcludeSemantics(
                  child: GestureDetector(
                    onTap: disabled ? null : onUnpin,
                    behavior: HitTestBehavior.opaque,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(color: tokens.outline, width: 1),
                      ),
                      child: Center(
                        child: RetroIcon(Icons.close, tokens: tokens, size: 20),
                      ),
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
}

/// D205/D222/AC-188..AC-191/AC-344..AC-348: one SAF child per row, with
/// one actionable TalkBack node; disabled P0 items use AA-safe disabled shades.
class _BrowserEntryRow extends StatelessWidget {
  const _BrowserEntryRow({
    required this.entry,
    required this.disabled,
    required this.tokens,
    required this.onOpenDirectory,
    required this.onOpenImageFolder,
    required this.onOpenFile,
  });

  final BrowserEntry entry;
  final bool disabled;
  final LocusTokens tokens;
  final VoidCallback onOpenDirectory;
  final VoidCallback onOpenImageFolder;
  final VoidCallback onOpenFile;

  @override
  Widget build(BuildContext context) {
    final isDir = entry.isDir;
    final format = entry.format?.trim().isNotEmpty == true
        ? entry.format!.toUpperCase()
        : (entry.mime.contains('/')
              ? entry.mime.split('/').last.toUpperCase()
              : '');
    final isImageFolder =
        isDir &&
        (entry.format?.toLowerCase() == 'image_folder' ||
            entry.format?.toLowerCase() == 'images' ||
            entry.format?.toLowerCase() == 'image-folder');
    final supported = isDir || entry.enabled;
    final enabled = !disabled && supported;
    final VoidCallback? action = !enabled
        ? null
        : isDir
        ? (isImageFolder ? onOpenImageFolder : onOpenDirectory)
        : onOpenFile;
    final semanticLabel = isDir
        ? (isImageFolder
              ? 'Open image folder ${entry.name}'
              : 'Open folder ${entry.name}')
        : entry.enabled
        ? 'Open ${entry.name}, $format file'
        : '${entry.name}, $format, disabled. Enable this format in $_kFormatHandlersSetting to open it.';
    final foreground = supported ? tokens.onPage : tokens.separation;
    final badgeColor = supported ? tokens.accentOnSurface : tokens.separation;

    return Semantics(
      container: true,
      explicitChildNodes: true,
      button: true,
      enabled: enabled,
      label: semanticLabel,
      onTap: action,
      // UXL-17: physical taps must work alongside TalkBack SemanticsAction.tap.
      child: GestureDetector(
        onTap: action,
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
          child: InsetWell(
            tokens: tokens,
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Row(
                    children: <Widget>[
                      RetroIcon(
                        isDir
                            ? (isImageFolder
                                  ? Icons.photo_library_outlined
                                  : Icons.folder_outlined)
                            : Icons.description_outlined,
                        tokens: tokens,
                        size: 24,
                        disabled: !enabled,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          entry.name.isEmpty ? 'Untitled' : entry.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'serif',
                            fontFamilyFallback: const <String>[
                              'Noto Serif',
                              'Georgia',
                            ],
                            fontWeight: FontWeight.w600,
                            fontSize: LocusChromeMetrics.controlTitleSize,
                            color: foreground,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (isImageFolder || format.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    isImageFolder ? 'IMAGE FOLDER' : format,
                    style: TextStyle(
                      fontFamily: 'sans-serif',
                      fontSize: LocusChromeMetrics.badgeSize,
                      fontWeight: FontWeight.w600,
                      color: badgeColor,
                    ),
                  ),
                ],
                if (!isDir && !entry.enabled) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    'Disabled. Enable in $_kFormatHandlersSetting.',
                    style: TextStyle(
                      fontFamily: 'sans-serif',
                      fontSize: LocusChromeMetrics.helperSize,
                      height: LocusChromeMetrics.helperHeight,
                      color: tokens.separation,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// D30/D65/D66/D115/D180/D201: metadata plus reserved bounded cover slot;
/// never a file path. Decorative cover is excluded from TalkBack semantics.
class _RecentRow extends StatelessWidget {
  const _RecentRow({
    required this.book,
    required this.cover,
    required this.stale,
    required this.disabled,
    required this.tokens,
    required this.onOpen,
    required this.onRepick,
  });

  final BookRecord book;
  final ui.Image? cover;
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
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                _CoverThumb(cover: cover, tokens: tokens),
                const SizedBox(width: 12),
                Expanded(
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
                            BevelButton(
                              label: 'Re-pick file',
                              tokens: tokens,
                              onPressed: disabled ? null : onRepick,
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
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// D180/D201/§3.14.20: reserved bounded 48x64dp decorative thumb slot;
/// RawImage paints an in-memory ui.Image without entering Flutter ImageCache.
class _CoverThumb extends StatelessWidget {
  const _CoverThumb({required this.cover, required this.tokens});

  final ui.Image? cover;
  final LocusTokens tokens;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(
        width: 48,
        height: 64,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: tokens.progressTrack,
            border: Border.all(color: tokens.outline, width: 1),
          ),
          child: cover == null
              ? Center(
                  child: RetroIcon(
                    Icons.menu_book_outlined,
                    tokens: tokens,
                    size: 20,
                  ),
                )
              : RawImage(image: cover!, fit: BoxFit.cover),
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
              'Use "Browse files" to open a pinned folder, or "Browse folders" to grant a new one. Books, comics, and image folders open in place; no copies are kept. You can also share a document with Locus Reader from your file manager.',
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
