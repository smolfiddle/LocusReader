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

/// D20/D71: initial page index supplied by OPEN when the stored locator is mapped.
abstract interface class HasInitialPageIndex {
  int? get initialPageIndex;
}

/// D83/D90: optional bridge capability to pass an explicit re-pick match confirmation.
abstract interface class ConfirmableRepick {
  Future<Map<String, dynamic>> repickWithConfirm(
    String sessionUuid,
    String newUri, {
    required bool confirm,
  });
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

  Stream<UriIntent> get stream => _controller.stream;
  Stream<IntentRejection> get rejections => _rejections.stream;
  Stream<ExternalEditEvent> get externalEdits => _externalEdits.stream;

  Future<void> start() async {
    _channel.setMethodCallHandler(_onMethodCall);
    // Best-effort replay for a VIEW intent delivered before Flutter attached.
    try {
      final initial = await _channel.invokeMapMethod<String, dynamic>(
        kInitialIntentMethod,
      );
      if (initial != null) _emit(initial);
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
  }
}

/// D15: UI state holder; features use this rather than MethodChannels directly.
class LocusController extends ChangeNotifier {
  LocusController({
    required this.bridge,
    LocusDiagnosticLog? log,
    LocusIntentListener? intentListener,
  }) : log = log ?? LocusDiagnosticLog(),
       _intentListener = intentListener ?? LocusIntentListener();

  final LocusBridge bridge;
  final LocusDiagnosticLog log;
  final LocusIntentListener _intentListener;

  StreamSubscription<UriIntent>? _intentSub;
  StreamSubscription<IntentRejection>? _rejectionSub;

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
  ReadingTheme _readingTheme = ReadingTheme.system;
  int _cacheCapMb = 256;
  List<String> _enabledFormats = const [];
  bool _formatsLoaded = false;
  int _reloadEpoch = 0;

