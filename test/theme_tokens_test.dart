import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:locus_reader/app.dart';
import 'package:locus_reader/core/contracts.dart';
import 'package:locus_reader/core/theme.dart';

import 'fake_locus_bridge.dart';

/// Minimal in-memory messenger for the single `locus/bridge` channel.
class _AppearanceMessenger implements BinaryMessenger {
  final Map<String, MessageHandler?> _handlers = <String, MessageHandler?>{};
  final List<String> channels = <String>[];

  @override
  Future<ByteData?>? send(String channel, ByteData? message) async {
    channels.add(channel);
    return const StandardMethodCodec().encodeSuccessEnvelope(
      <String, dynamic>{},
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
    callback(await send(channel, message));
  }

  Future<dynamic> push(String method, Object? arguments) async {
    final handler = _handlers[LocusMethods.channel];
    if (handler == null) return null;
    final response = await handler(
      const StandardMethodCodec().encodeMethodCall(
        MethodCall(method, arguments),
      ),
    );
    return response == null
        ? null
        : const StandardMethodCodec().decodeEnvelope(response);
  }
}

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

/// WCAG 2.1 contrast ratio between two opaque colors.
double contrastRatio(Color a, Color b) {
  final hi = math.max(_luminance(a), _luminance(b));
  final lo = math.min(_luminance(a), _luminance(b));
  return (hi + 0.05) / (lo + 0.05);
}

Color hex(String value) => Color(int.parse(value.replaceFirst('#', '0xFF')));

/// D15: bridge wrapper that deliberately does NOT implement LocusAppearanceStore
/// so the controller falls back to the single `locus/bridge` channel store.
class _ChannelOnlyBridge implements LocusBridge {
  _ChannelOnlyBridge(this.inner);

  final FakeLocusBridge inner;

  @override
  Future<OpenResult> open(
    String uri, {
    String? treeGrant,
    String? formatHint,
  }) => inner.open(uri, treeGrant: treeGrant, formatHint: formatHint);

  @override
  Future<PageResult> getPage(String sessionId, int pageIndex) =>
      inner.getPage(sessionId, pageIndex);

  @override
  Future<List<TocEntry>> getToc(String sessionId) => inner.getToc(sessionId);

  @override
  Future<void> updateProgress(
    String sessionId,
    double progress,
    String locator,
  ) => inner.updateProgress(sessionId, progress, locator);

  @override
  Future<bool> toggleBookmark(
    String sessionId,
    String locator, {
    String? note,
  }) => inner.toggleBookmark(sessionId, locator, note: note);

  @override
  Future<void> addAnnotation(
    String sessionId,
    String locator,
    String highlight, {
    String? note,
  }) => inner.addAnnotation(sessionId, locator, highlight, note: note);

  @override
  Future<List<AnnotationRecord>> getAnnotations(String sessionId) =>
      inner.getAnnotations(sessionId);

  @override
  Future<void> close(String sessionId) => inner.close(sessionId);

  @override
  Future<List<BookRecord>> recents() => inner.recents();

  @override
  Future<String> exportMetadata() => inner.exportMetadata();

  @override
  Future<void> clearRecents() => inner.clearRecents();

  @override
  Future<bool> recentsEnabled() => inner.recentsEnabled();

  @override
  Future<void> setRecentsEnabled(bool enabled) =>
      inner.setRecentsEnabled(enabled);

  @override
  Future<BrowserPreferences> browserPreferences() => inner.browserPreferences();

  @override
  Future<void> setBrowserPreferences(BrowserPreferences preferences) =>
      inner.setBrowserPreferences(preferences);

  @override
  Future<String?> takeTreeGrant() => inner.takeTreeGrant();

  @override
  Future<List<String>> enabledFormats() => inner.enabledFormats();

  @override
  Future<void> setEnabledFormats(List<String> formats) =>
      inner.setEnabledFormats(formats);

  @override
  Future<List<String>> logs() => inner.logs();

  @override
  Future<Map<String, dynamic>> repick(String sessionUuid, String newUri) =>
      inner.repick(sessionUuid, newUri);

  @override
  Future<Map<String, dynamic>> reload(String sessionId) =>
      inner.reload(sessionId);

  @override
  Future<String?> pickFile() => inner.pickFile();

  @override
  Future<bool> bannerDismissed() => inner.bannerDismissed();

  @override
  Future<void> setBannerDismissed() => inner.setBannerDismissed();

  @override
  Future<void> setCacheCap(int mb) => inner.setCacheCap(mb);

