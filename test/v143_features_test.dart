import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:locus_reader/app.dart';
import 'package:locus_reader/core/contracts.dart';
import 'package:locus_reader/core/theme.dart';
import 'package:locus_reader/features/reader/reader_progress.dart';
import 'package:locus_reader/features/reader/reader_sheets.dart';
import 'package:locus_reader/features/reader/reader_screen.dart';

import 'fake_locus_bridge.dart';

const String _directRoot = 'file:///storage/emulated/0';
const String _treeUri =
    'content://com.android.externalstorage.documents/tree/primary%3ABooks';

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

Future<void> _openReader(
  WidgetTester tester,
  LocusController controller,
  String uri,
) async {
  await tester.runAsync(() => controller.openUri(uri));
  await tester.pumpAndSettle();
  expect(find.byType(ReaderScreen), findsOneWidget);
}

Future<void> _openSettingsSheet(WidgetTester tester) async {
  await tester.tap(find.bySemanticsLabel('Reader settings'));
  await tester.pumpAndSettle();
}

Future<void> _ensureVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

class _SlowBridge extends FakeLocusBridge {
  _SlowBridge({required super.pageCount});

  int inFlight = 0;
  int maxInFlight = 0;
  final List<int> requested = <int>[];

  @override
  Future<PageResult> getPage(String sessionId, int pageIndex) async {
    requested.add(pageIndex);
    inFlight++;
    if (inFlight > maxInFlight) maxInFlight = inFlight;
    try {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      return await super.getPage(sessionId, pageIndex);
    } finally {
      inFlight--;
    }
  }
}

class _GatedPageBridge extends FakeLocusBridge {
  final Completer<PageResult> gate = Completer<PageResult>();

  @override
  Future<PageResult> getPage(String sessionId, int pageIndex) async {
    if (pageIndex == 1 && !gate.isCompleted) {
      await gate.future;
    }
    return super.getPage(sessionId, pageIndex);
  }
}

