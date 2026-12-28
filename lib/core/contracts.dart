import 'package:flutter/services.dart';

/// D15: frozen MethodChannel contract; mirrors Kotlin LocusChannel.
abstract final class LocusMethods {
  static const String channel = 'locus/bridge';

  static const String open = 'open';
  static const String getPage = 'getPage';
  static const String getToc = 'getToc';
  static const String updateProgress = 'updateProgress';
  static const String toggleBookmark = 'toggleBookmark';
  static const String addAnnotation = 'addAnnotation';
  static const String getAnnotations = 'getAnnotations';
  static const String close = 'close';
  static const String recents = 'recents';
  static const String exportMetadata = 'exportMetadata';
  static const String clearRecents = 'clearRecents';
  static const String recentsEnabled = 'recentsEnabled';
  static const String setRecentsEnabled = 'setRecentsEnabled';
  static const String takeTreeGrant = 'takeTreeGrant';
  static const String enabledFormats = 'enabledFormats';
  static const String setEnabledFormats = 'setEnabledFormats';
  static const String logs = 'logs';
  static const String repick = 'repick';
  static const String reload = 'reload';
  static const String pickFile = 'pickFile';
  static const String bannerDismissed = 'bannerDismissed';
  static const String setBannerDismissed = 'setBannerDismissed';
  static const String setCacheCap = 'setCacheCap';
  static const String getCacheCap = 'getCacheCap';
  static const String pageForLocator = 'pageForLocator';
  static const String isBookmarked = 'isBookmarked';
  static const String getBookmarks = 'getBookmarks';
  static const String argCacheCapMb = 'cacheCapMb';
  static const String argConfirm = 'confirm';
  static const String epubViewType = 'locus/EpubView';

  // D217-D222 (v1.1): frozen browser, pin, cover, zoom, and EPUB bridge methods.
  static const String browserRoots = 'browserRoots';
  static const String browserChildren = 'browserChildren';
  static const String browserPreferences = 'browserPreferences';
  static const String setBrowserPreferences = 'setBrowserPreferences';
  static const String argEnabled = 'enabled';
  static const String argViewMode = 'viewMode';
  static const String argSortField = 'sortField';
  static const String argSortAscending = 'sortAscending';
  static const String argFolderFirst = 'folderFirst';
  // D316 (v1.3): direct storage access and location listing.
  static const String storageAccessStatus = 'storageAccessStatus';
  static const String requestStorageAccess = 'requestStorageAccess';
  static const String browserLocations = 'browserLocations';
  static const String pinTree = 'pinTree';
  static const String unpinTree = 'unpinTree';
  // D323/D334/D336/D344 (v1.4): reading mode, pinned folders, app version.
  static const String readingMode = 'readingMode';
  static const String setReadingMode = 'setReadingMode';
  // D366 (v1.4.3): persisted reading typography and horizontal padding.
  static const String readingPadding = 'readingPadding';
  static const String setReadingPadding = 'setReadingPadding';
  static const String readingFontSize = 'readingFontSize';
  static const String setReadingFontSize = 'setReadingFontSize';
  static const String readingLineHeight = 'readingLineHeight';
  static const String setReadingLineHeight = 'setReadingLineHeight';
  static const String pinnedFolders = 'pinnedFolders';
  static const String pinFolder = 'pinFolder';
  static const String unpinFolder = 'unpinFolder';
  static const String appVersion = 'appVersion';
  static const String argMode = 'mode';
  static const String cover = 'cover';
  static const String pageAtScale = 'pageAtScale';
  static const String epubEvent = 'epubEvent';
  static const String epubAppend = 'epubAppend';
  static const String epubJumpCfi = 'epubJumpCfi';

  static const String argScale = 'scale';
  static const String argViewId = 'viewId';
  static const String argEvent = 'event';
  static const String argPayload = 'payload';
  static const String argFraction = 'fraction';
  static const String argCfi = 'cfi';
  static const String argChildUri = 'childUri';

  static const String argUri = 'uri';
  static const String argTreeGrant = 'treeGrant';
  static const String argFormatHint = 'formatHint';
  static const String argSessionId = 'sessionId';
  static const String argPageIndex = 'pageIndex';
  static const String argProgress = 'progress';
  static const String argLocator = 'locator';
  static const String argNote = 'note';
  static const String argHighlight = 'highlight';
  static const String argFormats = 'formats';
  static const String argNewUri = 'newUri';
  static const String argSessionUuid = 'sessionUuid';