  @override
  Future<int> getCacheCap() => inner.getCacheCap();

  @override
  Future<int> pageForLocator(String sessionId, String locator) =>
      inner.pageForLocator(sessionId, locator);

  @override
  Future<List<BookmarkRecord>> getBookmarks(String sessionId) =>
      inner.getBookmarks(sessionId);

  @override
  Future<bool> isBookmarked(String sessionId, String locator) =>
      inner.isBookmarked(sessionId, locator);

  @override
  Future<List<PinEntry>> browserRoots() => inner.browserRoots();

  @override
  Future<List<BrowserEntry>> browserChildren(String uri) =>
      inner.browserChildren(uri);

  @override
  Future<StorageAccessStatus> storageAccessStatus() =>
      inner.storageAccessStatus();

  @override
  Future<bool> requestStorageAccess() => inner.requestStorageAccess();

  @override
  Future<List<BrowserLocation>> browserLocations() => inner.browserLocations();

  @override
  Future<bool> pinTree(String uri) => inner.pinTree(uri);

  @override
  Future<bool> unpinTree(String uri) => inner.unpinTree(uri);

  @override
  Future<List<PinnedFolder>> pinnedFolders() => inner.pinnedFolders();

  @override
  Future<PinFolderResult> pinFolder(String uri, {String? treeGrant}) =>
      inner.pinFolder(uri, treeGrant: treeGrant);

  @override
  Future<bool> unpinFolder(String uri) => inner.unpinFolder(uri);

  @override
  Future<AppVersionInfo> appVersion() => inner.appVersion();

  @override
  Future<CoverResult?> coverFor(String uri, {String? format}) =>
      inner.coverFor(uri, format: format);

  @override
  Future<PageResult> getPageAtScale(
    String sessionId,
    int pageIndex,
    double scale,
  ) => inner.getPageAtScale(sessionId, pageIndex, scale);

  @override
  Future<void> epubAppend(int viewId, String html) =>
      inner.epubAppend(viewId, html);

  @override
  Future<void> epubJumpCfi(int viewId, String cfi) =>
      inner.epubJumpCfi(viewId, cfi);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Platinum-first theme tokens (D100/D159)', () {
    test('dark is the only launch theme enum and ice is the first accent', () {
      expect(ReadingTheme.values, <ReadingTheme>[
        ReadingTheme.dark,
        ReadingTheme.light,
        ReadingTheme.sepia,
      ]);
      expect(LocusAccent.values, <LocusAccent>[
        LocusAccent.ice,
        LocusAccent.slateBlue,
        LocusAccent.mutedLavender,
        LocusAccent.warmBronze,
      ]);
    });

    test(
      'exact dark/light/sepia surface and header tokens (AC-129..131, AC-156..158, AC-173)',
      () {
        final dark = resolveLocusTokens(ReadingTheme.dark, LocusAccent.ice);
        expect(dark.chrome, hex('#121212'));
        expect(dark.page, hex('#161514'));
        expect(dark.separation, hex('#6E8291'));
        expect(dark.headerStart, hex('#0A246A'));
        expect(dark.isDark, isTrue);
        expect(
          contrastRatio(dark.separation, dark.chrome),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          contrastRatio(dark.separation, dark.page),
          greaterThanOrEqualTo(4.5),
        );

        final light = resolveLocusTokens(ReadingTheme.light, LocusAccent.ice);
        expect(light.chrome, hex('#E6E9ED'));
        expect(light.page, hex('#F5F7FA'));
        expect(light.headerStart, hex('#0A246A'));
        expect(light.headerEnd, hex('#1F5E9C'));
        expect(light.isDark, isFalse);

        final sepia = resolveLocusTokens(ReadingTheme.sepia, LocusAccent.ice);
        expect(sepia.chrome, hex('#E8D9BE'));
        expect(sepia.page, hex('#F3E7D1'));
        expect(sepia.headerStart, hex('#D9C3A0'));
        expect(sepia.outline, hex('#8A5A2B'));
        expect(sepia.isDark, isFalse);
      },
    );