void main() {
  group('v1.4.3 pinned folders home bar', () {
    testWidgets('home has its own Pinned folders bar and Locations omits it', (
      WidgetTester tester,
    ) async {
      final bridge = FakeLocusBridge(
        pinnedFolders: const <PinnedFolder>[
          PinnedFolder(
            uri: _treeUri,
            label: 'My Books',
            kind: 'saf_root',
            treeGrant: _treeUri,
          ),
        ],
        childrenByUri: <String, List<BrowserEntry>>{
          _treeUri: const <BrowserEntry>[
            BrowserEntry(
              uri: '$_treeUri/document/1',
              name: 'Quiet Book.epub',
              mime: 'application/epub+zip',
              size: 2048,
              isDir: false,
              enabled: true,
              format: 'epub',
            ),
          ],
        },
      );
      await _pumpApp(tester, bridge);
      expect(find.text('Pinned folders'), findsOneWidget);
      expect(find.text('My Books'), findsNothing);

      await tester.tap(find.bySemanticsLabel('Open pinned folders'));
      await tester.pumpAndSettle();
      expect(find.text('My Books'), findsOneWidget);
      expect(find.bySemanticsLabel('Back to Recently read'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Open My Books').first);
      await tester.pumpAndSettle();
      expect(find.text('Quiet Book.epub'), findsOneWidget);
      expect(find.bySemanticsLabel('Back to Recently read'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Back to Recently read'));
      await tester.pumpAndSettle();
      expect(find.text('Open a book'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Browse files and folders'));
      await tester.pumpAndSettle();
      expect(find.text('Files'), findsOneWidget);
      expect(find.text('My Books'), findsNothing);
      expect(find.text('Add folder'), findsOneWidget);
    });
  });

  group('v1.4.3 return to folder after reading', () {
    testWidgets('closing a book opened in a folder returns to that folder', (
      WidgetTester tester,
    ) async {
      final bridge = FakeLocusBridge(
        storageAccess: const StorageAccessStatus(
          supported: true,
          granted: true,
        ),
        locations: const <BrowserLocation>[
          BrowserLocation(
            kind: 'direct',
            uri: _directRoot,
            label: 'Internal storage',
            removable: false,
          ),
        ],
        childrenByUri: <String, List<BrowserEntry>>{
          _directRoot: const <BrowserEntry>[
            BrowserEntry(
              uri: '$_directRoot/Books',
              name: 'Books',
              mime: 'vnd.android.document/directory',
              size: 0,
              isDir: true,
              enabled: true,
              format: 'directory',
            ),
          ],
          '$_directRoot/Books': const <BrowserEntry>[
            BrowserEntry(
              uri: '$_directRoot/Books/One.epub',
              name: 'One.epub',
              mime: 'application/epub+zip',
              size: 2048,
              isDir: false,
              enabled: true,
              format: 'epub',
            ),
            BrowserEntry(
              uri: '$_directRoot/Books/Two.epub',
              name: 'Two.epub',
              mime: 'application/epub+zip',
              size: 2048,
              isDir: false,
              enabled: true,
              format: 'epub',
            ),
          ],
        },
      );
      final controller = await _pumpApp(tester, bridge);
      await tester.tap(find.bySemanticsLabel('Browse files and folders'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Open Internal storage').first);
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Open folder Books').first);
      await tester.pumpAndSettle();
      expect(find.text('One.epub'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Open One.epub, EPUB file').first);
      await tester.pumpAndSettle();
      expect(find.byType(ReaderScreen), findsOneWidget);
      expect(controller.surface, LocusSurface.reader);

      await tester.tap(find.bySemanticsLabel('Close book'));
      await tester.pumpAndSettle();
      expect(find.byType(ReaderScreen), findsNothing);
      expect(find.text('One.epub'), findsOneWidget);
      expect(find.text('Two.epub'), findsOneWidget);
      expect(find.bySemanticsLabel('Back to Recently read'), findsOneWidget);
    });
  });

  group('v1.4.3 typography and padding settings', () {
    testWidgets('steppers and direct number entry update live and persist', (
      WidgetTester tester,
    ) async {
      final bridge = FakeLocusBridge();
      final controller = await _pumpApp(tester, bridge);
      await controller.setReadingMode(LocusReadingMode.horizontal);
      await _openReader(tester, controller, 'content://provider/Book.txt');
      await _openSettingsSheet(tester);

      final serif = find.text('Serif text size: 16');
      await _ensureVisible(tester, serif);
      expect(serif, findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Increase serif text size'));
      await tester.pumpAndSettle();
      expect(find.text('Serif text size: 18'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Increase serif text size'));
      await tester.pumpAndSettle();
      expect(find.text('Serif text size: 20'), findsOneWidget);

      await tester.tap(
        find.bySemanticsLabel('Serif text size, 20. Edit value'),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '30');
      await tester.tap(find.bySemanticsLabel('Save entry'));
      await tester.pumpAndSettle();
      expect(find.text('Serif text size: 30'), findsOneWidget);

      await _ensureVisible(tester, find.text('Line spacing: 1.55'));
      await tester.tap(find.bySemanticsLabel('Increase line spacing'));
      await tester.pumpAndSettle();
      expect(find.text('Line spacing: 1.65'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Line spacing, 1.65. Edit value'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '1.8');
      await tester.tap(find.bySemanticsLabel('Save entry'));
      await tester.pumpAndSettle();
      expect(find.text('Line spacing: 1.80'), findsOneWidget);

      await _ensureVisible(tester, find.text('Text side padding: 24dp'));
      await tester.tap(find.bySemanticsLabel('Increase text side padding'));
      await tester.pumpAndSettle();
      expect(find.text('Text side padding: 28dp'), findsOneWidget);
      await tester.tap(
        find.bySemanticsLabel('Text side padding, 28 dp. Edit value'),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '40');
      await tester.tap(find.bySemanticsLabel('Save entry'));
      await tester.pumpAndSettle();
      expect(find.text('Text side padding: 40dp'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Close sheet'));
      await tester.pumpAndSettle();
      expect(controller.readingFontSize, 30);
      expect(controller.readingLineHeight, 1.8);
      expect(controller.readingPadding, 40);
      expect(bridge.savedReadingFontSize, '30.0');
      expect(bridge.savedReadingLineHeight, '1.8');
      expect(bridge.savedReadingPadding, '40.0');

      final text = tester.widget<SelectableText>(find.byType(SelectableText));
      expect(text.style?.fontSize, 30);
      expect(text.style?.height, 1.8);
      final scroll = tester.widget<SingleChildScrollView>(
        find.descendant(
          of: find.byType(ReaderScreen),
          matching: find.byType(SingleChildScrollView),
        ),
      );
      final padding = scroll.padding! as EdgeInsets;
      expect(padding.left, 40);
      expect(padding.right, 40);

      final restored = LocusController(bridge: bridge);
      await restored.initialize();
      addTearDown(restored.dispose);
      expect(restored.readingFontSize, 30);
      expect(restored.readingLineHeight, 1.8);
      expect(restored.readingPadding, 40);
    });
  });

  group('v1.4.3 unified mode selector and progress', () {
    testWidgets('toolbar mode button opens the shared ReaderModeSelector', (
      WidgetTester tester,
    ) async {
      final bridge = FakeLocusBridge();
      final controller = await _pumpApp(tester, bridge);
      await _openReader(tester, controller, 'content://provider/Book.txt');
      await tester.tap(find.bySemanticsLabel('Reading mode: Vertical'));
      await tester.pumpAndSettle();
      expect(find.byType(ReaderModeSelector), findsOneWidget);
      expect(find.text('Reading mode'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Reading mode: Horizontal'));
      await tester.pumpAndSettle();
      expect(controller.readingMode, LocusReadingMode.horizontal);
      expect(find.bySemanticsLabel('Reading mode: Horizontal'), findsOneWidget);
      expect(find.byType(ReaderModeSelector), findsNothing);

      await _openSettingsSheet(tester);
      expect(find.byType(ReaderModeSelector), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(ReaderModeSelector),
          matching: find.bySemanticsLabel('Reading mode: Horizontal'),
        ),
        findsOneWidget,
      );
    });

    testWidgets(
      'bottom progress hides with toolbar and no transient load bar',
      (WidgetTester tester) async {
        final bridge = _GatedPageBridge();
        final controller = await _pumpApp(tester, bridge);
        await controller.setReadingMode(LocusReadingMode.horizontal);
        await _openReader(tester, controller, 'content://provider/Book.cbz');
        expect(find.byType(ReaderFramedProgress), findsOneWidget);
        expect(find.bySemanticsLabel('Reading progress bar'), findsOneWidget);
        final rect = tester.getRect(find.byType(ReaderFramedProgress));
        expect(rect.top, greaterThan(500));
        expect(find.bySemanticsLabel('Table of contents'), findsOneWidget);

        final size = tester.view.physicalSize / tester.view.devicePixelRatio;
        await tester.tapAt(Offset(size.width / 2, size.height / 2));
        await tester.pumpAndSettle();
        expect(find.bySemanticsLabel('Show reader controls'), findsOneWidget);
        expect(find.bySemanticsLabel('Reading progress bar'), findsNothing);
        expect(find.byType(ReaderFramedProgress), findsNothing);

        await tester.tapAt(Offset(size.width - 8, size.height / 2));
        await tester.pump();
        expect(find.byType(ReaderFramedProgress), findsNothing);
        bridge.gate.complete(
          const PageResult(
            kind: 'image',
            data: FakeLocusBridge.tinyPngBase64,
            locator: 'page:1',
            progress: 0.5,
            width: 8,
            height: 8,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.bySemanticsLabel('Page 2 image'), findsOneWidget);
        expect(find.bySemanticsLabel('Reading progress bar'), findsNothing);
        expect(find.byType(ReaderFramedProgress), findsNothing);
      },
    );

    testWidgets('Horizontal image mode matches the reading theme page token', (
      WidgetTester tester,
    ) async {
      final bridge = FakeLocusBridge();
      final controller = await _pumpApp(tester, bridge);
      await controller.setReadingMode(LocusReadingMode.horizontal);
      await _openReader(tester, controller, 'content://provider/Book.cbz');
      Scaffold readerScaffold() => tester.widget<Scaffold>(
        find.descendant(
          of: find.byType(ReaderScreen),
          matching: find.byType(Scaffold),
        ),
      );
      for (final theme in ReadingTheme.values) {
        await controller.setReadingTheme(theme);
        await tester.pumpAndSettle();
        expect(
          readerScaffold().backgroundColor,
          resolveLocusTokens(theme, LocusAccent.ice).page,
        );
      }
      await controller.setReadingMode(LocusReadingMode.vertical);
      await tester.pumpAndSettle();
      final sepiaPage = resolveLocusTokens(ReadingTheme.sepia, LocusAccent.ice);
      expect(readerScaffold().backgroundColor, sepiaPage.page);
    });
  });

  group('v1.4.3 continuous image loading', () {
    testWidgets('fast scroll serializes requests and settles without flicker', (
      WidgetTester tester,
    ) async {
      final bridge = _SlowBridge(pageCount: 30);
      final controller = await _pumpApp(tester, bridge);
      await _openReader(tester, controller, 'content://provider/Book.cbz');
      await tester.pumpAndSettle();
      expect(bridge.maxInFlight, lessThanOrEqualTo(1));
      await tester.fling(find.byType(ListView), const Offset(0, -3000), 4000);
      await tester.pumpAndSettle();
      expect(bridge.maxInFlight, lessThanOrEqualTo(1));
      expect(bridge.inFlight, 0);
      expect(bridge.requested.length, lessThan(20));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(Image), findsWidgets);
    });
  });

  group('v1.4.3 dynamic type', () {
    testWidgets('Reader settings and mode sheet do not overflow at 3x type', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      tester.binding.platformDispatcher.textScaleFactorTestValue = 3.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.binding.platformDispatcher.textScaleFactorTestValue = 1.0;
      });
      final bridge = FakeLocusBridge();
      final controller = await _pumpApp(tester, bridge);
      await _openReader(tester, controller, 'content://provider/Book.txt');
      expect(tester.takeException(), isNull);
      await tester.tap(find.bySemanticsLabel('Reading mode: Vertical'));
      await tester.pumpAndSettle();
      expect(find.byType(ReaderModeSelector), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.bySemanticsLabel('Reading mode: Vertical').last);
      await tester.pumpAndSettle();
      await _openSettingsSheet(tester);
      await _ensureVisible(tester, find.textContaining('Text side padding:'));
      expect(tester.takeException(), isNull);
    });
  });
}