  static const String resSessionId = 'sessionId';
  static const String resSessionUuid = 'sessionUuid';
  static const String resTier = 'tier';
  static const String resFormat = 'format';
  static const String resTitle = 'title';
  static const String resPageCount = 'pageCount';
  static const String resHash = 'hash';
  static const String resProgress = 'progress';
  static const String resLocator = 'locator';
  static const String resNotice = 'notice';
  static const String resError = 'error';
  static const String resData = 'data';
  static const String resKind = 'kind';
  static const String resWidth = 'width';
  static const String resHeight = 'height';
  static const String resChapter = 'chapter';
}

/// D27/D31: errors returned by the platform carry an action-oriented message.
class LocusBridgeException implements Exception {
  const LocusBridgeException(this.message, {this.code = 'unknown'});
  final String message;
  final String code;

  @override
  String toString() => 'LocusBridgeException($code): $message';
}

/// D5/D61/D73: tier reported for diagnostics only; parsers never branch on it.
enum SourceTier { direct, persistent, chunked }

SourceTier tierFromString(String? value) => switch (value) {
  'PERSISTENT' || 'persistent' => SourceTier.persistent,
  'CHUNKED' || 'chunked' => SourceTier.chunked,
  _ => SourceTier.direct,
};

/// D7/D67/D90: metadata only; never contains book bytes.
class BookRecord {
  const BookRecord({
    required this.sessionUuid,
    this.id,
    required this.title,
    required this.format,
    required this.progress,
    required this.locator,
    required this.lastUri,
    required this.authority,
    required this.displayName,
    required this.lastOpened,
    this.folderGrant,
    this.providerRoot,
    this.accessible = true,
  });

  final String sessionUuid;
  final String? id;
  final String title;
  final String format;
  final double progress;
  final String locator;
  final String lastUri;
  final String authority;
  final String displayName;
  final int lastOpened;
  final String? folderGrant;
  final String? providerRoot;

  /// D358: false when the saved URI can no longer be opened (revoked grant).
  final bool accessible;

  factory BookRecord.fromMap(Map<dynamic, dynamic> map) => BookRecord(
    sessionUuid: map[LocusMethods.resSessionUuid] as String? ?? '',
    id: map[LocusMethods.resHash] as String?,
    title: map[LocusMethods.resTitle] as String? ?? 'Untitled',
    format: map[LocusMethods.resFormat] as String? ?? '',
    progress: (map[LocusMethods.resProgress] as num?)?.toDouble() ?? 0.0,
    locator: map[LocusMethods.resLocator] as String? ?? '',
    lastUri: map['lastUri'] as String? ?? '',
    authority: map['authority'] as String? ?? '',
    displayName: map['displayName'] as String? ?? '',
    lastOpened: (map['lastOpened'] as num?)?.toInt() ?? 0,
    folderGrant: map['folderGrant'] as String?,
    providerRoot: map['providerRoot'] as String?,
    accessible: map['accessible'] as bool? ?? true,
  );
}

/// D11/D57/D82: result of opening a source.
class OpenResult {
  const OpenResult({
    required this.sessionId,
    required this.tier,
    required this.format,
    required this.title,
    required this.pageCount,
    required this.progress,
    required this.locator,
    this.pageIndex,
    this.notice,
    this.error,
  });

  final String sessionId;
  final SourceTier tier;
  final String format;
  final String title;
  final int pageCount;
  final double progress;
  final String locator;
  final int? pageIndex;
  final String? notice;
  final String? error;
}

/// D18/D53/D63/D71: one rendered page, either an image or a text/HTML payload.
class PageResult {
  const PageResult({
    required this.kind,
    required this.data,
    required this.locator,
    required this.progress,
    this.width = 0,
    this.height = 0,
    this.chapter,
    this.notice,
  });

  final String kind; // 'image' | 'html' | 'text'
  final String data; // base64 for image, UTF-8 payload for html/text
  final String locator;
  final double progress;
  final int width;
  final int height;
  final String? chapter;
  final String? notice;
}

