import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:locus_reader/app.dart';
import 'package:locus_reader/core/contracts.dart';
import 'package:locus_reader/core/errors.dart';
import 'package:locus_reader/core/theme.dart';
import 'package:locus_reader/features/reader/reader_screen.dart';
import 'package:locus_reader/features/reader/reader_sheets.dart';

import 'fake_locus_bridge.dart';

const String _root = 'file:///storage/emulated/0';

Future<LocusController> _pumpApp(
  WidgetTester tester,
  FakeLocusBridge bridge,
) async {
  final controller = LocusController(bridge: bridge);
  await controller.initialize();
  await tester.pumpWidget(LocusApp(controller: controller));
  await tester.pumpAndSettle();
  addTearDown(controller.dispose);
  return controller;
}

Future<void> _openRootFolder(
  WidgetTester tester,
  FakeLocusBridge bridge,
) async {
  await _pumpApp(tester, bridge);
  await tester.tap(find.text('Browse files'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Internal storage'));
  await tester.pumpAndSettle();
}

FakeLocusBridge _fileBridge({BrowserPreferences? preferences}) =>
    FakeLocusBridge(
      storageAccess: const StorageAccessStatus(supported: true, granted: true),
      locations: const <BrowserLocation>[
        BrowserLocation(
          kind: 'direct',
          uri: _root,
          label: 'Internal storage',
          removable: false,
        ),
      ],
      browserPreferences: preferences ?? const BrowserPreferences(),
      childrenByUri: <String, List<BrowserEntry>>{
        _root: const <BrowserEntry>[
          BrowserEntry(
            uri: '$_root/zeta',
            name: 'Zeta',
            mime: 'vnd.android.document/directory',
            size: 0,
            mtime: 500,
            isDir: true,
            enabled: true,
            format: 'directory',
          ),
          BrowserEntry(
            uri: '$_root/My Books',
            name: 'My Books',
            mime: 'vnd.android.document/directory',
            size: 0,
            mtime: 100,
            isDir: true,
            enabled: true,
            format: 'directory',
          ),
          BrowserEntry(
            uri: '$_root/alpha.epub',
            name: 'alpha.epub',
            mime: 'application/epub+zip',
            size: 3000,
            mtime: 200,
            isDir: false,
            enabled: true,
            format: 'epub',
          ),
          BrowserEntry(
            uri: '$_root/beta.pdf',
            name: 'beta.pdf',
            mime: 'application/pdf',
            size: 1000,
            mtime: 400,
            isDir: false,
            enabled: true,
            format: 'pdf',
          ),
          BrowserEntry(
            uri: '$_root/gamma.cbz',
            name: 'gamma.cbz',
            mime: 'application/vnd.comicbook+zip',
            size: 2000,
            mtime: 300,
            isDir: false,
            enabled: true,
            format: 'cbz',
          ),
        ],
      },
    );

List<String> _verticalOrder(WidgetTester tester, List<String> names) {
  final ordered = List<String>.from(names);
  ordered.sort(
    (String a, String b) => tester
        .getTopLeft(find.text(a))
        .dy
        .compareTo(tester.getTopLeft(find.text(b)).dy),
  );
  return ordered;
}

Future<void> _openSortSheet(WidgetTester tester) async {
  final button = find.text('Sort & view');
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

Future<void> _closeSortSheet(WidgetTester tester) async {
  await tester.tap(find.bySemanticsLabel('Close sort options'));
  await tester.pumpAndSettle();
}

Future<void> _openReader(
  WidgetTester tester,
  LocusController controller,
  String uri,
) async {
  await tester.runAsync(() => controller.openUri(uri));
  await tester.pumpAndSettle();
  expect(controller.surface, LocusSurface.reader);
}

void main() {
  group('v1.5 browser preferences', () {
    test('defaults and map parsing keep legacy fallback values', () {
      const defaults = BrowserPreferences();
      expect(defaults.viewMode, BrowserViewMode.list);
      expect(defaults.sortField, BrowserSortField.name);
      expect(defaults.sortAscending, isTrue);
      expect(defaults.folderFirst, isTrue);
      expect(defaults.toMap(), <String, dynamic>{
        'viewMode': 'list',
        'sortField': 'name',
        'sortAscending': true,
        'folderFirst': true,
      });

      final parsed = BrowserPreferences.fromMap(<String, dynamic>{
        'viewMode': 'grid',
        'sortField': 'lastModified',
        'sortAscending': false,
        'folderFirst': false,
      });
      expect(parsed.viewMode, BrowserViewMode.grid);
      expect(parsed.sortField, BrowserSortField.lastModified);
      expect(parsed.sortAscending, isFalse);
      expect(parsed.folderFirst, isFalse);
      expect(
        BrowserPreferences.fromMap(<String, dynamic>{'viewMode': 'bogus'}),
        defaults,
      );
    });

    test('BrowserEntry parses optional mtime', () {
      final entry = BrowserEntry.fromMap(<String, dynamic>{
        'uri': 'file:///book.epub',
        'name': 'book.epub',
        'mime': 'application/epub+zip',
        'size': 12,
        'mtime': 1700000000000,
        'isDir': false,
        'enabled': true,
        'format': 'epub',
      });
      expect(entry.mtime, 1700000000000);
      expect(
        BrowserEntry.fromMap(<String, dynamic>{'name': 'legacy'}).mtime,
        isNull,
      );
    });

    testWidgets('List and Grid toggle updates layout and persists preference', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final bridge = _fileBridge();
      final controller = await _pumpApp(tester, bridge);
      await tester.tap(find.text('Browse files'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Internal storage'));
      await tester.pumpAndSettle();

      expect(controller.browserPreferences.viewMode, BrowserViewMode.list);
      final listMyBooks = tester.getTopLeft(find.text('My Books'));
      final listZeta = tester.getTopLeft(find.text('Zeta'));
      expect(listZeta.dy, greaterThan(listMyBooks.dy));

      await tester.tap(find.bySemanticsLabel('File view: Grid'));
      await tester.pumpAndSettle();
      expect(controller.browserPreferences.viewMode, BrowserViewMode.grid);
      expect(bridge.savedBrowserPreferences.viewMode, BrowserViewMode.grid);
      final gridMyBooks = tester.getTopLeft(find.text('My Books'));
      final gridZeta = tester.getTopLeft(find.text('Zeta'));
      expect(gridZeta.dy, closeTo(gridMyBooks.dy, 1.0));
      expect(gridZeta.dx, greaterThan(gridMyBooks.dx));
      expect(
        tester.getSize(find.bySemanticsLabel('File view: Grid')).height,
        greaterThanOrEqualTo(48),
      );

      await tester.tap(find.bySemanticsLabel('File view: List'));
      await tester.pumpAndSettle();
      expect(controller.browserPreferences.viewMode, BrowserViewMode.list);
      expect(bridge.savedBrowserPreferences.viewMode, BrowserViewMode.list);

      final restored = LocusController(bridge: bridge);
      addTearDown(restored.dispose);
      await restored.initialize();
      expect(restored.browserPreferences.viewMode, BrowserViewMode.list);
    });

    testWidgets('grid tile opens from its edge and padding', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final bridge = _fileBridge();
      await _openRootFolder(tester, bridge);
      await tester.tap(find.bySemanticsLabel('File view: Grid'));
      await tester.pumpAndSettle();
      final tile = find.ancestor(
        of: find.text('alpha.epub'),
        matching: find.byWidgetPredicate(
          (Widget widget) =>
              widget.runtimeType.toString() == '_FileEntryGridTile',
        ),
      );
      expect(tile, findsOneWidget);
      final rect = tester.getRect(tile);
      await tester.tapAt(Offset(rect.right - 2, rect.top + 2));
      await tester.pumpAndSettle();
      expect(find.byType(ReaderScreen), findsOneWidget);
    });

    testWidgets(
      'sort sheet covers fields, direction, folder first, and restore',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(800, 1800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        final bridge = _fileBridge();
        final controller = await _pumpApp(tester, bridge);
        await tester.tap(find.text('Browse files'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Internal storage'));
        await tester.pumpAndSettle();

        const names = <String>[
          'My Books',
          'Zeta',
          'alpha.epub',
          'beta.pdf',
          'gamma.cbz',
        ];
        expect(_verticalOrder(tester, names), <String>[
          'My Books',
          'Zeta',
          'alpha.epub',
          'beta.pdf',
          'gamma.cbz',
        ]);

        await _openSortSheet(tester);
        expect(find.text('Sort options'), findsOneWidget);
        await tester.tap(find.bySemanticsLabel('Sort by Type'));
        await tester.pumpAndSettle();
        await _closeSortSheet(tester);
        expect(_verticalOrder(tester, names), <String>[
          'My Books',
          'Zeta',
          'gamma.cbz',
          'alpha.epub',
          'beta.pdf',
        ]);

        await _openSortSheet(tester);
        await tester.tap(find.bySemanticsLabel('Sort by Last modified'));
        await tester.pumpAndSettle();
        await tester.tap(find.bySemanticsLabel('Sort direction: Descending'));
        await tester.pumpAndSettle();
        await _closeSortSheet(tester);
        expect(_verticalOrder(tester, names), <String>[
          'Zeta',
          'My Books',
          'beta.pdf',
          'gamma.cbz',
          'alpha.epub',
        ]);

        await _openSortSheet(tester);
        await tester.tap(find.bySemanticsLabel('Folder first'));
        await tester.pumpAndSettle();
        await _closeSortSheet(tester);
        expect(_verticalOrder(tester, names), <String>[
          'Zeta',
          'beta.pdf',
          'gamma.cbz',
          'alpha.epub',
          'My Books',
        ]);
        expect(
          bridge.savedBrowserPreferences,
          const BrowserPreferences(
            viewMode: BrowserViewMode.list,
            sortField: BrowserSortField.lastModified,
            sortAscending: false,
            folderFirst: false,
          ),
        );

        final restored = LocusController(bridge: bridge);
        addTearDown(restored.dispose);
        await restored.initialize();
        expect(
          restored.browserPreferences,
          const BrowserPreferences(
            viewMode: BrowserViewMode.list,
            sortField: BrowserSortField.lastModified,
            sortAscending: false,
            folderFirst: false,
          ),
        );
        expect(controller.browserPreferences.folderFirst, isFalse);
      },
    );

    testWidgets('size descending with folder first off sorts across folders', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final bridge = _fileBridge(
        preferences: const BrowserPreferences(
          sortField: BrowserSortField.size,
          sortAscending: false,
          folderFirst: false,
        ),
      );
      await _openRootFolder(tester, bridge);
      expect(
        _verticalOrder(tester, const <String>[
          'My Books',
          'Zeta',
          'alpha.epub',
          'beta.pdf',
          'gamma.cbz',
        ]),
        <String>['alpha.epub', 'gamma.cbz', 'beta.pdf', 'My Books', 'Zeta'],
      );
    });
  });

  group('v1.5 audit regressions', () {
    test('chapter search does not skip characters after a surrogate pair', () {
      expect(findChapterMatches('😀abc', 'abc'), <int>[2]);
      expect(findChapterMatches('x😀y😀z', 'z'), <int>[6]);
    });

    test('payload-too-large page errors map to reload, never re-pick', () {
      final mapped = LocusUiError.fromMessage(
        'This page is too large to display. Reduce zoom or reload the book.',
        code: 'PAYLOAD_TOO_LARGE',
      );
      expect(mapped.action, LocusErrorAction.reload);
      expect(mapped.buttonLabel, 'Reload');
      expect(mapped.message, isNot(contains('Re-pick')));
    });

    test('chapter highlight spans stay within snippet and do not overlap', () {
      final tokens = resolveLocusTokens(ReadingTheme.light, LocusAccent.ice);
      const text = '0123456789abcabc';
      final spans = buildChapterHighlightSpans(
        text,
        'abcabc',
        0,
        tokens,
        snippetStart: 12,
        snippetLength: 4,
      );
      final rendered = spans.map((span) => span.text ?? '').join();
      expect(rendered, 'cabc');
    });
  });

  group('v1.5 light default and reader top inset', () {
    testWidgets(
      'light is default while an explicit saved dark choice persists',
      (WidgetTester tester) async {
        final lightBridge = FakeLocusBridge();
        final light = await _pumpApp(tester, lightBridge);
        expect(light.readingTheme, ReadingTheme.light);
        expect(light.tokens.page, const Color(0xFFF5F7FA));

        final darkBridge = FakeLocusBridge(readingTheme: 'dark');
        final dark = LocusController(bridge: darkBridge);
        addTearDown(dark.dispose);
        await dark.initialize();
        expect(dark.readingTheme, ReadingTheme.dark);
        expect(dark.tokens.page, const Color(0xFF161514));
      },
    );

    testWidgets('horizontal text clears status bar inset by 16dp', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      tester.view.viewPadding = const FakeViewPadding(top: 24);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.view.resetViewPadding();
      });
      final bridge = FakeLocusBridge();
      final controller = await _pumpApp(tester, bridge);
      await controller.setReadingMode(LocusReadingMode.horizontal);
      await _openReader(tester, controller, 'content://provider/Book.txt');

      final scroll = tester.widget<SingleChildScrollView>(
        find
            .descendant(
              of: find.byType(ReaderScreen),
              matching: find.byType(SingleChildScrollView),
            )
            .first,
      );
      final padding = scroll.padding as EdgeInsets;
      expect(padding.top, 40);
      expect(padding.bottom, 16);
    });

    testWidgets('vertical text list keeps a sticky top gutter', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      tester.view.viewPadding = const FakeViewPadding(top: 24);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.view.resetViewPadding();
      });
      final bridge = FakeLocusBridge();
      final controller = await _pumpApp(tester, bridge);
      await _openReader(tester, controller, 'content://provider/Book.txt');

      final text = find
          .descendant(
            of: find.byType(ReaderScreen),
            matching: find.byType(SelectableText),
          )
          .first;
      expect(tester.getTopLeft(text).dy, greaterThanOrEqualTo(40));
    });

    testWidgets('vertical image formats remain full-bleed under inset', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      tester.view.viewPadding = const FakeViewPadding(top: 24);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.view.resetViewPadding();
      });
      final bridge = FakeLocusBridge();
      final controller = await _pumpApp(tester, bridge);
      await _openReader(tester, controller, 'content://provider/Comic.cbz');

      final image = find
          .descendant(
            of: find.byType(ReaderScreen),
            matching: find.byType(Image),
          )
          .first;
      expect(tester.getTopLeft(image).dy, 0);
    });

    testWidgets('native Flutter EPUB fallback clears top inset', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      tester.view.viewPadding = const FakeViewPadding(top: 24);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.view.resetViewPadding();
      });
      final bridge = FakeLocusBridge();
      final controller = await _pumpApp(tester, bridge);
      await controller.setReadingMode(LocusReadingMode.horizontal);
      await _openReader(tester, controller, 'content://provider/Book.epub');

      final scroll = tester.widget<SingleChildScrollView>(
        find
            .descendant(
              of: find.byType(ReaderScreen),
              matching: find.byType(SingleChildScrollView),
            )
            .first,
      );
      expect((scroll.padding as EdgeInsets).top, 40);
    });
  });
}
