import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:locus_reader/app.dart';
import 'package:locus_reader/core/contracts.dart';
import 'package:locus_reader/core/theme.dart';
import 'package:locus_reader/features/reader/reader_progress.dart';
import 'package:locus_reader/features/reader/reader_screen.dart';

import 'fake_locus_bridge.dart';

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

const String _cbzUri = 'content://provider/document/Book.cbz';
const String _txtUri = 'content://provider/document/Book.txt';

BookRecord _cbzRecent() => const BookRecord(
  sessionUuid: 'recent-cbz',
  id: 'hash-recent',
  title: 'Fixture Book',
  format: 'cbz',
  progress: 0.0,
  locator: 'page:0',
  lastUri: _cbzUri,
  authority: 'com.example.provider',
  displayName: 'Book.cbz',
  lastOpened: 1,
);

class _RetryCoverBridge extends FakeLocusBridge {
  int coverCalls = 0;

  @override
  Future<CoverResult?> coverFor(String uri, {String? format}) async {
    coverCalls++;
    return null;
  }
}

void main() {
  group('v1.4.2 reading modes', () {
    test('legacy reading mode values map to Horizontal and Vertical', () {
      expect(parseLocusReadingMode('tap'), LocusReadingMode.horizontal);
      expect(parseLocusReadingMode('horizontal'), LocusReadingMode.horizontal);
      expect(parseLocusReadingMode('scrollSwipe'), LocusReadingMode.vertical);
      expect(parseLocusReadingMode('vertical'), LocusReadingMode.vertical);
      expect(parseLocusReadingMode('unknown'), isNull);
      expect(parseLocusReadingMode(null), isNull);
    });

    testWidgets(
      'first launch defaults to Vertical and persists canonical names',
      (WidgetTester tester) async {
        final bridge = FakeLocusBridge();
        final controller = await _pumpApp(tester, bridge);
        expect(controller.readingMode, LocusReadingMode.vertical);
        await controller.setReadingMode(LocusReadingMode.horizontal);
        expect(bridge.savedReadingMode, 'horizontal');
        final restored = LocusController(bridge: bridge);
        await restored.initialize();
        addTearDown(restored.dispose);
        expect(restored.readingMode, LocusReadingMode.horizontal);
      },
    );

    testWidgets('legacy stored preference restores into renamed mode', (
      WidgetTester tester,
    ) async {
      final bridge = FakeLocusBridge(readingMode: 'tap');
      final controller = await _pumpApp(tester, bridge);
      expect(controller.readingMode, LocusReadingMode.horizontal);
    });

    testWidgets(
      'Vertical mode disables edge taps but keeps center tap and swipe',
      (WidgetTester tester) async {
        final bridge = FakeLocusBridge();
        final controller = await _pumpApp(tester, bridge);
        await _openReader(tester, controller, _cbzUri);
        final size = tester.view.physicalSize / tester.view.devicePixelRatio;
        final progressBefore = bridge.calls
            .where((c) => c.startsWith('${LocusMethods.updateProgress}:'))
            .length;
        await tester.tapAt(Offset(size.width - 8, size.height / 2));
        await tester.pumpAndSettle();
        final progressAfter = bridge.calls
            .where((c) => c.startsWith('${LocusMethods.updateProgress}:'))
            .toList();
        expect(progressAfter.length, progressBefore);
        expect(progressAfter.any((c) => c.contains(':0.5:')), isFalse);

        // Center tap still toggles the toolbar.
        await tester.tapAt(Offset(size.width / 2, size.height / 2));
        await tester.pumpAndSettle();
        expect(find.bySemanticsLabel('Show reader controls'), findsOneWidget);
        await tester.tapAt(Offset(size.width / 2, size.height / 2));
        await tester.pump();
        expect(find.bySemanticsLabel('Close book'), findsOneWidget);

        // Horizontal swipe still moves to the next page in Vertical mode.
        await tester.drag(find.byType(ListView), const Offset(-180, 0));
        await tester.pumpAndSettle();
        expect(
          bridge.calls.any(
            (c) =>
                c.startsWith('${LocusMethods.updateProgress}:') &&
                c.contains(':0.5:'),
          ),
          isTrue,
        );
      },
    );

    testWidgets('Horizontal mode ignores vertical drags after touch slop', (
      WidgetTester tester,
    ) async {
      final bridge = FakeLocusBridge();
      final controller = await _pumpApp(tester, bridge);
      await controller.setReadingMode(LocusReadingMode.horizontal);
      await _openReader(tester, controller, _txtUri);
      expect(find.text('Page 1 of 3'), findsOneWidget);
      await tester.drag(find.byType(ReaderScreen), const Offset(0, 140));
      await tester.pumpAndSettle();
      expect(find.text('Page 1 of 3'), findsOneWidget);
      expect(find.bySemanticsLabel('Close book'), findsOneWidget);

      final size = tester.view.physicalSize / tester.view.devicePixelRatio;
      await tester.tapAt(Offset(size.width - 8, size.height / 2));
      await tester.pumpAndSettle();
      expect(find.text('Page 2 of 3'), findsOneWidget);
    });

    testWidgets('paged turns swap instantly with no slide transition', (
      WidgetTester tester,
    ) async {
      final bridge = FakeLocusBridge();
      final controller = await _pumpApp(tester, bridge);
      await controller.setReadingMode(LocusReadingMode.horizontal);
      await _openReader(tester, controller, _cbzUri);
      final pagedSize = tester.view.physicalSize / tester.view.devicePixelRatio;
      await tester.tapAt(Offset(pagedSize.width - 8, pagedSize.height / 2));
      await tester.pump();
      expect(find.bySemanticsLabel('Page 2 image'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(ReaderScreen),
          matching: find.byType(SlideTransition),
        ),
        findsNothing,
      );
    });

    testWidgets('Vertical continuous horizontal swipe jumps instantly', (
      WidgetTester tester,
    ) async {
      final bridge = FakeLocusBridge();
      final controller = await _pumpApp(tester, bridge);
      await _openReader(tester, controller, _cbzUri);
      await tester.drag(find.byType(ListView), const Offset(-180, 0));
      await tester.pump();
      final scrollable = tester.state<ScrollableState>(
        find
            .descendant(
              of: find.byType(ReaderScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(scrollable.position.pixels, greaterThan(0));
    });
  });

  group('v1.4.3 bottom progress and restored toolbar', () {
    testWidgets(
      'bottom progress scrubber spans width and toolbar actions are restored',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        final bridge = FakeLocusBridge();
        final controller = await _pumpApp(tester, bridge);
        await _openReader(tester, controller, _cbzUri);
        final progress = find.byType(ReaderFramedProgress);
        expect(progress, findsOneWidget);
        final rect = tester.getRect(progress);
        expect(rect.width, greaterThan(290));
        expect(rect.top, greaterThan(650));
        expect(find.bySemanticsLabel('Table of contents'), findsOneWidget);
        expect(find.bySemanticsLabel('Add bookmark'), findsOneWidget);
        expect(find.bySemanticsLabel('Highlight and note'), findsOneWidget);

        await tester.tap(find.bySemanticsLabel('Reader settings'));
        await tester.pumpAndSettle();
        expect(find.byType(ReaderFramedProgress), findsWidgets);
        await tester.tap(find.bySemanticsLabel('Close sheet'));
        await tester.pumpAndSettle();

        final track = find.byType(ReaderFramedProgress);
        final box = tester.getRect(track);
        await tester.dragFrom(
          Offset(box.left + box.width * 0.15, box.center.dy),
          Offset(box.width * 0.55, 0),
        );
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pumpAndSettle();
        expect(
          bridge.calls.any(
            (c) => c.startsWith('${LocusMethods.getPage}:') && c.endsWith(':2'),
          ),
          isTrue,
        );
      },
    );
  });

  group('v1.4.2 recents and covers', () {
    testWidgets(
      'inaccessible recent row shows visible Re-pick and skips cover',
      (WidgetTester tester) async {
        final bridge = _RetryCoverBridge()
          ..recentBooks.add(
            const BookRecord(
              sessionUuid: 'gone-cbz',
              id: 'hash-gone',
              title: 'Gone Comic',
              format: 'cbz',
              progress: 0.25,
              locator: '1',
              lastUri: 'file:///storage/emulated/0/Comics/Gone.cbz',
              authority: 'local',
              displayName: 'Gone.cbz',
              lastOpened: 5,
              accessible: false,
            ),
          );
        await _pumpApp(tester, bridge);
        expect(find.text('Re-pick file'), findsOneWidget);
        expect(
          find.bySemanticsLabel('Re-pick file for Gone Comic'),
          findsOneWidget,
        );
        expect(bridge.coverCalls, 0);
      },
    );

    testWidgets('cover decode retries transient failures up to two attempts', (
      WidgetTester tester,
    ) async {
      final bridge = _RetryCoverBridge()
        ..recentBooks.add(
          const BookRecord(
            sessionUuid: 'cbz-1',
            id: 'hash-1',
            title: 'Comic',
            format: 'cbz',
            progress: 0.0,
            locator: '0',
            lastUri: 'file:///storage/emulated/0/Comics/Comic.cbz',
            authority: 'local',
            displayName: 'Comic.cbz',
            lastOpened: 5,
          ),
        );
      await _pumpApp(tester, bridge);
      await tester.pumpAndSettle();
      expect(bridge.coverCalls, 2);
    });

    testWidgets('text formats never request a cover decode', (
      WidgetTester tester,
    ) async {
      final bridge = _RetryCoverBridge()
        ..recentBooks.add(
          const BookRecord(
            sessionUuid: 'txt-1',
            id: 'hash-txt',
            title: 'Notes',
            format: 'txt',
            progress: 0.0,
            locator: '0',
            lastUri: 'file:///storage/emulated/0/Notes.txt',
            authority: 'local',
            displayName: 'Notes.txt',
            lastOpened: 5,
          ),
        );
      await _pumpApp(tester, bridge);
      await tester.pumpAndSettle();
      expect(bridge.coverCalls, 0);
    });
  });

  group('v1.4.2 reading position persistence', () {
    testWidgets(
      'close flushes progress before platform close and recents load',
      (WidgetTester tester) async {
        final bridge = FakeLocusBridge(recents: <BookRecord>[_cbzRecent()]);
        final controller = await _pumpApp(tester, bridge);
        await controller.setReadingMode(LocusReadingMode.horizontal);
        await _openReader(tester, controller, _cbzUri);
        final pagedSize =
            tester.view.physicalSize / tester.view.devicePixelRatio;
        await tester.tapAt(Offset(pagedSize.width - 8, pagedSize.height / 2));
        await tester.pumpAndSettle();
        final session = controller.openResult!.sessionId;
        await tester.tap(find.bySemanticsLabel('Close book'));
        await tester.pumpAndSettle();
        final flush = bridge.calls.lastIndexWhere(
          (c) => c.startsWith('${LocusMethods.updateProgress}:$session:0.5:'),
        );
        final close = bridge.calls.indexOf('${LocusMethods.close}:$session');
        final recents = bridge.calls.lastIndexOf(LocusMethods.recents);
        expect(flush, greaterThanOrEqualTo(0));
        expect(close, greaterThan(flush));
        expect(recents, greaterThan(close));
      },
    );

    testWidgets('paged format restores saved page on reopen', (
      WidgetTester tester,
    ) async {
      final bridge = FakeLocusBridge(recents: <BookRecord>[_cbzRecent()]);
      final controller = await _pumpApp(tester, bridge);
      await controller.setReadingMode(LocusReadingMode.horizontal);
      await _openReader(tester, controller, _cbzUri);
      final pagedSize = tester.view.physicalSize / tester.view.devicePixelRatio;
      await tester.tapAt(Offset(pagedSize.width - 8, pagedSize.height / 2));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Close book'));
      await tester.pumpAndSettle();
      await _openReader(tester, controller, _cbzUri);
      expect(find.bySemanticsLabel('Page 2 image'), findsOneWidget);
    });

    testWidgets('vertical continuous scroll stores and restores @fraction', (
      WidgetTester tester,
    ) async {
      final bridge = FakeLocusBridge(recents: <BookRecord>[_cbzRecent()]);
      final controller = await _pumpApp(tester, bridge);
      await _openReader(tester, controller, _cbzUri);
      await tester.drag(find.byType(ListView), const Offset(0, -120));
      await tester.pumpAndSettle();
      expect(
        bridge.calls.any(
          (c) =>
              c.startsWith('${LocusMethods.updateProgress}:') &&
              c.contains('@'),
        ),
        isTrue,
      );
      await tester.tap(find.bySemanticsLabel('Close book'));
      await tester.pumpAndSettle();
      await _openReader(tester, controller, _cbzUri);
      final scrollable = tester.state<ScrollableState>(
        find
            .descendant(
              of: find.byType(ReaderScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(scrollable.position.pixels, greaterThan(0));
    });
  });
}