  LocusSurface get surface => _surface;
  OpenResult? get openResult => _openResult;
  String? get currentUri => _currentUri;
  List<BookRecord> get recents => _recents;
  bool get loaded => _loaded;
  bool get busy => _busy;
  bool get bannerDismissed => _bannerDismissed;
  LocusUiError? get error => _error;
  LocusNotice? get notice => _notice;
  ReadingTheme get readingTheme => _readingTheme;
  int get cacheCapMb => _cacheCapMb;
  List<String> get enabledFormats => _enabledFormats;
  int get reloadEpoch => _reloadEpoch;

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
    ]);
    _loaded = true;
    notifyListeners();
  }

  Future<void> attachIntents() async {
    _intentSub ??= _intentListener.stream.listen((intent) {
      unawaited(openUri(intent.uri, treeGrant: intent.treeGrant));
    });
    _rejectionSub ??= _intentListener.rejections.listen((rejection) {
      _handleFailure('openUri', LocusUiError.fromMessage(rejection.message));
    });
    await _intentListener.start();
  }

  Future<void> refresh() async {
    await Future.wait<void>([
      _loadRecents(silent: true),
      _loadBannerState(),
      _loadEnabledFormats(),
      _loadCacheCap(),
    ]);
    notifyListeners();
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
      if (!silent) _error = null;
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

  void _handleFailure(String context, LocusUiError failure) {
    _error = failure;
    log.failure(
      LocusBridgeException(failure.message, code: failure.code),
      context: context,
    );
    notifyListeners();
  }

  void showPicker() {
    _surface = LocusSurface.picker;
    _error = null;
    notifyListeners();
  }

  void openSettings() {
    _surface = LocusSurface.settings;
    _error = null;
    notifyListeners();
  }

  void setNotice(LocusNotice? value) {
    _notice = value;
    notifyListeners();
  }

  Future<void> dismissBanner() async {
    _bannerDismissed = true;
    notifyListeners();
    try {
      await bridge.setBannerDismissed();
    } on Object catch (error) {
      _handleFailure('setBannerDismissed', LocusUiError.from(error));
    }
  }

  Future<void> openUri(String uri, {String? treeGrant}) async {
    _busy = true;
    _error = null;
    _notice = null;
    notifyListeners();
    try {
      final result = await bridge.open(uri, treeGrant: treeGrant);
      final failure = result.error;
      if (failure != null && failure.isNotEmpty) {
        _handleFailure('open', LocusUiError.fromMessage(failure));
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
        );
        return;
      }
      _openResult = result;
      _currentUri = uri;
      _surface = LocusSurface.reader;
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
      _handleFailure('open', LocusUiError.from(error));
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<String?> _pickFile() async {
    try {
      return await bridge.pickFile();
    } on Object catch (error) {
      _handleFailure('pickFile', LocusUiError.from(error));
      return null;
    }
  }

  /// D36/D61: ACTION_OPEN_DOCUMENT through system DocumentsUI.
  Future<void> pickFileAndOpen() async {
    if (_openResult != null) await closeReader();
    final uri = await _pickFile();
    if (uri != null && uri.isNotEmpty) await openUri(uri);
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

  /// D45/D64: open images in place from the granted tree.
  Future<void> openImageFolder() async {
    final grant = await takeTreeGrant();
    if (grant != null && grant.isNotEmpty) {
      await openUri(grant, treeGrant: grant);
    }
  }

  /// D34/D83/D88/D90: re-pick a file to re-link metadata by SHA-256 or confirmed identity.
  Future<void> repickSession(String sessionUuid) async {
    final uri = await _pickFile();
    if (uri == null || uri.isEmpty) return;
    _busy = true;
    _error = null;
    _notice = null;
    notifyListeners();
    try {
      final map = await bridge.repick(sessionUuid, uri);
      final failure = map[LocusMethods.resError] as String?;
      if (failure != null && failure.isNotEmpty) {
        _handleFailure('repick', LocusUiError.fromMessage(failure));
        return;
      }
      if (_repickNeedsConfirmation(map)) {
        _notice = LocusNotice(
          _repickConfirmationMessage(map),
          NoticeKind.generic,
        );
        log.warning('repick match requires user confirmation');
        await _loadRecents(silent: true);
        return;
      }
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
          notice: map[LocusMethods.resNotice] as String?,
        );
        _currentUri = uri;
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
      _handleFailure('repick', LocusUiError.from(error));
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
    final notice = map[LocusMethods.resNotice]?.toString().toLowerCase() ?? '';
    if (notice.contains('confirm') || notice.contains('ambiguous')) {
      if (map['matched'] == false ||
          (map[LocusMethods.resSessionId] as String? ?? '').isEmpty) {
        return true;
      }
    }
    return false;
  }

  String _repickConfirmationMessage(Map<String, dynamic> map) {
    final notice = (map[LocusMethods.resNotice] as String?)?.trim();
    if (notice != null && notice.isNotEmpty) return notice;
    final candidates = map['candidates'];
    if (candidates is List && candidates.length > 1) {
      return '${candidates.length} books could match this file. Confirm which one to link in Recently read before continuing.';
    }
    return 'A possible book match needs confirmation in Recently read before the books can be linked.';
  }

  /// D37/D79/D85: reload an externally edited source and re-key metadata.
  Future<void> reloadReader() async {
    final previous = _openResult;
    if (previous == null) return;
    _busy = true;
    _error = null;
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

  /// D11: Back closes the book and deletes session.db on the platform side.
  Future<void> closeReader() async {
    final sessionId = _openResult?.sessionId;
    _openResult = null;
    _currentUri = null;
    _surface = LocusSurface.picker;
    _error = null;
    _notice = null;
    notifyListeners();
    if (sessionId != null && sessionId.isNotEmpty) {
      try {
        await bridge.close(sessionId);
      } on Object catch (error) {
        _handleFailure('close', LocusUiError.from(error));
      }
    }
    await _loadRecents(silent: true);
  }

  Future<void> setReadingTheme(ReadingTheme value) async {
    _readingTheme = value;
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

  Future<String> exportMetadata() async {
    try {
      return await bridge.exportMetadata();
    } on Object catch (error) {
      _handleFailure('exportMetadata', LocusUiError.from(error));
      return '{}';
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
          final theme = buildLocusTheme(
            controller.readingTheme,
            MediaQuery.platformBrightnessOf(context),
          );
          final Widget surface = switch (controller.surface) {
            LocusSurface.reader => ReaderScreen(
              key: ValueKey<String?>(
                'reader-${controller.openResult?.sessionId}',
              ),
              openResult: controller.openResult!,
              uri: controller.currentUri ?? '',
            ),
            // Non-const: controller state (banner, grants, recents) must rebuild the surface.
            // ignore: prefer_const_constructors
            LocusSurface.settings => SettingsScreen(),
            // ignore: prefer_const_constructors
            LocusSurface.picker => PickerRecentScreen(),
          };
          return MaterialApp(
            title: 'Locus Reader',
            debugShowCheckedModeBanner: false,
            theme: theme,
            home: PopScope<void>(
              canPop: false,
              onPopInvokedWithResult: (bool didPop, Object? result) {
                if (!didPop && controller.surface == LocusSurface.reader) {
                  unawaited(controller.closeReader());
                }
              },
              child: surface,
            ),
          );
        },
      ),
    );
  }
}