class TocEntry {
  const TocEntry({required this.title, required this.locator});
  final String title;
  final String locator;
}

class AnnotationRecord {
  const AnnotationRecord({
    required this.locator,
    required this.highlight,
    required this.note,
    required this.createdAt,
  });
  final String locator;
  final String highlight;
  final String note;
  final int createdAt;
}

/// D15: single async bridge used by all features; no feature talks to MethodChannel directly.
/// D252/§3.15.26: metadata-only persisted bookmark anchor.
class BookmarkRecord {
  const BookmarkRecord({
    required this.locator,
    required this.label,
    required this.createdAt,
  });

  factory BookmarkRecord.fromMap(Map<String, dynamic> map) => BookmarkRecord(
    locator: map['locator']?.toString() ?? '',
    label: map['label']?.toString() ?? '',
    createdAt: map['createdAt']?.toString() ?? '',
  );

  final String locator;
  final String label;
  final String createdAt;
}

abstract interface class LocusBridge {
  Future<OpenResult> open(String uri, {String? treeGrant, String? formatHint});
  Future<PageResult> getPage(String sessionId, int pageIndex);
  Future<List<TocEntry>> getToc(String sessionId);
  Future<void> updateProgress(
    String sessionId,
    double progress,
    String locator,
  );
  Future<bool> toggleBookmark(String sessionId, String locator, {String? note});
  Future<void> addAnnotation(
    String sessionId,
    String locator,
    String highlight, {
    String? note,
  });
  Future<List<AnnotationRecord>> getAnnotations(String sessionId);
  Future<void> close(String sessionId);
  Future<List<BookRecord>> recents();
  Future<String> exportMetadata();
  Future<void> clearRecents();
  Future<bool> recentsEnabled();
  Future<void> setRecentsEnabled(bool enabled);
  Future<BrowserPreferences> browserPreferences();
  Future<void> setBrowserPreferences(BrowserPreferences preferences);
  Future<String?> takeTreeGrant();
  Future<List<String>> enabledFormats();
  Future<void> setEnabledFormats(List<String> formats);
  Future<List<String>> logs();
  Future<Map<String, dynamic>> repick(String sessionUuid, String newUri);
  Future<Map<String, dynamic>> reload(String sessionId);
  Future<String?> pickFile();
  Future<bool> bannerDismissed();
  Future<void> setBannerDismissed();
  Future<void> setCacheCap(int mb);
  Future<int> getCacheCap();
  Future<int> pageForLocator(String sessionId, String locator);
  Future<bool> isBookmarked(String sessionId, String locator);
  Future<List<BookmarkRecord>> getBookmarks(String sessionId);

  // D217-D222 (v1.1): browser, pinned grants, cover decode, and zoom re-render.
  Future<List<PinEntry>> browserRoots();
  Future<List<BrowserEntry>> browserChildren(String uri);
  // D316/D317 (v1.3): All Files Access status, system grant, and unified locations.
  Future<StorageAccessStatus> storageAccessStatus();
  Future<bool> requestStorageAccess();
  Future<List<BrowserLocation>> browserLocations();
  Future<bool> pinTree(String uri);
  Future<bool> unpinTree(String uri);
  Future<List<PinnedFolder>> pinnedFolders();
  Future<PinFolderResult> pinFolder(String uri, {String? treeGrant});
  Future<bool> unpinFolder(String uri);
  Future<AppVersionInfo> appVersion();
  Future<CoverResult?> coverFor(String uri, {String? format});
  Future<PageResult> getPageAtScale(
    String sessionId,
    int pageIndex,
    double scale,
  );
  Future<void> epubAppend(int viewId, String html);
  Future<void> epubJumpCfi(int viewId, String cfi);
}

/// D83/D90: optional bridge capability for explicit re-pick match confirmation.
abstract interface class ConfirmableRepick {
  Future<Map<String, dynamic>> repickWithConfirm(
    String sessionUuid,
    String newUri, {
    required bool confirm,
  });
}

