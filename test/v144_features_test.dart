import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:locus_reader/app.dart';
import 'package:locus_reader/core/chrome.dart';
import 'package:locus_reader/core/contracts.dart';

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

void main() {
  group('v1.4.4 logo asset', () {
    test('bundled logo is a transparent PNG', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final data = await rootBundle.load('assets/logo.png');
      expect(data.lengthInBytes, greaterThan(1000));
      final bytes = data.buffer.asUint8List();
      expect(bytes[0], 0x89);
      expect(bytes[1], 0x50);
      expect(bytes[2], 0x4E);
      expect(bytes[3], 0x47);
      expect(bytes[25], 6); // PNG color type 6 = RGBA.
    });

    test('android launcher icons exist at mdpi through xxxhdpi', () {
      const sizes = <String, int>{
        'mdpi': 48,
        'hdpi': 72,
        'xhdpi': 96,
        'xxhdpi': 144,
        'xxxhdpi': 192,
      };
      for (final entry in sizes.entries) {
        final file = File(
          'android/app/src/main/res/mipmap-${entry.key}/ic_launcher.png',
        );
        expect(file.existsSync(), isTrue, reason: file.path);
        final bytes = file.readAsBytesSync();
        expect(bytes.sublist(0, 8), <int>[137, 80, 78, 71, 13, 10, 26, 10]);
        final data = ByteData.sublistView(bytes);
        expect(data.getUint32(16, Endian.big), entry.value, reason: file.path);
        expect(data.getUint32(20, Endian.big), entry.value, reason: file.path);
        expect(bytes[25], 6, reason: file.path);
      }
    });
  });

  group('v1.4.4 clear recent books on home', () {
    testWidgets('home shows clear button when Recently read is enabled', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await _pumpApp(tester, FakeLocusBridge());
      expect(find.byType(BevelButton), findsWidgets);
      expect(find.bySemanticsLabel('Clear recent books'), findsOneWidget);
      expect(find.text('Nothing open yet'), findsOneWidget);
    });

    testWidgets('home hides clear button and list when disabled and empty', (
      WidgetTester tester,
    ) async {
      await _pumpApp(tester, FakeLocusBridge(recentsEnabled: false));
      expect(find.text('Recently read'), findsNothing);
      expect(find.text('Nothing open yet'), findsNothing);
      expect(find.bySemanticsLabel('Clear recent books'), findsNothing);
    });

    testWidgets('disabled Recently read hides list but keeps clear history', (
      WidgetTester tester,
    ) async {
      final bridge = FakeLocusBridge(
        recentsEnabled: false,
        recents: const <BookRecord>[
          BookRecord(
            sessionUuid: 'uuid-1',
            id: 'hash-1',
            title: 'Quiet Book',
            format: 'epub',
            progress: 0.2,
            locator: '0',
            lastUri: 'file:///storage/emulated/0/Quiet.epub',
            authority: 'local',
            displayName: 'Quiet.epub',
            lastOpened: 1,
          ),
        ],
      );
      final controller = await _pumpApp(tester, bridge);
      expect(find.text('Recently read'), findsNothing);
      expect(find.text('Quiet Book'), findsNothing);
      expect(find.bySemanticsLabel('Clear recent books'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Clear recent books'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Confirm clear recent books'));
      await tester.pumpAndSettle();
      expect(controller.recents, isEmpty);
      expect(find.bySemanticsLabel('Clear recent books'), findsNothing);
    });

    testWidgets('Settings toggle disables and re-enables Recently read', (
      WidgetTester tester,
    ) async {
      final bridge = FakeLocusBridge(
        recents: const <BookRecord>[
          BookRecord(
            sessionUuid: 'uuid-1',
            id: 'hash-1',
            title: 'Quiet Book',
            format: 'epub',
            progress: 0.2,
            locator: '0',
            lastUri: 'file:///storage/emulated/0/Quiet.epub',
            authority: 'local',
            displayName: 'Quiet.epub',
            lastOpened: 1,
          ),
        ],
      );
      final controller = await _pumpApp(tester, bridge);
      controller.openSettings();
      await tester.pumpAndSettle();
      final toggle = find.bySemanticsLabel('Show recently read');
      expect(toggle, findsOneWidget);
      await tester.scrollUntilVisible(
        toggle,
        220,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(controller.recentsEnabled, isFalse);
      expect(bridge.savedRecentsEnabled, isFalse);
      expect(bridge.calls, contains('${LocusMethods.setRecentsEnabled}:false'));
      // Settings keeps its Clear action even when the home list is off.
      expect(find.bySemanticsLabel('Clear recent books'), findsWidgets);
      controller.showPicker();
      await tester.pumpAndSettle();
      expect(find.text('Recently read'), findsNothing);
      expect(find.text('Quiet Book'), findsNothing);
      expect(find.bySemanticsLabel('Clear recent books'), findsOneWidget);
    });

    testWidgets('home clear button cancels and confirms with same bar', (
      WidgetTester tester,
    ) async {
      final bridge = FakeLocusBridge(
        recents: const <BookRecord>[
          BookRecord(
            sessionUuid: 'uuid-1',
            id: 'hash-1',
            title: 'Quiet Book',
            format: 'epub',
            progress: 0.2,
            locator: '0',
            lastUri: 'file:///storage/emulated/0/Quiet.epub',
            authority: 'local',
            displayName: 'Quiet.epub',
            lastOpened: 1,
          ),
        ],
      );
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final controller = await _pumpApp(tester, bridge);
      expect(find.text('Quiet Book'), findsOneWidget);
      final clear = find.bySemanticsLabel('Clear recent books');
      expect(clear, findsOneWidget);
      await tester.tap(clear);
      await tester.pumpAndSettle();
      expect(find.text('Clear recent books?'), findsOneWidget);
      expect(find.byType(LocusConfirmCancelBar), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Cancel clearing recent books'));
      await tester.pumpAndSettle();
      expect(controller.recents, hasLength(1));
      expect(find.text('Quiet Book'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Clear recent books'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Confirm clear recent books'));
      await tester.pumpAndSettle();
      expect(bridge.calls, contains(LocusMethods.clearRecents));
      expect(controller.recents, isEmpty);
      expect(find.text('Quiet Book'), findsNothing);
      expect(find.text('Nothing open yet'), findsOneWidget);
      expect(find.bySemanticsLabel('Clear recent books'), findsOneWidget);
    });
  });
}
