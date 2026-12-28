import 'dart:async';
import 'dart:ui' show SemanticsAction, Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:locus_reader/app.dart';
import 'package:locus_reader/core/contracts.dart';
import 'package:locus_reader/core/errors.dart';
import 'package:locus_reader/core/logging.dart';
import 'package:locus_reader/core/chrome.dart';
import 'package:locus_reader/core/theme.dart';
import 'package:locus_reader/features/first_run/first_run_banner.dart';
import 'package:locus_reader/core/message_cards.dart';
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
  locator: 'page:${(progress * 2).round()}',
  lastUri: lastUri,
  authority: 'com.android.externalstorage.documents',
  displayName: displayName,
  lastOpened: 100,
);

Future<LocusController> _pumpApp(
  WidgetTester tester,
  FakeLocusBridge bridge, {
  LocusIntentListener? intentListener,
  bool attachIntents = false,
}) async {
  final controller = LocusController(
    bridge: bridge,
    log: LocusDiagnosticLog(),
    intentListener: intentListener,
  );
  await controller.initialize();
  if (attachIntents) await controller.attachIntents();
  await tester.pumpWidget(LocusApp(controller: controller));
  await tester.pumpAndSettle();
  addTearDown(controller.dispose);
  return controller;
}

/// D95: in-memory BinaryMessenger so tests can push real MethodChannel calls on
/// the single `locus/bridge` channel without a platform plugin.
class _IntentMessenger implements BinaryMessenger {
  final Map<String, MessageHandler?> _handlers = <String, MessageHandler?>{};
  final Map<String, Object?> initialReplies = <String, Object?>{};
  final List<String> channels = <String>[];

  @override
  Future<ByteData?>? send(String channel, ByteData? message) async {
    channels.add(channel);
    if (message == null) return null;
    final call = const StandardMethodCodec().decodeMethodCall(message);
    return const StandardMethodCodec().encodeSuccessEnvelope(
      initialReplies[call.method],
    );
  }

  @override
  void setMessageHandler(String channel, MessageHandler? handler) {
    _handlers[channel] = handler;
  }

  @override
  Future<void> handlePlatformMessage(
    String channel,
    ByteData? message,
    PlatformMessageResponseCallback? callback,
  ) async {
    if (callback == null) return;
    final reply = await send(channel, message);
    callback(reply);
  }

  Future<dynamic> push(String method, Object? arguments) async {
    final handler = _handlers[LocusMethods.channel];
    if (handler == null) return null;
    final response = await handler(
      const StandardMethodCodec().encodeMethodCall(
        MethodCall(method, arguments),
      ),
    );
    if (response == null) return null;
    return const StandardMethodCodec().decodeEnvelope(response);
  }
}

/// UX-17: holds pickFileAndOpen in flight so the Picker busy state is observable.
class _GatedPickBridge extends FakeLocusBridge {
  _GatedPickBridge({super.pickedUri, required this.gate});

  final Future<void> gate;

  @override
  Future<String?> pickFile() async {
    await gate;
    return super.pickFile();
  }
}

/// V-07: injects a Settings-surface bridge failure with a recovery action.
class _FailingBridge extends FakeLocusBridge {
  _FailingBridge({required this.failure});

  final String failure;

  @override
  Future<void> setCacheCap(int mb) async {
    throw LocusBridgeException(failure, code: 'settings_write');
  }
}

