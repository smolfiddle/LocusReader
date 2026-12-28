import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// D52/AC-81: golden SHA-256 sums of tool/fixtures.py standard-library output.
// Any change to fixture bytes must be an intentional regeneration of these constants.
const Map<String, String> goldenHashes = <String, String>{
  'images/page-01.png':
      '5db12b0fab76ab17e32cf1783ccd8da16438e5ffe5887e5c1506e15f60393ed5',
  'images/page-02.png':
      'b4f4194424bf2b9fe3eca29a438face95a5d30dfdd31354101293c2cadfd8cf1',
  'images/page-03.png':
      '8933a8e57b7aade1d2e560519034523c93e6708b0acaddbfca0ad71f5e52e437',
  'sample.cbz':
      'a76e0fe4c3c1133299ccb11e8b3f22ecd9abe463cf68c744b259f7208f422eca',
  'sample.epub':
      'fe5fa45f91fcfc1849fa11463caf7a884d128d4bc958cd8b8a9b7d56caf5031d',
  'sample.html':
      'b64ace6c6ed47b50ab7b87c695636b13a0865e773455a372e8f88892aa8608b3',
  'sample.md':
      'f090bb79adffe303e7557055d5184e29b259247c13811b5a4b918eca31a0a2ab',
  'sample.pdf':
      '74ed3ff1a54aa5cef9ae5fc090fad40aa50c2ebb5075e609adf7306b8ab40fc2',
  'sample.txt':
      '9e2f6138fbcb93e519cedad9401d5ab26da483a213a533b6768c8ba19270315c',
};

const Set<String> forbiddenBookExtensions = <String>{
  '.cbz',
  '.cbr',
  '.epub',
  '.pdf',
  '.png',
  '.jpg',
  '.jpeg',
  '.webp',
  '.gif',
};

// D52: launcher icons, bundled app assets, and curated UI screenshots are app
// resources and documentation, never book fixtures.
const Set<String> excludedResourcePrefixes = <String>{
  '.git/',
  '.dart_tool/',
  '.idea/',
  'build/',
  'android/app/src/main/res/',
  'assets/',
  'docs/images/',
};

Directory _repoRoot() {
  var dir = Directory.current;
  while (true) {
    if (File.fromUri(dir.uri.resolve('tool/fixtures.py')).existsSync() &&
        File.fromUri(dir.uri.resolve('pubspec.yaml')).existsSync()) {
      return dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      fail('Could not locate LocusReader root from ${Directory.current.path}');
    }
    dir = parent;
  }
}

Future<ProcessResult> _runGenerator(Directory outputDir) =>
    Process.run('python3', [
      File.fromUri(_repoRoot().uri.resolve('tool/fixtures.py')).path,
      outputDir.path,
    ]);

Map<String, String> _parseChecksums(String stdout) {
  final result = <String, String>{};
  for (final line in const LineSplitter().convert(stdout)) {
    if (line.trim().isEmpty) {
      continue;
    }
    final parts = line.split(RegExp(r'\s{2}'));
    expect(parts, hasLength(2), reason: 'Unexpected fixtures.py line: $line');
    result[parts[1]] = parts[0];
  }
  return result;
}

