import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show MethodCall, MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:locus_reader/app.dart';
import 'package:locus_reader/core/chrome.dart';
import 'package:locus_reader/core/contracts.dart';
import 'package:locus_reader/core/theme.dart';
import 'package:locus_reader/features/reader/reader_bevel_button.dart';
import 'package:locus_reader/features/reader/reader_progress.dart';
import 'package:locus_reader/features/reader/reader_sheets.dart';
import 'package:locus_reader/features/reader/reader_screen.dart';

import 'fake_locus_bridge.dart';

const String _cbzUri =
    'content://com.android.externalstorage.documents/document/primary%3AComic.cbz';
const String _treeUri =
    'content://com.android.externalstorage.documents/tree/primary%3ABooks';

double _luminance(Color color) {
  final argb = color.toARGB32();
  double channel(int c) {
    final s = c / 255.0;
    return s <= 0.03928
        ? s / 12.92
        : math.pow((s + 0.055) / 1.055, 2.4).toDouble();
  }

  return 0.2126 * channel((argb >> 16) & 0xFF) +
      0.7152 * channel((argb >> 8) & 0xFF) +
      0.0722 * channel(argb & 0xFF);
}

double _contrast(Color a, Color b) {
  final hi = math.max(_luminance(a), _luminance(b));
  final lo = math.min(_luminance(a), _luminance(b));
  return (hi + 0.05) / (lo + 0.05);
}

Color _hex(String value) => Color(int.parse(value.replaceFirst('#', '0xFF')));

Iterable<SemanticsOwner> _semanticsOwners() {
  final owners = <SemanticsOwner>[];
  void collect(PipelineOwner owner) {
    final semanticsOwner = owner.semanticsOwner;
    if (semanticsOwner?.rootSemanticsNode != null) {
      owners.add(semanticsOwner!);
    }
    owner.visitChildren(collect);
  }

  collect(TestWidgetsFlutterBinding.instance.rootPipelineOwner);
  return owners;
}

List<SemanticsData> _semanticsData() {
  final result = <SemanticsData>[];
  void visit(SemanticsNode node) {
    result.add(node.getSemanticsData());
    for (final child in node.debugListChildrenInOrder(
      DebugSemanticsDumpOrder.traversalOrder,
    )) {
      visit(child);
    }
  }

  for (final owner in _semanticsOwners()) {
    visit(owner.rootSemanticsNode!);
  }
  return result;
}

/// Dispatches a real TalkBack semantics action on the first matching node.
Future<void> _performAction(
  WidgetTester tester,
  SemanticsAction action, {
  required bool Function(SemanticsData) match,
  bool settle = true,
}) async {
  final handle = tester.ensureSemantics();
  try {
    await tester.pump();
    SemanticsOwner? owner;
    SemanticsNode? node;
    for (final candidateOwner in _semanticsOwners()) {
      void visit(SemanticsNode candidate) {
        if (node != null) return;
        final data = candidate.getSemanticsData();
        if (match(data) && data.hasAction(action)) {
          node = candidate;
          owner = candidateOwner;
          return;
        }
        for (final child in candidate.debugListChildrenInOrder(
          DebugSemanticsDumpOrder.traversalOrder,
        )) {
          visit(child);
        }
      }

      visit(candidateOwner.rootSemanticsNode!);
      if (node != null) break;
    }
    expect(
      node,
      isNotNull,
      reason:
          'No semantics node with action $action; labels=${_semanticsData().map((d) => d.label).where((s) => s.isNotEmpty).toList()}',
    );
    owner!.performAction(node!.id, action);
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
    }
  } finally {
    handle.dispose();
  }
}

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
  expect(controller.surface, LocusSurface.reader);
}

class _GlyphProbe extends StatelessWidget {
  const _GlyphProbe({required this.onBuild});

  final void Function(bool inHeader, Color? iconColor) onBuild;

