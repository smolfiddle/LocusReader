import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/contracts.dart';
import 'core/errors.dart';
import 'core/logging.dart';
import 'core/theme.dart';
import 'features/picker_recent/picker_recent_screen.dart';
import 'features/reader/reader_screen.dart';
import 'features/settings/settings_screen.dart';

/// D8/D41: three routed surfaces plus the one-time first-run banner on Picker.
enum LocusSurface { picker, reader, settings }

/// D8/D58/D95: platform pushes VIEW intent outcomes on the single `locus/bridge` channel.
const String kOpenUriMethod = 'openUri';
const String kOpenBrowserMethod = 'openBrowser';
const String kInitialIntentMethod = 'initialIntent';
const String kIntentRejectedMethod = 'onIntentRejected';
const String kIntentErrorMethod = 'onIntentError';
const String kExternalEditMethod = 'onExternalEdit';

@immutable
class UriIntent {
  const UriIntent(this.uri, {this.treeGrant});
  final String uri;
  final String? treeGrant;
}

@immutable
class IntentRejection {
  const IntentRejection(this.message, {this.uri});
  final String message;
  final String? uri;
}

/// D37/D68/D79: external hash drift detected by the platform for an active session.
@immutable
class ExternalEditEvent {
  const ExternalEditEvent(this.sessionId, this.notice);
  final String sessionId;
  final String notice;
}

/// D100/D147/D162: optional platform-persisted theme and global accent slots.
/// Uses the single `locus/bridge` channel; when no platform handlers are wired
/// yet, reads fall back to the light/ice defaults and writes stay in controller
/// memory for the running session.
abstract interface class LocusAppearanceStore {
  Future<String?> readingTheme();
  Future<void> setReadingTheme(String value);
  Future<String?> accent();
  Future<void> setAccent(String value);
  Future<String?> readingMode();
  Future<void> setReadingMode(String value);
  Future<String?> readingPadding();
  Future<void> setReadingPadding(String value);
  Future<String?> readingFontSize();
  Future<void> setReadingFontSize(String value);
  Future<String?> readingLineHeight();
  Future<void> setReadingLineHeight(String value);
}

const String kReadingThemeMethod = 'readingTheme';
const String kSetReadingThemeMethod = 'setReadingTheme';
const String kAccentMethod = 'accent';
const String kSetAccentMethod = 'setAccent';
const String kReadingModeMethod = 'readingMode';
const String kSetReadingModeMethod = 'setReadingMode';
const String kReadingPaddingMethod = 'readingPadding';
const String kSetReadingPaddingMethod = 'setReadingPadding';
const String kReadingFontSizeMethod = 'readingFontSize';
const String kSetReadingFontSizeMethod = 'setReadingFontSize';
const String kReadingLineHeightMethod = 'readingLineHeight';
const String kSetReadingLineHeightMethod = 'setReadingLineHeight';
const String kAppearanceArgValue = 'value';

