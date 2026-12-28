import 'dart:convert';

import 'package:locus_reader/app.dart';
import 'package:locus_reader/core/contracts.dart';

// D15: in-memory LocusBridge double for deterministic widget tests; no platform
// channel and no book bytes are ever written to disk (D2/D55).
// D100/D147: also serves as the appearance preference store in tests.
class FakeLocusBridge
    implements LocusBridge, ConfirmableRepick, LocusAppearanceStore {
  FakeLocusBridge({
    List<BookRecord> recents = const <BookRecord>[],
    List<String>? enabledFormats,
    bool bannerAlreadyDismissed = false,
    this.pickedUri,
    this.treeGrantValue,
    String? readingTheme,
    String? accent,
    String? readingMode,
    this.savedReadingPadding,
    this.savedReadingFontSize,
    this.savedReadingLineHeight,
    BrowserPreferences browserPreferences = const BrowserPreferences(),
    bool recentsEnabled = true,
    List<PinnedFolder>? pinnedFolders,
    this.appVersionInfo = const AppVersionInfo(
      versionName: '1.3.0',
      versionCode: 6,
    ),
    this.storageAccess = const StorageAccessStatus(
      supported: true,
      granted: false,
    ),
    List<BrowserLocation>? locations,
    Map<String, List<BrowserEntry>>? childrenByUri,
    this.storageRequestResult = true,
    this.pageCount = 3,
  }) : locations = List<BrowserLocation>.from(
         locations ?? const <BrowserLocation>[],
       ),
       childrenByUri = <String, List<BrowserEntry>>{
         for (final entry in (childrenByUri ?? const {}).entries)
           entry.key: List<BrowserEntry>.from(entry.value),
       },
       savedReadingTheme = readingTheme,
       savedAccent = accent,
       savedReadingMode = readingMode,
       savedBrowserPreferences = browserPreferences,
       savedRecentsEnabled = recentsEnabled,
       pinnedFolderItems = List<PinnedFolder>.from(
         pinnedFolders ?? const <PinnedFolder>[],
       ),

       recentBooks = List<BookRecord>.from(recents),
       _enabledFormats = List<String>.from(
         // D51/D58/LocusPlugin.DEFAULT_FORMATS: short keys gated in-app.
         enabledFormats ??
             const <String>[
               'epub',
               'pdf',
               'cbz',
               'cbr',
               'txt',
               'html',
               'md',
               'images',
             ],
       ),
       _bannerDismissed = bannerAlreadyDismissed;

  final List<BookRecord> recentBooks;
  final List<String> calls = <String>[];
  final Map<String, OpenResult> sessions = <String, OpenResult>{};
  final Map<String, int> currentPage = <String, int>{};
  final List<TocEntry> tocEntries = <TocEntry>[
    const TocEntry(title: 'Chapter 1', locator: 'page:0'),
    const TocEntry(title: 'Chapter 2', locator: 'page:1'),
  ];
  final Map<String, List<AnnotationRecord>> annotations =
      <String, List<AnnotationRecord>>{};
  final Set<String> bookmarks = <String>{};
  final List<String> logLines = <String>[];
  final Map<String, PageResult> pageOverrides = <String, PageResult>{};
  String? pickedUri;
  String? treeGrantValue;
  StorageAccessStatus storageAccess;
  final List<BrowserLocation> locations;
  final Map<String, List<BrowserEntry>> childrenByUri;
  bool storageRequestResult;
  final int pageCount;
  String? lastOpenFormatHint;
  String? openError;
  Map<String, dynamic>? repickResult;
  Map<String, dynamic>? confirmRepickResult;
  int cacheCapMb = 256;
  String? savedReadingTheme;
  String? savedAccent;
  String? savedReadingMode;
  BrowserPreferences savedBrowserPreferences;
  bool savedRecentsEnabled;
  String? savedReadingPadding;
  String? savedReadingFontSize;
  String? savedReadingLineHeight;
  final List<PinnedFolder> pinnedFolderItems;
  AppVersionInfo appVersionInfo;

  final List<String> _enabledFormats;
  bool _bannerDismissed;

  static const String tinyPngBase64 =
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

  void addLog(String line) => logLines.add(line);

  @override
  Future<OpenResult> open(
    String uri, {
    String? treeGrant,
    String? formatHint,
  }) async {
    lastOpenFormatHint = formatHint;
    calls.add('${LocusMethods.open}:$uri');
    if (formatHint != null) {
      calls.add('${LocusMethods.open}:formatHint:$formatHint');
    }
    final error = openError;
    if (error != null) {
      addLog('open failed: $error');
      return OpenResult(
        sessionId: '',
        tier: SourceTier.direct,
        format: '',
        title: 'Untitled',
        pageCount: 0,
        progress: 0.0,
        locator: '',
        error: error,
      );
    }
    final lower = uri.toLowerCase();
    final format = formatHint ?? _formatFor(lower);
    final tier = treeGrant != null || lower.contains('tree')
        ? SourceTier.persistent
        : lower.contains('chunked')
        ? SourceTier.chunked
        : SourceTier.direct;
    final existing = recentBooks.cast<BookRecord?>().firstWhere(
      (book) => book != null && book.lastUri == uri,
      orElse: () => null,
    );
    final sessionId = existing?.sessionUuid ?? 'session-${sessions.length + 1}';
    final startLocator = existing?.locator ?? 'page:0';
    final startIndex = _locatorToIndex(format, startLocator, pageCount);
    final result = OpenResult(
      sessionId: sessionId,
      tier: tier,
      format: format,
      title: existing?.title ?? 'Fixture Book',
      pageCount: pageCount,
      progress: pageCount > 1 ? startIndex / (pageCount - 1) : 0.0,
      locator: startLocator,
      pageIndex: startIndex,
      notice: tier == SourceTier.chunked ? 'Buffering source' : null,
    );
    sessions[sessionId] = result;
    currentPage[sessionId] = startIndex;
    annotations[sessionId] = <AnnotationRecord>[];
    return result;
  }

  String _formatFor(String uri) {
    for (final entry in const <MapEntry<String, String>>[
      MapEntry('.epub', 'epub'),
      MapEntry('.pdf', 'pdf'),
      MapEntry('.cbz', 'cbz'),
      MapEntry('.cbr', 'cbr'),
      MapEntry('.html', 'html'),
      MapEntry('.htm', 'html'),
      MapEntry('.md', 'markdown'),
      MapEntry('.txt', 'txt'),
    ]) {
      if (uri.contains(entry.key)) {
        return entry.value;
      }
    }
    return 'txt';
  }

  @override
  Future<PageResult> getPage(String sessionId, int pageIndex) async {
    calls.add('${LocusMethods.getPage}:$sessionId:$pageIndex');
    final session = sessions[sessionId];
    if (session == null) {
      throw const LocusBridgeException('Session closed');
    }
    final override = pageOverrides['$sessionId:$pageIndex'];
    if (override != null) return override;
    final total = session.pageCount > 1 ? session.pageCount - 1 : 1;
    final clamped = pageIndex.clamp(0, session.pageCount - 1);
    currentPage[sessionId] = clamped;
    final isImage =
        session.format == 'cbz' ||
        session.format == 'cbr' ||
        session.format == 'pdf' ||
        session.format == 'folder';
    return PageResult(
      kind: isImage ? 'image' : 'text',
      data: isImage
          ? tinyPngBase64
          : 'Page ${clamped + 1} of ${session.pageCount}',
      locator: 'page:$clamped',
      progress: clamped / total,
      width: 8,
      height: 8,
      chapter: 'Chapter ${clamped + 1}',
    );
  }

  @override
  Future<List<TocEntry>> getToc(String sessionId) async {
    calls.add('${LocusMethods.getToc}:$sessionId');
    return List<TocEntry>.unmodifiable(tocEntries);
  }

  @override
  Future<void> updateProgress(
    String sessionId,
    double progress,
    String locator,
  ) async {
    calls.add('${LocusMethods.updateProgress}:$sessionId:$progress:$locator');
    final index = recentBooks.indexWhere(
      (book) => book.sessionUuid == sessionId,
    );
    if (index >= 0) {
      final old = recentBooks[index];
      recentBooks[index] = BookRecord(
        sessionUuid: old.sessionUuid,
        id: old.id,
        title: old.title,
        format: old.format,
        progress: progress,
        locator: locator,
        lastUri: old.lastUri,
        authority: old.authority,
        displayName: old.displayName,
        lastOpened: old.lastOpened,
        folderGrant: old.folderGrant,
        providerRoot: old.providerRoot,
        accessible: old.accessible,
      );
    }
  }

  @override
  Future<bool> toggleBookmark(
    String sessionId,
    String locator, {
    String? note,
  }) async {
    calls.add('${LocusMethods.toggleBookmark}:$sessionId:$locator');
    final key = '$sessionId:$locator';
    if (bookmarks.contains(key)) {
      bookmarks.remove(key);
      return false;
    }
    bookmarks.add(key);
    return true;
  }

  @override
  Future<void> addAnnotation(
    String sessionId,
    String locator,
    String highlight, {
    String? note,
  }) async {
    calls.add('${LocusMethods.addAnnotation}:$sessionId:$locator');
    annotations
        .putIfAbsent(sessionId, () => <AnnotationRecord>[])
        .add(
          AnnotationRecord(
            locator: locator,
            highlight: highlight,
            note: note ?? '',
            createdAt: 0,
          ),
        );
  }

  @override
  Future<List<AnnotationRecord>> getAnnotations(String sessionId) async =>
      List<AnnotationRecord>.unmodifiable(
        annotations[sessionId] ?? const <AnnotationRecord>[],
      );

  @override
  Future<void> close(String sessionId) async {
    calls.add('${LocusMethods.close}:$sessionId');
    sessions.remove(sessionId);
    currentPage.remove(sessionId);
  }

  @override
  Future<List<BookRecord>> recents() async {
    calls.add(LocusMethods.recents);
    return List<BookRecord>.unmodifiable(recentBooks);
  }

  @override
  Future<String> exportMetadata() async {
    calls.add(LocusMethods.exportMetadata);
    return jsonEncode(<String, dynamic>{
      'books': recentBooks
          .map(
            (book) => <String, dynamic>{
              'sessionUuid': book.sessionUuid,
              'id': book.id,
              'title': book.title,
              'format': book.format,
              'progress': book.progress,
              'lastOpened': book.lastOpened,
            },
          )
          .toList(growable: false),
    });
  }

  @override
  Future<void> clearRecents() async {
    calls.add(LocusMethods.clearRecents);
    recentBooks.clear();
  }

  @override
  Future<bool> recentsEnabled() async {
    calls.add(LocusMethods.recentsEnabled);
    return savedRecentsEnabled;
  }

  @override
  Future<void> setRecentsEnabled(bool enabled) async {
    calls.add('${LocusMethods.setRecentsEnabled}:$enabled');
    savedRecentsEnabled = enabled;
  }

  @override
  Future<BrowserPreferences> browserPreferences() async {
    calls.add(LocusMethods.browserPreferences);
    return savedBrowserPreferences;
  }

  @override
  Future<void> setBrowserPreferences(BrowserPreferences preferences) async {
    calls.add(
      '${LocusMethods.setBrowserPreferences}:${preferences.viewMode.name}:'
      '${preferences.sortField.name}:${preferences.sortAscending}:'
      '${preferences.folderFirst}',
    );
    savedBrowserPreferences = preferences;
  }

  @override
  Future<String?> takeTreeGrant() async {
    calls.add(LocusMethods.takeTreeGrant);
    return treeGrantValue;
  }

  @override
  Future<List<String>> enabledFormats() async {
    calls.add(LocusMethods.enabledFormats);
    return List<String>.unmodifiable(_enabledFormats);
  }

  @override
  Future<void> setEnabledFormats(List<String> formats) async {
    calls.add('${LocusMethods.setEnabledFormats}:${formats.join(',')}');
    _enabledFormats
      ..clear()
      ..addAll(formats);
  }

  @override
  Future<List<String>> logs() async {
    calls.add(LocusMethods.logs);
    return List<String>.unmodifiable(logLines);
  }

  @override
  Future<Map<String, dynamic>> repick(String sessionUuid, String newUri) =>
      repickWithConfirm(sessionUuid, newUri, confirm: false);

  @override
  Future<List<BookmarkRecord>> getBookmarks(String sessionId) async =>
      const <BookmarkRecord>[];

  @override
  Future<bool> isBookmarked(String sessionId, String locator) async =>
      bookmarks.contains('$sessionId:$locator') || bookmarks.contains(locator);

  @override
  Future<Map<String, dynamic>> repickWithConfirm(
    String sessionUuid,
    String newUri, {
    required bool confirm,
  }) async {
    calls.add('${LocusMethods.repick}:$sessionUuid:$newUri:confirm=$confirm');
    final injected = confirm
        ? confirmRepickResult ?? repickResult
        : repickResult;
    if (injected != null) return Map<String, dynamic>.from(injected);
    final opened = await open(newUri);
    return <String, dynamic>{
      LocusMethods.resSessionUuid: sessionUuid,
      LocusMethods.resHash: '0' * 64,
      LocusMethods.argNewUri: newUri,
      LocusMethods.resSessionId: opened.sessionId,
      LocusMethods.resTier: opened.tier.name,
      LocusMethods.resFormat: opened.format,
      LocusMethods.resTitle: opened.title,
      LocusMethods.resPageCount: opened.pageCount,
      LocusMethods.resProgress: opened.progress,
      LocusMethods.resLocator: opened.locator,
      LocusMethods.resNotice: opened.notice,
      'matched': true,
    };
  }

  @override
  Future<Map<String, dynamic>> reload(String sessionId) async {
    calls.add('${LocusMethods.reload}:$sessionId');
    return <String, dynamic>{LocusMethods.resSessionId: sessionId};
  }

  @override
  Future<String?> pickFile() async {
    calls.add(LocusMethods.pickFile);
    return pickedUri;
  }

  @override
  Future<bool> bannerDismissed() async {
    calls.add(LocusMethods.bannerDismissed);
    return _bannerDismissed;
  }

  @override
  Future<void> setBannerDismissed() async {
    calls.add(LocusMethods.setBannerDismissed);
    _bannerDismissed = true;
  }

  @override
  Future<void> setCacheCap(int mb) async {
    calls.add('${LocusMethods.setCacheCap}:$mb');
    cacheCapMb = mb;
  }

  @override
  Future<int> getCacheCap() async {
    calls.add(LocusMethods.getCacheCap);
    return cacheCapMb;
  }

  @override
  Future<String?> readingTheme() async {
    calls.add(kReadingThemeMethod);
    return savedReadingTheme;
  }

  @override
  Future<void> setReadingTheme(String value) async {
    calls.add('$kSetReadingThemeMethod:$value');
    savedReadingTheme = value;
  }

  @override
  Future<String?> accent() async {
    calls.add(kAccentMethod);
    return savedAccent;
  }

  @override
  Future<void> setAccent(String value) async {
    calls.add('$kSetAccentMethod:$value');
    savedAccent = value;
  }

  @override
  Future<String?> readingMode() async {
    calls.add(kReadingModeMethod);
    return savedReadingMode;
  }

  @override
  Future<void> setReadingMode(String value) async {
    calls.add('$kSetReadingModeMethod:$value');
    savedReadingMode = value;
  }

  @override
  Future<String?> readingPadding() async {
    calls.add(kReadingPaddingMethod);
    return savedReadingPadding;
  }

  @override
  Future<void> setReadingPadding(String value) async {
    calls.add('$kSetReadingPaddingMethod:$value');
    savedReadingPadding = value;
  }

  @override
  Future<String?> readingFontSize() async {
    calls.add(kReadingFontSizeMethod);
    return savedReadingFontSize;
  }

  @override
  Future<void> setReadingFontSize(String value) async {
    calls.add('$kSetReadingFontSizeMethod:$value');
    savedReadingFontSize = value;
  }

  @override
  Future<String?> readingLineHeight() async {
    calls.add(kReadingLineHeightMethod);
    return savedReadingLineHeight;
  }

  @override
  Future<void> setReadingLineHeight(String value) async {
    calls.add('$kSetReadingLineHeightMethod:$value');
    savedReadingLineHeight = value;
  }

  @override
  Future<List<PinEntry>> browserRoots() async {
    calls.add(LocusMethods.browserRoots);
    final saf = pinnedFolderItems.where((item) => item.kind == 'saf_root');
    if (saf.isNotEmpty) {
      return saf
          .map((item) => PinEntry(uri: item.uri, label: item.label))
          .toList(growable: false);
    }
    return treeGrantValue == null
        ? const <PinEntry>[]
        : [PinEntry(uri: treeGrantValue!, label: 'Pinned folder')];
  }

  @override
  Future<List<BrowserEntry>> browserChildren(String uri) async {
    calls.add('${LocusMethods.browserChildren}:$uri');
    return childrenByUri[uri] ?? const <BrowserEntry>[];
  }

  @override
  Future<StorageAccessStatus> storageAccessStatus() async {
    calls.add(LocusMethods.storageAccessStatus);
    return storageAccess;
  }

  @override
  Future<bool> requestStorageAccess() async {
    calls.add(LocusMethods.requestStorageAccess);
    return storageRequestResult;
  }

  @override
  Future<List<BrowserLocation>> browserLocations() async {
    calls.add(LocusMethods.browserLocations);
    return locations;
  }

  @override
  Future<bool> pinTree(String uri) async {
    calls.add('${LocusMethods.pinTree}:$uri');
    return false;
  }

  @override
  Future<bool> unpinTree(String uri) async {
    calls.add('${LocusMethods.unpinTree}:$uri');
    return false;
  }

  @override
  Future<List<PinnedFolder>> pinnedFolders() async {
    calls.add(LocusMethods.pinnedFolders);
    return List<PinnedFolder>.unmodifiable(pinnedFolderItems);
  }

  @override
  Future<PinFolderResult> pinFolder(String uri, {String? treeGrant}) async {
    calls.add('${LocusMethods.pinFolder}:$uri');
    final label = uri.startsWith('file:')
        ? (Uri.parse(uri).pathSegments.isEmpty
              ? 'Folder'
              : Uri.parse(uri).pathSegments.last)
        : 'Folder';
    final existing = pinnedFolderItems.indexWhere((item) => item.uri == uri);
    final entry = PinnedFolder(
      uri: uri,
      label: label,
      kind: uri.startsWith('file:')
          ? 'direct'
          : treeGrant != null
          ? 'saf_child'
          : 'saf_root',
      treeGrant: uri.startsWith('file:') ? null : (treeGrant ?? uri),
    );
    if (existing >= 0) {
      pinnedFolderItems[existing] = entry;
    } else {
      pinnedFolderItems.add(entry);
    }
    return PinFolderResult(pinned: true, label: label);
  }

  @override
  Future<bool> unpinFolder(String uri) async {
    calls.add('${LocusMethods.unpinFolder}:$uri');
    final before = pinnedFolderItems.length;
    pinnedFolderItems.removeWhere(
      (item) =>
          item.uri == uri ||
          (item.kind == 'saf_child' && item.treeGrant == uri),
    );
    return before != pinnedFolderItems.length;
  }

  @override
  Future<AppVersionInfo> appVersion() async {
    calls.add(LocusMethods.appVersion);
    return appVersionInfo;
  }

  @override
  Future<CoverResult?> coverFor(String uri, {String? format}) async {
    calls.add('${LocusMethods.cover}:$uri');
    return null;
  }

  @override
  Future<PageResult> getPageAtScale(
    String sessionId,
    int pageIndex,
    double scale,
  ) => getPage(sessionId, pageIndex);

  @override
  Future<void> epubAppend(int viewId, String html) async {
    calls.add('${LocusMethods.epubAppend}:$viewId');
  }

  @override
  Future<void> epubJumpCfi(int viewId, String cfi) async {
    calls.add('${LocusMethods.epubJumpCfi}:$viewId:$cfi');
  }

  /// D20/D71: deterministic locator-to-page mapping for CFIs and character offsets.
  @override
  Future<int> pageForLocator(String sessionId, String locator) async {
    calls.add('${LocusMethods.pageForLocator}:$sessionId:$locator');
    final session = sessions[sessionId];
    return _locatorToIndex(
      session?.format ?? 'txt',
      locator,
      session?.pageCount ?? 3,
    );
  }

  int _locatorToIndex(String format, String locator, int count) {
    final max = count > 1 ? count - 1 : 0;
    final text = locator.split('@').first.trim();
    final pageMatch = RegExp(r'^page:(\d+)$').firstMatch(text);
    if (pageMatch != null) {
      return int.parse(pageMatch.group(1)!).clamp(0, max);
    }
    final isText = const <String>{
      'txt',
      'html',
      'markdown',
    }.contains(format.toLowerCase());
    if (isText) {
      final offset = int.tryParse(text.replaceFirst(RegExp(r'^offset:'), ''));
      if (offset != null) return (offset ~/ 100).clamp(0, max);
    } else {
      final asInt = int.tryParse(text);
      if (asInt != null) return asInt.clamp(0, max);
    }
    final steps = RegExp(r'/(\d+)')
        .allMatches(text)
        .map((match) => int.parse(match.group(1)!))
        .toList(growable: false);
    if (steps.isNotEmpty) return steps.last.clamp(0, max);
    var hash = 0x811c9dc5;
    for (final unit in text.codeUnits) {
      hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
    }
    return max == 0 ? 0 : hash % (max + 1);
  }
}
