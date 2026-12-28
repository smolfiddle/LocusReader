import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:locus_reader/app.dart';
import 'package:locus_reader/core/contracts.dart';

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

Future<void> _tapText(WidgetTester tester, String text) async {
  await tester.tap(find.text(text).first, warnIfMissed: false);
  await tester.pumpAndSettle();
}

void main() {
  group('v1.3 bridge contract (D316/D317/D318)', () {
    test('frozen v1.3 method names and arg key', () {
      expect(
        <String>[
          LocusMethods.storageAccessStatus,
          LocusMethods.requestStorageAccess,
          LocusMethods.browserLocations,
          LocusMethods.argFormatHint,
        ],
        <String>[
          'storageAccessStatus',
          'requestStorageAccess',
          'browserLocations',
          'formatHint',
        ],
      );
    });

    test('StorageAccessStatus and BrowserLocation parse maps', () {
      final status = StorageAccessStatus.fromMap(<String, dynamic>{
        'supported': true,
        'granted': true,
      });
      expect(status.supported, isTrue);
      expect(status.granted, isTrue);
      final location = BrowserLocation.fromMap(<String, dynamic>{
        'kind': 'direct',
        'uri': _directRoot,
        'label': 'Internal storage',
        'removable': false,
      });
      expect(location.isDirect, isTrue);
      expect(location.label, 'Internal storage');
      expect(location.removable, isFalse);
    });

    test(
      'MethodChannelLocusBridge sends v1.3 methods and formatHint',
      () async {
        final messenger = TestWidgetsFlutterBinding.ensureInitialized()
            .defaultBinaryMessenger;
        final calls = <MethodCall>[];
        const channel = MethodChannel(LocusMethods.channel);
        messenger.setMockMethodCallHandler(channel, (MethodCall call) async {
          calls.add(call);
          return switch (call.method) {
            LocusMethods.storageAccessStatus => <String, dynamic>{
              'supported': true,
              'granted': false,
            },
            LocusMethods.requestStorageAccess => <String, dynamic>{
              'requested': true,
            },
            LocusMethods.browserLocations => <String, dynamic>{
              'locations': <Map<String, dynamic>>[
                <String, dynamic>{
                  'kind': 'folder',
                  'uri': _treeUri,
                  'label': 'Books',
                  'removable': false,
                },
              ],
            },
            LocusMethods.open => <String, dynamic>{
              'sessionId': 'session-1',
              'format': 'image_folder',
            },
            _ => <String, dynamic>{},
          };
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

        final bridge = MethodChannelLocusBridge();
        final status = await bridge.storageAccessStatus();
        expect(status.supported, isTrue);
        expect(status.granted, isFalse);
        expect(await bridge.requestStorageAccess(), isTrue);
        final locations = await bridge.browserLocations();
        expect(locations.single.kind, 'folder');
        expect(locations.single.label, 'Books');
        await bridge.open(
          'file:///storage/emulated/0/Pictures',
          formatHint: 'image_folder',
        );
        expect(
          calls.map((call) => call.method).toList(),
          containsAll(<String>[
            LocusMethods.storageAccessStatus,
            LocusMethods.requestStorageAccess,
            LocusMethods.browserLocations,
            LocusMethods.open,
          ]),
        );
        final openCall = calls.lastWhere(
          (call) => call.method == LocusMethods.open,
        );
        expect((openCall.arguments as Map)['formatHint'], 'image_folder');
      },
    );
  });

  group('v1.3 file manager UI (D316/D317)', () {
    testWidgets('Locations shows access card, storage roots, added folders', (
      WidgetTester tester,
    ) async {
      final bridge = FakeLocusBridge(
        pinnedFolders: const <PinnedFolder>[
          PinnedFolder(
            uri: _treeUri,
            label: 'Books',
            kind: 'saf_root',
            treeGrant: _treeUri,
          ),
        ],
      );
      await _pumpApp(tester, bridge);
      expect(find.text('Pinned folders'), findsOneWidget);
      await _tapText(tester, 'Browse files');

      expect(find.text('Files'), findsOneWidget);
      expect(find.text('File access is off'), findsOneWidget);
      expect(find.text('Allow file access'), findsOneWidget);
      expect(find.text('Books'), findsNothing);
      expect(find.text('Add folder'), findsOneWidget);

      await _tapText(tester, 'Allow file access');
      expect(bridge.calls, contains(LocusMethods.requestStorageAccess));

      bridge.storageAccess = const StorageAccessStatus(
        supported: true,
        granted: true,
      );
      bridge.locations.addAll(const <BrowserLocation>[
        BrowserLocation(
          kind: 'direct',
          uri: _directRoot,
          label: 'Internal storage',
          removable: false,
        ),
      ]);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(find.text('Internal storage'), findsOneWidget);
      expect(find.text('File access is off'), findsNothing);

      await tester.tap(find.bySemanticsLabel('Back to Recently read'));
      await tester.pumpAndSettle();
      await _tapText(tester, 'Pinned folders');
      expect(find.text('My Books'), findsNothing);
      expect(find.text('Books'), findsOneWidget);
    });

    testWidgets(
      'folder view sorts naturally, hides dotfiles, opens image folder and navigates breadcrumbs',
      (WidgetTester tester) async {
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
                uri: '$_directRoot/zeta',
                name: 'zeta',
                mime: 'vnd.android.document/directory',
                size: 0,
                isDir: true,
                enabled: true,
                format: 'directory',
              ),
              BrowserEntry(
                uri: '$_directRoot/Pictures',
                name: 'Pictures',
                mime: 'vnd.android.document/directory',
                size: 0,
                isDir: true,
                enabled: true,
                format: 'image_folder',
              ),
              BrowserEntry(
                uri: '$_directRoot/book10.epub',
                name: 'book10.epub',
                mime: 'application/epub+zip',
                size: 2048,
                isDir: false,
                enabled: true,
                format: 'epub',
              ),
              BrowserEntry(
                uri: '$_directRoot/book2.epub',
                name: 'book2.epub',
                mime: 'application/epub+zip',
                size: 1048576,
                isDir: false,
                enabled: true,
                format: 'epub',
              ),
              BrowserEntry(
                uri: '$_directRoot/.hidden',
                name: '.hidden',
                mime: 'application/octet-stream',
                size: 10,
                isDir: false,
                enabled: false,
                format: 'unsupported',
              ),
              BrowserEntry(
                uri: '$_directRoot/Locked.azw3',
                name: 'Locked.azw3',
                mime: 'application/x-azw3',
                size: 4096,
                isDir: false,
                enabled: false,
                format: 'azw3',
              ),
            ],
            '$_directRoot/Pictures': const <BrowserEntry>[
              BrowserEntry(
                uri: '$_directRoot/Pictures/01.jpg',
                name: '01.jpg',
                mime: 'image/jpeg',
                size: 4096,
                isDir: false,
                enabled: true,
                format: 'jpg',
              ),
            ],
          },
        );
        await _pumpApp(tester, bridge);
        await _tapText(tester, 'Browse files');
        await _tapText(tester, 'Internal storage');

        expect(find.text('.hidden'), findsNothing);
        expect(find.text('Locked.azw3'), findsOneWidget);
        expect(find.text('Folder'), findsOneWidget);
        expect(find.text('Image folder'), findsOneWidget);
        expect(find.textContaining('2.0 KB'), findsOneWidget);
        expect(find.textContaining('1.0 MB'), findsOneWidget);
        final picturesY = tester.getTopLeft(find.text('Pictures')).dy;
        final zetaY = tester.getTopLeft(find.text('zeta')).dy;
        final book2Y = tester.getTopLeft(find.text('book2.epub')).dy;
        final book10Y = tester.getTopLeft(find.text('book10.epub')).dy;
        expect(picturesY, lessThan(zetaY));
        expect(zetaY, lessThan(book2Y));
        expect(book2Y, lessThan(book10Y));

        await _tapText(tester, 'Pictures');
        expect(find.text('Open as image folder'), findsOneWidget);
        await _tapText(tester, 'Open as image folder');
        expect(bridge.lastOpenFormatHint, 'image_folder');
      },
    );

    testWidgets('back returns to parent, Locations, then Recently read', (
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
              uri: '$_directRoot/Books',
              name: 'Books',
              mime: 'vnd.android.document/directory',
              size: 0,
              isDir: true,
              enabled: true,
              format: 'directory',
            ),
          ],
          '$_directRoot/Books': const <BrowserEntry>[
            BrowserEntry(
              uri: '$_directRoot/Books/One.epub',
              name: 'One.epub',
              mime: 'application/epub+zip',
              size: 1024,
              isDir: false,
              enabled: true,
              format: 'epub',
            ),
          ],
        },
      );
      await _pumpApp(tester, bridge);
      await _tapText(tester, 'Browse files');
      await _tapText(tester, 'Internal storage');
      await _tapText(tester, 'Books');
      expect(find.text('One.epub'), findsOneWidget);
      expect(find.bySemanticsLabel('Breadcrumb Books'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Back to parent folder'));
      await tester.pumpAndSettle();
      expect(find.text('Books'), findsOneWidget);
      expect(find.text('One.epub'), findsNothing);

      await tester.tap(find.bySemanticsLabel('Back to Locations'));
      await tester.pumpAndSettle();
      expect(find.text('Internal storage'), findsOneWidget);
      expect(find.text('Add folder'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Back to Recently read'));
      await tester.pumpAndSettle();
      expect(find.text('Open a book'), findsOneWidget);
    });

    testWidgets('tapping an enabled file opens Reader with its URI', (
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
              uri: '$_directRoot/Tearmoon.epub',
              name: 'Tearmoon.epub',
              mime: 'application/epub+zip',
              size: 8192,
              isDir: false,
              enabled: true,
              format: 'epub',
            ),
          ],
        },
      );
      final controller = await _pumpApp(tester, bridge);
      await _tapText(tester, 'Browse files');
      await _tapText(tester, 'Internal storage');
      await _tapText(tester, 'Tearmoon.epub');
      expect(
        bridge.calls,
        contains('${LocusMethods.open}:$_directRoot/Tearmoon.epub'),
      );
      expect(controller.surface, LocusSurface.reader);
    });

    testWidgets(
      'Add folder grants, enters the added folder, and unpin calls bridge',
      (WidgetTester tester) async {
        final bridge = FakeLocusBridge(
          treeGrantValue: _treeUri,
          pinnedFolders: const <PinnedFolder>[
            PinnedFolder(
              uri: _treeUri,
              label: 'My Books',
              kind: 'saf_root',
              treeGrant: _treeUri,
            ),
          ],
          childrenByUri: <String, List<BrowserEntry>>{
            _treeUri: const <BrowserEntry>[
              BrowserEntry(
                uri: '$_treeUri/document/1',
                name: 'Quiet Book.epub',
                mime: 'application/epub+zip',
                size: 2048,
                isDir: false,
                enabled: true,
                format: 'epub',
              ),
            ],
          },
        );
        await _pumpApp(tester, bridge);
        await _tapText(tester, 'Browse files');
        await _tapText(tester, 'Add folder');
        expect(bridge.calls, contains(LocusMethods.takeTreeGrant));
        expect(find.text('My Books'), findsWidgets);
        expect(find.text('Quiet Book.epub'), findsOneWidget);

        await tester.tap(find.bySemanticsLabel('Back to Locations'));
        await tester.pumpAndSettle();
        await tester.tap(find.bySemanticsLabel('Back to Recently read'));
        await tester.pumpAndSettle();
        await _tapText(tester, 'Pinned folders');
        await tester.tap(find.bySemanticsLabel('Unpin folder My Books'));
        await tester.pumpAndSettle();
        expect(bridge.calls, contains('${LocusMethods.unpinFolder}:$_treeUri'));
      },
    );
  });
}
