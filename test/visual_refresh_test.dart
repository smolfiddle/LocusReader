import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:locus_reader/app.dart';
import 'package:locus_reader/core/chrome.dart';
import 'package:locus_reader/core/theme.dart';
import 'package:locus_reader/features/settings/settings_controls.dart';
import 'package:locus_reader/features/settings/settings_screen.dart';

import 'fake_locus_bridge.dart';

const String _bookUri =
    'content://com.android.externalstorage.documents/document/primary%3AQuiet%20Book.epub';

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

/// Activates the real TalkBack SemanticsAction.tap for the first actionable
/// node whose label matches [pattern], independent of scroll position.
Future<void> _tapSemantics(WidgetTester tester, RegExp pattern) async {
  final handle = tester.ensureSemantics();
  try {
    await tester.pump();
    SemanticsOwner? foundOwner;
    SemanticsNode? foundNode;
    for (final owner in _activeSemanticsOwners()) {
      void visit(SemanticsNode node) {
        if (foundNode != null) return;
        final data = node.getSemanticsData();
        if (pattern.hasMatch(data.label) &&
            data.hasAction(SemanticsAction.tap)) {
          foundOwner = owner;
          foundNode = node;
          return;
        }
        for (final child in node.debugListChildrenInOrder(
          DebugSemanticsDumpOrder.traversalOrder,
        )) {
          visit(child);
        }
      }

      visit(owner.rootSemanticsNode!);
      if (foundNode != null) break;
    }
    expect(
      foundNode,
      isNotNull,
      reason:
          'No actionable TalkBack node matching $pattern '
          'in $_semanticsLabels()',
    );
    foundOwner!.performAction(foundNode!.id, SemanticsAction.tap);
    await tester.pumpAndSettle();
  } finally {
    handle.dispose();
  }
}

Future<void> _openSettings(WidgetTester tester) =>
    _tapSemantics(tester, RegExp(r'^Settings$'));

Future<void> _openReader(
  WidgetTester tester,
  LocusController controller,
) async {
  await tester.runAsync(() => controller.openUri(_bookUri));
  await tester.pumpAndSettle();
  expect(controller.surface, LocusSurface.reader);
}

