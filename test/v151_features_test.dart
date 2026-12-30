import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:locus_reader/app.dart';
import 'package:locus_reader/core/contracts.dart';
import 'package:locus_reader/core/theme.dart';
import 'package:locus_reader/features/reader/reader_screen.dart';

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

FakeLocusBridge _folderBridge({
  BrowserViewMode viewMode = BrowserViewMode.list,
}) => FakeLocusBridge(
  storageAccess: const StorageAccessStatus(supported: true, granted: true),
  locations: const <BrowserLocation>[
    BrowserLocation(
      kind: 'direct',
      uri: _root,
      label: 'Internal storage',
      removable: false,
    ),
  ],
  browserPreferences: BrowserPreferences(viewMode: viewMode),
  childrenByUri: <String, List<BrowserEntry>>{
    _root: const <BrowserEntry>[
      BrowserEntry(
        uri: '$_root/Pictures',
        name: 'Pictures',
        mime: 'vnd.android.document/directory',
        size: 0,
        mtime: 500,
        isDir: true,
        enabled: true,
        format: 'directory',
      ),
      BrowserEntry(
        uri: '$_root/Note.txt',
        name: 'Note.txt',
        mime: 'text/plain',
        size: 128,
        mtime: 400,
        isDir: false,
        enabled: true,
        format: 'txt',
      ),
    ],
    '$_root/Pictures': const <BrowserEntry>[
      BrowserEntry(
        uri: '$_root/Pictures/01.jpg',
        name: '01.jpg',
        mime: 'image/jpeg',
        size: 128,
        mtime: 400,
        isDir: false,
        enabled: false,
        format: 'image',
      ),
    ],
  },
);

void main() {
  group('v1.5.1 UI fix round', () {
    testWidgets('reopening an image-folder recent passes its stored format', (
      WidgetTester tester,
    ) async {
      final bridge = FakeLocusBridge(
        recents: <BookRecord>[
          const BookRecord(
            sessionUuid: 'folder-uuid',
            lastUri: 'file:///sdcard/Pictures',
            authority: 'local',
            displayName: 'Pictures',
            format: 'image_folder',
            title: 'Pictures',
            progress: 0.5,
            locator: 'page:3',
            lastOpened: 1,
          ),
        ],
      );
      await _pumpApp(tester, bridge);
      await tester.tap(
        find.bySemanticsLabel(RegExp(r'^Open Pictures, IMAGE_FOLDER')),
      );
      await tester.pumpAndSettle();
      expect(bridge.lastOpenFormatHint, 'image_folder');
      expect(
        bridge.calls,
        contains('${LocusMethods.open}:formatHint:image_folder'),
      );
    });

    testWidgets('picker back from a nested folder goes to Recently read', (
      WidgetTester tester,
    ) async {
      final bridge = _folderBridge();
      await _pumpApp(tester, bridge);
      await tester.tap(find.bySemanticsLabel('Browse files and folders'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Open Internal storage'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Open folder Pictures').first);
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Breadcrumb Pictures'), findsOneWidget);
      expect(find.bySemanticsLabel('Back to Recently read'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Back to Recently read'));
      await tester.pumpAndSettle();
      expect(find.text('Open a book'), findsOneWidget);
      expect(find.bySemanticsLabel('Browse files and folders'), findsOneWidget);
    });

    testWidgets('status bar overlay polarity follows the reading theme', (
      WidgetTester tester,
    ) async {
      final controller = await _pumpApp(tester, FakeLocusBridge());
      SystemUiOverlayStyle overlay() => tester
          .widget<AnnotatedRegion<SystemUiOverlayStyle>>(
            find.byType(AnnotatedRegion<SystemUiOverlayStyle>).first,
          )
          .value;
      for (final theme in ReadingTheme.values) {
        await controller.setReadingTheme(theme);
        await tester.pumpAndSettle();
        expect(
          overlay().statusBarIconBrightness,
          theme == ReadingTheme.sepia ? Brightness.dark : Brightness.light,
        );
      }
    });

    testWidgets('Grid tiles share one height across directory and file rows', (
      WidgetTester tester,
    ) async {
      final bridge = _folderBridge(viewMode: BrowserViewMode.grid);
      await _pumpApp(tester, bridge);
      await tester.tap(find.bySemanticsLabel('Browse files and folders'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Open Internal storage'));
      await tester.pumpAndSettle();
      final wells = find.byWidgetPredicate(
        (w) => w.toStringShort().contains('InsetWell'),
      );
      final count = wells.evaluate().length;
      expect(count, greaterThanOrEqualTo(2));
      final heights = <int>{
        for (var i = 0; i < count; i++)
          tester.getRect(wells.at(i)).height.round(),
      };
      expect(heights.length, 1);
    });

    testWidgets('Reader toolbar holds 120dp under 3x text scale', (
      WidgetTester tester,
    ) async {
      final controller = LocusController(bridge: _folderBridge());
      await controller.initialize();
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(3)),
          child: LocusApp(controller: controller),
        ),
      );
      await tester.pumpAndSettle();
      addTearDown(controller.dispose);
      await controller.openUri('$_root/Note.txt');
      await tester.pumpAndSettle();
      expect(find.byType(ReaderScreen), findsOneWidget);
      await tester.tapAt(const Offset(400, 1200));
      await tester.pumpAndSettle();
      final toolbar = tester.getRect(
        find
            .descendant(
              of: find.byType(ReaderScreen),
              matching: find.byWidgetPredicate(
                (w) => w.toStringShort().contains('PinstripeHeader'),
              ),
            )
            .first,
      );
      expect(toolbar.height.round(), 120);
    });

    testWidgets('stationary center tap toggles toolbar above 1x zoom', (
      WidgetTester tester,
    ) async {
      final semanticsHandle = tester.ensureSemantics();
      final bridge = FakeLocusBridge();
      final controller = await _pumpApp(tester, bridge);
      await controller.setReadingMode(LocusReadingMode.horizontal);
      await tester.runAsync(
        () => controller.openUri('content://provider/Book.cbz'),
      );
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Reader settings'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Reader settings'));
      await tester.pumpAndSettle();
      final zoomIn = find.bySemanticsLabel('Zoom in');
      await tester.ensureVisible(zoomIn);
      await tester.pumpAndSettle();
      await tester.tap(zoomIn);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.bySemanticsLabel('Close sheet'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Close sheet'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(400, 300));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Close book'), findsOneWidget);
      semanticsHandle.dispose();
    });
  });
}