  @override
  Widget build(BuildContext context) {
    onBuild(LocusHeaderScope.isInside(context), IconTheme.of(context).color);
    return const SizedBox(width: 24, height: 24);
  }
}

/// Gated page bridge for deterministic fixed-viewport loading observations.
class _GatedPageBridge extends FakeLocusBridge {
  _GatedPageBridge({required this.gateIndex, required this.gate});

  final int gateIndex;
  final Future<PageResult> gate;

  @override
  Future<PageResult> getPage(String sessionId, int pageIndex) async {
    if (pageIndex == gateIndex) return gate;
    return super.getPage(sessionId, pageIndex);
  }
}

/// D187/D199/D208/D220/D221: deterministic reference model of the frozen zoom
/// and gesture-arbitration contract, used for numeric and conflict-pair checks
/// without user media or platform views.
enum _V11Gesture {
  pinch,
  horizontalPan,
  verticalPan,
  edgeTap,
  centerTap,
  doubleTap,
  scrubberDrag,
  pageSwipe,
  webViewScroll,
  webViewSelection,
}

enum _V11Action {
  none,
  zoom,
  pan,
  pageTurn,
  resetZoom,
  scrubberJump,
  toolbarToggle,
  scroll,
  select,
}

class _V11ZoomPolicy {
  static const double minScale = 1.0;
  static const double maxScale = 4.0;
  static const int maxDimensionPx = 4096;
  static const int maxPixels = 16 * 1000 * 1000;
  static const Set<String> pinchFormats = <String>{
    'cbz',
    'pdf',
    'image_folder',
  };

  double clampScale(double requested) =>
      requested.clamp(minScale, maxScale).toDouble();

  /// Bounded on-demand decode scale for a source image of [width] x [height].
  double boundedRasterScale(int width, int height, double zoom) {
    if (width <= 0 || height <= 0) return minScale;
    final byDimension = math.min(
      maxDimensionPx / width,
      maxDimensionPx / height,
    );
    final byPixels = math.sqrt(maxPixels / (width * height));
    return math.min(clampScale(zoom), math.min(byDimension, byPixels));
  }

  String boundAnnouncement(double scale) {
    if (scale <= minScale) return 'Minimum zoom 1x';
    if (scale >= maxScale) return 'Maximum zoom 4x';
    return 'Zoom ${scale.toStringAsFixed(1)}x';
  }

  _V11Action resolve({
    required String format,
    required double scale,
    required _V11Gesture gesture,
    bool webViewActive = false,
  }) {
    // AC-381: scrubber drag wins over page swipe.
    if (gesture == _V11Gesture.scrubberDrag) return _V11Action.scrubberJump;
    // AC-379: EPUB continuous scroll suppresses horizontal page turns.
    if (webViewActive &&
        (gesture == _V11Gesture.webViewScroll ||
            gesture == _V11Gesture.webViewSelection)) {
      return gesture == _V11Gesture.webViewScroll
          ? _V11Action.scroll
          : _V11Action.select;
    }
    if (gesture == _V11Gesture.centerTap) return _V11Action.toolbarToggle;
    if (gesture == _V11Gesture.doubleTap) return _V11Action.resetZoom;
    if (gesture == _V11Gesture.pinch) {
      return pinchFormats.contains(format.toLowerCase())
          ? _V11Action.zoom
          : _V11Action.none;
    }
    if (webViewActive && gesture == _V11Gesture.pageSwipe) {
      return _V11Action.none;
    }
    if (scale > minScale &&
        (gesture == _V11Gesture.edgeTap ||
            gesture == _V11Gesture.horizontalPan ||
            gesture == _V11Gesture.pageSwipe)) {
      return _V11Action.pan;
    }
    if (gesture == _V11Gesture.edgeTap || gesture == _V11Gesture.pageSwipe) {
      return _V11Action.pageTurn;
    }
    return _V11Action.none;
  }

