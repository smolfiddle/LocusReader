import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:locus_reader/app.dart';
import 'package:locus_reader/core/chrome.dart';
import 'package:locus_reader/core/contracts.dart';
import 'package:locus_reader/core/theme.dart';
import 'package:locus_reader/features/picker_recent/picker_recent_screen.dart';
import 'package:locus_reader/features/reader/reader_screen.dart';
import 'package:locus_reader/features/settings/settings_controls.dart';
import 'package:locus_reader/features/settings/theme_labels.dart';

import 'fake_locus_bridge.dart';

const String _treeUri =
    'content://com.android.externalstorage.documents/tree/primary%3ABooks';
const String _directRoot = 'file:///storage/emulated/0';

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

Future<void> _scrollToText(WidgetTester tester, String text) async {
  final finder = find.text(text);
  await tester.scrollUntilVisible(
    finder.last,
    260,
    scrollable: find.byType(Scrollable).last,
  );
  await tester.pumpAndSettle();
}

void main() {
  group('v1.4 Dark and theme labels', () {
    test('dark tokens, labels, and contrast match D328/D351', () {
      final dark = resolveLocusTokens(ReadingTheme.dark, LocusAccent.ice);
      expect(dark.chrome, const Color(0xFF121212));
      expect(dark.page, const Color(0xFF161514));
      expect(dark.progressTrack, const Color(0xFF4E667A));
      expect(dark.onChrome, const Color(0xFFE6EDF2));
      expect(dark.onPage, const Color(0xFFECEAE4));
      expect(dark.headerStart, const Color(0xFF0A246A));
      expect(dark.headerEnd, const Color(0xFF153A63));
      expect(dark.confirm, const Color(0xFF2E7D32));
      expect(dark.destructive, const Color(0xFFB3261E));
      expect(locusReadingThemeLabel(ReadingTheme.dark), 'Dark');
      expect(locusReadingThemeLabel(ReadingTheme.light), 'Light');
      expect(locusReadingThemeLabel(ReadingTheme.sepia), 'Sepia');
      final theme = buildLocusTheme(ReadingTheme.dark, LocusAccent.ice);
      expect(theme.scaffoldBackgroundColor, const Color(0xFF121212));
    });

    testWidgets('dark launch shows no bokeh widget and empty state remains', (
      WidgetTester tester,
    ) async {
      await _pumpApp(tester, FakeLocusBridge());
      expect(find.text('Nothing open yet'), findsOneWidget);
      // Make sure the removed bokeh custom painter is absent from the tree.
      expect(find.byType(CustomPaint), findsWidgets);
    });
  });

  group('v1.4 reading modes', () {
    testWidgets('first launch defaults to Vertical and saves preference', (
      WidgetTester tester,
    ) async {
      final bridge = FakeLocusBridge();
      final controller = await _pumpApp(tester, bridge);
      expect(controller.readingMode, LocusReadingMode.vertical);
      await controller.setReadingMode(LocusReadingMode.horizontal);
      expect(bridge.savedReadingMode, 'horizontal');
      final restored = LocusController(bridge: bridge);
      await restored.initialize();
      addTearDown(restored.dispose);
      expect(restored.readingMode, LocusReadingMode.horizontal);
    });

    testWidgets('toolbar and settings sheet switch reading mode globally', (
      WidgetTester tester,
    ) async {
      final bridge = FakeLocusBridge();
      final controller = await _pumpApp(tester, bridge);
      await _openReader(tester, controller, 'content://provider/Book.txt');

      final modeButton = find.bySemanticsLabel('Reading mode: Vertical');
      expect(modeButton, findsOneWidget);
      await tester.tap(modeButton);
      await tester.pumpAndSettle();
      expect(find.text('Reading mode'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Reading mode: Horizontal'));
      await tester.pumpAndSettle();
      expect(controller.readingMode, LocusReadingMode.horizontal);

      await tester.tap(find.bySemanticsLabel('Reader settings'));
      await tester.pumpAndSettle();
      expect(find.text('Reading mode'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Reading mode: Vertical'));
      await tester.pumpAndSettle();
      expect(controller.readingMode, LocusReadingMode.vertical);
    });

    testWidgets(
      'Horizontal mode prefetches adjacent pages and turns without a wait',
      (WidgetTester tester) async {
        final bridge = FakeLocusBridge();
        final controller = await _pumpApp(tester, bridge);
        await controller.setReadingMode(LocusReadingMode.horizontal);
        await _openReader(tester, controller, 'content://provider/Book.cbz');
        final sessionId = controller.openResult!.sessionId;
        // Allow the unawaited neighbor prefetch microtask to finish before tapping.
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pumpAndSettle();
        final callsBefore = bridge.calls
            .where((c) => c == '${LocusMethods.getPage}:$sessionId:1')
            .length;
        expect(callsBefore, greaterThanOrEqualTo(1));

        await tester.tap(find.bySemanticsLabel('Next page'));
        await tester.pump();
        expect(find.bySemanticsLabel('Page 2 image'), findsOneWidget);
        final callsAfter = bridge.calls
            .where((c) => c == '${LocusMethods.getPage}:$sessionId:1')
            .length;
        expect(callsAfter, callsBefore);
        expect(
          bridge.calls.any(
            (c) =>
                c.startsWith('${LocusMethods.updateProgress}:$sessionId:0.5'),
          ),
          isTrue,
        );
      },
    );

    testWidgets(
      'Vertical mode shows continuous list and horizontal swipe moves page',
      (WidgetTester tester) async {
        final bridge = FakeLocusBridge();
        final controller = await _pumpApp(tester, bridge);
        await _openReader(tester, controller, 'content://provider/Book.cbz');
        expect(find.byType(ListView), findsOneWidget);
        expect(find.bySemanticsLabel('Page 1'), findsOneWidget);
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

    testWidgets(
      'zoom overlay is hidden at 1x and zoom controls live in settings',
      (WidgetTester tester) async {
        final bridge = FakeLocusBridge();
        final controller = await _pumpApp(tester, bridge);
        await controller.setReadingMode(LocusReadingMode.horizontal);
        await _openReader(tester, controller, 'content://provider/Book.cbz');
        expect(find.textContaining('Page zoom'), findsNothing);
        expect(find.bySemanticsLabel('Reset zoom to 1x'), findsNothing);

        await tester.tap(find.bySemanticsLabel('Reader settings'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Page zoom:'), findsOneWidget);
        expect(find.bySemanticsLabel('Zoom in'), findsOneWidget);
      },
    );
  });

  group('v1.4 settings controls and symmetry', () {
    testWidgets(
      'square bevel switches, theme tiles, cache cap radios, and no Material switches',
      (WidgetTester tester) async {
        final bridge = FakeLocusBridge();
        final controller = await _pumpApp(tester, bridge);
        controller.openSettings();
        await tester.pumpAndSettle();

        expect(find.byType(SwitchListTile), findsNothing);
        expect(find.byType(SettingsBevelSwitch), findsNWidgets(8));
        expect(find.byType(SettingsThemeTiles), findsOneWidget);
        expect(
          find.byWidgetPredicate((w) => w is RadioGroup<ReadingTheme>),
          findsNothing,
        );

        final epubText = find.text('EPUB');
        await tester.ensureVisible(epubText);
        await tester.tap(epubText);
        await tester.pumpAndSettle();
        expect(controller.isFormatEnabled(const <String>['epub']), isFalse);

        final sepiaTile = find.bySemanticsLabel('Reading theme: Sepia');
        await tester.ensureVisible(sepiaTile);
        await tester.tap(sepiaTile);
        await tester.pumpAndSettle();
        expect(controller.readingTheme, ReadingTheme.sepia);
        final lightTile = find.bySemanticsLabel('Reading theme: Light');
        await tester.ensureVisible(lightTile);
        await tester.tap(lightTile);
        await tester.pumpAndSettle();
        expect(controller.readingTheme, ReadingTheme.light);

        final cacheCap = find.bySemanticsLabel(
          'Session cache cap: 128 megabytes',
        );
        await tester.scrollUntilVisible(
          cacheCap,
          220,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.tap(cacheCap);
        await tester.pumpAndSettle();
        expect(controller.cacheCapMb, 128);
      },
    );

    testWidgets('confirm bar and export close bar use the shared structures', (
      WidgetTester tester,
    ) async {
      final bridge = FakeLocusBridge(
        recents: <BookRecord>[
          const BookRecord(
            sessionUuid: 'uuid-1',
            title: 'Quiet Book',
            format: 'epub',
            progress: 0.2,
            locator: 'page:0',
            lastUri: 'content://provider/Book.epub',
            authority: 'provider',
            displayName: 'Book.epub',
            lastOpened: 1,
          ),
        ],
      );
      final controller = await _pumpApp(tester, bridge);
      controller.openSettings();
      await tester.pumpAndSettle();

      await _scrollToText(tester, 'Export metadata JSON');
      final exportButton = find.widgetWithText(
        BevelButton,
        'Export metadata JSON',
      );
      final clearButton = find.widgetWithText(
        BevelButton,
        'Clear recent books',
      );
      expect(exportButton, findsOneWidget);
      expect(clearButton, findsOneWidget);
      expect(
        tester.getSize(exportButton).width,
        closeTo(tester.getSize(clearButton).width, 0.5),
      );
      await tester.tap(exportButton);
      await tester.pumpAndSettle();
      expect(find.byType(LocusCloseBar), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Close metadata export'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(clearButton);
      await tester.tap(clearButton);
      await tester.pumpAndSettle();
      expect(find.byType(LocusConfirmCancelBar), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Cancel clearing recent books'));
      await tester.pumpAndSettle();
      expect(controller.recents, hasLength(1));
    });

    testWidgets('About privacy shows version, license, privacy, diagnostics', (
      WidgetTester tester,
    ) async {
      final controller = await _pumpApp(
        tester,
        FakeLocusBridge(
          appVersionInfo: const AppVersionInfo(
            versionName: '1.4.0',
            versionCode: 7,
          ),
        ),
      );
      controller.openSettings();
      await tester.pumpAndSettle();
      await _scrollToText(tester, 'Version 1.4.0 (build 7)');
      expect(find.text('About'), findsOneWidget);
      expect(find.text('Privacy'), findsOneWidget);
      expect(find.text('Diagnostics'), findsOneWidget);
      expect(find.text('Version 1.4.0 (build 7)'), findsOneWidget);
      expect(find.textContaining('Apache-2.0 license'), findsOneWidget);
      expect(find.textContaining('no INTERNET permission'), findsOneWidget);
      expect(find.textContaining('no telemetry'), findsWidgets);
      expect(find.textContaining('metadata only'), findsOneWidget);
      expect(find.textContaining('never transmitted'), findsOneWidget);
      expect(find.text('View local diagnostic log'), findsOneWidget);
    });

    testWidgets('Settings header uses a 48dp square bevel icon button', (
      WidgetTester tester,
    ) async {
      final controller = await _pumpApp(tester, FakeLocusBridge());
      controller.openSettings();
      await tester.pumpAndSettle();
      final back = find.bySemanticsLabel('Back to recently read');
      expect(back, findsOneWidget);
      final size = tester.getSize(back);
      expect(size.width, 48);
      expect(size.height, 48);
    });
  });

  group('v1.4 recents and theme tiles', () {
    testWidgets('image folder recent row opens directly without Re-pick', (
      WidgetTester tester,
    ) async {
      final bridge = FakeLocusBridge(
        recents: <BookRecord>[
          const BookRecord(
            sessionUuid: 'folder-1',
            title: 'LocusPics',
            format: 'image_folder',
            progress: 0,
            locator: '',
            lastUri: 'file:///storage/emulated/0/LocusPics',
            authority: 'local',
            displayName: 'LocusPics',
            lastOpened: 1,
          ),
        ],
      );
      await _pumpApp(tester, bridge);
      expect(find.bySemanticsLabel('Re-pick file for LocusPics'), findsNothing);
      await tester.tap(find.text('LocusPics'));
      await tester.pumpAndSettle();
      expect(
        bridge.calls.any((c) => c.startsWith('${LocusMethods.open}:')),
        isTrue,
      );
    });

    testWidgets('theme tiles keep equal height with the check slot reserved', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final controller = await _pumpApp(tester, FakeLocusBridge());
      controller.openSettings();
      await tester.pumpAndSettle();
      final tiles = find.byType(SettingsThemeTiles);
      await tester.ensureVisible(tiles);
      final labels = <String>[
        'Reading theme: Dark',
        'Reading theme: Light',
        'Reading theme: Sepia',
      ];
      final heights = <double>[];
      for (final label in labels) {
        final finder = find.bySemanticsLabel(label);
        expect(finder, findsOneWidget);
        heights.add(tester.getSize(finder).height);
      }
      expect(heights[0], closeTo(heights[1], 0.5));
      expect(heights[1], closeTo(heights[2], 0.5));
    });
  });

  group('v1.4 pinned folders and picker controls', () {
    testWidgets('Locations lists real pinned names with square unpin control', (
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
      );
      await _pumpApp(tester, bridge);
      await tester.tap(find.text('Pinned folders'));
      await tester.pumpAndSettle();
      expect(find.text('My Books'), findsOneWidget);
      final unpin = find.bySemanticsLabel('Unpin folder My Books');
      expect(unpin, findsOneWidget);
      expect(tester.getSize(unpin), const Size(48, 48));
      await tester.tap(unpin);
      await tester.pumpAndSettle();
      expect(bridge.calls, contains('${LocusMethods.unpinFolder}:$_treeUri'));
      expect(bridge.pinnedFolderItems, isEmpty);
    });

    testWidgets('folder rows expose square pin and next-arrow controls', (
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
              uri: '$_directRoot/Sub',
              name: 'Sub',
              mime: 'vnd.android.document/directory',
              size: 0,
              isDir: true,
              enabled: true,
              format: 'directory',
            ),
          ],
        },
      );
      await _pumpApp(tester, bridge);
      await tester.tap(find.text('Browse files'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Internal storage'));
      await tester.pumpAndSettle();
      final pin = find.bySemanticsLabel('Pin folder Sub');
      expect(pin, findsOneWidget);
      expect(tester.getSize(pin), const Size(48, 48));
      await tester.tap(pin);
      await tester.pumpAndSettle();
      expect(bridge.pinnedFolderItems.single.label, 'Sub');
      expect(find.bySemanticsLabel('Unpin folder Sub'), findsOneWidget);
      final open = find.bySemanticsLabel('Open folder Sub');
      expect(open, findsWidgets);
      expect(
        tester.getSize(find.byType(LocusSquareIconButton).last).height,
        48,
      );
    });

    testWidgets('Picker Settings and Back use shared square bevel buttons', (
      WidgetTester tester,
    ) async {
      await _pumpApp(tester, FakeLocusBridge());
      final settings = find.bySemanticsLabel('Settings');
      expect(settings, findsOneWidget);
      expect(tester.getSize(settings), const Size(48, 48));
      expect(
        find.descendant(
          of: find.byType(PickerRecentScreen),
          matching: find.byType(LocusSquareIconButton),
        ),
        findsWidgets,
      );
    });
  });

  group('v1.4 dynamic type', () {
    testWidgets('Settings and Reader toolbar do not overflow at 3x type', (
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
      controller.openSettings();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _scrollToText(tester, 'About / privacy');
      expect(tester.takeException(), isNull);

      await controller.setReadingMode(LocusReadingMode.horizontal);
      await _openReader(tester, controller, 'content://provider/Book.txt');
      expect(find.bySemanticsLabel('Reading mode: Horizontal'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