class _ChannelAppearanceStore implements LocusAppearanceStore {
  _ChannelAppearanceStore({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(LocusMethods.channel);

  final MethodChannel _channel;

  Future<String?> _read(String method) async {
    try {
      final raw = await _channel.invokeMethod<dynamic>(method);
      if (raw is String) return raw;
      if (raw is Map) {
        return raw[kAppearanceArgValue] as String? ?? raw[method] as String?;
      }
      return null;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<void> _write(String method, String value) async {
    try {
      await _channel.invokeMethod<void>(method, <String, dynamic>{
        kAppearanceArgValue: value,
      });
    } on MissingPluginException {
      // Defensive fallback when the platform plugin is unavailable.
    }
  }

  @override
  Future<String?> readingTheme() => _read(kReadingThemeMethod);

  @override
  Future<void> setReadingTheme(String value) =>
      _write(kSetReadingThemeMethod, value);

  @override
  Future<String?> accent() => _read(kAccentMethod);

  @override
  Future<void> setAccent(String value) => _write(kSetAccentMethod, value);

  @override
  Future<String?> readingMode() => _read(kReadingModeMethod);

  @override
  Future<void> setReadingMode(String value) =>
      _write(kSetReadingModeMethod, value);

  @override
  Future<String?> readingPadding() => _read(kReadingPaddingMethod);

  @override
  Future<void> setReadingPadding(String value) =>
      _write(kSetReadingPaddingMethod, value);

  @override
  Future<String?> readingFontSize() => _read(kReadingFontSizeMethod);

  @override
  Future<void> setReadingFontSize(String value) =>
      _write(kSetReadingFontSizeMethod, value);

  @override
  Future<String?> readingLineHeight() => _read(kReadingLineHeightMethod);

  @override
  Future<void> setReadingLineHeight(String value) =>
      _write(kSetReadingLineHeightMethod, value);
}

/// D95: stream adapter for the single `locus/bridge` channel.
class LocusIntentListener {
  LocusIntentListener({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(LocusMethods.channel);

  final MethodChannel _channel;
  final StreamController<UriIntent> _controller =
      StreamController<UriIntent>.broadcast();
  final StreamController<IntentRejection> _rejections =
      StreamController<IntentRejection>.broadcast();
  final StreamController<ExternalEditEvent> _externalEdits =
      StreamController<ExternalEditEvent>.broadcast();
  final StreamController<String> _browserOpens =
      StreamController<String>.broadcast();

  Stream<UriIntent> get stream => _controller.stream;
  Stream<IntentRejection> get rejections => _rejections.stream;
  Stream<ExternalEditEvent> get externalEdits => _externalEdits.stream;
  Stream<String> get browserOpens => _browserOpens.stream;

  Future<void> start() async {
    _channel.setMethodCallHandler(_onMethodCall);
    // Best-effort replay for a VIEW intent delivered before Flutter attached.
    try {
      final initial = await _channel.invokeMapMethod<String, dynamic>(
        kInitialIntentMethod,
      );
      if (initial != null) {
        if (initial['openBrowser'] == true) {
          _emitBrowser(initial[LocusMethods.argUri] as String?);
        } else {
          _emit(initial);
        }
      }
    } on MissingPluginException {
      // Platform may only push openUri directly.
    } on PlatformException {
      // Platform may push openUri without answering initialIntent.
    }
  }

  Future<dynamic> _onMethodCall(MethodCall call) async {
    if (call.arguments is! Map) return null;
    final args = Map<String, dynamic>.from(call.arguments as Map);
    switch (call.method) {
      case kOpenUriMethod:
        _emit(args);
      case kOpenBrowserMethod:
        _emitBrowser(args[LocusMethods.argUri] as String?);
      case kIntentRejectedMethod:
      case kIntentErrorMethod:
        _emitRejection(args);
      case kExternalEditMethod:
        _emitExternalEdit(args);
    }
    return null;
  }

  void _emit(Map<String, dynamic> args) {
    final uri = args[LocusMethods.argUri] as String?;
    if (uri == null || uri.isEmpty) return;
    if (!_controller.isClosed) {
      _controller.add(
        UriIntent(uri, treeGrant: args[LocusMethods.argTreeGrant] as String?),
      );
    }
  }

  void _emitBrowser(String? uri) {
    if (uri == null || uri.isEmpty) return;
    if (!_browserOpens.isClosed) {
      _browserOpens.add(uri);
    }
  }

  void _emitRejection(Map<String, dynamic> args) {
    final raw = (args[LocusMethods.resError] as String?)?.trim();
    final message = raw == null || raw.isEmpty
        ? 'This file could not be opened from an intent.'
        : raw;
    if (!_rejections.isClosed) {
      _rejections.add(
        IntentRejection(message, uri: args[LocusMethods.argUri] as String?),
      );
    }
  }

  void _emitExternalEdit(Map<String, dynamic> args) {
    final sessionId = args[LocusMethods.argSessionId] as String?;
    final notice = args[LocusMethods.resNotice] as String?;
    if (sessionId == null || sessionId.isEmpty) return;
    if (notice == null || notice.trim().isEmpty) return;
    if (!_externalEdits.isClosed) {
      _externalEdits.add(ExternalEditEvent(sessionId, notice.trim()));
    }
  }

  Future<void> dispose() async {
    _channel.setMethodCallHandler(null);
    await _controller.close();
    await _rejections.close();
    await _externalEdits.close();
    await _browserOpens.close();
  }
}

/// D15: UI state holder; features use this rather than MethodChannels directly.
class LocusController extends ChangeNotifier {
  LocusController({
    required this.bridge,
    LocusDiagnosticLog? log,
    LocusIntentListener? intentListener,
    LocusAppearanceStore? appearanceStore,
  }) : log = log ?? LocusDiagnosticLog(),
       _intentListener = intentListener ?? LocusIntentListener(),
       _appearanceStore =
           appearanceStore ??
           (bridge is LocusAppearanceStore
               ? bridge as LocusAppearanceStore
               : _ChannelAppearanceStore());

  final LocusBridge bridge;
  final LocusDiagnosticLog log;
  final LocusIntentListener _intentListener;
  final LocusAppearanceStore _appearanceStore;

  StreamSubscription<UriIntent>? _intentSub;
  StreamSubscription<IntentRejection>? _rejectionSub;
  StreamSubscription<ExternalEditEvent>? _externalEditSub;
  StreamSubscription<String>? _browserOpenSub;

  LocusSurface _surface = LocusSurface.picker;
  OpenResult? _openResult;
  String? _currentUri;
  List<BookRecord> _recents = const [];
  bool _loaded = false;
  bool _busy = false;
  bool _bannerDismissed = true;
  String? _treeGrant;
  LocusUiError? _error;
  LocusNotice? _notice;
  // D383: Light is the launch fallback (retro Platinum); stored choices persist.
  ReadingTheme _readingTheme = ReadingTheme.light;
  LocusAccent _accent = LocusAccent.ice;
  LocusReadingMode _readingMode = LocusReadingMode.vertical;
  double _readingPadding = 24.0;
  double _readingFontSize = 16.0;
  double _readingLineHeight = 1.55;
  int _cacheCapMb = 256;
  List<String> _enabledFormats = const [];
  bool _formatsLoaded = false;
  int _reloadEpoch = 0;
  ({String sessionUuid, String uri})? _pendingRepick;
  String? _errorUri;
  bool _reloadPending = false;
  bool _recentsEnabled = true;
  String? _pendingBrowserUri;
  BrowserPreferences _browserPreferences = const BrowserPreferences();
  Future<void> _browserPreferencesWrite = Future<void>.value();

  LocusSurface get surface => _surface;
  OpenResult? get openResult => _openResult;
  String? get currentUri => _currentUri;
  List<BookRecord> get recents => _recents;
  bool get loaded => _loaded;

  /// DC-5: true while a pick/open/re-pick/reload is in flight.
  bool get busy => _busy;
  bool get bannerDismissed => _bannerDismissed;
  LocusUiError? get error => _error;

  /// URI of the most recent failure, used to match a stale session in recents.
  String? get errorUri => _errorUri;
  LocusNotice? get notice => _notice;
  ReadingTheme get readingTheme => _readingTheme;
  LocusAccent get accent => _accent;
  LocusReadingMode get readingMode => _readingMode;
  double get readingPadding => _readingPadding;
  double get readingFontSize => _readingFontSize;
  double get readingLineHeight => _readingLineHeight;

  /// D100/D159: resolved Platinum-first tokens for the active theme + accent.
  LocusTokens get tokens => resolveLocusTokens(_readingTheme, _accent);
  int get cacheCapMb => _cacheCapMb;
  List<String> get enabledFormats => _enabledFormats;
  int get reloadEpoch => _reloadEpoch;
  bool get hasPendingRepick => _pendingRepick != null;
  bool get recentsEnabled => _recentsEnabled;
  String? consumePendingBrowserUri() {
    final uri = _pendingBrowserUri;
    _pendingBrowserUri = null;
    return uri;
  }

  BrowserPreferences get browserPreferences => _browserPreferences;

  /// D37/D79/D85/AC-42: awaiting explicit user confirmation before reload.
  bool get reloadPending => _reloadPending;

  /// D45/D64: persisted tree URI held for in-place image folder opens.
  String? get treeGrant => _treeGrant;

  /// D317: first-run guidance names the single in-app file manager entry.
  String get firstRunGuidance =>
      'Open books, comics, and image folders in place. Tap "Browse files" to '
      'open a book or folder from your device or folders you added. '
      'No copies are kept, and nothing leaves your device.';

  /// D64/D38: a grant exists when platform returned one or a recent row holds it.
  bool get hasTreeGrant =>
      (_treeGrant != null && _treeGrant!.isNotEmpty) ||
      _recents.any(
        (book) => book.folderGrant != null && book.folderGrant!.isNotEmpty,
      );

  bool isFormatEnabled(List<String> keys) {
    if (!_formatsLoaded) return true;
    return keys.any(_enabledFormats.contains);
  }

  Future<void> initialize() async {
    await Future.wait<void>([
      _loadRecents(silent: true),
      _loadBannerState(),
      _loadEnabledFormats(),
      _loadCacheCap(),
      _loadAppearance(),
      _loadRecentsEnabled(),
      _loadBrowserPreferences(),
    ]);
    _loaded = true;
    notifyListeners();
  }

  Future<void> attachIntents() async {
    _intentSub ??= _intentListener.stream.listen((intent) {
      unawaited(openUri(intent.uri, treeGrant: intent.treeGrant));
    });
    _rejectionSub ??= _intentListener.rejections.listen((rejection) async {
      final failure = LocusUiError.fromMessage(rejection.message);
      if (_surface == LocusSurface.reader) {
        // D58/AC-57/98: a rejected VIEW while reading must be visible with its
        // recovery action, not swallowed by the reader's local error state.
        await closeReader();
      }
      _handleFailure(kIntentRejectedMethod, failure, uri: rejection.uri);
    });
    _browserOpenSub ??= _intentListener.browserOpens.listen((uri) {
      if (uri.isEmpty) return;
      if (_surface == LocusSurface.reader) unawaited(closeReader());
      _pendingBrowserUri = uri;
      _surface = LocusSurface.picker;
      _clearError();
      notifyListeners();
    });
    _externalEditSub ??= _intentListener.externalEdits.listen((event) {
      final open = _openResult;
      if (open == null || open.sessionId != event.sessionId) {
        log.warning('External edit notice ignored for inactive session');
        return;
      }
      // D37/D68/D79: surface the platform's reload notice/action on the active book.
      setNotice(LocusNotice.from(event.notice));
    });
    await _intentListener.start();
  }

  Future<void> refresh() async {
    await Future.wait<void>([
      _loadRecents(silent: true),
      _loadBannerState(),
      _loadEnabledFormats(),
      _loadCacheCap(),
      _loadAppearance(),
      _loadRecentsEnabled(),
      _loadBrowserPreferences(),
    ]);
    notifyListeners();
  }

  /// D100/D147/D162/D383: restore the saved theme and global accent; unknown
  /// or absent values keep the light/ice defaults.
  Future<void> _loadAppearance() async {
    try {
      await Future.wait<void>([
        _appearanceStore.readingTheme().then((String? raw) {
          final next = _parseEnum(ReadingTheme.values, raw);
          if (next != null) _readingTheme = next;
        }),
        _appearanceStore.accent().then((String? raw) {
          final next = _parseEnum(LocusAccent.values, raw);
          if (next != null) _accent = next;
        }),
        _appearanceStore.readingMode().then((String? raw) {
          final next = parseLocusReadingMode(raw);
          if (next != null) _readingMode = next;
        }),
        _appearanceStore.readingPadding().then((String? raw) {
          final next = _parseDouble(raw, 16.0, 48.0);
          if (next != null) _readingPadding = next;
        }),
        _appearanceStore.readingFontSize().then((String? raw) {
          final next = _parseDouble(raw, 10.0, 48.0);
          if (next != null) _readingFontSize = next;
        }),
        _appearanceStore.readingLineHeight().then((String? raw) {
          final next = _parseDouble(raw, 1.0, 2.4);
          if (next != null) _readingLineHeight = next;
        }),
      ]);
    } on Object catch (error) {
      log.failure(error, context: 'appearance');
    }
    notifyListeners();
  }

  Future<void> _loadRecentsEnabled() async {
    try {
      _recentsEnabled = await bridge.recentsEnabled();
    } on Object catch (error) {
      log.failure(error, context: 'recentsEnabled');
    }
  }

  Future<void> _loadBrowserPreferences() async {
    try {
      _browserPreferences = await bridge.browserPreferences();
    } on Object catch (error) {
      log.failure(error, context: 'browserPreferences');
    }
  }

  double? _parseDouble(String? raw, double min, double max) {
    final parsed = double.tryParse(raw?.trim() ?? '');
    if (parsed == null || !parsed.isFinite) return null;
    return parsed.clamp(min, max);
  }

  T? _parseEnum<T extends Enum>(List<T> values, String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final needle = raw.trim().toLowerCase();
    for (final value in values) {
      if (value.name.toLowerCase() == needle) return value;
    }
    return null;
  }

  /// D9/D35: platform chunk retention cap, initialized from getCacheCap().
  Future<void> _loadCacheCap() async {
    try {
      final cap = await bridge.getCacheCap();
      if (cap > 0) _cacheCapMb = cap;
    } on Object catch (error) {
      log.failure(error, context: 'getCacheCap');
    }
    notifyListeners();
  }

  Future<void> _loadRecents({bool silent = false}) async {
    try {
      final items = await bridge.recents();
      _recents = items;
      // D64: recover the platform-persisted folder_grant after a cold restart.
      if (_treeGrant == null || _treeGrant!.isEmpty) {
        for (final book in items) {
          final grant = book.folderGrant;
          if (grant != null && grant.isNotEmpty) {
            _treeGrant = grant;
            break;
          }
        }
      }
      if (!silent) _clearError();
    } on Object catch (error) {
      log.failure(error, context: 'recents');
      if (!silent) _error = LocusUiError.from(error);
    }
    notifyListeners();
  }

  Future<void> _loadBannerState() async {
    try {
      final dismissed = await bridge.bannerDismissed();
      // D8: a successful open during initialize wins over stored banner state.
      _bannerDismissed = dismissed || _openResult != null;
    } on Object catch (error) {
      log.failure(error, context: 'bannerDismissed');
    }
    notifyListeners();
  }

  Future<void> _loadEnabledFormats() async {
    try {
      _enabledFormats = (await bridge.enabledFormats())
          .map((String value) => value.toLowerCase())
          .toList(growable: false);
      _formatsLoaded = true;
    } on Object catch (error) {
      log.failure(error, context: 'enabledFormats');
    }
    notifyListeners();
  }

  void _clearError() {
    _error = null;
    _errorUri = null;
  }

  void _handleFailure(String context, LocusUiError failure, {String? uri}) {
    _error = failure;
    if (uri != null && uri.isNotEmpty) _errorUri = uri;
    log.failure(
      LocusBridgeException(failure.message, code: failure.code),
      context: context,
    );
    notifyListeners();
  }

  /// D34/D83/D90/AC-36/37/91: resolve the sessionUuid for a repick action from
  /// the active reader session or a URI match in recents; never guesses recents.first.
  String? matchedRepickSessionUuid({String? uri}) {
    final open = _openResult;
    if (open != null && open.sessionId.isNotEmpty) return open.sessionId;
    final candidate = uri ?? _errorUri;
    if (candidate != null && candidate.isNotEmpty) {
      for (final book in _recents) {
        if (book.lastUri == candidate ||
            (book.folderGrant != null && book.folderGrant == candidate)) {
          return book.sessionUuid.isEmpty ? null : book.sessionUuid;
        }
      }
    }
    return null;
  }

  void showPicker() {
    _surface = LocusSurface.picker;
    _clearError();
    notifyListeners();
  }

  void openSettings() {
    _surface = LocusSurface.settings;
    _clearError();
    notifyListeners();
  }

  void setNotice(LocusNotice? value) {
    _notice = value;
    notifyListeners();
  }

  /// D35/DC-10: clear a recoverable error card without changing active state.
  void dismissError() {
    _clearError();
    notifyListeners();
  }

  /// DC-5/DC-10: dismiss an inline notice and any pending re-pick confirmation.
  void dismissNotice() {
    _notice = null;
    _pendingRepick = null;
    notifyListeners();
  }

  /// D83/D90: drop an unconfirmed ambiguous re-pick match.
  void clearPendingRepick() {
    if (_pendingRepick == null) return;
    _pendingRepick = null;
    notifyListeners();
  }

  /// D8/§3.4.6/AC-64: the dismiss control hides the banner for this session
  /// only; setBannerDismissed() runs exclusively after the first successful open.
  Future<void> dismissBanner() async {
    _bannerDismissed = true;
    notifyListeners();
  }

  Future<void> openUri(
    String uri, {
    String? treeGrant,
    String? formatHint,
  }) async {
    _busy = true;
    _clearError();
    _notice = null;
    notifyListeners();
    try {
      final result = await bridge.open(
        uri,
        treeGrant: treeGrant,
        formatHint: formatHint,
      );
      final failure = result.error;
      if (failure != null && failure.isNotEmpty) {
        _handleFailure('open', LocusUiError.fromMessage(failure), uri: uri);
        return;
      }
      if (result.sessionId.isEmpty) {
        _handleFailure(
          'open',
          const LocusUiError(
            'Could not open this file. Re-pick file to continue.',
            action: LocusErrorAction.repick,
            code: 'empty_session',
          ),
          uri: uri,
        );
        return;
      }
      _openResult = result;
      _currentUri = uri;
      _surface = LocusSurface.reader;
      _reloadPending = false;
      _notice = LocusNotice.from(result.notice);

      // D8/D63: first successful open permanently dismisses the first-run banner.
      _bannerDismissed = true;
      unawaited(
        bridge.setBannerDismissed().catchError((Object error) {
          log.failure(error, context: 'setBannerDismissed');
        }),
      );
      await _loadRecents(silent: true);
    } on Object catch (error) {
      _handleFailure('open', LocusUiError.from(error), uri: uri);
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Completer<String?>? _browserPickCompleter;

  /// D219/§3.14.4: one-off read grant obtained through the in-app browser.
  Future<String?> awaitBrowserPick() {
    final existing = _browserPickCompleter;
    if (existing != null && !existing.isCompleted) return existing.future;
    final completer = Completer<String?>();
    _browserPickCompleter = completer;
    _surface = LocusSurface.picker;
    notifyListeners();
    return completer.future;
  }

  bool get isBrowserPickPending =>
      _browserPickCompleter != null && !_browserPickCompleter!.isCompleted;

  void completeBrowserPick(String? uri) {
    final completer = _browserPickCompleter;
    if (completer == null || completer.isCompleted) return;
    _browserPickCompleter = null;
    completer.complete(uri);
  }

  Future<String?> _pickFile() async {
    try {
      final uri = await bridge.pickFile();
      if (uri != null && uri.isNotEmpty) return uri;
      // UXL-01: release controller busy while the in-app browser awaits selection.
      _busy = false;
      notifyListeners();
      final selected = await awaitBrowserPick();
      _busy = true;
      notifyListeners();
      return selected;
    } on Object catch (error) {
      _handleFailure('pickFile', LocusUiError.from(error));
      return null;
    }
  }

  /// D175/D219/D222: in-app SAF browser roots and children, metadata only.
  Future<List<PinEntry>> browserRoots() => bridge.browserRoots();

  Future<List<BrowserEntry>> browserChildren(String uri) =>
      bridge.browserChildren(uri);

  /// D316 (v1.3): All Files Access status, system grant, and unified locations.
  Future<StorageAccessStatus> storageAccessStatus() =>
      bridge.storageAccessStatus();

  Future<bool> requestStorageAccess() => bridge.requestStorageAccess();

  Future<List<BrowserLocation>> browserLocations() => bridge.browserLocations();

  Future<bool> pinTree(String uri) => bridge.pinTree(uri);

  Future<bool> unpinTree(String uri) => bridge.unpinTree(uri);

  Future<List<PinnedFolder>> pinnedFolders() => bridge.pinnedFolders();

  Future<PinFolderResult> pinFolder(String uri, {String? treeGrant}) =>
      bridge.pinFolder(uri, treeGrant: treeGrant);

  Future<bool> unpinFolder(String uri) => bridge.unpinFolder(uri);

  Future<AppVersionInfo> appVersion() => bridge.appVersion();

  /// D180/D193: bounded in-memory cover decode; null means skip.
  Future<CoverResult?> coverFor(String uri, {String? format}) =>
      bridge.coverFor(uri, format: format);

  /// D36/D61: legacy hook retained for error recovery tests.
  Future<void> pickFileAndOpen() async {
    if (_openResult != null) await closeReader();
    _busy = true;
    _clearError();
    notifyListeners();
    final uri = await _pickFile();
    if (uri == null || uri.isEmpty) {
      _busy = false;
      notifyListeners();
      return;
    }
    await openUri(uri);
  }

  /// D64/AC-58: ACTION_OPEN_DOCUMENT_TREE through platform D.
  Future<String?> takeTreeGrant() async {
    try {
      final grant = await bridge.takeTreeGrant();
      if (grant != null && grant.isNotEmpty) {
        _treeGrant = grant;
        await _loadRecents(silent: true);
      }
      return grant;
    } on Object catch (error) {
      _handleFailure('takeTreeGrant', LocusUiError.from(error));
      return null;
    }
  }

  /// D45/D64/AC-60: open images in place from the existing folder_grant;
  /// takeTreeGrant() only runs from Settings to acquire a new grant.
  Future<void> openImageFolder() async {
    final grant = _treeGrant;
    if (grant == null || grant.isEmpty) {
      _handleFailure(
        'openImageFolder',
        const LocusUiError(
          'No folder grant yet. Grant folder access in Settings → SD card access to open an image folder.',
          code: 'grant_missing',
        ),
      );
      return;
    }
    await openUri(grant, treeGrant: grant);
  }

  /// D83/D90: confirm a pending re-pick match with the platform.
  Future<void> confirmPendingRepick() async {
    final pending = _pendingRepick;
    if (pending == null) return;
    _pendingRepick = null;
    await repickSession(pending.sessionUuid, uri: pending.uri, confirm: true);
  }

  Future<Map<String, dynamic>> _callRepick(
    String sessionUuid,
    String uri, {
    required bool confirm,
  }) {
    if (confirm && bridge is ConfirmableRepick) {
      return (bridge as ConfirmableRepick).repickWithConfirm(
        sessionUuid,
        uri,
        confirm: true,
      );
    }
    return bridge.repick(sessionUuid, uri);
  }

  /// D34/D83/D88/D90: re-pick a file to re-link metadata by SHA-256 or confirmed identity.
  Future<void> repickSession(
    String sessionUuid, {
    String? uri,
    bool confirm = false,
  }) async {
    _busy = true;
    _clearError();
    _notice = null;
    _reloadPending = false;
    if (!confirm) _pendingRepick = null;
    notifyListeners();
    final picked = uri ?? await _pickFile();
    if (picked == null || picked.isEmpty) {
      _busy = false;
      notifyListeners();
      return;
    }
    try {
      final map = await _callRepick(sessionUuid, picked, confirm: confirm);
      final failure = map[LocusMethods.resError] as String?;
      if (failure != null && failure.isNotEmpty) {
        _handleFailure(
          'repick',
          LocusUiError.fromMessage(failure),
          uri: picked,
        );
        return;
      }
      if (_repickNeedsConfirmation(map)) {
        _notice = LocusNotice(
          _repickConfirmationMessage(map),
          NoticeKind.generic,
        );
        // Only offer confirmation once, on an unconfirmed ambiguous match.
        if (!confirm) _pendingRepick = (sessionUuid: sessionUuid, uri: picked);
        log.warning('repick match requires user confirmation');
        await _loadRecents(silent: true);
        return;
      }
      _pendingRepick = null;
      final sessionId = map[LocusMethods.resSessionId] as String?;
      if (sessionId != null && sessionId.isNotEmpty) {
        _openResult = OpenResult(
          sessionId: sessionId,
          tier: tierFromString(map[LocusMethods.resTier] as String?),
          format: map[LocusMethods.resFormat] as String? ?? '',
          title: map[LocusMethods.resTitle] as String? ?? 'Untitled',
          pageCount: (map[LocusMethods.resPageCount] as num?)?.toInt() ?? -1,
          progress: (map[LocusMethods.resProgress] as num?)?.toDouble() ?? 0.0,
          locator: map[LocusMethods.resLocator] as String? ?? '',
          pageIndex: (map[LocusMethods.argPageIndex] as num?)?.toInt(),
          notice: map[LocusMethods.resNotice] as String?,
        );
        _currentUri = picked;
        _surface = LocusSurface.reader;
        _notice = LocusNotice.from(_openResult?.notice);
        _bannerDismissed = true;
        unawaited(
          bridge.setBannerDismissed().catchError((Object error) {
            log.failure(error, context: 'setBannerDismissed');
          }),
        );
      }
      await _loadRecents(silent: true);
    } on Object catch (error) {
      _handleFailure('repick', LocusUiError.from(error), uri: picked);
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  /// D83/D90: ambiguous or confirmation-gated matches must never be reported as linked.
  bool _repickNeedsConfirmation(Map<String, dynamic> map) {
    if (map['needsConfirmation'] == true ||
        map['confirmationRequired'] == true ||
        map['ambiguous'] == true) {
      return true;
    }
    final status = map['status']?.toString().toLowerCase();
    if (status == 'confirmation_required' ||
        status == 'needs_confirmation' ||
        status == 'ambiguous') {
      return true;
    }
    final candidates = map['candidates'];
    if (candidates is List && candidates.length > 1) return true;
    final notice = (map[LocusMethods.resNotice] as String?)?.trim() ?? '';
    if (map['matched'] == false && notice.isNotEmpty) return true;
    final lower = notice.toLowerCase();
    if ((lower.contains('confirm') || lower.contains('ambiguous')) &&
        (map[LocusMethods.resSessionId] as String? ?? '').isEmpty) {
      return true;
    }
    return false;
  }

  String _repickConfirmationMessage(Map<String, dynamic> map) {
    const action = 'Confirm re-pick match';
    final notice = (map[LocusMethods.resNotice] as String?)?.trim();
    final candidates = map['candidates'];
    final base = switch (notice) {
      final text when text != null && text.isNotEmpty => text,
      _ when candidates is List && candidates.length > 1 =>
        '${candidates.length} books could match this file. Choose which one to link in Recently read.',
      _ =>
        'A possible book match needs confirmation before the books can be linked.',
    };
    if (base.toLowerCase().contains(action.toLowerCase())) return base;
    return '$base Tap "$action" to link the matching book, or dismiss this notice.';
  }

  /// D37/D79/D85/AC-42/96/97: request a reload; the UI must obtain explicit
  /// user confirmation and then call [confirmReload].
  void requestReload() {
    if (_openResult == null) return;
    _reloadPending = true;
    notifyListeners();
  }

  void cancelReload() {
    if (!_reloadPending) return;
    _reloadPending = false;
    notifyListeners();
  }

  /// D37/D79/D85: call only after the user has explicitly confirmed the reload.
  Future<void> confirmReload() async {
    _reloadPending = false;
    await reloadReader(confirmed: true);
  }

  /// D37/D79/D85: metadata identity migration is gated on [confirmed].
  Future<void> reloadReader({bool confirmed = false}) async {
    final previous = _openResult;
    if (previous == null) return;
    if (!confirmed) {
      requestReload();
      return;
    }
    _reloadPending = false;
    _busy = true;
    _clearError();
    notifyListeners();
    try {
      final map = await bridge.reload(previous.sessionId);
      final failure = map[LocusMethods.resError] as String?;
      if (failure != null && failure.isNotEmpty) {
        _handleFailure('reload', LocusUiError.fromMessage(failure));
        return;
      }
      final notice = map[LocusMethods.resNotice] as String?;
      final sessionId = map[LocusMethods.resSessionId] as String?;
      if (sessionId != null && sessionId.isNotEmpty) {
        _openResult = OpenResult(
          sessionId: sessionId,
          tier: tierFromString(
            map[LocusMethods.resTier] as String? ?? previous.tier.name,
          ),
          format: map[LocusMethods.resFormat] as String? ?? previous.format,
          title: map[LocusMethods.resTitle] as String? ?? previous.title,
          pageCount:
              (map[LocusMethods.resPageCount] as num?)?.toInt() ??
              previous.pageCount,
          progress:
              (map[LocusMethods.resProgress] as num?)?.toDouble() ??
              previous.progress,
          locator: map[LocusMethods.resLocator] as String? ?? previous.locator,
          pageIndex:
              (map[LocusMethods.argPageIndex] as num?)?.toInt() ??
              previous.pageIndex,
          notice: notice,
        );
      }
      _notice = LocusNotice.from(notice ?? _openResult?.notice);
      _reloadEpoch++;
      await _loadRecents(silent: true);
    } on Object catch (error) {
      _handleFailure('reload', LocusUiError.from(error));
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  /// D11/D358: Back closes the book and deletes session.db; Picker rebuilds
  /// only after platform close (and any transient grant revoke) completes.
  Future<void> closeReader() async {
    final sessionId = _openResult?.sessionId;
    Object? closeError;
    if (sessionId != null && sessionId.isNotEmpty) {
      try {
        await bridge.close(sessionId);
      } on Object catch (error) {
        closeError = error;
      }
    }
    _openResult = null;
    _currentUri = null;
    _surface = LocusSurface.picker;
    _clearError();
    _notice = null;
    _reloadPending = false;
    notifyListeners();
    if (closeError != null) {
      _handleFailure('close', LocusUiError.from(closeError));
    }
    await _loadRecents(silent: true);
  }

  /// D382: in-memory setting immediately, persisted through the platform bridge.
  Future<void> setRecentsEnabled(bool enabled) async {
    if (_recentsEnabled == enabled) return;
    _recentsEnabled = enabled;
    notifyListeners();
    try {
      await bridge.setRecentsEnabled(enabled);
    } on MissingPluginException {
      // Defensive fallback when the platform plugin is unavailable.
    } on Object catch (error) {
      _appearanceWriteFailure('setRecentsEnabled', error);
    }
  }

  /// D381: persist view mode, sort field, direction, and folder-first preference.
  Future<void> setBrowserPreferences(BrowserPreferences preferences) async {
    if (_browserPreferences == preferences) return;
    final previous = _browserPreferences;
    _browserPreferences = preferences;
    notifyListeners();
    final target = preferences;
    final write = _browserPreferencesWrite.then(
      (_) => bridge.setBrowserPreferences(target),
    );
    _browserPreferencesWrite = write.then<void>(
      (_) {},
      onError: (Object error) {
        if (error is MissingPluginException) return;
        if (_browserPreferences == target) {
          _browserPreferences = previous;
          notifyListeners();
        }
        _appearanceWriteFailure('setBrowserPreferences', error);
      },
    );
    await _browserPreferencesWrite;
  }

  /// D100/D101/D102/D146: switch the active theme without system-follow.
  Future<void> setReadingTheme(ReadingTheme value) async {
    _readingTheme = value;
    notifyListeners();
    try {
      await _appearanceStore.setReadingTheme(value.name);
    } on MissingPluginException {
      // Defensive fallback when the platform plugin is unavailable.
    } on Object catch (error) {
      _appearanceWriteFailure('setReadingTheme', error);
    }
  }

  /// D323: one global reading mode shared across every format.
  Future<void> setReadingMode(LocusReadingMode value) async {
    _readingMode = value;
    notifyListeners();
    try {
      await _appearanceStore.setReadingMode(value.name);
    } on MissingPluginException {
      // Defensive fallback when the platform plugin is unavailable.
    } on Object catch (error) {
      _appearanceWriteFailure('setReadingMode', error);
    }
  }

  /// D366: global horizontal text padding in logical pixels.
  Future<void> setReadingPadding(double value) async {
    _readingPadding = value.clamp(16.0, 48.0);
    notifyListeners();
    try {
      await _appearanceStore.setReadingPadding(_readingPadding.toString());
    } on MissingPluginException {
      // Defensive fallback when the platform plugin is unavailable.
    } on Object catch (error) {
      _appearanceWriteFailure('setReadingPadding', error);
    }
  }

  /// D366: global reading font size for native and Flutter text.
  Future<void> setReadingFontSize(double value) async {
    _readingFontSize = value.clamp(10.0, 48.0);
    notifyListeners();
    try {
      await _appearanceStore.setReadingFontSize(_readingFontSize.toString());
    } on MissingPluginException {
      // Defensive fallback when the platform plugin is unavailable.
    } on Object catch (error) {
      _appearanceWriteFailure('setReadingFontSize', error);
    }
  }

  /// D366: global reading line-height multiplier.
  Future<void> setReadingLineHeight(double value) async {
    _readingLineHeight = value.clamp(1.0, 2.4);
    notifyListeners();
    try {
      await _appearanceStore.setReadingLineHeight(
        _readingLineHeight.toString(),
      );
    } on MissingPluginException {
      // Defensive fallback when the platform plugin is unavailable.
    } on Object catch (error) {
      _appearanceWriteFailure('setReadingLineHeight', error);
    }
  }

  /// D105/D147/D162: one global accent shared by all three themes.
  Future<void> setAccent(LocusAccent value) async {
    _accent = value;
    notifyListeners();
    try {
      await _appearanceStore.setAccent(value.name);
    } on MissingPluginException {
      // Defensive fallback when the platform plugin is unavailable.
    } on Object catch (error) {
      _appearanceWriteFailure('setAccent', error);
    }
  }

  void _appearanceWriteFailure(String context, Object error) {
    log.failure(error, context: context);
    _error = const LocusUiError(
      'Preference could not be saved on this device.',
      action: LocusErrorAction.none,
      code: 'appearance_write',
    );
    notifyListeners();
  }

  /// D9/D35: platform chunk retention honors the selected cap.
  Future<void> setCacheCapMb(int value) async {
    try {
      await bridge.setCacheCap(value);
      _cacheCapMb = value;
    } on Object catch (error) {
      _handleFailure('setCacheCap', LocusUiError.from(error));
    }
    notifyListeners();
  }

  Future<void> setFormatEnabled(
    List<String> keys,
    String primaryKey,
    bool enabled,
  ) async {
    final next = Set<String>.from(_enabledFormats);
    if (enabled) {
      next.add(primaryKey);
    } else {
      for (final key in keys) {
        next.remove(key);
      }
    }
    final formats = next.toList(growable: false);
    try {
      await bridge.setEnabledFormats(formats);
      _enabledFormats = formats;
      _formatsLoaded = true;
    } on Object catch (error) {
      _handleFailure('setEnabledFormats', LocusUiError.from(error));
    }
    notifyListeners();
  }

  /// DC-5/DC-10/AC-54/74: propagate export failures by throwing [LocusUiError]
  /// after recording them; never return '{}' as a fake empty success.
  Future<String> exportMetadata() async {
    try {
      return await bridge.exportMetadata();
    } on Object catch (error) {
      final failure = LocusUiError.from(error);
      _handleFailure('exportMetadata', failure);
      throw failure;
    }
  }

  Future<void> clearRecents() async {
    try {
      await bridge.clearRecents();
      await _loadRecents(silent: true);
    } on Object catch (error) {
      _handleFailure('clearRecents', LocusUiError.from(error));
    }
  }

  Future<List<String>> loadLogs() async {
    try {
      return log.merge(await bridge.logs());
    } on Object catch (error) {
      log.failure(error, context: 'logs');
      return log.entries;
    }
  }

  @override
  void dispose() {
    unawaited(_intentSub?.cancel());
    unawaited(_rejectionSub?.cancel());
    unawaited(_externalEditSub?.cancel());
    unawaited(_browserOpenSub?.cancel());
    _intentListener.dispose();
    super.dispose();
  }
}

/// InheritedNotifier so every surface rebuilds from one controller.
class LocusScope extends InheritedNotifier<LocusController> {
  const LocusScope({
    super.key,
    required LocusController controller,
    required super.child,
  }) : super(notifier: controller);

  static LocusController of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<LocusScope>();
    assert(scope?.notifier != null, 'LocusScope is missing above this widget');
    return scope!.notifier!;
  }
}

class LocusApp extends StatelessWidget {
  const LocusApp({super.key, required this.controller});

  final LocusController controller;

  @override
  Widget build(BuildContext context) {
    return LocusScope(
      controller: controller,
      child: ListenableBuilder(
        listenable: controller,
        builder: (BuildContext context, Widget? child) {
          // D146/AC-172: theme derives solely from the controller state, never
          // from system night-mode changes.
          final theme = buildLocusTheme(
            controller.readingTheme,
            controller.accent,
          );
          final bool pickerActive = controller.surface == LocusSurface.picker;
          final Widget? activeSurface = switch (controller.surface) {
            LocusSurface.reader => ReaderScreen(
              key: ValueKey<String?>(
                'reader-${controller.openResult?.sessionId}',
              ),
              openResult: controller.openResult!,
              uri: controller.currentUri ?? '',
            ),
            LocusSurface.settings => const SettingsScreen(),
            LocusSurface.picker => null,
          };
          return MaterialApp(
            title: 'Locus Reader',
            debugShowCheckedModeBanner: false,
            theme: theme,
            // D8/D41/§3.7.2/D365: Reader owns its own back handler; Settings
            // returns to Picker here, and Picker stays mounted offstage so
            // closing a book returns to the exact folder view.
            home: AnnotatedRegion<SystemUiOverlayStyle>(
              value: locusSystemUiOverlay(controller.readingTheme),
              child: PopScope<void>(
                canPop: pickerActive,
                onPopInvokedWithResult: (bool didPop, Object? result) {
                  if (didPop) return;
                  if (controller.surface == LocusSurface.settings) {
                    controller.showPicker();
                  }
                },
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    Offstage(
                      offstage: !pickerActive,
                      child: TickerMode(
                        enabled: pickerActive,
                        child: const PickerRecentScreen(
                          key: ValueKey<String>('picker-surface'),
                        ),
                      ),
                    ),
                    ?activeSurface,
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