    test('four swatches expose D159 per-surface-role hexes (AC-161)', () {
      const expected = <LocusAccent, List<String>>{
        LocusAccent.ice: <String>['#B9C9D6', '#2E4D63', '#D9E7F2', '#1F3A4D'],
        LocusAccent.slateBlue: <String>[
          '#8FC2E8',
          '#1F4E75',
          '#C7E2F7',
          '#1A3E5E',
        ],
        LocusAccent.mutedLavender: <String>[
          '#BDB4E8',
          '#544785',
          '#E0D9F7',
          '#3D3363',
        ],
        LocusAccent.warmBronze: <String>[
          '#E0B58A',
          '#6B421C',
          '#F3DEC2',
          '#5A3616',
        ],
      };
      for (final entry in expected.entries) {
        expect(
          <String>[
            entry.key.darkHex,
            entry.key.bodyHex,
            entry.key.lightHeaderHex,
            entry.key.sepiaHeaderHex,
          ],
          entry.value,
          reason: entry.key.name,
        );
      }
    });

    test(
      'every theme and accent meets AA text and non-text contrast (AC-169, AC-170)',
      () {
        for (final theme in ReadingTheme.values) {
          for (final accent in LocusAccent.values) {
            final t = resolveLocusTokens(theme, accent);
            final label = '${theme.name}/${accent.name}';
            for (final pair in <MapEntry<String, List<Color>>>[
              MapEntry('onChrome/chrome', <Color>[t.onChrome, t.chrome]),
              MapEntry('onPage/page', <Color>[t.onPage, t.page]),
              MapEntry('onHeader/headerStart', <Color>[
                t.onHeader,
                t.headerStart,
              ]),
              MapEntry('onHeader/headerEnd', <Color>[t.onHeader, t.headerEnd]),
              MapEntry('accentOnSurface/chrome', <Color>[
                t.accentOnSurface,
                t.chrome,
              ]),
              MapEntry('accentOnSurface/page', <Color>[
                t.accentOnSurface,
                t.page,
              ]),
              MapEntry('accentOnHeader/headerStart', <Color>[
                t.accentOnHeader,
                t.headerStart,
              ]),
              MapEntry('accentOnHeader/headerEnd', <Color>[
                t.accentOnHeader,
                t.headerEnd,
              ]),
            ]) {
              expect(
                contrastRatio(pair.value[0], pair.value[1]),
                greaterThanOrEqualTo(4.5),
                reason: 'AA text contrast failed for $label ${pair.key}',
              );
            }
            // Non-text UI boundaries: outline against both surfaces and the
            // accent used for progress fills, badges, and selected controls.
            for (final pair in <MapEntry<String, List<Color>>>[
              MapEntry('outline/chrome', <Color>[t.outline, t.chrome]),
              MapEntry('outline/page', <Color>[t.outline, t.page]),
              MapEntry('accentOnSurface/chrome', <Color>[
                t.accentOnSurface,
                t.chrome,
              ]),
            ]) {
              expect(
                contrastRatio(pair.value[0], pair.value[1]),
                greaterThanOrEqualTo(3.0),
                reason: 'AA non-text contrast failed for $label ${pair.key}',
              );
            }
            // D149/D328/D351: dark separation border is 4.70:1 on chrome and 4.57:1 on page.
            if (theme == ReadingTheme.dark) {
              expect(
                contrastRatio(t.separation, t.chrome),
                greaterThanOrEqualTo(4.5),
              );
              expect(
                contrastRatio(t.separation, t.page),
                greaterThanOrEqualTo(4.5),
              );
            }
            expect(t.accent, accent);
            expect(t.theme, theme);
          }
        }
      },
    );

