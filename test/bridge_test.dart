import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:locus_reader/app.dart';
import 'package:locus_reader/core/contracts.dart';
import 'package:locus_reader/core/logging.dart';
import 'package:locus_reader/features/first_run/first_run_banner.dart';
import 'package:locus_reader/features/picker_recent/picker_recent_screen.dart';
import 'package:locus_reader/features/reader/reader_screen.dart';
import 'package:locus_reader/features/settings/settings_screen.dart';

import 'fake_locus_bridge.dart';

const String kBookUri =
    'content://com.android.externalstorage.documents/document/primary%3AQuiet%20Book.epub';
const String kOtherUri =
    'content://com.android.providers.downloads.documents/document/42';

BookRecord _recent({
  required String sessionUuid,
  required String title,
  required String format,
  double progress = 0.42,
  String? id,
  String lastUri = kBookUri,
  String displayName = 'Quiet Book.epub',
}) => BookRecord(
  sessionUuid: sessionUuid,
  id: id,
  title: title,
  format: format,
  progress: progress,
  locator: 'page:1',
  lastUri: lastUri,
  authority: 'com.android.externalstorage.documents',
  displayName: displayName,
  lastOpened: 100,
);

Future<LocusController> _pumpApp(
  WidgetTester tester,
  FakeLocusBridge bridge,
) async {
  final controller = LocusController(bridge: bridge, log: LocusDiagnosticLog());
  await controller.initialize();
  await tester.pumpWidget(LocusApp(controller: controller));
  await tester.pumpAndSettle();
  addTearDown(controller.dispose);
  return controller;
}

/// Flutter 3.41 semantics finders need an active handle only during lookup;
/// disposing it before the test body ends satisfies end-of-test verification.
Future<void> _withSemantics(
  WidgetTester tester,
  Future<void> Function() body,
) async {
  final handle = tester.ensureSemantics();
  try {
    await body();
  } finally {
    handle.dispose();
  }
}

Future<void> _openSettings(WidgetTester tester) async {
  await _withSemantics(tester, () async {
    await tester.tap(find.bySemanticsLabel(RegExp('Settings')));
    await tester.pumpAndSettle();
  });
}

bool _hasTextOrSemanticsLabel(WidgetTester tester, RegExp pattern) {
  for (final widget in tester.allWidgets) {
    if (widget is Text && pattern.hasMatch(widget.data ?? '')) {
      return true;
    }
    if (widget is Semantics &&
        widget.properties.label != null &&
        pattern.hasMatch(widget.properties.label!)) {
      return true;
    }
  }
  return false;
}

/// D42/AC-75/AC-76: every actionable node in the real accessibility tree is
/// labeled, and every button widget meets the 48dp target.
Future<void> _expectAccessibleControls(WidgetTester tester) async {
  const double minTarget = 48.0;
  await _withSemantics(tester, () async {
    final root = RendererBinding
        .instance
        .rootPipelineOwner
        .semanticsOwner
        ?.rootSemanticsNode;
    void visit(SemanticsNode node) {
      final data = node.getSemanticsData();
      final flags = data.flagsCollection;
      if ((flags.isButton || flags.isToggled != Tristate.none) &&
          data.label.isEmpty) {
        fail(
          'Unlabeled TalkBack control at ${node.rect} '
          '(role=${data.role}, flags=${flags.toStrings()}, '
          'settings=${find.byType(SettingsScreen).evaluate().isNotEmpty}, '
          'reader=${find.byType(ReaderScreen).evaluate().isNotEmpty})',
        );
      }
      for (final child in node.debugListChildrenInOrder(
        DebugSemanticsDumpOrder.traversalOrder,
      )) {
        visit(child);
      }
    }

    if (root != null) visit(root);
  });
  for (final widget in tester.allWidgets) {
    if (widget is IconButton ||
        widget is FilledButton ||
        widget is OutlinedButton ||
        widget is TextButton) {
      final finder = find.byWidget(widget);
      if (finder.evaluate().isEmpty) continue;
      final size = tester.getSize(finder);
      expect(
        size.width,
        greaterThanOrEqualTo(minTarget),
        reason: '${widget.runtimeType} width ${size.width} < 48dp',
      );
      expect(
        size.height,
        greaterThanOrEqualTo(minTarget),
        reason: '${widget.runtimeType} height ${size.height} < 48dp',
      );
    }
  }
}