List<File> _repoFiles(Directory root) {
  final files = <File>[];
  for (final entity in root.listSync(recursive: true, followLinks: false)) {
    if (entity is! File) {
      continue;
    }
    final rel = entity.path
        .substring(root.path.length)
        .replaceAll(r'\', '/')
        .replaceFirst(RegExp(r'^/'), '');
    if (excludedResourcePrefixes.any(rel.startsWith)) {
      continue;
    }
    files.add(entity);
  }
  return files;
}

void main() {
  late Directory firstDir;
  late Directory secondDir;

  setUp(() async {
    firstDir = await Directory.systemTemp.createTemp('locus_fixtures_a_');
    secondDir = await Directory.systemTemp.createTemp('locus_fixtures_b_');
  });

  tearDown(() async {
    if (firstDir.existsSync()) {
      await firstDir.delete(recursive: true);
    }
    if (secondDir.existsSync()) {
      await secondDir.delete(recursive: true);
    }
  });

  test(
    'generated fixtures produce golden SHA-256 checksums (AC-81, D52)',
    () async {
      final result = await _runGenerator(firstDir);
      expect(result.exitCode, 0, reason: result.stderr as String?);
      expect(_parseChecksums(result.stdout as String), goldenHashes);
      for (final entry in goldenHashes.entries) {
        final file = File.fromUri(firstDir.uri.resolve(entry.key));
        expect(file.existsSync(), isTrue, reason: entry.key);
        expect(file.lengthSync(), greaterThan(0), reason: entry.key);
      }
    },
  );

  test(
    'generator bytes are deterministic between independent runs (D52)',
    () async {
      final first = await _runGenerator(firstDir);
      final second = await _runGenerator(secondDir);
      expect(first.exitCode, 0, reason: first.stderr as String?);
      expect(second.exitCode, 0, reason: second.stderr as String?);
      expect(second.stdout, first.stdout);
      for (final key in goldenHashes.keys) {
        expect(
          File.fromUri(secondDir.uri.resolve(key)).readAsBytesSync(),
          File.fromUri(firstDir.uri.resolve(key)).readAsBytesSync(),
          reason: key,
        );
      }
    },
  );

  test(
    'generated fixtures satisfy minimal valid format signatures (D52)',
    () async {
      final result = await _runGenerator(firstDir);
      expect(result.exitCode, 0, reason: result.stderr as String?);

      final png = File.fromUri(
        firstDir.uri.resolve('images/page-01.png'),
      ).readAsBytesSync();
      expect(png.sublist(0, 8), <int>[137, 80, 78, 71, 13, 10, 26, 10]);
      expect(utf8.decode(png.sublist(12, 16)), 'IHDR');

      final cbz = File.fromUri(
        firstDir.uri.resolve('sample.cbz'),
      ).readAsBytesSync();
      expect(cbz.sublist(0, 4), <int>[80, 75, 3, 4]);
      expect(utf8.decode(cbz, allowMalformed: true), contains('page-01.png'));
      expect(utf8.decode(cbz, allowMalformed: true), contains('page-03.png'));

      final epub = File.fromUri(
        firstDir.uri.resolve('sample.epub'),
      ).readAsBytesSync();
      expect(epub.sublist(0, 4), <int>[80, 75, 3, 4]);
      expect(
        utf8.decode(epub, allowMalformed: true),
        contains('application/epub+zip'),
      );
      expect(
        utf8.decode(epub, allowMalformed: true),
        contains('META-INF/container.xml'),
      );
      expect(
        utf8.decode(epub, allowMalformed: true),
        contains('OEBPS/content.opf'),
      );
      expect(
        utf8.decode(epub, allowMalformed: true),
        contains('OEBPS/chapter1.xhtml'),
      );

      final pdf = utf8.decode(
        File.fromUri(firstDir.uri.resolve('sample.pdf')).readAsBytesSync(),
      );
      expect(pdf, startsWith('%PDF-1.4\n'));
      expect(pdf, contains('/Type /Catalog'));
      expect(pdf, contains('startxref\n'));
      expect(pdf.trimRight(), endsWith('%%EOF'));

      expect(
        utf8.decode(
          File.fromUri(firstDir.uri.resolve('sample.txt')).readAsBytesSync(),
        ),
        contains('Chapter 1'),
      );
      expect(
        utf8.decode(
          File.fromUri(firstDir.uri.resolve('sample.html')).readAsBytesSync(),
        ),
        contains('<!doctype html>'),
      );
      expect(
        utf8.decode(
          File.fromUri(firstDir.uri.resolve('sample.md')).readAsBytesSync(),
        ),
        startsWith('# Locus Reader Fixture'),
      );
    },
  );

  test(
    'no binary book fixtures are committed in the repository (AC-82, D52)',
    () async {
      final root = _repoRoot();
      final generatedNames = goldenHashes.keys
          .map((path) => path.split('/').last)
          .toSet();
      final offenders = <String>[];
      for (final file in _repoFiles(root)) {
        final rel = file.path
            .substring(root.path.length)
            .replaceAll(r'\', '/')
            .replaceFirst(RegExp(r'^/'), '');
        final lower = rel.toLowerCase();
        if (forbiddenBookExtensions.any(lower.endsWith) ||
            generatedNames.contains(lower.split('/').last)) {
          offenders.add(rel);
        }
      }
      expect(
        offenders,
        isEmpty,
        reason: 'Binary book fixtures found: $offenders',
      );
    },
  );

  test('test sources contain no embedded binary book payloads (AC-82)', () {
    final testDir = Directory.fromUri(_repoRoot().uri.resolve('test/'));
    // D52: block embedded book bytes (ZIP/PDF/PNG headers) in test sources.
    // MIME strings and the 1x1 PNG pixel used by the in-memory bridge double
    // are not book payloads.
    const markers = <String>['iVBORw0KGgo', 'UEsDB', 'JVBERi0'];
    final offenders = <String>[];
    for (final file in testDir.listSync(recursive: true)) {
      final name = file.uri.pathSegments.last;
      if (file is! File ||
          name == 'fixtures_test.dart' ||
          name == 'fake_locus_bridge.dart') {
        continue;
      }
      final text = file.readAsStringSync();
      for (final marker in markers) {
        if (text.contains(marker)) {
          offenders.add('${file.path}: $marker');
        }
      }
    }
    expect(offenders, isEmpty, reason: 'Embedded fixture payloads: $offenders');
  });
}