void main() {
  testWidgets(
    'light launch default ignores system dark mode (AC-72, AC-125, AC-172)',
    (WidgetTester tester) async {
      final dispatcher = tester.binding.platformDispatcher;
      dispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(
        () => dispatcher.platformBrightnessTestValue = Brightness.light,
      );

      final controller = await _pumpApp(tester, FakeLocusBridge());
      expect(controller.readingTheme, ReadingTheme.light);
      expect(controller.accent, LocusAccent.ice);
      expect(controller.tokens.isDark, isFalse);
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).theme?.brightness,
        Brightness.light,
      );

      dispatcher.platformBrightnessTestValue = Brightness.light;
      await tester.pumpAndSettle();
      expect(controller.readingTheme, ReadingTheme.light);
      expect(controller.tokens.chrome, const Color(0xFFE6E9ED));
    },
  );

  testWidgets(
    'Settings theme control switches dark/light/sepia (AC-126, AC-128)',
    (WidgetTester tester) async {
      final controller = await _pumpApp(tester, FakeLocusBridge());
      await _openSettings(tester);

      await _tapSemantics(tester, RegExp(r'^Reading theme: Sepia$'));
      expect(controller.readingTheme, ReadingTheme.sepia);
      expect(controller.tokens.chrome, const Color(0xFFE8D9BE));
      expect(controller.tokens.page, const Color(0xFFF3E7D1));

      await _tapSemantics(tester, RegExp(r'^Reading theme: Light$'));
      expect(controller.readingTheme, ReadingTheme.light);
      expect(controller.tokens.chrome, const Color(0xFFE6E9ED));

      await _tapSemantics(tester, RegExp(r'^Reading theme: Dark$'));
      expect(controller.readingTheme, ReadingTheme.dark);
      expect(controller.tokens.page, const Color(0xFF161514));
    },
  );

  testWidgets('Reader toolbar theme control switches active theme (AC-127)', (
    WidgetTester tester,
  ) async {
    final controller = await _pumpApp(tester, FakeLocusBridge());
    await _openReader(tester, controller);

    await _tapSemantics(tester, RegExp(r'^Reading theme$'));
    await _tapSemantics(tester, RegExp(r'^Reading theme: Dark$'));
    expect(controller.readingTheme, ReadingTheme.dark);
    expect(controller.tokens.headerStart, const Color(0xFF0A246A));
    expect(controller.tokens.headerEnd, const Color(0xFF153A63));

    await _tapSemantics(tester, RegExp(r'^Reading theme$'));
    await _tapSemantics(tester, RegExp(r'^Reading theme: Light$'));
    expect(controller.readingTheme, ReadingTheme.light);
    expect(controller.tokens.headerEnd, const Color(0xFF1F5E9C));
  });

  testWidgets(
    'four enumerated accent swatches persist across themes (AC-160..164)',
    (WidgetTester tester) async {
      final bridge = FakeLocusBridge();
      final controller = await _pumpApp(tester, bridge);
      await _openSettings(tester);

      // AC-160/161/A11Y-03/12: human-readable swatch labels with mutually
      // exclusive checked state; D159 hexes live in tokens, not TalkBack speech.
      for (final entry in const <LocusAccent, String>{
        LocusAccent.ice: 'Accent: Ice',
        LocusAccent.slateBlue: 'Accent: Slate Blue',
        LocusAccent.mutedLavender: 'Accent: Muted Lavender',
        LocusAccent.warmBronze: 'Accent: Warm Bronze',
      }.entries) {
        final selected = entry.key == LocusAccent.ice;
        expect(
          _semanticsLabels(),
          contains('${entry.value} ${selected ? 'selected' : 'not selected'}'),
          reason: 'Missing TalkBack label for ${entry.key.name}',
        );
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is Semantics &&
                widget.properties.inMutuallyExclusiveGroup == true &&
                widget.properties.checked == selected &&
                widget.properties.label?.startsWith(entry.value) == true,
          ),
          findsOneWidget,
          reason: 'Missing checked radio semantics for ${entry.key.name}',
        );
      }
      expect(
        find.ancestor(
          of: find.byType(SettingsAccentSwatch),
          matching: find.byType(SettingsScreen),
        ),
        findsWidgets,
      );

      // AC-162: one global accent survives theme switches.
      await _tapSemantics(tester, RegExp(r'^Accent: Slate Blue '));
      expect(controller.accent, LocusAccent.slateBlue);
      expect(bridge.savedAccent, 'slateBlue');
      expect(bridge.calls, contains('setAccent:slateBlue'));
      expect(controller.tokens.accentOnSurface, const Color(0xFF1F4E75));

      for (final theme in ReadingTheme.values) {
        await controller.setReadingTheme(theme);
        await tester.pumpAndSettle();
        expect(controller.accent, LocusAccent.slateBlue);
        expect(
          controller.tokens.accentOnSurface,
          theme == ReadingTheme.dark
              ? const Color(0xFF8FC2E8)
              : const Color(0xFF1F4E75),
        );
      }

      final restored = LocusController(bridge: bridge);
      addTearDown(restored.dispose);
      await restored.initialize();
      expect(restored.accent, LocusAccent.slateBlue);
      expect(restored.readingTheme, ReadingTheme.sepia);
    },
  );

  testWidgets(
    'accent grid has no overflow at 360dp and 2x dynamic type (A11Y-11/D162/AC-77)',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      tester.binding.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.binding.platformDispatcher.textScaleFactorTestValue = 1.0;
      });

      final bridge = FakeLocusBridge();
      final controller = await _pumpApp(tester, bridge);
      await _openSettings(tester);
      expect(find.byType(SettingsAccentSwatch), findsNWidgets(4));

      await _tapSemantics(tester, RegExp(r'^Accent: Warm Bronze '));
      expect(controller.accent, LocusAccent.warmBronze);
      expect(bridge.savedAccent, 'warmBronze');
    },
  );

  testWidgets(
    'bokeh ornament is confined to the Picker empty state (AC-138, AC-139)',
    (WidgetTester tester) async {
      final controller = await _pumpApp(tester, FakeLocusBridge());
      expect(find.text('Nothing open yet'), findsOneWidget);

      await _openReader(tester, controller);
      expect(find.text('Nothing open yet'), findsNothing);
      expect(
        find.byWidgetPredicate(
          (Widget widget) =>
              widget is CustomPaint &&
              widget.painter.runtimeType.toString().contains('Bokeh'),
        ),
        findsNothing,
        reason: 'AC-139: no decorative bokeh painter behind reading text',
      );
    },
  );

  testWidgets(
    'Settings has grouped bevel panels and pinstriped headers (AC-152, AC-153)',
    (WidgetTester tester) async {
      await _pumpApp(tester, FakeLocusBridge());
      await _openSettings(tester);

      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(
        find.byType(BevelFrame).evaluate().length,
        greaterThanOrEqualTo(6),
      );
      expect(
        find.byType(PinstripeHeader).evaluate(),
        isNotEmpty,
        reason: 'Settings section headers must be pinstriped',
      );
      expect(
        find.descendant(
          of: find.byType(SingleChildScrollView),
          matching: find.byType(PinstripeHeader),
        ),
        findsNWidgets(6),
      );
    },
  );

  testWidgets(
    'Reader toolbar is pinstriped, auto-hides, and tap-center toggles (AC-145..147)',
    (WidgetTester tester) async {
      final controller = await _pumpApp(tester, FakeLocusBridge());
      await _openReader(tester, controller);

      expect(find.byType(PinstripeHeader), findsOneWidget);
      expect(_semanticsLabels(), contains('Reading theme'));

      // D116/AC-146: ~3 s idle hides the toolbar.
      await tester.pump(const Duration(milliseconds: 3200));
      await tester.pumpAndSettle();
      expect(
        tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity,
        0.0,
      );
      expect(_semanticsLabels(), isNot(contains('Reading theme')));

      // D116/AC-147: tap center brings it back.
      final size = tester.view.physicalSize / tester.view.devicePixelRatio;
      await tester.tapAt(Offset(size.width / 2, size.height / 2));
      await tester.pumpAndSettle();
      expect(
        tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity,
        1.0,
      );
      expect(_semanticsLabels(), contains('Reading theme'));
    },
  );

  test('no app-authored tap sounds or haptics in UI sources (AC-168)', () {
    const forbidden = <String>[
      'SystemSound',
      'HapticFeedback',
      'AudioPlayer',
      'AudioCache',
    ];
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((File file) => file.path.endsWith('.dart'))
        .toList(growable: false);
    expect(files, isNotEmpty);
    for (final file in files) {
      final source = file.readAsStringSync();
      for (final token in forbidden) {
        expect(
          source.contains(token),
          isFalse,
          reason: '$token found in ${file.path} (D122/AC-168)',
        );
      }
    }
  });

  testWidgets('bevel chrome taps emit no system click sound (AC-168)', (
    WidgetTester tester,
  ) async {
    final calls = <MethodCall>[];
    final messenger =
        TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
    const channel = SystemChannels.platform;
    messenger.setMockMethodCallHandler(channel, (MethodCall call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final controller = await _pumpApp(tester, FakeLocusBridge());
    await _openSettings(tester);
    calls.clear();

    // BevelButton uses GestureDetector (no Material InkWell/Feedback.forTap).
    await _tapSemantics(tester, RegExp(r'^Grant folder access$'));
    expect(controller.surface, LocusSurface.settings);
    expect(
      calls.where(
        (call) =>
            call.method == 'SystemSound.play' ||
            call.method.contains('HapticFeedback'),
      ),
      isEmpty,
      reason: 'D122/AC-168: bevel chrome tap must not play a click sound',
    );

    await _openReader(tester, controller);
    calls.clear();
    await _tapSemantics(tester, RegExp(r'^Close book$'));
    expect(controller.surface, LocusSurface.picker);
    expect(
      calls.where(
        (call) =>
            call.method == 'SystemSound.play' ||
            call.method.contains('HapticFeedback'),
      ),
      isEmpty,
      reason:
          'D122/AC-168: reader bevel button tap must not play a click sound',
    );
  });
}