void main() {
  testWidgets(
    'empty state shows Pick a file and file-manager hint (AC-62, AC-112)',
    (WidgetTester tester) async {
      final bridge = FakeLocusBridge();
      await _pumpApp(tester, bridge);

      expect(find.text('Nothing open yet'), findsOneWidget);
      expect(find.text('Pick a file'), findsOneWidget);
      expect(find.textContaining('file manager'), findsOneWidget);
      expect(find.byType(FirstRunBanner), findsOneWidget);
      expect(
        _hasTextOrSemanticsLabel(
          tester,
          RegExp('import', caseSensitive: false),
        ),
        isFalse,
      );
    },
  );

  testWidgets(
    'first-run banner is dismissible and stays dismissed (AC-63, AC-64)',
    (WidgetTester tester) async {
      final bridge = FakeLocusBridge(bannerAlreadyDismissed: false);
      final controller = await _pumpApp(tester, bridge);

      expect(find.byType(FirstRunBanner), findsOneWidget);
      await _withSemantics(tester, () async {
        await tester.tap(
          find.bySemanticsLabel(RegExp('Dismiss first-run notice')),
        );
        await tester.pumpAndSettle();
      });

      expect(find.byType(FirstRunBanner), findsNothing);
      expect(controller.bannerDismissed, isTrue);
      expect(bridge.calls, contains('setBannerDismissed'));
    },
  );

  testWidgets('first successful open permanently dismisses banner (AC-64)', (
    WidgetTester tester,
  ) async {
    final bridge = FakeLocusBridge(
      bannerAlreadyDismissed: false,
      pickedUri: kBookUri,
    );
    final controller = await _pumpApp(tester, bridge);
    expect(find.byType(FirstRunBanner), findsOneWidget);

    await _withSemantics(tester, () async {
      await tester.tap(
        find.bySemanticsLabel(RegExp('Pick a file from your device')),
      );
      await tester.pumpAndSettle();
    });

    expect(controller.surface, LocusSurface.reader);
    expect(controller.bannerDismissed, isTrue);
    expect(bridge.calls, contains('setBannerDismissed'));

    await tester.runAsync(() => controller.closeReader());
    await tester.pumpAndSettle();
    expect(find.byType(FirstRunBanner), findsNothing);
  });

  testWidgets(
    'recent rows show title, format, progress and no file path (AC-65, AC-66, AC-113, AC-114)',
    (WidgetTester tester) async {
      final bridge = FakeLocusBridge(
        recents: <BookRecord>[
          _recent(sessionUuid: 'uuid-1', title: 'Quiet Book', format: 'epub'),
          _recent(
            sessionUuid: 'uuid-2',
            title: 'Unfinished Comic',
            format: 'cbz',
            progress: 0.0,
            id: null,
            lastUri: kOtherUri,
            displayName: 'unfinished.cbz',
          ),
        ],
      );
      await _pumpApp(tester, bridge);

      expect(find.text('Quiet Book'), findsOneWidget);
      expect(find.text('Unfinished Comic'), findsOneWidget);
      expect(find.textContaining('EPUB · 42% read'), findsOneWidget);
      expect(find.textContaining('CBZ · 0% read'), findsOneWidget);
      await _withSemantics(tester, () async {
        expect(
          find.bySemanticsLabel(RegExp('Re-pick file for Unfinished Comic')),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel(
            RegExp(r'Open Quiet Book, EPUB, 42 percent read'),
          ),
          findsOneWidget,
        );
      });

      // D30/AC-66: provider paths and display filenames never appear in metadata rows.
      expect(_hasTextOrSemanticsLabel(tester, RegExp(r'content://')), isFalse);
      expect(_hasTextOrSemanticsLabel(tester, RegExp(r'primary%3A')), isFalse);
      expect(
        _hasTextOrSemanticsLabel(tester, RegExp(r'Quiet Book\.epub')),
        isFalse,
      );
      expect(
        _hasTextOrSemanticsLabel(tester, RegExp(r'unfinished\.cbz')),
        isFalse,
      );
    },
  );

  testWidgets('app has exactly four surfaces (AC-70)', (
    WidgetTester tester,
  ) async {
    final bridge = FakeLocusBridge(pickedUri: kBookUri);
    final controller = await _pumpApp(tester, bridge);

    // D8/D41: three routed surfaces plus the one-time first-run banner.
    expect(LocusSurface.values, hasLength(3));
    expect(LocusSurface.values, <LocusSurface>[
      LocusSurface.picker,
      LocusSurface.reader,
      LocusSurface.settings,
    ]);
    expect(find.byType(Scaffold), findsOneWidget);
    expect(find.byType(PickerRecentScreen), findsOneWidget);

    await _openSettings(tester);
    expect(find.byType(Scaffold), findsOneWidget);
    expect(find.byType(SettingsScreen), findsOneWidget);

    await tester.runAsync(() => controller.openUri(kBookUri));
    await tester.pumpAndSettle();
    expect(find.byType(Scaffold), findsOneWidget);
    expect(find.byType(ReaderScreen), findsOneWidget);
  });

  testWidgets(
    'Settings has six areas and no import folder control (AC-73, AC-56)',
    (WidgetTester tester) async {
      final bridge = FakeLocusBridge();
      await _pumpApp(tester, bridge);
      await _openSettings(tester);

      expect(find.byType(SettingsScreen), findsOneWidget);
      for (final title in const <String>[
        'SD card access / folder grants',
        'Format handlers',
        'Reading theme',
        'Session cache cap',
        'About / privacy',
      ]) {
        expect(find.text(title), findsOneWidget, reason: title);
      }
      expect(find.text('Clear recent books'), findsNWidgets(2));
      // Each _SettingsSection ends with one Divider (D9/D70).
      expect(
        find.descendant(
          of: find.byType(SingleChildScrollView),
          matching: find.byType(Divider),
        ),
        findsNWidgets(6),
      );
      expect(find.text('Export metadata JSON'), findsOneWidget);
      expect(find.text('View local diagnostic log'), findsOneWidget);
      expect(find.text('Grant folder access'), findsOneWidget);
      expect(
        _hasTextOrSemanticsLabel(
          tester,
          RegExp('import', caseSensitive: false),
        ),
        isFalse,
        reason: 'D10/NG-1: Settings must not offer an import control',
      );
    },
  );

  testWidgets(
    'format toggle gates in-app handler and rejects disabled VIEW (AC-57, AC-98)',
    (WidgetTester tester) async {
      final bridge = FakeLocusBridge();
      final controller = await _pumpApp(tester, bridge);
      await _openSettings(tester);

      final epubSwitch = find.byWidgetPredicate(
        (widget) =>
            widget is SwitchListTile &&
            widget.title is Text &&
            (widget.title! as Text).data == 'EPUB',
      );
      expect(epubSwitch, findsOneWidget);
      await tester.tap(epubSwitch);
      await tester.pumpAndSettle();

      expect(bridge.enabledFormats(), isNot(contains('epub')));
      expect(
        controller.isFormatEnabled(const <String>[
          'epub',
          'application/epub+zip',
        ]),
        isFalse,
      );
      expect(
        bridge.calls.any((call) => call.startsWith('setEnabledFormats:')),
        isTrue,
      );

      // D51/D58: gating is enforced by the platform before a session is created.
      bridge.openError =
          'Unsupported or disabled format. Enable it in Settings.';
      await tester.runAsync(() => controller.openUri(kBookUri));
      await tester.pumpAndSettle();

      expect(controller.surface, isNot(LocusSurface.reader));
      expect(controller.openResult, isNull);
      expect(find.textContaining('Unsupported format'), findsOneWidget);
      expect(bridge.sessions, isEmpty);
      expect(bridge.logLines, isNotEmpty);
    },
  );

  testWidgets(
    'TalkBack labels and 48dp touch targets cover all surfaces (AC-75, AC-76)',
    (WidgetTester tester) async {
      final bridge = FakeLocusBridge(
        recents: <BookRecord>[
          _recent(sessionUuid: 'uuid-1', title: 'Quiet Book', format: 'epub'),
        ],
        pickedUri: kBookUri,
      );
      final controller = await _pumpApp(tester, bridge);
      await _expectAccessibleControls(tester);

      await _openSettings(tester);
      await _expectAccessibleControls(tester);

      await tester.runAsync(() => controller.openUri(kBookUri));
      await tester.pumpAndSettle();
      await _expectAccessibleControls(tester);
      expect(find.text('Bookmark saved'), findsNothing);
    },
  );

  testWidgets(
    'interactive controls remain labeled at 2x dynamic type (AC-77)',
    (WidgetTester tester) async {
      tester.binding.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(
        () => tester.binding.platformDispatcher.textScaleFactorTestValue = 1.0,
      );

      final bridge = FakeLocusBridge(
        recents: <BookRecord>[
          _recent(sessionUuid: 'uuid-1', title: 'Quiet Book', format: 'epub'),
        ],
      );
      await _pumpApp(tester, bridge);
      expect(find.text('Pick a file'), findsOneWidget);
      await _expectAccessibleControls(tester);

      await _openSettings(tester);
      expect(
        find.descendant(
          of: find.byType(SingleChildScrollView),
          matching: find.byType(Divider),
        ),
        findsNWidgets(6),
      );
      await _expectAccessibleControls(tester);
    },
  );

  testWidgets(
    'fake bridge covers open, page, progress, recents, export and settings',
    (WidgetTester tester) async {
      final bridge = FakeLocusBridge(
        recents: <BookRecord>[
          _recent(
            sessionUuid: 'uuid-1',
            title: 'Quiet Book',
            format: 'epub',
            progress: 0.0,
          ),
        ],
        pickedUri: kBookUri,
        treeGrantValue:
            'content://com.android.externalstorage.documents/tree/primary%3ABooks',
      );
      final controller = await _pumpApp(tester, bridge);

      await tester.runAsync(() => controller.openUri(kBookUri));
      await tester.pumpAndSettle();
      final open = controller.openResult!;
      expect(open.tier, SourceTier.direct);
      expect(open.format, 'epub');
      expect(bridge.calls, contains('getPage:${open.sessionId}:0'));
      expect(
        bridge.calls.any(
          (call) => call.startsWith('updateProgress:${open.sessionId}:'),
        ),
        isTrue,
      );

      expect(await bridge.toggleBookmark(open.sessionId, 'page:0'), isTrue);
      await bridge.addAnnotation(
        open.sessionId,
        'page:0',
        'a quote',
        note: 'note',
      );
      expect(await bridge.getAnnotations(open.sessionId), hasLength(1));
      expect(await bridge.getToc(open.sessionId), hasLength(2));

      final json = await controller.exportMetadata();
      expect(json, contains('Quiet Book'));
      expect(json, isNot(contains('content://')));
      expect(await controller.takeTreeGrant(), isNotNull);
      expect(controller.hasTreeGrant, isTrue);
      expect(await controller.loadLogs(), isA<List<String>>());

      await tester.runAsync(() => controller.repickSession('uuid-1'));
      await tester.pumpAndSettle();
      expect(
        bridge.calls.any((call) => call.startsWith('repick:uuid-1:')),
        isTrue,
      );

      await tester.runAsync(() => controller.reloadReader());
      await tester.pumpAndSettle();
      expect(controller.reloadEpoch, 1);

      await tester.runAsync(() => controller.closeReader());
      await tester.pumpAndSettle();
      await controller.clearRecents();
      await tester.pumpAndSettle();
      expect(controller.recents, isEmpty);
      expect(find.text('Nothing open yet'), findsOneWidget);
    },
  );
}