/// D15/D44: MethodChannel implementation of [LocusBridge].
class MethodChannelLocusBridge implements LocusBridge, ConfirmableRepick {
  MethodChannelLocusBridge({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(LocusMethods.channel);

  final MethodChannel _channel;

  Future<Map<String, dynamic>> _call(String method, [Object? args]) async {
    try {
      final result = await _channel.invokeMapMethod<String, dynamic>(
        method,
        args,
      );
      if (result == null) {
        throw const LocusBridgeException('Platform returned no result');
      }
      return result;
    } on PlatformException catch (error) {
      throw LocusBridgeException(
        error.message ?? 'Operation failed',
        code: error.code,
      );
    }
  }

  @override
  Future<OpenResult> open(
    String uri, {
    String? treeGrant,
    String? formatHint,
  }) async {
    final map = await _call(LocusMethods.open, {
      LocusMethods.argUri: uri,
      LocusMethods.argTreeGrant: treeGrant,
      if (formatHint != null && formatHint.isNotEmpty)
        LocusMethods.argFormatHint: formatHint,
    });
    return OpenResult(
      sessionId: map[LocusMethods.resSessionId] as String? ?? '',
      tier: tierFromString(map[LocusMethods.resTier] as String?),
      format: map[LocusMethods.resFormat] as String? ?? '',
      title: map[LocusMethods.resTitle] as String? ?? 'Untitled',
      pageCount: (map[LocusMethods.resPageCount] as num?)?.toInt() ?? -1,
      progress: (map[LocusMethods.resProgress] as num?)?.toDouble() ?? 0.0,
      locator: map[LocusMethods.resLocator] as String? ?? '',
      // D20/D71: platform maps stored CFI/offset locator to an initial page index.
      pageIndex: (map['pageIndex'] as num?)?.toInt(),
      notice: map[LocusMethods.resNotice] as String?,
      error: map[LocusMethods.resError] as String?,
    );
  }

  PageResult _pageFromMap(Map<String, dynamic> map) => PageResult(
    kind: map[LocusMethods.resKind] as String? ?? 'text',
    data: map[LocusMethods.resData] as String? ?? '',
    locator: map[LocusMethods.resLocator] as String? ?? '',
    progress: (map[LocusMethods.resProgress] as num?)?.toDouble() ?? 0.0,
    width: (map[LocusMethods.resWidth] as num?)?.toInt() ?? 0,
    height: (map[LocusMethods.resHeight] as num?)?.toInt() ?? 0,
    chapter: map[LocusMethods.resChapter] as String?,
    notice: map[LocusMethods.resNotice] as String?,
  );

  @override
  Future<PageResult> getPage(String sessionId, int pageIndex) async {
    final map = await _call(LocusMethods.getPage, {
      LocusMethods.argSessionId: sessionId,
      LocusMethods.argPageIndex: pageIndex,
    });
    return _pageFromMap(map);
  }

  @override
  Future<List<TocEntry>> getToc(String sessionId) async {
    final map = await _call(LocusMethods.getToc, {
      LocusMethods.argSessionId: sessionId,
    });
    final items = (map['entries'] as List<dynamic>? ?? const []);
    return items
        .map(
          (e) => TocEntry(
            title: e['title'] as String? ?? '',
            locator: e['locator'] as String? ?? '',
          ),
        )
        .toList(growable: false);
  }

  @override
  Future<void> updateProgress(
    String sessionId,
    double progress,
    String locator,
  ) => _call(LocusMethods.updateProgress, {
    LocusMethods.argSessionId: sessionId,
    LocusMethods.argProgress: progress,
    LocusMethods.argLocator: locator,
  });

  @override
  Future<bool> toggleBookmark(
    String sessionId,
    String locator, {
    String? note,
  }) async {
    final map = await _call(LocusMethods.toggleBookmark, {
      LocusMethods.argSessionId: sessionId,
      LocusMethods.argLocator: locator,
      LocusMethods.argNote: note,
    });
    return map['bookmarked'] as bool? ?? false;
  }

  @override
  Future<void> addAnnotation(
    String sessionId,
    String locator,
    String highlight, {
    String? note,
  }) => _call(LocusMethods.addAnnotation, {
    LocusMethods.argSessionId: sessionId,
    LocusMethods.argLocator: locator,
    LocusMethods.argHighlight: highlight,
    LocusMethods.argNote: note,
  });

  @override
  Future<List<AnnotationRecord>> getAnnotations(String sessionId) async {
    final map = await _call(LocusMethods.getAnnotations, {
      LocusMethods.argSessionId: sessionId,
    });
    final items = (map['annotations'] as List<dynamic>? ?? const []);
    return items
        .map(
          (e) => AnnotationRecord(
            locator: e['locator'] as String? ?? '',
            highlight: e['highlight'] as String? ?? '',
            note: e['note'] as String? ?? '',
            createdAt: (e['createdAt'] as num?)?.toInt() ?? 0,
          ),
        )
        .toList(growable: false);
  }

  @override
  Future<void> close(String sessionId) =>
      _call(LocusMethods.close, {LocusMethods.argSessionId: sessionId});

  @override
  Future<List<BookRecord>> recents() async {
    final map = await _call(LocusMethods.recents);
    final items = (map['books'] as List<dynamic>? ?? const []);
    return items
        .map((e) => BookRecord.fromMap(e as Map<dynamic, dynamic>))
        .toList(growable: false);
  }

  @override
  Future<String> exportMetadata() async {
    final map = await _call(LocusMethods.exportMetadata);
    return map['json'] as String? ?? '{}';
  }

  @override
  Future<void> clearRecents() => _call(LocusMethods.clearRecents);

  @override
  Future<bool> recentsEnabled() async {
    final map = await _call(LocusMethods.recentsEnabled);
    return map[LocusMethods.argEnabled] as bool? ?? true;
  }

  @override
  Future<void> setRecentsEnabled(bool enabled) => _call(
    LocusMethods.setRecentsEnabled,
    <String, dynamic>{LocusMethods.argEnabled: enabled},
  );

  @override
  Future<BrowserPreferences> browserPreferences() async {
    final map = await _call(LocusMethods.browserPreferences);
    return BrowserPreferences.fromMap(map);
  }

  @override
  Future<void> setBrowserPreferences(BrowserPreferences preferences) =>
      _call(LocusMethods.setBrowserPreferences, preferences.toMap());

  @override
  Future<String?> takeTreeGrant() async {
    final map = await _call(LocusMethods.takeTreeGrant);
    return map['treeGrant'] as String?;
  }

  @override
  Future<List<String>> enabledFormats() async {
    final map = await _call(LocusMethods.enabledFormats);
    return (map[LocusMethods.argFormats] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .toList(growable: false);
  }

  @override
  Future<void> setEnabledFormats(List<String> formats) =>
      _call(LocusMethods.setEnabledFormats, {LocusMethods.argFormats: formats});

  @override
  Future<List<String>> logs() async {
    final map = await _call(LocusMethods.logs);
    return (map['lines'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .toList(growable: false);
  }

  @override
  Future<Map<String, dynamic>> repick(String sessionUuid, String newUri) =>
      _call(LocusMethods.repick, {
        LocusMethods.argSessionUuid: sessionUuid,
        LocusMethods.argNewUri: newUri,
      });

  @override
  Future<Map<String, dynamic>> reload(String sessionId) =>
      _call(LocusMethods.reload, {LocusMethods.argSessionId: sessionId});

  @override
  Future<String?> pickFile() async {
    final map = await _call(LocusMethods.pickFile);
    return map['uri'] as String?;
  }

  @override
  Future<bool> bannerDismissed() async {
    final map = await _call(LocusMethods.bannerDismissed);
    return map['dismissed'] as bool? ?? false;
  }

  @override
  Future<void> setBannerDismissed() => _call(LocusMethods.setBannerDismissed);

  @override
  Future<void> setCacheCap(int mb) =>
      _call(LocusMethods.setCacheCap, {LocusMethods.argCacheCapMb: mb});

  @override
  Future<int> getCacheCap() async {
    final map = await _call(LocusMethods.getCacheCap);
    return (map[LocusMethods.argCacheCapMb] as num?)?.toInt() ?? 256;
  }

  @override
  Future<int> pageForLocator(String sessionId, String locator) async {
    final map = await _call(LocusMethods.pageForLocator, {
      LocusMethods.argSessionId: sessionId,
      LocusMethods.argLocator: locator,
    });
    return (map[LocusMethods.argPageIndex] as num?)?.toInt() ?? 0;
  }

  @override
  Future<bool> isBookmarked(String sessionId, String locator) async {
    final map = await _call(LocusMethods.isBookmarked, {
      LocusMethods.argSessionId: sessionId,
      LocusMethods.argLocator: locator,
    });
    return map['bookmarked'] as bool? ?? false;
  }

  @override
  Future<List<PinEntry>> browserRoots() async {
    final map = await _call(LocusMethods.browserRoots);
    final raw = (map['roots'] as List<dynamic>?) ?? const <dynamic>[];
    return raw
        .whereType<Map<dynamic, dynamic>>()
        .map(PinEntry.fromMap)
        .toList();
  }

  @override
  Future<List<BrowserEntry>> browserChildren(String uri) async {
    final map = await _call(LocusMethods.browserChildren, {
      LocusMethods.argUri: uri,
    });
    final raw = (map['children'] as List<dynamic>?) ?? const <dynamic>[];
    return raw
        .whereType<Map<dynamic, dynamic>>()
        .map(BrowserEntry.fromMap)
        .toList();
  }

  @override
  Future<StorageAccessStatus> storageAccessStatus() async {
    final map = await _call(LocusMethods.storageAccessStatus);
    return StorageAccessStatus.fromMap(map);
  }

  @override
  Future<bool> requestStorageAccess() async {
    final map = await _call(LocusMethods.requestStorageAccess);
    return map['requested'] as bool? ?? false;
  }

  @override
  Future<List<BrowserLocation>> browserLocations() async {
    final map = await _call(LocusMethods.browserLocations);
    final raw = (map['locations'] as List<dynamic>?) ?? const <dynamic>[];
    return raw
        .whereType<Map<dynamic, dynamic>>()
        .map(BrowserLocation.fromMap)
        .toList(growable: false);
  }

  @override
  Future<bool> pinTree(String uri) async {
    final map = await _call(LocusMethods.pinTree, {LocusMethods.argUri: uri});
    return map['pinned'] as bool? ?? false;
  }

  @override
  Future<bool> unpinTree(String uri) async {
    final map = await _call(LocusMethods.unpinTree, {LocusMethods.argUri: uri});
    return map['pinned'] as bool? ?? false;
  }

  @override
  Future<List<PinnedFolder>> pinnedFolders() async {
    final map = await _call(LocusMethods.pinnedFolders);
    final raw = map['folders'];
    if (raw is! List) return const <PinnedFolder>[];
    return raw
        .whereType<Map>()
        .map((item) => PinnedFolder.fromMap(item))
        .where((item) => item.uri.isNotEmpty)
        .toList(growable: false);
  }

  @override
  Future<PinFolderResult> pinFolder(String uri, {String? treeGrant}) async {
    final map = await _call(LocusMethods.pinFolder, <String, dynamic>{
      LocusMethods.argUri: uri,
      if (treeGrant != null && treeGrant.isNotEmpty)
        LocusMethods.argTreeGrant: treeGrant,
    });
    return PinFolderResult.fromMap(map);
  }

  @override
  Future<bool> unpinFolder(String uri) async {
    final map = await _call(LocusMethods.unpinFolder, {
      LocusMethods.argUri: uri,
    });
    return map['pinned'] as bool? ?? false;
  }

  @override
  Future<AppVersionInfo> appVersion() async {
    final map = await _call(LocusMethods.appVersion);
    return AppVersionInfo.fromMap(map);
  }

  @override
  Future<CoverResult?> coverFor(String uri, {String? format}) async {
    try {
      final map = await _call(LocusMethods.cover, {
        LocusMethods.argUri: uri,
        'format': ?format,
      });
      return CoverResult.fromMap(map);
    } on LocusBridgeException {
      return null;
    }
  }

  @override
  Future<PageResult> getPageAtScale(
    String sessionId,
    int pageIndex,
    double scale,
  ) async {
    final map = await _call(LocusMethods.pageAtScale, {
      LocusMethods.argSessionId: sessionId,
      LocusMethods.argPageIndex: pageIndex,
      LocusMethods.argScale: scale,
    });
    return _pageFromMap(map);
  }

  @override
  Future<List<BookmarkRecord>> getBookmarks(String sessionId) async {
    final map = await _call(LocusMethods.getBookmarks, {
      LocusMethods.argSessionId: sessionId,
    });
    final list = map['bookmarks'] as List<dynamic>? ?? <dynamic>[];
    return list
        .whereType<Map<dynamic, dynamic>>()
        .map((item) => BookmarkRecord.fromMap(Map<String, dynamic>.from(item)))
        .toList(growable: false);
  }

  @override
  Future<void> epubAppend(int viewId, String html) async {
    await _call(LocusMethods.epubAppend, {
      LocusMethods.argViewId: viewId,
      'html': html,
    });
  }

  @override
  Future<void> epubJumpCfi(int viewId, String cfi) async {
    await _call(LocusMethods.epubJumpCfi, {
      LocusMethods.argViewId: viewId,
      LocusMethods.argCfi: cfi,
    });
  }

  @override
  Future<Map<String, dynamic>> repickWithConfirm(
    String sessionUuid,
    String newUri, {
    required bool confirm,
  }) => _call(LocusMethods.repick, {
    LocusMethods.argSessionUuid: sessionUuid,
    LocusMethods.argNewUri: newUri,
    LocusMethods.argConfirm: confirm,
  });
}

/// D381: file-picker display and sort preferences persisted in library.db.
enum BrowserViewMode { list, grid }

enum BrowserSortField { name, type, size, lastModified }

BrowserViewMode parseBrowserViewMode(String? raw) =>
    switch (raw?.trim().toLowerCase()) {
      'grid' => BrowserViewMode.grid,
      _ => BrowserViewMode.list,
    };

BrowserSortField parseBrowserSortField(String? raw) =>
    switch (raw?.trim().toLowerCase()) {
      'type' => BrowserSortField.type,
      'size' => BrowserSortField.size,
      'lastmodified' => BrowserSortField.lastModified,
      _ => BrowserSortField.name,
    };

class BrowserPreferences {
  const BrowserPreferences({
    this.viewMode = BrowserViewMode.list,
    this.sortField = BrowserSortField.name,
    this.sortAscending = true,
    this.folderFirst = true,
  });

  final BrowserViewMode viewMode;
  final BrowserSortField sortField;
  final bool sortAscending;
  final bool folderFirst;

  BrowserPreferences copyWith({
    BrowserViewMode? viewMode,
    BrowserSortField? sortField,
    bool? sortAscending,
    bool? folderFirst,
  }) => BrowserPreferences(
    viewMode: viewMode ?? this.viewMode,
    sortField: sortField ?? this.sortField,
    sortAscending: sortAscending ?? this.sortAscending,
    folderFirst: folderFirst ?? this.folderFirst,
  );

  factory BrowserPreferences.fromMap(
    Map<dynamic, dynamic> map,
  ) => BrowserPreferences(
    viewMode: parseBrowserViewMode(map[LocusMethods.argViewMode] as String?),
    sortField: parseBrowserSortField(map[LocusMethods.argSortField] as String?),
    sortAscending: map[LocusMethods.argSortAscending] as bool? ?? true,
    folderFirst: map[LocusMethods.argFolderFirst] as bool? ?? true,
  );

  Map<String, dynamic> toMap() => <String, dynamic>{
    LocusMethods.argViewMode: viewMode.name,
    LocusMethods.argSortField: sortField.name,
    LocusMethods.argSortAscending: sortAscending,
    LocusMethods.argFolderFirst: folderFirst,
  };

  @override
  bool operator ==(Object other) =>
      other is BrowserPreferences &&
      other.viewMode == viewMode &&
      other.sortField == sortField &&
      other.sortAscending == sortAscending &&
      other.folderFirst == folderFirst;

  @override
  int get hashCode =>
      Object.hash(viewMode, sortField, sortAscending, folderFirst);
}

/// D222 (v1.1): one SAF browser child, metadata only, never a file path.
class BrowserEntry {
  const BrowserEntry({
    required this.uri,
    required this.name,
    required this.mime,
    required this.size,
    required this.isDir,
    required this.enabled,
    this.format,
    this.mtime,
  });

  final String uri;
  final String name;
  final String mime;
  final int size;
  final bool isDir;
  final bool enabled;
  final String? format;
  final int? mtime;

  factory BrowserEntry.fromMap(Map<dynamic, dynamic> map) =
      BrowserEntry._fromMap;

  BrowserEntry._fromMap(Map<dynamic, dynamic> map)
    : uri = map['uri'] as String? ?? '',
      name = map['name'] as String? ?? '',
      mime = map['mime'] as String? ?? '',
      size = (map['size'] as num?)?.toInt() ?? 0,
      isDir = map['isDir'] as bool? ?? false,
      enabled = map['enabled'] as bool? ?? true,
      format = map['format'] as String?,
      mtime = (map['mtime'] as num?)?.toInt();
}

/// D316 (v1.3): Android All Files Access status.
class StorageAccessStatus {
  const StorageAccessStatus({required this.supported, required this.granted});

  final bool supported;
  final bool granted;

  factory StorageAccessStatus.fromMap(Map<dynamic, dynamic> map) =>
      StorageAccessStatus._fromMap(map);

  StorageAccessStatus._fromMap(Map<dynamic, dynamic> map)
    : supported = map['supported'] as bool? ?? false,
      granted = map['granted'] as bool? ?? false;
}

/// D316/D317 (v1.3): one file-manager location root, direct or added SAF folder.
class BrowserLocation {
  const BrowserLocation({
    required this.kind,
    required this.uri,
    required this.label,
    required this.removable,
  });

  final String kind;
  final String uri;
  final String label;
  final bool removable;

  bool get isDirect => kind == 'direct';

  factory BrowserLocation.fromMap(Map<dynamic, dynamic> map) =>
      BrowserLocation._fromMap(map);

  BrowserLocation._fromMap(Map<dynamic, dynamic> map)
    : kind = map['kind'] as String? ?? 'folder',
      uri = map['uri'] as String? ?? '',
      label = map['label'] as String? ?? '',
      removable = map['removable'] as bool? ?? false;
}

/// D178/D222 (v1.1): one pinned read-only SAF tree grant.
class PinEntry {
  const PinEntry({required this.uri, required this.label});

  final String uri;
  final String label;

  factory PinEntry.fromMap(Map<dynamic, dynamic> map) = PinEntry._fromMap;

  PinEntry._fromMap(Map<dynamic, dynamic> map)
    : uri = map['uri'] as String? ?? '',
      label = map['label'] as String? ?? '';
}

/// D334/D344 (v1.4): one pinned folder metadata row with resolved real name.
class PinnedFolder {
  const PinnedFolder({
    required this.uri,
    required this.label,
    required this.kind,
    this.treeGrant,
  });

  final String uri;
  final String label;
  final String kind;
  final String? treeGrant;

  bool get isDirect => kind == 'direct';

  factory PinnedFolder.fromMap(Map<dynamic, dynamic> map) =>
      PinnedFolder._fromMap(map);

  PinnedFolder._fromMap(Map<dynamic, dynamic> map)
    : uri = map['uri'] as String? ?? '',
      label = map['label'] as String? ?? '',
      kind = map['kind'] as String? ?? 'direct',
      treeGrant = map['treeGrant'] as String?;
}

/// D334/D344 (v1.4): pinFolder result with resolved label.
class PinFolderResult {
  const PinFolderResult({required this.pinned, required this.label});

  final bool pinned;
  final String label;

  factory PinFolderResult.fromMap(Map<dynamic, dynamic> map) => PinFolderResult(
    pinned: map['pinned'] as bool? ?? false,
    label: map['label'] as String? ?? '',
  );
}

/// D336/D344 (v1.4): Android package version shown in About.
class AppVersionInfo {
  const AppVersionInfo({required this.versionName, required this.versionCode});

  final String versionName;
  final int versionCode;

  factory AppVersionInfo.fromMap(Map<dynamic, dynamic> map) => AppVersionInfo(
    versionName: map['versionName'] as String? ?? '',
    versionCode: (map['versionCode'] as num?)?.toInt() ?? 0,
  );
}

/// D180/D193 (v1.1): bounded in-memory cover thumbnail payload.
class CoverResult {
  const CoverResult({
    required this.data,
    required this.width,
    required this.height,
  });

  final String data;
  final int width;
  final int height;

  factory CoverResult.fromMap(Map<dynamic, dynamic> map) = CoverResult._fromMap;

  CoverResult._fromMap(Map<dynamic, dynamic> map)
    : data = map['data'] as String? ?? '',
      width = (map['width'] as num?)?.toInt() ?? 0,
      height = (map['height'] as num?)?.toInt() ?? 0;
}
