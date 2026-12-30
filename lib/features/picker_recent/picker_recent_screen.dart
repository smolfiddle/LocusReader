import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui show Image, ImmutableBuffer, TargetImageSize;

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/chrome.dart';
import '../../core/contracts.dart';
import '../../core/errors.dart';
import '../../core/icons.dart';
import '../../core/message_cards.dart';
import '../../core/theme.dart';
import '../first_run/first_run_banner.dart';

const String _kFormatHandlersSetting = 'Settings → Format handlers';

class _FolderCrumb {
  const _FolderCrumb({required this.uri, required this.label});

  final String uri;
  final String label;
}

/// D316/D317: launcher surface with one Browse files entry, an in-place
/// Platinum file manager, and Recently read with in-memory cover thumbnails.
class PickerRecentScreen extends StatefulWidget {
  const PickerRecentScreen({super.key});

  @override
  State<PickerRecentScreen> createState() => _PickerRecentScreenState();
}

class _PickerRecentScreenState extends State<PickerRecentScreen>
    with WidgetsBindingObserver {
  final Set<String> _staleUuids = <String>{};

  // D180/D193/D207/D222: decoded cover ui.Image objects live only here;
  // RawImage paints them directly, bypassing Flutter's ImageCache entirely.
  final Map<String, ui.Image> _covers = <String, ui.Image>{};
  final Set<String> _coverUnavailable = <String>{};
  final Set<String> _coverPending = <String>{};
  final Map<String, int> _coverAttempts = <String, int>{};

  bool _browserOpen = false;
  bool _pinnedOpen = false;
  final List<_FolderCrumb> _trail = <_FolderCrumb>[];
  List<BrowserLocation> _locations = const <BrowserLocation>[];
  List<PinnedFolder> _pinnedFolders = const <PinnedFolder>[];
  bool _storageSupported = true;
  bool _storageGranted = false;
  bool _locationsLoading = false;
  String? _locationsError;
  List<BrowserEntry> _entries = const <BrowserEntry>[];
  bool _entriesLoading = false;
  String? _entriesError;
  String? _entriesErrorRecovery;
  int _browserGeneration = 0;
  bool _busyAction = false;
  String _announcement = '';

  LocusController? _controller;
  LocusSurface? _lastSurface;

  static const Duration _coverDeadline = Duration(milliseconds: 5000);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final controller = LocusScope.of(context);
    if (!identical(controller, _controller)) {
      _controller?.removeListener(_onControllerChanged);
      _controller = controller..addListener(_onControllerChanged);
      _onControllerChanged();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _browserOpen && _trail.isEmpty) {
      if (_pinnedOpen) {
        unawaited(_loadPinnedFolders(silent: true));
      } else {
        unawaited(_loadLocations(silent: true));
      }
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
    WidgetsBinding.instance.removeObserver(this);
    for (final timer in _coverTimers) {
      timer.cancel();
    }
    _coverTimers.clear();
    _controller?.removeListener(_onControllerChanged);
    for (final image in _covers.values) {
      image.dispose();
    }
    _covers.clear();
    _coverAttempts.clear();
    super.dispose();
  }

  void _onControllerChanged() {
    final controller = _controller;
    if (controller == null) return;
    final browserUri = controller.consumePendingBrowserUri();
    if (browserUri != null && browserUri.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_openExternalBrowserUri(browserUri));
      });
    }
    final surface = controller.surface;
    if (surface == LocusSurface.picker &&
        _lastSurface != LocusSurface.picker &&
        _browserOpen &&
        _trail.isEmpty) {
      if (_pinnedOpen) {
        unawaited(_loadPinnedFolders(silent: true));
      } else {
        unawaited(_loadLocations(silent: true));
      }
    }
    _lastSurface = surface;
    if (controller.recentsEnabled && controller.recents.isNotEmpty) {
      unawaited(_loadCovers(controller.recents));
    }
  }

  void _announce(String message) {
    if (!mounted || message == _announcement) return;
    setState(() => _announcement = message);
  }

  bool _looksStale(BookRecord book) {
    if (!book.accessible) return true;
    final uri = book.lastUri.trim();
    return uri.isEmpty ||
        !(uri.startsWith('content://') || uri.startsWith('file:'));
  }

  bool _formatHasCover(String format) => const <String>{
    'epub',
    'pdf',
    'cbz',
    'cbr',
    'image_folder',
    'images',
  }.contains(format.toLowerCase());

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
          'heif',
        ].contains(format);
  }

  bool get _hasImageChild =>
      _entries.any((entry) => !entry.isDir && _isImageEntry(entry));

  Future<void> _enterBrowser() async {
    if (_busyAction) return;
    _browserGeneration++;
    setState(() {
      _browserOpen = true;
      _pinnedOpen = false;
      _trail.clear();
      _locations = const <BrowserLocation>[];
      _entries = const <BrowserEntry>[];
      _locationsLoading = false;
      _locationsError = null;
      _entriesLoading = false;
      _entriesError = null;
      _entriesErrorRecovery = null;
      _announcement = 'Browsing files';
    });
    await _loadLocations();
  }

  Future<void> _openPinnedHome() async {
    if (_busyAction) return;
    _browserGeneration++;
    setState(() {
      _browserOpen = true;
      _pinnedOpen = true;
      _trail.clear();
      _entries = const <BrowserEntry>[];
      _entriesLoading = false;
      _entriesError = null;
      _entriesErrorRecovery = null;
      _locationsError = null;
      _announcement = 'Pinned folders';
    });
    await _loadPinnedFolders();
  }

  Future<void> _loadPinnedFolders({bool silent = false}) async {
    final controller = _controller;
    if (controller == null) return;
    final generation = ++_browserGeneration;
    if (!silent) {
      setState(() {
        _locationsLoading = true;
        _locationsError = null;
        _announcement = 'Loading pinned folders';
      });
    }
    try {
      final pinned = await controller.pinnedFolders();
      if (!mounted || generation != _browserGeneration) return;
      setState(() {
        _pinnedFolders = pinned;
        _locationsLoading = false;
        _locationsError = null;
        _announcement = pinned.isEmpty
            ? 'No pinned folders yet'
            : '${pinned.length} pinned folders available';
      });
    } on Object catch (error) {
      if (!mounted || generation != _browserGeneration) return;
      final grantFailure = _isGrantFailure(error);
      setState(() {
        _locationsLoading = false;
        _locationsError = grantFailure
            ? 'Folder access is not granted.'
            : 'Could not load pinned folders.';
        _announcement = _locationsError!;
      });
    }
  }

  Future<void> _loadLocations({bool silent = false}) async {
    final controller = _controller;
    if (controller == null) return;
    final generation = ++_browserGeneration;
    if (!silent) {
      setState(() {
        _locationsLoading = true;
        _locationsError = null;
        _announcement = 'Loading locations';
      });
    }
    try {
      final status = await controller.storageAccessStatus();
      final locations = await controller.browserLocations();
      final pinned = await controller.pinnedFolders();
      if (!mounted || generation != _browserGeneration) return;
      final visible = locations
          .where((location) => location.uri.isNotEmpty && location.isDirect)
          .toList(growable: false);
      setState(() {
        _storageSupported = status.supported;
        _storageGranted = status.granted;
        _locations = visible;
        _pinnedFolders = pinned;
        _locationsLoading = false;
        _locationsError = null;
        _announcement = visible.isEmpty && pinned.isEmpty
            ? 'No locations yet'
            : '${visible.length + pinned.length} locations available';
      });
    } on Object catch (error) {
      if (!mounted || generation != _browserGeneration) return;
      final grantFailure = _isGrantFailure(error);
      setState(() {
        _locationsLoading = false;
        _locationsError = grantFailure
            ? 'Folder access is not granted.'
            : 'Could not load locations.';
        _announcement = _locationsError!;
      });
    }
  }

  Future<void> _allowFileAccess() async {
    final controller = _controller;
    if (controller == null || _busyAction) return;
    setState(() => _busyAction = true);
    try {
      final requested = await controller.requestStorageAccess();
      if (!mounted) return;
      if (requested) {
        _announce('Opened file access settings');
      } else {
        setState(() {
          _locationsError = 'Could not open file access settings.';
          _announcement = _locationsError!;
        });
      }
    } on Object {
      if (mounted) {
        setState(() {
          _locationsError = 'Could not open file access settings.';
          _announcement = _locationsError!;
        });
      }
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _addFolder() async {
    final controller = _controller;
    if (controller == null || _busyAction) return;
    setState(() => _busyAction = true);
    _announce('Choosing a folder to add');
    try {
      final grant = await controller.takeTreeGrant();
      if (!mounted) return;
      if (grant == null || grant.isEmpty) {
        _announce('No folder was selected');
        return;
      }
      await _loadLocations(silent: true);
      if (!mounted) return;
      var label = 'Folder';
      for (final folder in _pinnedFolders) {
        if (folder.uri == grant) {
          label = folder.label;
          break;
        }
      }
      setState(() {
        _trail
          ..clear()
          ..add(_FolderCrumb(uri: grant, label: label));
      });
      await _loadEntries(grant);
    } on Object catch (error) {
      if (!mounted) return;
      final grantFailure = _isGrantFailure(error);
      setState(() {
        _locationsError = grantFailure
            ? 'Folder access could not be saved.'
            : 'Could not add this folder.';
        _announcement = _locationsError!;
      });
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _removeFolder(PinnedFolder location) async {
    final controller = _controller;
    if (controller == null || _busyAction) return;
    setState(() => _busyAction = true);
    try {
      await controller.unpinFolder(location.uri);
      if (!mounted) return;
      await _loadLocations(silent: true);
      if (mounted) _announce('Removed folder ${location.label}');
    } on Object catch (error) {
      if (!mounted) return;
      if (_isGrantFailure(error)) {
        await _loadLocations(silent: true);
        if (mounted) _announce('Removed folder ${location.label}');
      } else {
        setState(() {
          _locationsError =
              'Could not remove ${location.label}. Tap Retry to reload locations.';
          _announcement = 'Could not remove ${location.label}';
        });
      }
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _confirmClearRecents() async {
    final controller = _controller;
    if (controller == null || _busyAction) return;
    final tokens = resolveLocusTokens(
      controller.readingTheme,
      controller.accent,
    );
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        backgroundColor: tokens.chrome,
        titlePadding: EdgeInsets.zero,
        contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        actionsPadding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        title: PinstripeHeader(
          tokens: tokens,
          height: 48,
          child: Text(
            'Clear recent books?',
            style: Theme.of(dialogContext).textTheme.titleMedium?.copyWith(
              fontFamily: 'serif',
              color: tokens.onHeader,
            ),
          ),
        ),
        content: Text(
          'Recent book entries are removed from this device. Your files are not changed.',
          style: TextStyle(
            fontFamily: 'sans-serif',
            fontSize: LocusChromeMetrics.helperSize,
            height: LocusChromeMetrics.helperHeight,
            color: tokens.onChrome,
          ),
        ),
        actions: <Widget>[
          SizedBox(
            width: double.maxFinite,
            child: LocusConfirmCancelBar(
              tokens: tokens,
              cancelLabel: 'Cancel clearing recent books',
              confirmLabel: 'Confirm clear recent books',
              onCancel: () => Navigator.of(dialogContext).pop(false),
              onConfirm: () => Navigator.of(dialogContext).pop(true),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busyAction = true);
    await controller.clearRecents();
    if (!mounted) return;
    for (final image in _covers.values) {
      image.dispose();
    }
    setState(() {
      _covers.clear();
      _coverUnavailable.clear();
      _coverAttempts.clear();
      _staleUuids.clear();
      _busyAction = false;
    });
    _announce(
      controller.error == null
          ? 'Recent books cleared'
          : 'Could not clear recent books.',
    );
  }

  Future<void> _openLocation(BrowserLocation location) async {
    if (location.uri.isEmpty) return;
    setState(() {
      _entries = const <BrowserEntry>[];
      _entriesError = null;
      _entriesErrorRecovery = null;
      _trail
        ..clear()
        ..add(_FolderCrumb(uri: location.uri, label: location.label));
    });
    await _loadEntries(location.uri);
  }

  Future<void> _openPinnedFolder(PinnedFolder folder) async {
    if (folder.uri.isEmpty) return;
    setState(() {
      _pinnedOpen = true;
      _entries = const <BrowserEntry>[];
      _entriesError = null;
      _entriesErrorRecovery = null;
      _trail
        ..clear()
        ..add(_FolderCrumb(uri: folder.uri, label: folder.label));
    });
    await _loadEntries(folder.uri);
  }

  bool _isPinned(String uri) =>
      _pinnedFolders.any((folder) => folder.uri == uri);

  Future<void> _togglePin(BrowserEntry entry) async {
    final controller = _controller;
    if (controller == null || _busyAction || !entry.isDir) return;
    setState(() => _busyAction = true);
    try {
      if (_isPinned(entry.uri)) {
        await controller.unpinFolder(entry.uri);
        if (mounted) _announce('Unpinned ${entry.name}');
      } else {
        final treeGrant = entry.uri.startsWith('content:') && _trail.isNotEmpty
            ? _trail.first.uri
            : null;
        await controller.pinFolder(entry.uri, treeGrant: treeGrant);
        if (mounted) _announce('Pinned ${entry.name}');
      }
      final pinned = await controller.pinnedFolders();
      if (!mounted) return;
      setState(() => _pinnedFolders = pinned);
    } on Object catch (error) {
      if (!mounted) return;
      final message = _isGrantFailure(error)
          ? 'Folder access is required to pin this folder.'
          : 'Could not update the pin for ${entry.name}.';
      setState(() {
        _entriesError = message;
        _entriesErrorRecovery = 'Tap Retry to reload this folder.';
        _announcement = message;
      });
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _openExternalBrowserUri(String uri) async {
    _browserGeneration++;
    setState(() {
      _browserOpen = true;
      _pinnedOpen = false;
      _locations = const <BrowserLocation>[];
      _entries = const <BrowserEntry>[];
      _locationsLoading = false;
      _locationsError = null;
      _entriesLoading = false;
      _entriesError = null;
      _entriesErrorRecovery = null;
      _trail
        ..clear()
        ..add(_FolderCrumb(uri: uri, label: 'Folder'));
      _announcement = 'Browsing files';
    });
    await _loadEntries(uri);
  }

  Future<void> _openDirectory(BrowserEntry entry) async {
    if (!entry.isDir || entry.uri.isEmpty) return;
    setState(() {
      _entries = const <BrowserEntry>[];
      _entriesError = null;
      _entriesErrorRecovery = null;
      _trail.add(_FolderCrumb(uri: entry.uri, label: entry.name));
    });
    await _loadEntries(entry.uri);
  }

  Future<void> _loadEntries(String uri) async {
    final controller = _controller;
    if (controller == null) return;
    final generation = ++_browserGeneration;
    setState(() {
      _entriesLoading = true;
      _entriesError = null;
      _entriesErrorRecovery = null;
      _entries = const <BrowserEntry>[];
      _announcement = 'Loading folder contents';
    });
    try {
      final children = await controller.browserChildren(uri);
      final pinned = await controller.pinnedFolders();
      if (!mounted || generation != _browserGeneration) return;
      final visible = children
          .where((entry) => entry.uri.isNotEmpty && !entry.name.startsWith('.'))
          .toList(growable: false);
      setState(() {
        _entries = visible;
        _pinnedFolders = pinned;
        _entriesLoading = false;
        _announcement = visible.isEmpty
            ? 'Folder is empty'
            : '${visible.length} items';
      });
    } on Object catch (error) {
      if (!mounted || generation != _browserGeneration) return;
      final grantFailure = _isGrantFailure(error);
      setState(() {
        _entriesLoading = false;
        _entriesError = grantFailure
            ? 'This folder is no longer readable.'
            : 'Could not load this folder.';
        _entriesErrorRecovery = grantFailure
            ? 'Grant folder access again, or go back to Recently read and choose another folder.'
            : 'Tap Retry to try again, or go back to Recently read.';
        _announcement = _entriesError!;
      });
    }
  }

  List<BrowserEntry> _sortedEntries(LocusController controller) {
    final entries = List<BrowserEntry>.from(_entries);
    final prefs = controller.browserPreferences;
    entries.sort(
      (BrowserEntry a, BrowserEntry b) => _compareEntries(a, b, prefs),
    );
    return entries;
  }

  int _compareEntries(
    BrowserEntry a,
    BrowserEntry b,
    BrowserPreferences prefs,
  ) {
    if (prefs.folderFirst && a.isDir != b.isDir) return a.isDir ? -1 : 1;
    var cmp = 0;
    switch (prefs.sortField) {
      case BrowserSortField.name:
        cmp = _naturalCompare(a.name.toLowerCase(), b.name.toLowerCase());
        if (!prefs.sortAscending) cmp = -cmp;
      case BrowserSortField.type:
        cmp = _browserTypeSortKey(a).compareTo(_browserTypeSortKey(b));
        if (!prefs.sortAscending) cmp = -cmp;
      case BrowserSortField.size:
        cmp = a.size.compareTo(b.size);
        if (!prefs.sortAscending) cmp = -cmp;
      case BrowserSortField.lastModified:
        final aMtime = a.mtime != null && a.mtime! > 0 ? a.mtime : null;
        final bMtime = b.mtime != null && b.mtime! > 0 ? b.mtime : null;
        if (aMtime == null && bMtime == null) {
          cmp = 0;
        } else if (aMtime == null) {
          cmp = 1;
        } else if (bMtime == null) {
          cmp = -1;
        } else {
          cmp = prefs.sortAscending
              ? aMtime.compareTo(bMtime)
              : bMtime.compareTo(aMtime);
        }
    }
    if (cmp != 0) return cmp;
    final byName = _naturalCompare(a.name.toLowerCase(), b.name.toLowerCase());
    if (byName != 0) return byName;
    final raw = a.name.compareTo(b.name);
    if (raw != 0) return raw;
    return a.uri.compareTo(b.uri);
  }

  String _prefsSummary(BrowserPreferences prefs) => _browserPrefsSummary(prefs);

  void _applyBrowserPreferences(
    LocusController controller,
    BrowserPreferences next,
    String message,
  ) {
    unawaited(controller.setBrowserPreferences(next));
    _announce(message);
  }

  Future<void> _showSortSheet(LocusController controller) async {
    final sheetTokens = resolveLocusTokens(
      controller.readingTheme,
      controller.accent,
    );
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: sheetTokens.chrome,
      builder: (BuildContext sheetContext) => _FolderSortSheet(
        controller: controller,
        tokens: sheetTokens,
        onAnnounce: _announce,
      ),
    );
  }

  /// D394: upper-left back and system back always return to Picker home;
  /// breadcrumbs handle ancestor folder navigation.
  Future<void> _browserBack() async {
    _browserGeneration++;
    setState(() {
      _browserOpen = false;
      _pinnedOpen = false;
      _trail.clear();
      _locationsError = null;
      _entries = const <BrowserEntry>[];
      _entriesLoading = false;
      _entriesError = null;
      _entriesErrorRecovery = null;
      _announcement = 'Returned to Recently read';
    });
  }

  Future<void> _openBreadcrumb(int index) async {
    if (index < 0 || index >= _trail.length || index == _trail.length - 1) {
      return;
    }
    setState(() => _trail.removeRange(index + 1, _trail.length));
    await _loadEntries(_trail.last.uri);
  }

  Future<void> _openFile(BrowserEntry entry) async {
    final controller = _controller;
    if (controller == null || !entry.enabled || entry.isDir) return;
    if (controller.isBrowserPickPending) {
      controller.completeBrowserPick(entry.uri);
      return;
    }
    final treeGrant = entry.uri.startsWith('content:') && _trail.isNotEmpty
        ? _trail.first.uri
        : null;
    await controller.openUri(entry.uri, treeGrant: treeGrant);
    if (mounted && controller.error != null) {
      _announce('Could not open ${entry.name}. ${controller.error!.message}');
    }
  }

  Future<void> _openCurrentAsImageFolder() async {
    final controller = _controller;
    if (controller == null || _trail.isEmpty) return;
    final current = _trail.last;
    if (controller.isBrowserPickPending) {
      controller.completeBrowserPick(current.uri);
      return;
    }
    final treeGrant = current.uri.startsWith('content:')
        ? _trail.first.uri
        : null;
    await controller.openUri(
      current.uri,
      treeGrant: treeGrant,
      formatHint: 'image_folder',
    );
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
      if (!_formatHasCover(book.format)) {
        _coverUnavailable.add(book.sessionUuid);
        continue;
      }
      _coverPending.add(book.sessionUuid);
      ui.Image? loaded;
      try {
        var attempts = _coverAttempts[book.sessionUuid] ?? 0;
        while (loaded == null && attempts < 2 && mounted) {
          attempts++;
          _coverAttempts[book.sessionUuid] = attempts;
          Future<ui.Image>? decodeFuture;
          try {
            final result = await _withCoverDeadline(
              controller.coverFor(
                book.lastUri,
                format: book.format.isEmpty ? null : book.format,
              ),
            );
            if (!mounted) return;
            if (result == null ||
                result.data.isEmpty ||
                result.width <= 0 ||
                result.height <= 0) {
              continue;
            }
            final bytes = base64Decode(result.data);
            decodeFuture = _decodeCoverThumb(bytes);
            final image = await _withCoverDeadline(decodeFuture);
            if (!mounted) {
              image.dispose();
              return;
            }
            decodeFuture = null;
            loaded = image;
          } on TimeoutException {
            final pending = decodeFuture;
            if (pending != null) {
              unawaited(
                pending.then(
                  (ui.Image late) => late.dispose(),
                  onError: (Object _) {},
                ),
              );
            }
          } on Object {
            // Transient decode or channel failure: retry within the attempt cap.
          }
        }
        if (loaded != null) {
          setState(() {
            _covers[book.sessionUuid]?.dispose();
            _covers[book.sessionUuid] = loaded!;
          });
        } else if (mounted) {
          _coverUnavailable.add(book.sessionUuid);
        }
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
    await controller.openUri(
      book.lastUri,
      treeGrant: book.folderGrant,
      formatHint: book.format,
    );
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
          // UXL-12: select through the in-app file manager so metadata can re-link.
          unawaited(() async {
            unawaited(_enterBrowser());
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
    final pickerActive = controller.surface == LocusSurface.picker;
    final title = _browserOpen
        ? (_trail.isEmpty
              ? (_pinnedOpen ? 'Pinned folders' : 'Files')
              : _trail.last.label)
        : 'Locus Reader';
    const backLabel = 'Back to Recently read';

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
                    LocusSquareIconButton(
                      icon: Icons.arrow_back,
                      label: backLabel,
                      tokens: tokens,
                      background: tokens.headerStart,
                      onPressed: disabled ? null : _browserBack,
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  LocusSquareIconButton(
                    icon: Icons.settings_outlined,
                    label: 'Settings',
                    tokens: tokens,
                    background: tokens.headerStart,
                    onPressed: controller.openSettings,
                  ),
                ],
              ),
            ),
          ),
        ),
        // D106/D109: no second bevel frame inside the outer chrome backdrop.
        // D395: ListView applies the bottom gesture inset once.
        body: SafeArea(
          bottom: false,
          child: PopScope<void>(
            // AC-338/D365: explicit back behavior inside the in-place browser;
            // offstage Picker must not consume the Reader's back press.
            canPop: !pickerActive || !_browserOpen,
            onPopInvokedWithResult: (bool didPop, Object? result) {
              if (!didPop && pickerActive) unawaited(_browserBack());
            },
            child: RefreshIndicator(
              onRefresh: () async {
                if (_browserOpen && _trail.isNotEmpty) {
                  await _loadEntries(_trail.last.uri);
                } else if (_browserOpen) {
                  await _loadLocations();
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
                  if (!_browserOpen) ...<Widget>[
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
                    if (controller.notice != null &&
                        !controller.notice!.isEmpty)
                      LocusNoticeCard(
                        notice: controller.notice!,
                        onConfirm: !disabled && controller.hasPendingRepick
                            ? controller.confirmPendingRepick
                            : null,
                        onDismiss: !disabled ? controller.dismissNotice : null,
                      ),
                  ],
                  if (_browserOpen)
                    _fileManagerSection(controller, tokens, disabled)
                  else ...<Widget>[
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
                      // visible 1px bevel button keeps its short label.
                      child: Semantics(
                        button: true,
                        enabled: !disabled,
                        label: 'Browse files and folders',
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
                    const SizedBox(height: 12),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Semantics(
                        button: true,
                        enabled: !disabled,
                        label: 'Open pinned folders',
                        onTap: disabled ? null : _openPinnedHome,
                        child: ExcludeSemantics(
                          child: BevelButton(
                            label: 'Pinned folders',
                            icon: Icons.folder_special_outlined,
                            primary: true,
                            onPressed: disabled ? null : _openPinnedHome,
                            tokens: tokens,
                          ),
                        ),
                      ),
                    ),
                    if (controller.recentsEnabled) ...<Widget>[
                      const SizedBox(
                        height: LocusChromeMetrics.betweenSections,
                      ),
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
                      const SizedBox(
                        height: LocusChromeMetrics.headingToContent,
                      ),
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
                      if (controller.loaded && recents.isEmpty)
                        _EmptyState(tokens: tokens),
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
                    if (controller.recentsEnabled || recents.isNotEmpty)
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          24,
                          controller.recentsEnabled
                              ? 12
                              : LocusChromeMetrics.betweenSections,
                          24,
                          0,
                        ),
                        child: Semantics(
                          button: true,
                          enabled: !disabled,
                          label: 'Clear recent books',
                          onTap: disabled
                              ? null
                              : () => unawaited(_confirmClearRecents()),
                          child: ExcludeSemantics(
                            child: BevelButton(
                              label: 'Clear recent books',
                              icon: Icons.delete_outline,
                              tokens: tokens,
                              onPressed: disabled
                                  ? null
                                  : () => unawaited(_confirmClearRecents()),
                            ),
                          ),
                        ),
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

  Widget _fileManagerSection(
    LocusController controller,
    LocusTokens tokens,
    bool disabled,
  ) {
    if (_trail.isEmpty) {
      return _pinnedOpen
          ? _pinnedSection(controller, tokens, disabled)
          : _locationsSection(controller, tokens, disabled);
    }
    return _folderSection(controller, tokens, disabled);
  }

  Widget _locationsSection(
    LocusController controller,
    LocusTokens tokens,
    bool disabled,
  ) {
    final direct = _locations
        .where((location) => location.isDirect)
        .toList(growable: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SizedBox(height: LocusChromeMetrics.betweenSections),
        if (_storageSupported && !_storageGranted)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: InsetWell(
              tokens: tokens,
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'File access is off',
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
                    'Allow all files access in Android Settings to browse books on this device. No files are copied or changed.',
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
                    label: 'Allow file access',
                    onTap: disabled ? null : _allowFileAccess,
                    child: ExcludeSemantics(
                      child: BevelButton(
                        label: 'Allow file access',
                        icon: Icons.folder_shared_outlined,
                        primary: true,
                        onPressed: disabled ? null : _allowFileAccess,
                        tokens: tokens,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (_locationsLoading)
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
                      'Loading locations',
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
        if (!_locationsLoading && _locationsError != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: InsetWell(
              tokens: tokens,
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    _locationsError!,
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
                    'Tap Retry to load locations again.',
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
                        label: 'Retry loading locations',
                        onTap: disabled ? null : _loadLocations,
                        child: ExcludeSemantics(
                          child: BevelButton(
                            label: 'Retry',
                            icon: Icons.refresh,
                            onPressed: disabled ? null : _loadLocations,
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
        if (!_locationsLoading && _locationsError == null) ...<Widget>[
          if (direct.isNotEmpty) ...<Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(
                'Storage',
                style: TextStyle(
                  fontFamily: 'sans-serif',
                  fontSize: LocusChromeMetrics.helperSize,
                  fontWeight: FontWeight.w600,
                  color: tokens.onChrome,
                ),
              ),
            ),
            for (final location in direct)
              _LocationRow(
                label: location.label,
                meta: location.removable
                    ? 'Removable storage'
                    : 'Device storage',
                icon: Icons.sd_storage_outlined,
                disabled: disabled,
                tokens: tokens,
                onOpen: () => unawaited(_openLocation(location)),
              ),
          ],
          if (_locations.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
              child: InsetWell(
                tokens: tokens,
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'No locations yet',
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
                      'Tap Add folder to browse a folder on this device. No copies are kept.',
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
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 4, 24, 12),
          child: Semantics(
            button: true,
            enabled: !disabled,
            label: 'Add folder',
            onTap: disabled ? null : _addFolder,
            child: ExcludeSemantics(
              child: BevelButton(
                label: 'Add folder',
                icon: Icons.create_new_folder_outlined,
                onPressed: disabled ? null : _addFolder,
                tokens: tokens,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _pinnedSection(
    LocusController controller,
    LocusTokens tokens,
    bool disabled,
  ) {
    final pinned = _pinnedFolders;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SizedBox(height: LocusChromeMetrics.betweenSections),
        if (_locationsLoading)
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
                      'Loading pinned folders',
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
        if (!_locationsLoading && _locationsError != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: InsetWell(
              tokens: tokens,
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    _locationsError!,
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
                  const SizedBox(height: 12),
                  Semantics(
                    button: true,
                    enabled: !disabled,
                    label: 'Retry loading pinned folders',
                    onTap: disabled
                        ? null
                        : () => unawaited(_loadPinnedFolders()),
                    child: ExcludeSemantics(
                      child: BevelButton(
                        label: 'Retry',
                        icon: Icons.refresh,
                        onPressed: disabled
                            ? null
                            : () => unawaited(_loadPinnedFolders()),
                        tokens: tokens,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (!_locationsLoading && _locationsError == null && pinned.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: InsetWell(
              tokens: tokens,
              padding: const EdgeInsets.all(12),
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
                    'Pin a folder from Browse files to reach it here.',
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
        if (!_locationsLoading && _locationsError == null)
          for (final folder in pinned)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _LocationRow(
                label: folder.label,
                meta: 'Pinned folder',
                icon: Icons.folder_outlined,
                disabled: disabled,
                tokens: tokens,
                onOpen: () => unawaited(_openPinnedFolder(folder)),
                onRemove: () => unawaited(_removeFolder(folder)),
              ),
            ),
      ],
    );
  }

  Widget _folderSection(
    LocusController controller,
    LocusTokens tokens,
    bool disabled,
  ) {
    final currentLabel = _trail.last.label;
    final prefs = controller.browserPreferences;
    final sortedEntries = _sortedEntries(controller);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SizedBox(height: LocusChromeMetrics.betweenSections),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: <Widget>[
                for (var i = 0; i < _trail.length; i++) ...<Widget>[
                  if (i > 0)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: RetroIcon(
                        Icons.chevron_right,
                        tokens: tokens,
                        size: 18,
                      ),
                    ),
                  Semantics(
                    button: i < _trail.length - 1,
                    enabled: !disabled,
                    label: 'Breadcrumb ${_trail[i].label}',
                    onTap: disabled || i == _trail.length - 1
                        ? null
                        : () => unawaited(_openBreadcrumb(i)),
                    child: ExcludeSemantics(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: disabled || i == _trail.length - 1
                            ? null
                            : () => unawaited(_openBreadcrumb(i)),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 48),
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                              ),
                              child: Text(
                                _trail[i].label,
                                style: TextStyle(
                                  fontFamily: 'sans-serif',
                                  fontSize: LocusChromeMetrics.helperSize,
                                  fontWeight: i == _trail.length - 1
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: tokens.onChrome,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (!_entriesLoading && _entriesError == null) ...<Widget>[
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: _FolderViewModeSelector(
              tokens: tokens,
              value: prefs.viewMode,
              disabled: disabled,
              onChanged: (BrowserViewMode mode) {
                final next = prefs.copyWith(viewMode: mode);
                _applyBrowserPreferences(
                  controller,
                  next,
                  '${mode == BrowserViewMode.grid ? 'Grid' : 'List'} view, '
                  '${_prefsSummary(next)}',
                );
              },
            ),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: BevelButton(
              label: 'Sort & view',
              icon: Icons.sort,
              tokens: tokens,
              onPressed: disabled
                  ? null
                  : () => unawaited(_showSortSheet(controller)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 6, 24, 4),
            child: Text(
              _prefsSummary(prefs),
              textAlign: TextAlign.left,
              style: TextStyle(
                fontFamily: 'sans-serif',
                fontSize: LocusChromeMetrics.helperSize,
                height: LocusChromeMetrics.helperHeight,
                color: tokens.onChrome,
              ),
            ),
          ),
        ],
        if (_hasImageChild && !_entriesLoading && _entriesError == null)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 4),
            child: Semantics(
              button: true,
              enabled: !disabled,
              label: 'Open $currentLabel as an image folder',
              onTap: disabled ? null : _openCurrentAsImageFolder,
              child: ExcludeSemantics(
                child: BevelButton(
                  label: 'Open as image folder',
                  icon: Icons.photo_library_outlined,
                  onPressed: disabled ? null : _openCurrentAsImageFolder,
                  tokens: tokens,
                ),
              ),
            ),
          ),
        const SizedBox(height: LocusChromeMetrics.betweenRows),
        if (_entriesLoading)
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
        if (!_entriesLoading && _entriesError != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: InsetWell(
              tokens: tokens,
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    _entriesError!,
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
                    _entriesErrorRecovery ?? '',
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
                            : () => unawaited(_loadEntries(_trail.last.uri)),
                        child: ExcludeSemantics(
                          child: BevelButton(
                            label: 'Retry',
                            icon: Icons.refresh,
                            onPressed: disabled
                                ? null
                                : () =>
                                      unawaited(_loadEntries(_trail.last.uri)),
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
        if (!_entriesLoading && _entriesError == null && _entries.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: InsetWell(
              tokens: tokens,
              padding: const EdgeInsets.all(12),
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
                    'Go back to choose another folder.',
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
          ),
        if (!_entriesLoading && _entriesError == null)
          if (prefs.viewMode == BrowserViewMode.grid)
            _FileEntryGrid(
              entries: sortedEntries,
              tokens: tokens,
              disabled: disabled,
              isPinned: _isPinned,
              onOpen: (BrowserEntry entry) => unawaited(
                entry.isDir ? _openDirectory(entry) : _openFile(entry),
              ),
              onTogglePin: (BrowserEntry entry) => unawaited(_togglePin(entry)),
            )
          else
            for (final entry in sortedEntries)
              _FileEntryRow(
                entry: entry,
                pinned: _isPinned(entry.uri),
                disabled: disabled,
                tokens: tokens,
                onOpen: () => unawaited(
                  entry.isDir ? _openDirectory(entry) : _openFile(entry),
                ),
                onTogglePin: entry.isDir
                    ? () => unawaited(_togglePin(entry))
                    : null,
              ),
      ],
    );
  }
}

int _naturalCompare(String a, String b) {
  var i = 0;
  var j = 0;
  while (i < a.length && j < b.length) {
    final ca = a.codeUnitAt(i);
    final cb = b.codeUnitAt(j);
    final da = ca >= 48 && ca <= 57;
    final db = cb >= 48 && cb <= 57;
    if (da && db) {
      final si = i;
      while (i < a.length && a.codeUnitAt(i) >= 48 && a.codeUnitAt(i) <= 57) {
        i++;
      }
      final sj = j;
      while (j < b.length && b.codeUnitAt(j) >= 48 && b.codeUnitAt(j) <= 57) {
        j++;
      }
      final na = int.tryParse(a.substring(si, i)) ?? 0;
      final nb = int.tryParse(b.substring(sj, j)) ?? 0;
      if (na != nb) return na.compareTo(nb);
      final la = i - si;
      final lb = j - sj;
      if (la != lb) return la.compareTo(lb);
    } else {
      if (ca != cb) return ca.compareTo(cb);
      i++;
      j++;
    }
  }
  return (a.length - i).compareTo(b.length - j);
}

String _formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  const units = <String>['KB', 'MB', 'GB', 'TB'];
  var value = bytes / 1024;
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final text = value >= 100
      ? value.round().toString()
      : value.toStringAsFixed(1);
  return '$text ${units[unit]}';
}

bool _isImageFileEntry(BrowserEntry entry) {
  if (entry.isDir) return false;
  final mime = entry.mime.toLowerCase();
  if (mime.startsWith('image/')) return true;
  final dot = entry.name.lastIndexOf('.');
  if (dot < 0 || dot == entry.name.length - 1) return false;
  final ext = entry.name.substring(dot + 1).toLowerCase();
  return const <String>{
    'jpg',
    'jpeg',
    'png',
    'webp',
    'gif',
    'bmp',
    'heic',
    'heif',
  }.contains(ext);
}

/// D316/D317/D334: one compact location row in the file manager Locations view.
class _LocationRow extends StatelessWidget {
  const _LocationRow({
    required this.label,
    required this.meta,
    required this.icon,
    required this.disabled,
    required this.tokens,
    required this.onOpen,
    this.onRemove,
  });

  final String label;
  final String meta;
  final IconData icon;
  final bool disabled;
  final LocusTokens tokens;
  final VoidCallback onOpen;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final safeLabel = label.isEmpty ? 'Folder' : label;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
      child: InsetWell(
        tokens: tokens,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Semantics(
                button: true,
                enabled: !disabled,
                label: 'Open $safeLabel',
                onTap: disabled ? null : onOpen,
                child: ExcludeSemantics(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: disabled ? null : onOpen,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Row(
                        children: <Widget>[
                          RetroIcon(
                            icon,
                            tokens: tokens,
                            size: 28,
                            disabled: disabled,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: <Widget>[
                                Text(
                                  safeLabel,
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
                                    color: disabled
                                        ? tokens.separation
                                        : tokens.onPage,
                                  ),
                                ),
                                Text(
                                  meta,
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
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (onRemove != null) ...<Widget>[
              const SizedBox(width: 8),
              LocusSquareIconButton(
                icon: Icons.close,
                label: 'Unpin folder $safeLabel',
                tokens: tokens,
                onPressed: disabled ? null : onRemove,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

String _browserFormatName(BrowserEntry entry) {
  final raw = entry.format?.trim() ?? '';
  if (raw.isNotEmpty) return raw.toUpperCase();
  final mime = entry.mime;
  if (mime.contains('/')) return mime.split('/').last.toUpperCase();
  return 'FILE';
}

bool _isImageFolderEntry(BrowserEntry entry) {
  if (!entry.isDir) return false;
  final format = _browserFormatName(entry);
  return format == 'IMAGE_FOLDER' ||
      format == 'IMAGES' ||
      format == 'IMAGE-FOLDER';
}

String _browserTypeSortKey(BrowserEntry entry) {
  if (!entry.isDir) return _browserFormatName(entry).toLowerCase();
  return _isImageFolderEntry(entry) ? 'image folder' : 'folder';
}

String _sortFieldLabel(BrowserSortField field) => switch (field) {
  BrowserSortField.name => 'Name',
  BrowserSortField.type => 'Type',
  BrowserSortField.size => 'Size',
  BrowserSortField.lastModified => 'Last modified',
};

String _browserPrefsSummary(BrowserPreferences prefs) =>
    '${_sortFieldLabel(prefs.sortField)} '
    '${prefs.sortAscending ? 'ascending' : 'descending'}, '
    '${prefs.folderFirst ? 'folders first' : 'folders mixed'}';

String _browserEntryLabel(BrowserEntry entry) {
  final isDir = entry.isDir;
  final isImageFile = !isDir && _isImageFileEntry(entry);
  final formatLabel = _browserFormatName(entry);
  if (isDir) return 'Open folder ${entry.name}';
  if (isImageFile) {
    return '${entry.name}, image. Open the folder as an image folder to view it.';
  }
  if (entry.enabled) return 'Open ${entry.name}, $formatLabel file';
  return '${entry.name}, $formatLabel, disabled. Enable in $_kFormatHandlersSetting to open it.';
}

String _browserEntryMeta(BrowserEntry entry) {
  final isDir = entry.isDir;
  final isImageFolder = isDir && _isImageFolderEntry(entry);
  final isImageFile = !isDir && _isImageFileEntry(entry);
  final formatLabel = _browserFormatName(entry);
  if (isDir) return isImageFolder ? 'Image folder' : 'Folder';
  if (isImageFile) {
    return entry.size > 0 ? 'Image · ${_formatBytes(entry.size)}' : 'Image';
  }
  if (!entry.enabled) return 'Disabled. Enable in $_kFormatHandlersSetting.';
  if (entry.size > 0) return '$formatLabel · ${_formatBytes(entry.size)}';
  return formatLabel;
}

IconData _browserEntryIcon(BrowserEntry entry) {
  if (entry.isDir) {
    return _isImageFolderEntry(entry)
        ? Icons.photo_library_outlined
        : Icons.folder_outlined;
  }
  return _isImageFileEntry(entry)
      ? Icons.image_outlined
      : Icons.description_outlined;
}

class _FolderViewModeSelector extends StatelessWidget {
  const _FolderViewModeSelector({
    required this.tokens,
    required this.value,
    required this.disabled,
    required this.onChanged,
  });

  final LocusTokens tokens;
  final BrowserViewMode value;
  final bool disabled;
  final ValueChanged<BrowserViewMode> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        for (var i = 0; i < BrowserViewMode.values.length; i++) ...<Widget>[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: _PickerChoiceTile(
              tokens: tokens,
              label: BrowserViewMode.values[i] == BrowserViewMode.list
                  ? 'List'
                  : 'Grid',
              semanticsLabel:
                  'File view: ${BrowserViewMode.values[i] == BrowserViewMode.list ? 'List' : 'Grid'}',
              icon: BrowserViewMode.values[i] == BrowserViewMode.list
                  ? Icons.view_list
                  : Icons.grid_view,
              selected: value == BrowserViewMode.values[i],
              onTap: disabled
                  ? null
                  : () => onChanged(BrowserViewMode.values[i]),
            ),
          ),
        ],
      ],
    );
  }
}

class _PickerChoiceTile extends StatelessWidget {
  const _PickerChoiceTile({
    required this.tokens,
    required this.label,
    required this.semanticsLabel,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final LocusTokens tokens;
  final String label;
  final String semanticsLabel;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: onTap != null,
      checked: selected,
      inMutuallyExclusiveGroup: true,
      label: semanticsLabel,
      onTap: onTap,
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: BevelFrame(
            tokens: tokens,
            raised: !selected,
            background: selected
                ? tokens.progressTrack.withValues(alpha: 0.25)
                : tokens.chrome,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  if (icon != null) ...<Widget>[
                    RetroIcon(
                      icon!,
                      tokens: tokens,
                      size: 18,
                      disabled: onTap == null && !selected,
                    ),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'sans-serif',
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: onTap == null && !selected
                            ? tokens.separation
                            : tokens.onChrome,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FolderSortSheet extends StatelessWidget {
  const _FolderSortSheet({
    required this.controller,
    required this.tokens,
    required this.onAnnounce,
  });

  final LocusController controller;
  final LocusTokens tokens;
  final ValueChanged<String> onAnnounce;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (BuildContext context, Widget? child) {
        final prefs = controller.browserPreferences;
        void apply(BrowserPreferences next) {
          unawaited(controller.setBrowserPreferences(next));
          onAnnounce('Sort: ${_browserPrefsSummary(next)}');
        }

        return Padding(
          // D395: keep the bottom bevel visible above the gesture inset.
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewPaddingOf(context).bottom,
          ),
          child: BevelFrame(
            tokens: tokens,
            thick: true,
            child: SafeArea(
              bottom: false,
              child: SingleChildScrollView(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.viewInsetsOf(context).bottom + 16,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    PinstripeHeader(
                      tokens: tokens,
                      height: LocusChromeMetrics.appBarHeight,
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              'Sort options',
                              style: TextStyle(
                                fontFamily: 'serif',
                                fontSize: 20,
                                fontWeight: FontWeight.w600,
                                color: tokens.onHeader,
                              ),
                            ),
                          ),
                          LocusSquareIconButton(
                            icon: Icons.close,
                            label: 'Close sort options',
                            tokens: tokens,
                            background: tokens.headerStart,
                            onPressed: () => Navigator.of(context).pop(),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Text(
                            'Sort by',
                            style: TextStyle(
                              fontFamily: 'serif',
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: tokens.onChrome,
                            ),
                          ),
                          const SizedBox(height: 8),
                          for (
                            var i = 0;
                            i < BrowserSortField.values.length;
                            i++
                          ) ...<Widget>[
                            _PickerChoiceTile(
                              tokens: tokens,
                              label: _sortFieldLabel(
                                BrowserSortField.values[i],
                              ),
                              semanticsLabel:
                                  'Sort by ${_sortFieldLabel(BrowserSortField.values[i])}',
                              selected:
                                  prefs.sortField == BrowserSortField.values[i],
                              onTap: () => apply(
                                prefs.copyWith(
                                  sortField: BrowserSortField.values[i],
                                ),
                              ),
                            ),
                            if (i < BrowserSortField.values.length - 1)
                              const SizedBox(height: 8),
                          ],
                          const SizedBox(height: 16),
                          Text(
                            'Direction',
                            style: TextStyle(
                              fontFamily: 'serif',
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: tokens.onChrome,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: _PickerChoiceTile(
                                  tokens: tokens,
                                  label: 'Ascending',
                                  semanticsLabel: 'Sort direction: Ascending',
                                  icon: Icons.arrow_upward,
                                  selected: prefs.sortAscending,
                                  onTap: prefs.sortAscending
                                      ? null
                                      : () => apply(
                                          prefs.copyWith(sortAscending: true),
                                        ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _PickerChoiceTile(
                                  tokens: tokens,
                                  label: 'Descending',
                                  semanticsLabel: 'Sort direction: Descending',
                                  icon: Icons.arrow_downward,
                                  selected: !prefs.sortAscending,
                                  onTap: !prefs.sortAscending
                                      ? null
                                      : () => apply(
                                          prefs.copyWith(sortAscending: false),
                                        ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          _FolderFirstToggle(
                            tokens: tokens,
                            value: prefs.folderFirst,
                            onTap: () => apply(
                              prefs.copyWith(folderFirst: !prefs.folderFirst),
                            ),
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
      },
    );
  }
}

class _FolderFirstToggle extends StatelessWidget {
  const _FolderFirstToggle({
    required this.tokens,
    required this.value,
    required this.onTap,
  });

  final LocusTokens tokens;
  final bool value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Folder first',
      toggled: value,
      onTap: onTap,
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: BevelFrame(
            tokens: tokens,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        Text(
                          'Folder first',
                          style: TextStyle(
                            fontFamily: 'sans-serif',
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: tokens.onChrome,
                          ),
                        ),
                        Text(
                          'Keep folders above files.',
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
                  const SizedBox(width: 8),
                  _PickerBevelSwitch(
                    tokens: tokens,
                    value: value,
                    onTap: onTap,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PickerBevelSwitch extends StatelessWidget {
  const _PickerBevelSwitch({
    required this.tokens,
    required this.value,
    required this.onTap,
  });

  final LocusTokens tokens;
  final bool value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            SizedBox(
              width: 52,
              height: 30,
              child: BevelFrame(
                tokens: tokens,
                raised: false,
                padding: const EdgeInsets.all(3),
                background: value
                    ? tokens.accentOnSurface.withValues(alpha: 0.35)
                    : tokens.progressTrack,
                child: AnimatedAlign(
                  duration: const Duration(milliseconds: 150),
                  curve: Curves.easeOut,
                  alignment: value
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: BevelFrame(
                      tokens: tokens,
                      raised: true,
                      background: value ? tokens.accentOnSurface : tokens.page,
                      child: Center(
                        child: Icon(
                          value ? Icons.check : Icons.close,
                          size: 12,
                          color: value ? tokens.page : tokens.onPage,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            SizedBox(
              width: 26,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  value ? 'ON' : 'OFF',
                  style: TextStyle(
                    fontFamily: 'sans-serif',
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: tokens.onChrome,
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

class _FileEntryGrid extends StatelessWidget {
  const _FileEntryGrid({
    required this.entries,
    required this.tokens,
    required this.disabled,
    required this.isPinned,
    required this.onOpen,
    required this.onTogglePin,
  });

  final List<BrowserEntry> entries;
  final LocusTokens tokens;
  final bool disabled;
  final bool Function(String uri) isPinned;
  final ValueChanged<BrowserEntry> onOpen;
  final ValueChanged<BrowserEntry> onTogglePin;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        const gap = 8.0;
        const horizontal = 24.0;
        final available = constraints.maxWidth - horizontal * 2;
        final columns = available >= 600 ? 4 : (available >= 360 ? 3 : 2);
        final tileWidth = ((available - gap * (columns - 1)) / columns).clamp(
          120.0,
          double.infinity,
        );
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: horizontal),
          child: Wrap(
            spacing: gap,
            runSpacing: gap,
            children: <Widget>[
              for (final entry in entries)
                // D395: uniform tile height keeps directory and file rows aligned.
                SizedBox(
                  width: tileWidth,
                  height: 164,
                  child: _FileEntryGridTile(
                    entry: entry,
                    pinned: isPinned(entry.uri),
                    disabled: disabled,
                    tokens: tokens,
                    onOpen: () => onOpen(entry),
                    onTogglePin: entry.isDir ? () => onTogglePin(entry) : null,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _FileEntryGridTile extends StatelessWidget {
  const _FileEntryGridTile({
    required this.entry,
    required this.pinned,
    required this.disabled,
    required this.tokens,
    required this.onOpen,
    this.onTogglePin,
  });

  final BrowserEntry entry;
  final bool pinned;
  final bool disabled;
  final LocusTokens tokens;
  final VoidCallback onOpen;
  final VoidCallback? onTogglePin;

  @override
  Widget build(BuildContext context) {
    final isDir = entry.isDir;
    final isImageFile = !isDir && _isImageFileEntry(entry);
    final enabled = !disabled && (isDir || (entry.enabled && !isImageFile));
    final dimmed = !isDir && !entry.enabled && !isImageFile;
    final foreground = (isDir || entry.enabled || isImageFile)
        ? tokens.onPage
        : tokens.separation;
    final label = _browserEntryLabel(entry);
    final meta = _browserEntryMeta(entry);
    return Semantics(
      container: true,
      explicitChildNodes: true,
      // D389: the whole tile opens the entry, including padding and the
      // blank area left of the pin and chevron controls.
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? onOpen : null,
        child: InsetWell(
          tokens: tokens,
          padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Expanded(
                child: Semantics(
                  button: enabled,
                  enabled: enabled,
                  label: label,
                  onTap: enabled ? onOpen : null,
                  child: ExcludeSemantics(
                    child: SizedBox(
                      width: double.infinity,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 80),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            RetroIcon(
                              _browserEntryIcon(entry),
                              tokens: tokens,
                              size: 32,
                              disabled: dimmed,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              entry.name.isEmpty ? 'Untitled' : entry.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: 'serif',
                                fontFamilyFallback: const <String>[
                                  'Noto Serif',
                                  'Georgia',
                                ],
                                fontWeight: FontWeight.w600,
                                fontSize: 15,
                                color: foreground,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              meta,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: 'sans-serif',
                                fontSize: LocusChromeMetrics.helperSize,
                                height: LocusChromeMetrics.helperHeight,
                                color: foreground,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (isDir) ...<Widget>[
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: <Widget>[
                    if (onTogglePin != null)
                      LocusSquareIconButton(
                        icon: pinned ? Icons.push_pin : Icons.push_pin_outlined,
                        label: pinned
                            ? 'Unpin folder ${entry.name}'
                            : 'Pin folder ${entry.name}',
                        tokens: tokens,
                        onPressed: disabled ? null : onTogglePin,
                      ),
                    LocusSquareIconButton(
                      icon: Icons.chevron_right,
                      label: 'Open folder ${entry.name}',
                      tokens: tokens,
                      onPressed: enabled ? onOpen : null,
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// D317/AC-345..348/D331/D334: one compact file-manager row with square bevel
/// pin and next-arrow controls.
class _FileEntryRow extends StatelessWidget {
  const _FileEntryRow({
    required this.entry,
    required this.pinned,
    required this.disabled,
    required this.tokens,
    required this.onOpen,
    this.onTogglePin,
  });

  final BrowserEntry entry;
  final bool pinned;
  final bool disabled;
  final LocusTokens tokens;
  final VoidCallback onOpen;
  final VoidCallback? onTogglePin;

  @override
  Widget build(BuildContext context) {
    final isDir = entry.isDir;
    final isImageFolder = isDir && _isImageFolderEntry(entry);
    final isImageFile = !isDir && _isImageFileEntry(entry);
    final enabled = !disabled && (isDir || (entry.enabled && !isImageFile));
    final dimmed = !isDir && !entry.enabled && !isImageFile;
    final foreground = (isDir || entry.enabled || isImageFile)
        ? tokens.onPage
        : tokens.separation;
    final label = _browserEntryLabel(entry);
    final meta = _browserEntryMeta(entry);

    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
        child: InsetWell(
          tokens: tokens,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Semantics(
                    button: enabled,
                    enabled: enabled,
                    label: label,
                    onTap: enabled ? onOpen : null,
                    child: ExcludeSemantics(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: enabled ? onOpen : null,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 48),
                          child: Row(
                            children: <Widget>[
                              RetroIcon(
                                isDir
                                    ? (isImageFolder
                                          ? Icons.photo_library_outlined
                                          : Icons.folder_outlined)
                                    : (isImageFile
                                          ? Icons.image_outlined
                                          : Icons.description_outlined),
                                tokens: tokens,
                                size: 28,
                                disabled: dimmed,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: <Widget>[
                                    Text(
                                      entry.name.isEmpty
                                          ? 'Untitled'
                                          : entry.name,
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
                                        color: foreground,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      meta,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: 'sans-serif',
                                        fontSize: LocusChromeMetrics.helperSize,
                                        height: LocusChromeMetrics.helperHeight,
                                        color: foreground,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (isDir && onTogglePin != null)
                  LocusSquareIconButton(
                    icon: pinned ? Icons.push_pin : Icons.push_pin_outlined,
                    label: pinned
                        ? 'Unpin folder ${entry.name}'
                        : 'Pin folder ${entry.name}',
                    tokens: tokens,
                    onPressed: disabled ? null : onTogglePin,
                  ),
                if (isDir)
                  LocusSquareIconButton(
                    icon: Icons.chevron_right,
                    label: 'Open folder ${entry.name}',
                    tokens: tokens,
                    onPressed: enabled ? onOpen : null,
                  ),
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
    final isImageFolder = book.format.toLowerCase() == 'image_folder';
    final showRepickButton = stale || (book.id == null && !isImageFolder);
    final semanticLabel = stale
        ? 'Re-pick file for ${book.title}, $format, $percent percent read'
        : 'Open ${book.title}, $format, $percent percent read';

    return Semantics(
      container: true,
      explicitChildNodes: true,
      button: !showRepickButton,
      enabled: showRepickButton ? null : !disabled,
      label: semanticLabel,
      onTap: showRepickButton || disabled ? null : onOpen,
      // D121/D136/AC-168: GestureDetector avoids Material's click sound.
      child: GestureDetector(
        onTap: showRepickButton || disabled ? null : onOpen,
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
                        ],
                      ),
                      // D395: give the title full row width when a re-pick
                      // action is present.
                      if (showRepickButton) ...<Widget>[
                        const SizedBox(height: 8),
                        Semantics(
                          button: true,
                          enabled: !disabled,
                          label: 'Re-pick file for ${book.title}',
                          onTap: disabled ? null : onRepick,
                          child: ExcludeSemantics(
                            child: BevelButton(
                              label: 'Re-pick file',
                              tokens: tokens,
                              onPressed: disabled ? null : onRepick,
                            ),
                          ),
                        ),
                      ],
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

/// D317/AC-635..637: empty-state copy with no library chrome.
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
              'Tap "Browse files" to open a book from this device or an added folder. Books, comics, and image folders open in place. No copies are kept. You can also share a document with Locus Reader from your file manager.',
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