/// Flutter 3.41 semantics finders need an active handle only during lookup;
/// disposing it before the test body ends satisfies end-of-test verification.
Future<void> _withSemantics(
  WidgetTester tester,
  Future<void> Function() body,
) async {
  final handle = tester.ensureSemantics();
  try {
    // Ensure the semantics tree is built before inspecting or acting on it.
    await tester.pump();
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

/// Flutter 3.41 mounts views under child PipelineOwners; find the active
/// semantics tree the same way SemanticsFinder.roots does.
Iterable<SemanticsOwner> _activeSemanticsOwners() {
  final owners = <SemanticsOwner>[];
  void collect(PipelineOwner owner) {
    final semanticOwner = owner.semanticsOwner;
    if (semanticOwner?.rootSemanticsNode != null) {
      owners.add(semanticOwner!);
    }
    owner.visitChildren(collect);
  }

  collect(TestWidgetsFlutterBinding.instance.rootPipelineOwner);
  return owners;
}

Set<String> _semanticsLabels() {
  final labels = <String>{};
  for (final owner in _activeSemanticsOwners()) {
    void visit(SemanticsNode node) {
      final label = node.getSemanticsData().label;
      if (label.isNotEmpty) labels.add(label);
      for (final child in node.debugListChildrenInOrder(
        DebugSemanticsDumpOrder.traversalOrder,
      )) {
        visit(child);
      }
    }

    visit(owner.rootSemanticsNode!);
  }
  return labels;
}

/// D42/D50/AC-75: dispatch the actual SemanticsAction.tap TalkBack sends,
/// instead of relying on a hit-test tap that bypasses the semantics action.
Future<void> _performSemanticsTap(WidgetTester tester, String label) async {
  await _withSemantics(tester, () async {
    SemanticsOwner? foundOwner;
    SemanticsNode? match;
    for (final owner in _activeSemanticsOwners()) {
      void visit(SemanticsNode node) {
        if (match != null) return;
        final data = node.getSemanticsData();
        if (data.label == label && data.hasAction(SemanticsAction.tap)) {
          foundOwner = owner;
          match = node;
          return;
        }
        for (final child in node.debugListChildrenInOrder(
          DebugSemanticsDumpOrder.traversalOrder,
        )) {
          visit(child);
        }
      }

      visit(owner.rootSemanticsNode!);
      if (match != null) break;
    }
    expect(
      match,
      isNotNull,
      reason: 'No actionable TalkBack node labeled "$label"',
    );
    foundOwner!.performAction(match!.id, SemanticsAction.tap);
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

    final roots = _activeSemanticsOwners();
    expect(roots, isNotEmpty, reason: 'No active semantics tree');
    for (final owner in roots) {
      visit(owner.rootSemanticsNode!);
    }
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
    'empty state shows the single Browse files entry (AC-62, AC-635..637)',
    (WidgetTester tester) async {
      final bridge = FakeLocusBridge();
      await _pumpApp(tester, bridge);

      expect(find.text('Nothing open yet'), findsOneWidget);
      expect(find.text('Browse files'), findsOneWidget);
      expect(find.text('Browse folders'), findsNothing);
      expect(find.textContaining('added folder'), findsOneWidget);
      expect(find.textContaining('No copies are kept'), findsWidgets);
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
    'first-run banner points to the Browse files entry and dismiss X is session-only (AC-63, AC-64)',
    (WidgetTester tester) async {
      final bridge = FakeLocusBridge(bannerAlreadyDismissed: false);
      final controller = await _pumpApp(tester, bridge);

      expect(find.byType(FirstRunBanner), findsOneWidget);
      expect(controller.firstRunGuidance, contains('"Browse files"'));
      expect(controller.firstRunGuidance, isNot(contains('"Browse folders"')));
      expect(
        find.descendant(
          of: find.byType(FirstRunBanner),
          matching: find.text(controller.firstRunGuidance),
        ),
        findsOneWidget,
      );
      await _performSemanticsTap(tester, 'Dismiss first-run notice');

      expect(find.byType(FirstRunBanner), findsNothing);
      expect(controller.bannerDismissed, isTrue);
      expect(bridge.calls, isNot(contains('setBannerDismissed')));
    },
  );

  testWidgets(
    'session-only banner dismiss does not prevent permanent dismissal on first open (AC-64)',
    (WidgetTester tester) async {
      final bridge = FakeLocusBridge(
        bannerAlreadyDismissed: false,
        pickedUri: kBookUri,
      );
      final controller = await _pumpApp(tester, bridge);

      await _performSemanticsTap(tester, 'Dismiss first-run notice');
      expect(bridge.calls, isNot(contains('setBannerDismissed')));

      await controller.openUri(kBookUri);
      await tester.pumpAndSettle();
      expect(controller.surface, LocusSurface.reader);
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

    await controller.openUri(kBookUri);
    await tester.pumpAndSettle();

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

      expect(find.text('Quiet Book', skipOffstage: false), findsOneWidget);
      expect(
        find.text('Unfinished Comic', skipOffstage: false),
        findsOneWidget,
      );
      expect(
        find.textContaining('EPUB · 42% read', skipOffstage: false),
        findsOneWidget,
      );
      expect(
        find.textContaining('CBZ · 0% read', skipOffstage: false),
        findsOneWidget,
      );
      await _withSemantics(tester, () async {
        // UX-13: the incomplete row exposes its own row action plus a single
        // "Re-pick file" TextButton label, with no phantom button wrapper.
        expect(
          find.bySemanticsLabel(
            RegExp(r'Open Unfinished Comic, CBZ, 0 percent read'),
            skipOffstage: false,
          ),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel(
            'Re-pick file for Unfinished Comic',
            skipOffstage: false,
          ),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel(
            RegExp(r'Open Quiet Book, EPUB, 42 percent read'),
            skipOffstage: false,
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
      // Each of the six _SettingsSection groups has one PinstripeHeader (D9/D70/D119).
      expect(
        find.descendant(
          of: find.byType(SingleChildScrollView),
          matching: find.byType(PinstripeHeader),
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
      final messenger = _IntentMessenger();
      final listener = LocusIntentListener(
        channel: MethodChannel(
          LocusMethods.channel,
          const StandardMethodCodec(),
          messenger,
        ),
      );
      final controller = await _pumpApp(
        tester,
        bridge,
        intentListener: listener,
        attachIntents: true,
      );
      await _openSettings(tester);

      final epubToggle = find.text('EPUB');
      expect(epubToggle, findsOneWidget);
      await tester.tap(epubToggle);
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

      // D51/D58/D95: the platform pushes onIntentRejected on the single channel.
      await tester.runAsync(
        () => messenger.push(kIntentRejectedMethod, <String, dynamic>{
          LocusMethods.resError:
              'Unsupported or disabled format. Enable it in Settings.',
          LocusMethods.argUri: kBookUri,
        }),
      );
      await tester.pumpAndSettle();

      expect(controller.surface, isNot(LocusSurface.reader));
      expect(controller.openResult, isNull);
      expect(find.textContaining('Unsupported format'), findsOneWidget);
      expect(bridge.sessions, isEmpty);
      expect(controller.log.entries, isNotEmpty);
      expect(messenger.channels, isNot(contains('locus/intents')));
      expect(
        messenger.channels.every((c) => c == LocusMethods.channel),
        isTrue,
      );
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

  testWidgets('interactive controls remain labeled at 2x dynamic type (AC-77)', (
    WidgetTester tester,
  ) async {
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
    // UX-03 guidance at 2x makes Picker content scrollable; the control stays
    // present and is checked for labels and 48dp targets by _expectAccessibleControls.
    expect(find.text('Browse files', skipOffstage: false), findsOneWidget);
    await _expectAccessibleControls(tester);

    await _openSettings(tester);
    expect(
      find.descendant(
        of: find.byType(SingleChildScrollView),
        matching: find.byType(PinstripeHeader),
      ),
      findsNWidgets(6),
    );
    await _expectAccessibleControls(tester);
  });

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

      // D37/D79/D85: reload requires explicit confirmation.
      await tester.runAsync(() => controller.confirmReload());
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

  testWidgets(
    'single locus/bridge channel replays initialIntent and pushes openUri/onIntentError (D95)',
    (WidgetTester tester) async {
      final bridge = FakeLocusBridge();
      final messenger = _IntentMessenger()
        ..initialReplies[kInitialIntentMethod] = <String, dynamic>{
          LocusMethods.argUri: kBookUri,
        };
      final listener = LocusIntentListener(
        channel: MethodChannel(
          LocusMethods.channel,
          const StandardMethodCodec(),
          messenger,
        ),
      );
      final controller = await _pumpApp(
        tester,
        bridge,
        intentListener: listener,
        attachIntents: true,
      );
      await tester.pumpAndSettle();
      expect(controller.surface, LocusSurface.reader);
      expect(messenger.channels, contains(LocusMethods.channel));
      expect(messenger.channels, isNot(contains('locus/intents')));

      await tester.runAsync(() => controller.closeReader());
      await tester.pumpAndSettle();

      await tester.runAsync(
        () => messenger.push(kIntentErrorMethod, <String, dynamic>{
          LocusMethods.resError:
              'Source unavailable. Re-pick file to continue.',
        }),
      );
      await tester.pumpAndSettle();
      expect(controller.surface, isNot(LocusSurface.reader));
      expect(find.textContaining('Source unavailable'), findsOneWidget);

      await tester.runAsync(
        () => messenger.push(kOpenUriMethod, <String, dynamic>{
          LocusMethods.argUri: kBookUri,
        }),
      );
      await tester.pumpAndSettle();
      expect(controller.surface, LocusSurface.reader);
    },
  );

  testWidgets(
    'Settings cache cap initializes from platform and writes selection to bridge (D9/D35/AC-8/AC-10)',
    (WidgetTester tester) async {
      final bridge = FakeLocusBridge()..cacheCapMb = 512;
      final controller = await _pumpApp(tester, bridge);
      expect(controller.cacheCapMb, 512);
      expect(bridge.calls, contains('getCacheCap'));

      await _openSettings(tester);
      await tester.runAsync(() => controller.setCacheCapMb(128));
      await tester.pumpAndSettle();

      expect(controller.cacheCapMb, 128);
      expect(bridge.cacheCapMb, 128);
      expect(bridge.calls, contains('setCacheCap:128'));
      await _withSemantics(tester, () async {
        final selected = find.bySemanticsLabel(
          'Session cache cap: 128 megabytes',
        );
        expect(selected, findsOneWidget);
        expect(tester.widget<Semantics>(selected).properties.checked, isTrue);
      });
    },
  );

  testWidgets(
    'beyond-cap page abort keeps displayed page and progress untouched (D77/D84/D22/AC-25)',
    (WidgetTester tester) async {
      final bridge = FakeLocusBridge();
      final controller = await _pumpApp(tester, bridge);
      await controller.setReadingMode(LocusReadingMode.horizontal);
      await tester.runAsync(() => controller.openUri(kBookUri));
      await tester.pumpAndSettle();
      final open = controller.openResult!;
      expect(find.text('Page 1 of 3'), findsOneWidget);

      final size = tester.view.physicalSize / tester.view.devicePixelRatio;
      await tester.tapAt(Offset(size.width - 8, size.height / 2));
      await tester.pumpAndSettle();
      expect(find.text('Page 2 of 3'), findsOneWidget);
      final progressCalls = bridge.calls
          .where((call) => call.startsWith('updateProgress:'))
          .toList(growable: false);
      expect(progressCalls.last, contains(':0.5:page:1'));

      bridge.pageOverrides['${open.sessionId}:2'] = const PageResult(
        kind: 'text',
        data: '',
        locator: '2',
        progress: 0.0,
        notice: 'Page beyond cache cap. Raise the cache cap in Settings.',
      );
      await tester.tapAt(Offset(size.width - 8, size.height / 2));
      await tester.pumpAndSettle();

      expect(find.text('Page 2 of 3'), findsOneWidget);
      expect(find.textContaining('Storage limit reached'), findsOneWidget);
      expect(
        bridge.calls
            .where((call) => call.startsWith('updateProgress:'))
            .toList(),
        progressCalls,
      );
    },
  );

  testWidgets(
    'open restores stored locator and TOC jumps CFI/offset via pageForLocator (D20/D71/AC-33/AC-35)',
    (WidgetTester tester) async {
      final bridge = FakeLocusBridge();
      final controller = await _pumpApp(tester, bridge);
      bridge.recentBooks.add(
        const BookRecord(
          sessionUuid: 'uuid-epub',
          title: 'CFI Book',
          format: 'epub',
          progress: 0.0,
          locator: 'cfi:/6/2',
          lastUri: kBookUri,
          authority: 'com.android.externalstorage.documents',
          displayName: 'Quiet Book.epub',
          lastOpened: 100,
        ),
      );
      await tester.runAsync(() => controller.openUri(kBookUri));
      await tester.pumpAndSettle();
      final epubOpen = controller.openResult!;
      final epubSession = epubOpen.sessionId;
      expect(epubOpen.pageIndex, 2);
      expect(
        bridge.calls,
        isNot(contains('${LocusMethods.pageForLocator}:$epubSession:cfi:/6/2')),
      );
      expect(bridge.calls, contains('getPage:$epubSession:2'));
      expect(find.text('Page 3 of 3'), findsOneWidget);

      bridge.tocEntries
        ..clear()
        ..add(const TocEntry(title: 'Chapter CFI', locator: 'cfi:/6/1'));
      await _withSemantics(tester, () async {
        await tester.tap(find.bySemanticsLabel('Reader settings'));
        await tester.pumpAndSettle();
        await tester.tap(find.bySemanticsLabel('Table of contents'));
        await tester.pumpAndSettle();
        await tester.tap(find.bySemanticsLabel('Go to Chapter CFI'));
        await tester.pumpAndSettle();
      });
      expect(
        bridge.calls,
        contains('${LocusMethods.pageForLocator}:$epubSession:cfi:/6/1'),
      );
      expect(find.text('Page 2 of 3'), findsOneWidget);
      expect(
        bridge.calls.where(
          (call) => call.startsWith('updateProgress:$epubSession:'),
        ),
        isNotEmpty,
      );

      await tester.runAsync(() => controller.closeReader());
      await tester.pumpAndSettle();
      final txtUri = 'content://provider/document/notes.txt';
      bridge.recentBooks.add(
        BookRecord(
          sessionUuid: 'uuid-txt',
          title: 'Notes',
          format: 'txt',
          progress: 0.0,
          locator: '250',
          lastUri: txtUri,
          authority: 'com.android.externalstorage.documents',
          displayName: 'notes.txt',
          lastOpened: 100,
        ),
      );
      await tester.runAsync(() => controller.openUri(txtUri));
      await tester.pumpAndSettle();
      final txtSession = controller.openResult!.sessionId;
      expect(bridge.calls, contains('getPage:$txtSession:2'));
      expect(find.text('Page 3 of 3'), findsOneWidget);

      bridge.tocEntries
        ..clear()
        ..add(const TocEntry(title: 'Offset chapter', locator: '120'));
      await _withSemantics(tester, () async {
        await tester.tap(find.bySemanticsLabel('Reader settings'));
        await tester.pumpAndSettle();
        await tester.tap(find.bySemanticsLabel('Table of contents'));
        await tester.pumpAndSettle();
        await tester.tap(find.bySemanticsLabel('Go to Offset chapter'));
        await tester.pumpAndSettle();
      });
      expect(
        bridge.calls,
        contains('${LocusMethods.pageForLocator}:$txtSession:120'),
      );
      expect(find.text('Page 2 of 3'), findsOneWidget);
    },
  );

  testWidgets(
    'unmatched re-pick surfaces platform notice and confirm round-trip (D83/D90/AC-29/AC-123)',
    (WidgetTester tester) async {
      const ambiguousNotice =
          'Could not confidently match an incomplete book row. Started a fresh row; confirm the re-pick match to restore progress.';
      final bridge = FakeLocusBridge(pickedUri: kBookUri)
        ..repickResult = <String, dynamic>{
          'matched': false,
          LocusMethods.resSessionId: 'session-fresh',
          LocusMethods.resNotice: ambiguousNotice,
        }
        ..confirmRepickResult = <String, dynamic>{
          'matched': true,
          LocusMethods.resSessionId: 'session-confirmed',
          LocusMethods.resFormat: 'epub',
          LocusMethods.resTitle: 'Quiet Book',
          LocusMethods.resPageCount: 3,
          LocusMethods.resProgress: 0.0,
          LocusMethods.resLocator: 'page:0',
        };
      final controller = await _pumpApp(tester, bridge);
      await tester.runAsync(() => controller.repickSession('uuid-1'));
      await tester.pumpAndSettle();

      expect(controller.surface, LocusSurface.picker);
      expect(controller.openResult, isNull);
      expect(controller.hasPendingRepick, isTrue);
      expect(find.textContaining(ambiguousNotice), findsOneWidget);
      expect(
        find.textContaining('Tap "Confirm re-pick match"'),
        findsOneWidget,
      );
      expect(bridge.calls, contains('repick:uuid-1:$kBookUri:confirm=false'));

      await _withSemantics(tester, () async {
        await tester.tap(find.bySemanticsLabel('Confirm re-pick match'));
        await tester.pumpAndSettle();
      });
      expect(bridge.calls, contains('repick:uuid-1:$kBookUri:confirm=true'));
      expect(controller.hasPendingRepick, isFalse);
      expect(controller.surface, LocusSurface.reader);
      expect(controller.openResult?.sessionId, 'session-confirmed');
    },
  );

  testWidgets(
    'onExternalEdit push surfaces reload notice and action on active session (D37/D79/AC-42)',
    (WidgetTester tester) async {
      final bridge = FakeLocusBridge();
      final messenger = _IntentMessenger();
      final listener = LocusIntentListener(
        channel: MethodChannel(
          LocusMethods.channel,
          const StandardMethodCodec(),
          messenger,
        ),
      );
      final controller = await _pumpApp(
        tester,
        bridge,
        intentListener: listener,
        attachIntents: true,
      );
      await tester.runAsync(() => controller.openUri(kBookUri));
      await tester.pumpAndSettle();
      final sessionId = controller.openResult!.sessionId;

      await tester.runAsync(
        () => messenger.push(kExternalEditMethod, <String, dynamic>{
          LocusMethods.argSessionId: sessionId,
          LocusMethods.resNotice:
              'This book changed on your device. Reload to update your position.',
        }),
      );
      await tester.pumpAndSettle();

      expect(controller.notice, isNotNull);
      expect(controller.notice!.kind, NoticeKind.reload);
      expect(
        find.textContaining('This book changed on your device'),
        findsOneWidget,
      );
      await _withSemantics(tester, () async {
        await tester.tap(find.bySemanticsLabel('Reload'));
        await tester.pumpAndSettle();
      });
      // D37/D85/AC-42: reload requires explicit confirmation.
      expect(controller.reloadPending, isTrue);
      expect(find.text('Reload this book?'), findsOneWidget);
      await _withSemantics(tester, () async {
        await tester.tap(find.bySemanticsLabel('Reload now'));
        await tester.pumpAndSettle();
      });
      expect(controller.reloadEpoch, 1);
    },
  );

  testWidgets(
    'SemanticsAction.tap activates labeled Picker and Settings controls (D42/D50/AC-75)',
    (WidgetTester tester) async {
      final bridge = FakeLocusBridge(
        recents: <BookRecord>[
          _recent(sessionUuid: 'uuid-1', title: 'Quiet Book', format: 'epub'),
        ],
        pickedUri: kBookUri,
      );
      final controller = await _pumpApp(tester, bridge);

      await _performSemanticsTap(tester, 'Settings');
      expect(find.byType(SettingsScreen), findsOneWidget);

      await _performSemanticsTap(tester, 'EPUB format handler');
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

      await _performSemanticsTap(tester, 'Session cache cap: 128 megabytes');
      expect(controller.cacheCapMb, 128);
      expect(bridge.calls, contains('setCacheCap:128'));

      await _performSemanticsTap(tester, 'Reading theme: Sepia');
      expect(controller.readingTheme, ReadingTheme.sepia);

      await _performSemanticsTap(tester, 'Back to recently read');
      expect(find.byType(PickerRecentScreen), findsOneWidget);

      await _performSemanticsTap(tester, 'Dismiss first-run notice');
      expect(find.byType(FirstRunBanner), findsNothing);
      expect(bridge.calls, isNot(contains('setBannerDismissed')));
    },
  );

  testWidgets(
    'SemanticsAction.tap turns Reader pages and reveals hidden controls (A11Y-01/A11Y-02/D42/D50/AC-75)',
    (WidgetTester tester) async {
      final bridge = FakeLocusBridge(pickedUri: kBookUri);
      final controller = await _pumpApp(tester, bridge);
      await tester.runAsync(() => controller.openUri(kBookUri));
      await tester.pumpAndSettle();
      expect(controller.surface, LocusSurface.reader);
      expect(find.text('Page 1 of 3'), findsOneWidget);

      await _performSemanticsTap(tester, 'Next page');
      expect(find.text('Page 2 of 3'), findsOneWidget);
      await _performSemanticsTap(tester, 'Previous page');
      expect(find.text('Page 1 of 3'), findsOneWidget);

      // A11Y-02: auto-hidden toolbar still exposes an accessible reveal action.
      await tester.pump(const Duration(milliseconds: 3200));
      await tester.pumpAndSettle();
      expect(_semanticsLabels(), isNot(contains('Reading theme')));
      await _performSemanticsTap(tester, 'Show reader controls');
      expect(_semanticsLabels(), contains('Reading theme'));
    },
  );

  testWidgets(
    'error repick never falls back to an unrelated recent row (D83/D90/AC-91)',
    (WidgetTester tester) async {
      final bridge = FakeLocusBridge(
        recents: <BookRecord>[
          _recent(sessionUuid: 'uuid-1', title: 'Quiet Book', format: 'epub'),
        ],
        pickedUri: kBookUri,
      )..openError = 'Source unavailable. Re-pick file to continue.';
      final controller = await _pumpApp(tester, bridge);
      await controller.openUri(kBookUri);
      await tester.pumpAndSettle();

      expect(controller.error, isNotNull);
      expect(find.byType(LocusErrorCard), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(LocusErrorCard),
          matching: find.text('Re-pick file'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(LocusErrorCard),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Semantics &&
                widget.properties.button == true &&
                widget.properties.label == 'Re-pick file',
          ),
        ),
        findsOneWidget,
      );

      await controller.repickSession('uuid-1', uri: kBookUri);
      await tester.pump();
      expect(
        bridge.calls.any(
          (call) => call.startsWith('repick:') || call == LocusMethods.pickFile,
        ),
        isTrue,
      );
    },
  );

  testWidgets('Picker renders a progress indicator while busy (UX-17/DC-5)', (
    WidgetTester tester,
  ) async {
    final gate = Completer<void>();
    final bridge = _GatedPickBridge(pickedUri: kBookUri, gate: gate.future)
      ..openError = 'Source unavailable. Re-pick file to continue.';
    final controller = await _pumpApp(tester, bridge);

    final openFuture = controller.pickFileAndOpen();
    await tester.pump();

    expect(controller.busy, isTrue);
    unawaited(openFuture);
    expect(
      find.byWidgetPredicate((widget) => widget is ProgressIndicator),
      findsWidgets,
    );

    await tester.runAsync(() async {
      gate.complete();
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pumpAndSettle();
    expect(controller.busy, isFalse);
  });

  testWidgets(
    'Settings error card shares Picker styling and exposes recovery action (V-07/V-08/UX-13)',
    (WidgetTester tester) async {
      final bridge = _FailingBridge(
        failure: 'Source unavailable. Re-pick file to continue.',
      );
      final controller = await _pumpApp(tester, bridge);
      await _performSemanticsTap(tester, 'Settings');

      await tester.runAsync(() => controller.setCacheCapMb(512));
      await tester.pumpAndSettle();

      expect(controller.error, isNotNull);
      expect(controller.error!.buttonLabel, 'Re-pick file');
      expect(find.byType(LocusErrorCard), findsOneWidget);
      expect(find.text('Re-pick file'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Re-pick file', skipOffstage: false),
        findsOneWidget,
      );

      await controller.repickSession('uuid-1', uri: kBookUri);
      await tester.pump();
      expect(
        bridge.calls.any(
          (call) => call.startsWith('repick:') || call == LocusMethods.pickFile,
        ),
        isTrue,
      );
    },
  );
}
