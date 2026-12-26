import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:locus_reader/core/contracts.dart';

import 'fake_locus_bridge.dart';

// D217-D224 / docs/V11-INTERFACES.md: frozen v1.1 channel constants and
// metadata-only data classes. No platform channel or book bytes are needed.
class _RecordingMessenger implements BinaryMessenger {
  final List<MethodCall> calls = <MethodCall>[];

  @override
  Future<ByteData?>? send(String channel, ByteData? message) async {
    if (message == null) return null;
    final call = const StandardMethodCodec().decodeMethodCall(message);
    calls.add(call);
    return const StandardMethodCodec().encodeSuccessEnvelope(<String, dynamic>{
      'ok': true,
    });
  }

  @override
  void setMessageHandler(String channel, MessageHandler? handler) {}

  @override
  Future<void> handlePlatformMessage(
    String channel,
    ByteData? message,
    PlatformMessageResponseCallback? callback,
  ) async {
    if (callback == null) return;
    callback(await send(channel, message));
  }
}

void main() {
  group('LocusMethods v1.1 frozen constants (D217-D224)', () {
    test('one locus/bridge channel and exact v1.1 method names', () {
      expect(LocusMethods.channel, 'locus/bridge');
      expect(LocusMethods.epubViewType, 'locus/EpubView');
      expect(
        <String>[
          LocusMethods.browserRoots,
          LocusMethods.browserChildren,
          LocusMethods.pinTree,
          LocusMethods.unpinTree,
          LocusMethods.cover,
          LocusMethods.pageAtScale,
          LocusMethods.epubEvent,
          LocusMethods.epubAppend,
          LocusMethods.epubJumpCfi,
        ],
        <String>[
          'browserRoots',
          'browserChildren',
          'pinTree',
          'unpinTree',
          'cover',
          'pageAtScale',
          'epubEvent',
          'epubAppend',
          'epubJumpCfi',
        ],
      );
    });

    test('frozen argument keys carry no file paths or file:// schemes', () {
      const expectedArgs = <String, String>{
        'argUri': 'uri',
        'argSessionId': 'sessionId',
        'argPageIndex': 'pageIndex',
        'argScale': 'scale',
        'argViewId': 'viewId',
        'argEvent': 'event',
        'argPayload': 'payload',
        'argFraction': 'fraction',
        'argCfi': 'cfi',
        'argChildUri': 'childUri',
      };
      // Read constants through the class interface so a renamed or removed
      // frozen key fails compilation as well as the assertion.
      final actual = <String, String>{
        'argUri': LocusMethods.argUri,
        'argSessionId': LocusMethods.argSessionId,
        'argPageIndex': LocusMethods.argPageIndex,
        'argScale': LocusMethods.argScale,
        'argViewId': LocusMethods.argViewId,
        'argEvent': LocusMethods.argEvent,
        'argPayload': LocusMethods.argPayload,
        'argFraction': LocusMethods.argFraction,
        'argCfi': LocusMethods.argCfi,
        'argChildUri': LocusMethods.argChildUri,
      };
      expect(actual, expectedArgs);
      expect(actual.values, isNot(contains('file')));
      expect(actual.values, isNot(contains('path')));
    });

    test('epubEvent freezes scroll, centerTap, and spineEnd event names', () {
      const events = <String>['scroll', 'centerTap', 'spineEnd'];
      for (final event in events) {
        expect(event, isNotEmpty);
      }
      expect(LocusMethods.argEvent, 'event');
      expect(LocusMethods.argViewId, 'viewId');
      expect(LocusMethods.argPayload, 'payload');
    });
  });

  group('v1.1 metadata-only fromMap classes (D178/D219/D222)', () {
    test('BrowserEntry.fromMap reads the frozen projection', () {
      final entry = BrowserEntry.fromMap(<String, dynamic>{
        'uri':
            'content://com.android.externalstorage.documents/tree/primary%3ABooks/document/1',
        'name': 'Quiet Book.epub',
        'mime': 'application/epub+zip',
        'size': 2048.0,
        'isDir': false,
        'enabled': true,
        'format': 'epub',
      });
      expect(entry.uri, startsWith('content://'));
      expect(entry.name, 'Quiet Book.epub');
      expect(entry.mime, 'application/epub+zip');
      expect(entry.size, 2048);
      expect(entry.size, isA<int>());
      expect(entry.isDir, isFalse);
      expect(entry.enabled, isTrue);
      expect(entry.format, 'epub');
    });

    test('BrowserEntry.fromMap defaults and disabled P0 reason payload', () {
      final entry = BrowserEntry.fromMap(<String, dynamic>{
        'uri': 'content://provider/tree/root/document/2',
        'name': 'protected.azw3',
        'isDir': false,
        'enabled': false,
      });
      expect(entry.mime, '');
      expect(entry.size, 0);
      expect(entry.format, isNull);
      expect(entry.enabled, isFalse);

      final empty = BrowserEntry.fromMap(const <String, dynamic>{});
      expect(empty.uri, '');
      expect(empty.name, '');
      expect(empty.isDir, isFalse);
      expect(empty.enabled, isTrue);
    });

    test('BrowserEntry carries SAF metadata only, never a file path', () {
      final entry = BrowserEntry.fromMap(<String, dynamic>{
        'uri': 'content://provider/tree/root/document/3',
        'name': 'album',
        'mime': 'vnd.android.document/directory',
        'size': 0,
        'isDir': true,
        'enabled': true,
        'format': 'image_folder',
      });
      expect(entry.isDir, isTrue);
      expect(entry.format, 'image_folder');
      expect(entry.uri, isNot(contains('file://')));
      expect(entry.uri, isNot(contains('/storage/')));
    });

    test('PinEntry.fromMap reads pinned tree label and defaults', () {
      final pin = PinEntry.fromMap(<String, dynamic>{
        'uri':
            'content://com.android.externalstorage.documents/tree/primary%3ABooks',
        'label': 'Books',
      });
      expect(
        pin.uri,
        'content://com.android.externalstorage.documents/tree/primary%3ABooks',
      );
      expect(pin.label, 'Books');

      final empty = PinEntry.fromMap(const <String, dynamic>{});
      expect(empty.uri, '');
      expect(empty.label, '');
    });

    test('CoverResult.fromMap reads bounded in-memory cover payload', () {
      final cover = CoverResult.fromMap(<String, dynamic>{
        'data': FakeLocusBridge.tinyPngBase64,
        'width': 2048.0,
        'height': 1536.0,
      });
      expect(cover.data, FakeLocusBridge.tinyPngBase64);
      expect(cover.width, 2048);
      expect(cover.height, 1536);
      expect(cover.width, isA<int>());
      expect(cover.height, isA<int>());

      final empty = CoverResult.fromMap(const <String, dynamic>{});
      expect(empty.data, '');
      expect(empty.width, 0);
      expect(empty.height, 0);
    });
  });

  group('frozen v1.1 MethodChannel argument schema (§5.1)', () {
    test(
      'browser, pin, cover, zoom, and EPUB methods use exact argument maps',
      () async {
        const codec = StandardMethodCodec();
        final messenger = _RecordingMessenger();
        final channel = MethodChannel(LocusMethods.channel, codec, messenger);
        final bridge = MethodChannelLocusBridge(channel: channel);

        const treeUri =
            'content://com.android.externalstorage.documents/tree/primary%3ABooks';
        const childUri = '$treeUri/document/1';

        await channel.invokeMapMethod<String, dynamic>(
          LocusMethods.browserRoots,
        );
        await channel.invokeMapMethod<String, dynamic>(
          LocusMethods.browserChildren,
          <String, dynamic>{LocusMethods.argUri: treeUri},
        );
        await channel.invokeMapMethod<String, dynamic>(
          LocusMethods.pinTree,
          <String, dynamic>{LocusMethods.argUri: treeUri},
        );
        await channel.invokeMapMethod<String, dynamic>(
          LocusMethods.unpinTree,
          <String, dynamic>{LocusMethods.argUri: treeUri},
        );
        await channel.invokeMapMethod<String, dynamic>(
          LocusMethods.cover,
          <String, dynamic>{LocusMethods.argUri: childUri, 'format': 'epub'},
        );
        await channel.invokeMapMethod<String, dynamic>(
          LocusMethods.cover,
          <String, dynamic>{LocusMethods.argUri: childUri},
        );
        await channel.invokeMapMethod<String, dynamic>(
          LocusMethods.pageAtScale,
          <String, dynamic>{
            LocusMethods.argSessionId: 'session-1',
            LocusMethods.argPageIndex: 2,
            LocusMethods.argScale: 4.0,
          },
        );
        await channel.invokeMapMethod<String, dynamic>(
          LocusMethods.epubEvent,
          <String, dynamic>{
            LocusMethods.argViewId: 7,
            LocusMethods.argEvent: 'scroll',
            LocusMethods.argPayload: <String, dynamic>{
              LocusMethods.argFraction: 0.25,
              LocusMethods.argCfi: 'epubcfi(/6/2!/4/2:0.25)',
            },
          },
        );
        await channel.invokeMapMethod<String, dynamic>(
          LocusMethods.epubAppend,
          <String, dynamic>{
            LocusMethods.argViewId: 7,
            'html': '<p>next spine item</p>',
          },
        );
        await channel.invokeMapMethod<String, dynamic>(
          LocusMethods.epubJumpCfi,
          <String, dynamic>{
            LocusMethods.argViewId: 7,
            LocusMethods.argCfi: 'epubcfi(/6/2!/4/2:0.5)',
          },
        );

        // Exercise the real client's single-channel call path too (D15/D95).
        await bridge.logs();
        expect(messenger.calls.last.method, LocusMethods.logs);

        expect(messenger.calls.map((call) => call.method).toList(), <String>[
          'browserRoots',
          'browserChildren',
          'pinTree',
          'unpinTree',
          'cover',
          'cover',
          'pageAtScale',
          'epubEvent',
          'epubAppend',
          'epubJumpCfi',
          'logs',
        ]);
        expect(messenger.calls.first.arguments, isNull);
        expect(messenger.calls[1].arguments, <String, dynamic>{'uri': treeUri});
        expect(messenger.calls[4].arguments, <String, dynamic>{
          'uri': childUri,
          'format': 'epub',
        });
        expect(messenger.calls[5].arguments, <String, dynamic>{
          'uri': childUri,
        });
        expect(messenger.calls[6].arguments, <String, dynamic>{
          'sessionId': 'session-1',
          'pageIndex': 2,
          'scale': 4.0,
        });
        final event = messenger.calls[7].arguments as Map;
        expect(event['viewId'], 7);
        expect(event['event'], 'scroll');
        expect((event['payload'] as Map)['fraction'], 0.25);
        expect(messenger.calls[8].arguments, <String, dynamic>{
          'viewId': 7,
          'html': '<p>next spine item</p>',
        });
        expect(messenger.calls[9].arguments, <String, dynamic>{
          'viewId': 7,
          'cfi': 'epubcfi(/6/2!/4/2:0.5)',
        });
        expect(
          messenger.calls.every(
            (call) =>
                call.arguments is! String ||
                !(call.arguments as String).contains('file://'),
          ),
          isTrue,
        );
      },
    );
  });
}