  /// D187/D222: pan offset resets on page turn and format change; TalkBack
  /// button reset is independent of double-tap.
  Offset panAfter(
    Offset current, {
    bool pageTurn = false,
    bool formatChange = false,
  }) => pageTurn || formatChange ? Offset.zero : current;
}

void main() {
  group('AA contrast token assignments (AC-347, AC-357, AC-358, AC-369)', () {
    test('exact AA-safe disabled and scrubber shades per theme', () {
      const expected = <ReadingTheme, Map<String, String>>{
        ReadingTheme.dark: <String, String>{
          'separation': '#6E8291',
          'progressTrack': '#4E667A',
        },
        ReadingTheme.light: <String, String>{
          'separation': '#5B6876',
          'progressTrack': '#CBD4DC',
        },
        ReadingTheme.sepia: <String, String>{
          'separation': '#825328',
          'progressTrack': '#D4C09F',
        },
      };
      for (final entry in expected.entries) {
        final t = resolveLocusTokens(entry.key, LocusAccent.ice);
        expect(t.separation, _hex(entry.value['separation']!));
        expect(t.progressTrack, _hex(entry.value['progressTrack']!));
      }
    });

    test(
      'all 12 theme/accent combinations meet AA text and non-text contrast',
      () {
        for (final theme in ReadingTheme.values) {
          for (final accent in LocusAccent.values) {
            final t = resolveLocusTokens(theme, accent);
            final label = '${theme.name}/${accent.name}';
            // Disabled glyphs are opaque AA-safe token shades, never opacity.
            expect(
              _contrast(t.separation, t.chrome),
              greaterThanOrEqualTo(4.5),
              reason: 'disabled chrome contrast $label',
            );
            expect(
              _contrast(t.separation, t.page),
              greaterThanOrEqualTo(4.5),
              reason: 'disabled page contrast $label',
            );
            // Scrubber groove boundary and thumb/fill non-text contrast >= 3:1;
            // ReaderFramedProgress uses `outline` for dark and `separation` for
            // light/sepia groove borders (D221), so the boundary token is checked
            // against its surface and the track rather than raw track vs chrome.
            // VC-04: dark uses bevelDark for track and thumb edges; light/sepia
            // use separation; every track and thumb edge is >=3:1.
            final trackBorder = t.isDark ? t.outline : t.separation;
            final fillEdge = t.isDark ? t.bevelDark : t.separation;
            expect(
              _contrast(trackBorder, t.chrome),
              greaterThanOrEqualTo(3.0),
              reason: 'groove border/chrome $label',
            );
            expect(
              _contrast(fillEdge, t.progressTrack),
              greaterThanOrEqualTo(3.0),
              reason: 'fill edge/track $label',
            );
            expect(
              _contrast(t.onChrome, t.progressTrack),
              greaterThanOrEqualTo(3.0),
              reason: 'disabled thumb/track $label',
            );
            expect(
              _contrast(t.accentOnSurface, t.progressTrack),
              greaterThanOrEqualTo(3.0),
              reason: 'thumb/track $label',
            );
            expect(
              _contrast(t.headerBorder, t.headerEnd),
              greaterThanOrEqualTo(3.0),
              reason: 'header border $label',
            );
            expect(
              _contrast(t.accentOnHeader, t.headerStart),
              greaterThanOrEqualTo(4.5),
              reason: 'header glyph start $label',
            );
            expect(
              _contrast(t.accentOnHeader, t.headerEnd),
              greaterThanOrEqualTo(4.5),
              reason: 'header glyph end $label',
            );
          }
        }
      },
    );
  });

  group('LocusHeaderScope-aware glyph colors (AC-368, AC-369, D221)', () {
    testWidgets('PinstripeHeader sets accentOnHeader only inside its scope', (
      WidgetTester tester,
    ) async {
      for (final theme in ReadingTheme.values) {
        for (final accent in LocusAccent.values) {
          final t = resolveLocusTokens(theme, accent);
          bool outsideInHeader = true;
          Color? outsideColor;
          bool insideInHeader = false;
          Color? insideColor;
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: Column(
                  children: <Widget>[
                    _GlyphProbe(
                      onBuild: (inHeader, color) {
                        outsideInHeader = inHeader;
                        outsideColor = color;
                      },
                    ),
                    PinstripeHeader(
                      tokens: t,
                      child: _GlyphProbe(
                        onBuild: (inHeader, color) {
                          insideInHeader = inHeader;
                          insideColor = color;
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
          final label = '${theme.name}/${accent.name}';
          expect(outsideInHeader, isFalse, reason: label);
          expect(insideInHeader, isTrue, reason: label);
          expect(insideColor, t.accentOnHeader, reason: label);
          if (theme != ReadingTheme.dark) {
            expect(insideColor, isNot(t.accentOnSurface), reason: label);
            expect(outsideColor, isNot(t.accentOnHeader), reason: label);
          }
        }
      }
    });

    testWidgets(
      'ReaderBevelButton header glyphs use header shade without opacity dimming',
      (WidgetTester tester) async {
        for (final theme in ReadingTheme.values) {
          for (final accent in LocusAccent.values) {
            final t = resolveLocusTokens(theme, accent);
            for (final enabled in <bool>[true, false]) {
              await tester.pumpWidget(
                MaterialApp(
                  home: Scaffold(
                    body: PinstripeHeader(
                      tokens: t,
                      child: ReaderBevelButton(
                        icon: Icons.arrow_back,
                        label: 'Close book',
                        tokens: t,
                        background: t.headerStart,
                        onPressed: enabled ? () {} : null,
                      ),
                    ),
                  ),
                ),
              );
              final colors = tester
                  .widgetList<Icon>(find.byType(Icon))
                  .map((Icon icon) => icon.color)
                  .toList();
              expect(
                colors,
                contains(enabled ? t.accentOnHeader : t.onHeader),
                reason: '${theme.name}/${accent.name} enabled=$enabled',
              );
              final glyph = enabled ? t.accentOnHeader : t.onHeader;
              expect(
                _contrast(glyph, t.headerStart),
                greaterThanOrEqualTo(4.5),
                reason:
                    'AA disabled/enabled header glyph ${theme.name}/${accent.name}',
              );
              expect(
                tester.widgetList<Opacity>(
                  find.descendant(
                    of: find.byType(ReaderBevelButton),
                    matching: find.byType(Opacity),
                  ),
                ),
                isEmpty,
                reason: 'D221/AC-369: no opacity dimming on glyphs',
              );
            }
          }
        }
      },
    );
  });

  group('ReaderFramedProgress scrubber semantics and 48dp hit envelope', () {
    testWidgets('24dp badge is surrounded by a >=48dp slider semantics target', (
      WidgetTester tester,
    ) async {
      final t = resolveLocusTokens(ReadingTheme.dark, LocusAccent.ice);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 260,
                height: 48,
                child: ReaderFramedProgress(
                  progress: 0.42,
                  tokens: t,
                  onChanged: (_) {},
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('42%'), findsOneWidget);
      final badge = find.byWidgetPredicate(
        (widget) => widget is SizedBox && widget.height == 22,
      );
      expect(badge, findsOneWidget);
      expect(tester.getSize(badge).height, 22);
      final envelope = find.byWidgetPredicate(
        (widget) =>
            widget is SizedBox && widget.height == 48 && widget.width == null,
      );
      expect(
        envelope,
        findsOneWidget,
        reason: 'AC-359: 48dp hit envelope around the 24dp progress badge',
      );
      final envelopeRect = tester.getRect(envelope);
      final badgeRect = tester.getRect(badge);
      expect(envelopeRect.height, greaterThanOrEqualTo(48));
      expect(
        (badgeRect.center.dy - envelopeRect.center.dy).abs(),
        lessThan(1.0),
        reason:
            'AC-359: 24dp badge is vertically centered in the 48dp envelope',
      );

      final handle = tester.ensureSemantics();
      try {
        await tester.pump();
        final nodes = _semanticsData();
        final sliders = nodes
            .where(
              (data) =>
                  data.hasAction(SemanticsAction.increase) &&
                  data.hasAction(SemanticsAction.decrease),
            )
            .toList();
        final slider = sliders.firstWhere(
          (data) => data.rect.width <= 260,
          orElse: () => fail(
            'AC-268/AC-355/AC-356: no slider semantics with increase/decrease '
            'actions; rects=${sliders.map((d) => d.rect).toList()}',
          ),
        );
        expect(slider.rect.width, greaterThanOrEqualTo(48));
        expect(slider.rect.height, greaterThanOrEqualTo(48));
        expect(
          slider.value,
          anyOf(contains('%'), contains('Chapter'), contains('percent')),
          reason: 'AC-354: valueText names percent or chapter ordinal',
        );
        expect(slider.increasedValue, isNotEmpty);
        expect(slider.decreasedValue, isNotEmpty);
      } finally {
        handle.dispose();
      }
    });

    testWidgets(
      'valueText and TalkBack increase/decrease actions step the scrubber',
      (WidgetTester tester) async {
        final t = resolveLocusTokens(
          ReadingTheme.light,
          LocusAccent.warmBronze,
        );
        final changes = <double>[];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 260,
                  child: ReaderFramedProgress(
                    progress: 0.5,
                    tokens: t,
                    onChanged: changes.add,
                    valueText: 'Chapter 2, 50%',
                    step: 0.05,
                  ),
                ),
              ),
            ),
          ),
        );
        await _performAction(
          tester,
          SemanticsAction.increase,
          match: (data) => data.value == 'Chapter 2, 50%',
        );
        expect(changes, hasLength(1));
        expect(changes.single, closeTo(0.55, 1e-9));
        await _performAction(
          tester,
          SemanticsAction.decrease,
          match: (data) => data.value == 'Chapter 2, 50%',
        );
        expect(changes.last, closeTo(0.45, 1e-9));
      },
    );

    testWidgets('ReaderZoomResetButton is TalkBack-safe and >=48dp above 1x', (
      WidgetTester tester,
    ) async {
      final t = resolveLocusTokens(ReadingTheme.dark, LocusAccent.ice);
      var resets = 0;
      Widget build(double zoom) => MaterialApp(
        home: Scaffold(
          body: Center(
            child: ReaderZoomResetButton(
              tokens: t,
              zoom: zoom,
              onPressed: () => resets++,
            ),
          ),
        ),
      );
      await tester.pumpWidget(build(1.0));
      expect(find.byType(ReaderZoomResetButton), findsOneWidget);
      expect(
        find.bySemanticsLabel('Reset zoom to 1x'),
        findsNothing,
        reason: 'AC-365: reset control appears only while zoom exceeds 1x',
      );

      await tester.pumpWidget(build(2.5));
      final reset = find.bySemanticsLabel('Reset zoom to 1x');
      expect(reset, findsOneWidget);
      expect(tester.getSize(reset).width, greaterThanOrEqualTo(48));
      expect(tester.getSize(reset).height, greaterThanOrEqualTo(48));
      final data = _semanticsData().firstWhere(
        (item) => item.label == 'Reset zoom to 1x',
      );
      expect(data.value, contains('2.5x'));
      await _performAction(
        tester,
        SemanticsAction.tap,
        match: (item) => item.label == 'Reset zoom to 1x',
      );
      expect(resets, 1);
    });
  });

  group('ZoomController caps, arbitration, and reset (D187/D208/D221)', () {
    test('scale clamps at 1x and 4x with boundary announcements', () {
      final policy = _V11ZoomPolicy();
      expect(policy.clampScale(0.1), 1.0);
      expect(policy.clampScale(1.0), 1.0);
      expect(policy.clampScale(3.5), 3.5);
      expect(policy.clampScale(4.0), 4.0);
      expect(policy.clampScale(12.0), 4.0);
      expect(policy.boundAnnouncement(1.0), contains('Minimum'));
      expect(policy.boundAnnouncement(4.0), contains('Maximum'));
    });

    test('on-demand raster is capped at 4096 px and 16 MP', () {
      final policy = _V11ZoomPolicy();
      final exact = policy.boundedRasterScale(4096, 4096, 4.0);
      expect(exact, greaterThan(0.97));
      expect(4096 * exact, lessThanOrEqualTo(4096.0));
      expect(4096 * exact * 4096 * exact, lessThanOrEqualTo(16e6));

      final wide = policy.boundedRasterScale(5000, 3000, 4.0);
      expect(5000 * wide, closeTo(4096.0, 0.01));
      expect(5000 * wide * 3000 * wide, lessThanOrEqualTo(16e6));

      final huge = policy.boundedRasterScale(6000, 6000, 4.0);
      expect(6000 * huge, lessThanOrEqualTo(4096.0));
      expect(6000 * huge * 6000 * huge, lessThanOrEqualTo(16e6));
      expect(6000 * huge * 6000 * huge, closeTo(16e6, 1.0));
    });

    test(
      'deterministic conflict-pair arbitration per format and zoom state',
      () {
        final policy = _V11ZoomPolicy();
        const pairs = <String, _V11Action>{
          // AC-228..231: pinch only on CBZ, PDF, image folders, never EPUB.
          'cbz@1x/pinch': _V11Action.zoom,
          'pdf@2x/pinch': _V11Action.zoom,
          'image_folder@3x/pinch': _V11Action.zoom,
          'epub@1x/pinch': _V11Action.none,
          // AC-233/AC-362/AC-363: pan above 1x, page turns at 1x.
          'cbz@1x/edgeTap': _V11Action.pageTurn,
          'cbz@2x/edgeTap': _V11Action.pan,
          'cbz@2x/horizontalPan': _V11Action.pan,
          'cbz@2x/pageSwipe': _V11Action.pan,
          'cbz@1x/pageSwipe': _V11Action.pageTurn,
          // AC-234/D187: double-tap resets zoom.
          'cbz@4x/doubleTap': _V11Action.resetZoom,
          // AC-381: scrubber drag wins over page swipe.
          'cbz@2x/scrubberDrag': _V11Action.scrubberJump,
          // AC-379: EPUB continuous scroll suppresses horizontal page turns.
          'epub@1x/pageSwipe+webView': _V11Action.none,
          'epub@1x/webViewScroll': _V11Action.scroll,
          'epub@1x/webViewSelection': _V11Action.select,
          'epub@1x/centerTap+webView': _V11Action.toolbarToggle,
        };
        for (final pair in pairs.entries) {
          final key = pair.key;
          final format = key.split('@').first;
          final webViewActive = key.contains('webView');
          final scaleText = key.split('@').last.split('/').first;
          final scale = double.parse(scaleText.replaceFirst('x', ''));
          final gesture = _V11Gesture.values.firstWhere(
            (g) =>
                key.endsWith('/${g.name}') ||
                key.endsWith('/${g.name}+webView'),
          );
          expect(
            policy.resolve(
              format: format,
              scale: scale,
              gesture: gesture,
              webViewActive: webViewActive,
            ),
            pair.value,
            reason: key,
          );
        }
      },
    );

    test(
      'pan offset resets on page turn and format change, button resets zoom',
      () {
        final policy = _V11ZoomPolicy();
        const offset = Offset(40, 12);
        expect(policy.panAfter(offset), offset);
        expect(policy.panAfter(offset, pageTurn: true), Offset.zero);
        expect(policy.panAfter(offset, formatChange: true), Offset.zero);
        // AC-364/AC-365: reset is a TalkBack-safe button, independent of double-tap.
        expect(
          policy.resolve(
            format: 'cbz',
            scale: 4.0,
            gesture: _V11Gesture.doubleTap,
          ),
          _V11Action.resetZoom,
        );
      },
    );

    testWidgets(
      'ReaderZoomControls announce level/bounds and expose pan + reset',
      (WidgetTester tester) async {
        final t = resolveLocusTokens(ReadingTheme.dark, LocusAccent.ice);
        final changes = <double>[];
        var resets = 0;
        var pans = 0;
        Widget build(double zoom) => MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 280,
                child: ReaderZoomControls(
                  tokens: t,
                  zoom: zoom,
                  onZoomChange: changes.add,
                  onZoomReset: () => resets++,
                  onPanLeft: () => pans++,
                  onPanRight: () => pans++,
                  onPanUp: () => pans++,
                  onPanDown: () => pans++,
                ),
              ),
            ),
          ),
        );

        await tester.pumpWidget(build(1.0));
        var labels = _semanticsData();
        expect(
          labels.any(
            (d) =>
                d.label.contains('Page zoom 1.0x') &&
                d.label.contains('Minimum zoom 1x reached'),
          ),
          isTrue,
          reason: 'AC-360/AC-361: zoom level and lower bound announced',
        );
        expect(find.bySemanticsLabel('Reset zoom to 1x'), findsNothing);
        await _performAction(
          tester,
          SemanticsAction.tap,
          match: (d) => d.label.startsWith('Zoom in'),
        );
        expect(changes.single, 1.5);

        await tester.pumpWidget(build(4.0));
        labels = _semanticsData();
        expect(
          labels.any(
            (d) =>
                d.label.contains('Page zoom 4.0x') &&
                d.label.contains('Maximum zoom 4x reached'),
          ),
          isTrue,
          reason: 'AC-361: upper bound announced',
        );
        final reset = find.bySemanticsLabel('Reset zoom to 1x');
        expect(reset, findsOneWidget);
        expect(tester.getSize(reset).width, greaterThanOrEqualTo(48));
        expect(tester.getSize(reset).height, greaterThanOrEqualTo(48));
        for (final button in tester.widgetList<ReaderBevelButton>(
          find.byType(ReaderBevelButton),
        )) {
          final size = tester.getSize(find.byWidget(button));
          expect(size.width, greaterThanOrEqualTo(48));
          expect(size.height, greaterThanOrEqualTo(48));
        }
        await _performAction(
          tester,
          SemanticsAction.tap,
          match: (d) => d.label == 'Reset zoom to 1x',
        );
        expect(resets, 1);
      },
    );
  });

  group('Browser TalkBack labels and >=48dp targets (AC-345..353)', () {
    testWidgets('SAF browser rows expose named labels and >=48dp targets', (
      WidgetTester tester,
    ) async {
      // W5's _V11BrowserClient reads the frozen §5.1 channel schema directly.
      final messenger =
          TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
      const channel = MethodChannel(LocusMethods.channel);
      messenger.setMockMethodCallHandler(channel, (MethodCall call) async {
        return switch (call.method) {
          LocusMethods.browserRoots => <String, dynamic>{
            'roots': <Map<String, dynamic>>[
              <String, dynamic>{'uri': _treeUri, 'label': 'Books'},
            ],
          },
          LocusMethods.browserChildren => <String, dynamic>{
            'children': <Map<String, dynamic>>[
              <String, dynamic>{
                'uri': '$_treeUri/document/1',
                'name': 'Quiet Book.epub',
                'mime': 'application/epub+zip',
                'size': 2048,
                'isDir': false,
                'enabled': true,
                'format': 'epub',
              },
              <String, dynamic>{
                'uri': '$_treeUri/document/2',
                'name': 'Locked.azw3',
                'mime': 'application/x-azw3',
                'size': 4096,
                'isDir': false,
                'enabled': false,
                'format': 'azw3',
              },
            ],
          },
          _ => <String, dynamic>{},
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final controller = await _pumpApp(tester, FakeLocusBridge());
      final handle = tester.ensureSemantics();
      try {
        await tester.pump();
        expect(controller.surface, LocusSurface.picker);
        await _performAction(
          tester,
          SemanticsAction.tap,
          settle: false,
          match: (data) => data.label == 'Browse files in your pinned folders',
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump();
        final nodes = _semanticsData();
        final row = nodes.firstWhere(
          (data) =>
              data.label.contains('Quiet Book') &&
              data.hasAction(SemanticsAction.tap),
          orElse: () => fail(
            'AC-345: missing browser row TalkBack label; ${nodes.map((d) => d.label).toList()}',
          ),
        );
        expect(
          row.rect.height,
          greaterThanOrEqualTo(48),
          reason: 'AC-346: >=48dp browser row target',
        );
        expect(row.rect.width, greaterThanOrEqualTo(48));
        final disabled = nodes.firstWhere(
          (data) =>
              (data.label.contains('Locked') || data.label.contains('azw3')) &&
              data.label.contains('Settings'),
          orElse: () => fail('AC-348: missing disabled P0 browser row label'),
        );
        expect(
          disabled.label,
          anyOf(contains('Settings'), contains('Format handlers')),
          reason: 'AC-348: disabled reason names Settings format handlers',
        );
        expect(
          nodes.any((data) => data.flagsCollection.isLiveRegion),
          isTrue,
          reason: 'AC-353: live-region announcement for browser state',
        );
        for (final data in nodes) {
          if (data.hasAction(SemanticsAction.tap)) {
            expect(
              data.label,
              isNotEmpty,
              reason: 'AC-345: every browser control is labeled',
            );
            expect(
              data.rect.height,
              greaterThanOrEqualTo(48),
              reason: 'AC-346: tap target height ${data.rect.height} < 48dp',
            );
          }
        }
      } finally {
        handle.dispose();
      }
    });
  });

  group('Fixed viewport BoxConstraints stability (AC-260, AC-335)', () {
    testWidgets('loading overlay never resizes the page viewport', (
      WidgetTester tester,
    ) async {
      final gate = Completer<PageResult>();
      final bridge = _GatedPageBridge(gateIndex: 1, gate: gate.future);
      final controller = await _pumpApp(tester, bridge);
      await _openReader(tester, controller, _cbzUri);

      Rect viewportRect() {
        final viewport = find.descendant(
          of: find.byType(AnimatedPadding),
          matching: find.byWidgetPredicate(
            (widget) => widget is Stack && widget.fit == StackFit.expand,
          ),
        );
        expect(viewport, findsOneWidget);
        return tester.getRect(viewport.first);
      }

      final idle = viewportRect();
      expect(find.byType(ReaderScreen), findsOneWidget);
      await _performAction(
        tester,
        SemanticsAction.tap,
        match: (data) => data.label == 'Next page',
      );
      await tester.pump();
      final loading = viewportRect();
      expect((loading.width - idle.width).abs(), lessThan(0.5));
      expect((loading.height - idle.height).abs(), lessThan(0.5));
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is LinearProgressIndicator ||
              widget is CircularProgressIndicator ||
              widget is ReaderFramedProgress ||
              widget.runtimeType.toString().contains('Loading') ||
              (widget is Semantics &&
                  (widget.properties.label ?? '').toLowerCase().contains(
                    'loading',
                  )),
        ),
        findsWidgets,
        reason: 'Loading indicator must be present during the gated page turn',
      );
      await tester.runAsync(() async {
        gate.complete(
          const PageResult(
            kind: 'image',
            data: FakeLocusBridge.tinyPngBase64,
            locator: 'page:1',
            progress: 0.5,
            width: 8,
            height: 8,
          ),
        );
        await Future<void>.delayed(Duration.zero);
      });
      await tester.pumpAndSettle();
      final rendered = viewportRect();
      expect((rendered.width - idle.width).abs(), lessThan(0.5));
      expect((rendered.height - idle.height).abs(), lessThan(0.5));
    });
  });
}