    test('ThemeData brightness follows tokens, never platform brightness', () {
      for (final theme in ReadingTheme.values) {
        final t = buildLocusTheme(theme, LocusAccent.ice);
        expect(t.brightness, t.colorScheme.brightness);
        expect(
          t.brightness,
          resolveLocusTokens(theme, LocusAccent.ice).isDark
              ? Brightness.dark
              : Brightness.light,
        );
      }
    });
  });

  group('LocusController appearance state (D100/D147/D162)', () {
    test(
      'default is light + ice with no saved preference (AC-125, AC-163, AC-164)',
      () async {
        final bridge = FakeLocusBridge();
        final controller = LocusController(bridge: bridge);
        addTearDown(controller.dispose);
        await controller.initialize();

        expect(controller.readingTheme, ReadingTheme.light);
        expect(controller.accent, LocusAccent.ice);
        expect(controller.tokens.accentOnSurface, hex('#2E4D63'));
        expect(bridge.calls, contains(kReadingThemeMethod));
        expect(bridge.calls, contains(kAccentMethod));
        expect(bridge.calls, isNot(contains('$kSetReadingThemeMethod:light')));
        expect(bridge.calls, isNot(contains('$kSetAccentMethod:ice')));
      },
    );

    test(
      'theme switching dark/light/sepia persists and notifies (AC-126..128)',
      () async {
        final bridge = FakeLocusBridge();
        final controller = LocusController(bridge: bridge);
        addTearDown(controller.dispose);
        await controller.initialize();
        var notifications = 0;
        controller.addListener(() => notifications++);

        for (final theme in ReadingTheme.values) {
          await controller.setReadingTheme(theme);
          expect(controller.readingTheme, theme);
          expect(controller.tokens.theme, theme);
          expect(bridge.savedReadingTheme, theme.name);
          expect(
            bridge.calls,
            contains('$kSetReadingThemeMethod:${theme.name}'),
          );
        }
        expect(notifications, ReadingTheme.values.length);

        final restored = LocusController(bridge: bridge);
        addTearDown(restored.dispose);
        await restored.initialize();
        expect(restored.readingTheme, ReadingTheme.sepia);
      },
    );

    test(
      'one global accent persists across all three themes (AC-162)',
      () async {
        final bridge = FakeLocusBridge();
        final controller = LocusController(bridge: bridge);
        addTearDown(controller.dispose);
        await controller.initialize();

        await controller.setAccent(LocusAccent.warmBronze);
        expect(controller.accent, LocusAccent.warmBronze);
        expect(bridge.savedAccent, 'warmBronze');
        expect(bridge.calls, contains('$kSetAccentMethod:warmBronze'));

        for (final theme in ReadingTheme.values) {
          await controller.setReadingTheme(theme);
          expect(controller.accent, LocusAccent.warmBronze);
          final expected = theme == ReadingTheme.dark
              ? LocusAccent.warmBronze.darkHex
              : LocusAccent.warmBronze.bodyHex;
          expect(controller.tokens.accentOnSurface, hex(expected));
        }

        final restored = LocusController(bridge: bridge);
        addTearDown(restored.dispose);
        await restored.initialize();
        expect(restored.accent, LocusAccent.warmBronze);
        expect(restored.readingTheme, ReadingTheme.sepia);
        expect(
          restored.tokens.accentOnSurface,
          hex(LocusAccent.warmBronze.bodyHex),
        );
      },
    );

    test('invalid saved names keep light/ice defaults', () async {
      final bridge = FakeLocusBridge(
        readingTheme: 'system',
        accent: 'lavender-example',
      );
      final controller = LocusController(bridge: bridge);
      addTearDown(controller.dispose);
      await controller.initialize();
      expect(controller.readingTheme, ReadingTheme.light);
      expect(controller.accent, LocusAccent.ice);
    });

    test(
      'channel fallback uses the single locus/bridge channel (D95/D147)',
      () async {
        final messenger = _AppearanceMessenger();
        final defaultMessenger = TestWidgetsFlutterBinding.ensureInitialized()
            .defaultBinaryMessenger;
        final recorded = <MethodCall>[];
        defaultMessenger.setMockMethodCallHandler(
          const MethodChannel(LocusMethods.channel),
          (MethodCall call) async {
            recorded.add(call);
            return switch (call.method) {
              kReadingThemeMethod => 'light',
              kAccentMethod => 'slateBlue',
              _ => <String, dynamic>{},
            };
          },
        );
        addTearDown(
          () => defaultMessenger.setMockMethodCallHandler(
            const MethodChannel(LocusMethods.channel),
            null,
          ),
        );

        final listener = LocusIntentListener(
          channel: MethodChannel(
            LocusMethods.channel,
            const StandardMethodCodec(),
            messenger,
          ),
        );
        final controller = LocusController(
          bridge: _ChannelOnlyBridge(FakeLocusBridge()),
          intentListener: listener,
        );
        addTearDown(controller.dispose);
        await controller.initialize();
        expect(controller.readingTheme, ReadingTheme.light);
        expect(controller.accent, LocusAccent.slateBlue);

        await controller.setReadingTheme(ReadingTheme.sepia);
        await controller.setAccent(LocusAccent.mutedLavender);
        expect(
          recorded.map((call) => call.method).toList(),
          containsAll(<String>[
            kReadingThemeMethod,
            kAccentMethod,
            kSetReadingThemeMethod,
            kSetAccentMethod,
          ]),
        );
        expect(
          recorded
              .firstWhere((call) => call.method == kSetAccentMethod)
              .arguments,
          <String, dynamic>{kAppearanceArgValue: 'mutedLavender'},
        );
        expect(messenger.channels, everyElement(LocusMethods.channel));
      },
    );
  });
}
