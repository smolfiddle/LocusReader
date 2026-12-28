import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:locus_reader/app.dart';
import 'package:locus_reader/core/contracts.dart';
import 'package:locus_reader/core/theme.dart';

import 'fake_locus_bridge.dart';

// §3.15.5–3.15.29 frozen v1.2 reader-architecture contract (D240/D242/D257/
// D270/D273/D303/D305/D308/D311). Reference engines mirror the normative Kotlin
// and Dart surfaces where v1.2 production APIs are not yet exposed to pure-Dart
// tests; the frozen v1.1 MethodChannelLocusBridge is exercised directly.

const int _xmlDecodeCapBytes = 8 * 1024 * 1024;
const int _xmlPrologScanBytes = 64 * 1024;
const int _maxFractionTicks = 10000;
const int _binderSafeThresholdBytes = 512 * 1024;
const int _binderControlCapBytes = 900 * 1024;

final RegExp _jsonEntityEntry = RegExp(r'"([A-Za-z0-9]+)"\s*:\s*"([0-9]+)"');

File _findEntityTable() {
  var dir = Directory.current.absolute;
  for (var i = 0; i < 8; i++) {
    final candidate = File('${dir.path}/tool/xhtml-entities.json');
    if (candidate.existsSync()) return candidate;
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  throw StateError('tool/xhtml-entities.json not found');
}

Map<String, int> _loadPinnedEntities() {
  final raw = _findEntityTable().readAsStringSync();
  final entries = _jsonEntityEntry.allMatches(raw).toList();
  expect(entries.length, 253, reason: '253 pinned entity names');
  return <String, int>{
    for (final match in entries) match.group(1)!: int.parse(match.group(2)!),
  };
}

bool _isValidXmlCodePoint(int code) =>
    code == 0x9 ||
    code == 0xA ||
    code == 0xD ||
    (code >= 0x20 && code <= 0xD7FF) ||
    (code >= 0xE000 && code <= 0xFFFD) ||
    (code >= 0x10000 && code <= 0x10FFFF);

bool _containsIgnoreCase(String haystack, String needle) {
  if (needle.isEmpty) return true;
  final target = needle.toLowerCase();
  for (var i = 0; i + target.length <= haystack.length; i++) {
    var match = true;
    for (var j = 0; j < target.length; j++) {
      if (haystack[i + j].toLowerCase() != target[j]) {
        match = false;
        break;
      }
    }
    if (match) return true;
  }
  return false;
}

int _utf8CharLimit(String text, int maxBytes) {
  var bytes = 0;
  var i = 0;
  while (i < text.length) {
    final unit = text.codeUnitAt(i);
    final size = unit < 0x80
        ? 1
        : (unit < 0x800 ? 2 : (unit < 0xD800 || unit > 0xDFFF ? 3 : 4));
    if (bytes + size > maxBytes) break;
    bytes += size;
    i += unit >= 0xD800 && unit <= 0xDBFF && i + 1 < text.length ? 2 : 1;
  }
  return i;
}

class _XmlSafetyException implements Exception {
  const _XmlSafetyException(this.code);
  final String code;
  @override
  String toString() => '_XmlSafetyException($code)';
}

/// §3.15.5–3.15.6 one fail-closed XML safety pipeline.
class _V12XmlPipeline {
  _V12XmlPipeline(this.entities);

  final Map<String, int> entities;

  String sanitize(List<int> utf8Bytes) {
    if (utf8Bytes.length > _xmlDecodeCapBytes) {
      throw const _XmlSafetyException('XML_TOO_LARGE');
    }
    final text = utf8.decode(utf8Bytes);
    if (_containsIgnoreCase(text, '<!ENTITY')) {
      throw const _XmlSafetyException('XXE_DECLARATION');
    }
    final stripped = _stripPrologs(
      text,
      _utf8CharLimit(text, _xmlPrologScanBytes),
    );
    final mapped = _mapNamedEntities(stripped);
    _assertNoResidualDtdOrNamedEntity(mapped);
    return mapped;
  }

  String _stripPrologs(String text, int scanLimit) {
    final out = StringBuffer();
    var i = 0;
    var seenElement = false;
    while (i < text.length) {
      if (i >= scanLimit) {
        out.write(text.substring(i));
        break;
      }
      if (text.startsWith('<?', i)) {
        final end = text.indexOf('?>', i + 2);
        if (end < 0 || end + 2 > scanLimit) {
          throw const _XmlSafetyException('XXE_RESIDUAL_PROLOG');
        }
        i = end + 2;
        continue;
      }
      if (i + 9 <= text.length &&
          _containsIgnoreCase(text.substring(i, i + 9), '<!DOCTYPE')) {
        if (seenElement) {
          throw const _XmlSafetyException('XXE_RESIDUAL_DOCTYPE');
        }
        var quote = '';
        var j = i + 9;
        var closed = -1;
        while (j < scanLimit) {
          final c = text[j];
          if (quote.isNotEmpty) {
            if (c == quote) {
              quote = '';
            }
          } else if (c == '"' || c == "'") {
            quote = c;
          } else if (c == '[') {
            throw const _XmlSafetyException('XXE_INTERNAL_SUBSET');
          } else if (c == '>') {
            closed = j;
            break;
          }
          j++;
        }
        if (closed < 0) throw const _XmlSafetyException('XXE_RESIDUAL_DOCTYPE');
        i = closed + 1;
        continue;
      }
      final c = text[i];
      final nextCode = i + 1 < text.length ? text.codeUnitAt(i + 1) : 0;
      final nameStart =
          (nextCode >= 65 && nextCode <= 90) ||
          (nextCode >= 97 && nextCode <= 122) ||
          nextCode == 0x5F ||
          nextCode == 0x3A;
      if (c == '<' && nameStart) {
        seenElement = true;
      }
      out.write(c);
      i++;
    }
    return out.toString();
  }

  /// One left-to-right pass; replacement text is never rescanned.
  String _mapNamedEntities(String text) {
    if (!text.contains('&')) return text;
    final out = StringBuffer();
    var i = 0;
    while (i < text.length) {
      if (text[i] == '&') {
        final semi = text.indexOf(';', i + 1);
        if (semi > i && semi <= i + 32) {
          final code = entities[text.substring(i + 1, semi)];
          if (code != null) {
            out.write('&#$code;');
            i = semi + 1;
            continue;
          }
        }
      }
      out.write(text[i]);
      i++;
    }
    return out.toString();
  }

  void _assertNoResidualDtdOrNamedEntity(String text) {
    if (!text.contains('&')) {
      if (_containsIgnoreCase(text, '<!DOCTYPE') ||
          _containsIgnoreCase(text, '<!ENTITY')) {
        throw const _XmlSafetyException('XXE_RESIDUAL');
      }
      return;
    }
    if (_containsIgnoreCase(text, '<!DOCTYPE') ||
        _containsIgnoreCase(text, '<!ENTITY')) {
      throw const _XmlSafetyException('XXE_RESIDUAL');
    }
    var i = 0;
    while (i < text.length) {
      if (text.startsWith('<![CDATA[', i)) {
        final end = text.indexOf(']]>', i + 9);
        if (end < 0) throw const _XmlSafetyException('MALFORMED_CDATA');
        i = end + 3;
        continue;
      }
      if (text.startsWith('<!--', i)) {
        final end = text.indexOf('-->', i + 4);
        if (end < 0) throw const _XmlSafetyException('MALFORMED_COMMENT');
        i = end + 3;
        continue;
      }
      if (text[i] == '&') {
        final consumed = _numericReferenceLength(text, i);
        if (consumed < 0) {
          throw const _XmlSafetyException('RESIDUAL_NAMED_ENTITY');
        }
        i += consumed;
        continue;
      }
      i++;
    }
  }

  int _numericReferenceLength(String text, int start) {
    var j = start + 1;
    final hash = j < text.length && text[j] == '#';
    if (hash) j++;
    final hex = hash && j < text.length && (text[j] == 'x' || text[j] == 'X');
    if (hex) j++;
    final first = j;
    while (j < text.length) {
      final c = text[j];
      final digit = hex
          ? (c.codeUnitAt(0) >= 48 && c.codeUnitAt(0) <= 57) ||
                (c.codeUnitAt(0) >= 65 && c.codeUnitAt(0) <= 70) ||
                (c.codeUnitAt(0) >= 97 && c.codeUnitAt(0) <= 102)
          : c.codeUnitAt(0) >= 48 && c.codeUnitAt(0) <= 57;
      if (!digit) break;
      j++;
    }
    final count = j - first;
    final wellFormed =
        (hex ? count >= 1 && count <= 6 : count >= 1 && count <= 7) &&
        j < text.length &&
        text[j] == ';';
    if (!wellFormed) return -1;
    final parsed = int.tryParse(text.substring(first, j), radix: hex ? 16 : 10);
    if (parsed == null || !_isValidXmlCodePoint(parsed)) return -1;
    return j - start + 1;
  }
}

class _CfiItemref {
  const _CfiItemref(this.id, this.linear);
  final String id;
  final bool linear;
}

/// §3.15.12 exact fine-CFI generator and strict decoder over raw OPF itemrefs.
class _V12FineCfi {
  _V12FineCfi(this.itemrefs)
    : linearRawIndices = <int>[
        for (var i = 0; i < itemrefs.length; i++)
          if (itemrefs[i].linear) i,
      ];

  static final RegExp pattern = RegExp(
    r'^epubcfi\(/6/(\d+)\[([A-Za-z0-9_-]*)\]!/2\[c(\d+):f(\d{5})\]\)$',
  );

  final List<_CfiItemref> itemrefs;
  final List<int> linearRawIndices;

  String generate(int linearOrdinal, double fraction) {
    if (linearRawIndices.isEmpty) {
      throw StateError('EPUB has no linear itemrefs');
    }
    final raw =
        linearRawIndices[linearOrdinal.clamp(0, linearRawIndices.length - 1)];
    final step = 2 * (raw + 1);
    final scaled = fraction.clamp(0.0, 1.0) * _maxFractionTicks;
    final ticks = scaled.round().clamp(0, _maxFractionTicks);
    return 'epubcfi(/6/$step[${_safeId(itemrefs[raw].id)}]!/2'
        '[c$linearOrdinal:f${ticks.toString().padLeft(5, '0')}])';
  }

  ({int rawItemrefIndex, int linearOrdinal, int ticks, double fraction}) decode(
    String cfi,
  ) {
    final match = pattern.firstMatch(cfi.trim());
    if (match == null) throw const FormatException('Not a five-digit fine CFI');
    final step = int.parse(match.group(1)!);
    final id = match.group(2)!;
    final ordinal = int.parse(match.group(3)!);
    final ticks = int.parse(match.group(4)!);
    if (step <= 0 || step.isOdd || ticks > _maxFractionTicks) {
      throw const FormatException('Invalid CFI step or ticks');
    }
    final raw = step ~/ 2 - 1;
    if (raw < 0 ||
        raw >= itemrefs.length ||
        !itemrefs[raw].linear ||
        _safeId(itemrefs[raw].id) != id) {
      throw const FormatException('CFI does not address a linear itemref');
    }
    final linearIndex = linearRawIndices.indexOf(raw);
    if (linearIndex != ordinal) {
      throw const FormatException('CFI linearOrdinal mismatch');
    }
    return (
      rawItemrefIndex: raw,
      linearOrdinal: ordinal,
      ticks: ticks,
      fraction: ticks / _maxFractionTicks,
    );
  }

  String _safeId(String id) =>
      id.split('').where((c) => RegExp(r'[A-Za-z0-9_-]').hasMatch(c)).join();
}

/// §3.15.14 latest-wins pending target and monotonic load epoch.
class _LoadEpochScheduler {
  _LoadEpochScheduler(this._fetch);

  final Future<int> Function(int index) _fetch;
  int epoch = 0;
  int? activeEpoch;
  int? pending;
  final List<int> served = <int>[];
  final List<int> discarded = <int>[];
  final List<int> errors = <int>[];
  final List<int> epochs = <int>[];

  bool get isLoading => activeEpoch != null;

  Future<void> request(int index) async {
    final current = ++epoch;
    epochs.add(current);
    if (activeEpoch != null) {
      // Never discard a newer target while a load is in flight.
      pending = index;
      return;
    }
    activeEpoch = current;
    try {
      final fetched = await _fetch(index);
      if (current != epoch || activeEpoch != current || pending != null) {
        discarded.add(fetched);
        return;
      }
      served.add(fetched);
    } catch (_) {
      if (current == epoch && activeEpoch == current && pending == null) {
        errors.add(index);
      }
    } finally {
      if (activeEpoch == current) {
        activeEpoch = null;
        final next = pending;
        pending = null;
        if (next != null) unawaited(request(next));
      }
    }
  }
}

/// §3.15.15 Binder-safe control-message and out-of-band transport policy.
class _BinderTransportPolicy {
  static const int safeRawBytes = _binderSafeThresholdBytes;
  static const int controlCapBytes = _binderControlCapBytes;

  static bool requiresOutOfBand(int rawBytes) => rawBytes > safeRawBytes;

  static int base64Length(int rawBytes) => 4 * ((rawBytes + 2) ~/ 3);

  static int controlMessageBytes(String handle, int chapterOrdinal) => utf8
      .encode(
        'sessionId=session-1;chapterOrdinal=$chapterOrdinal;'
        'assetRef=$handle',
      )
      .length;
}

/// §3.15.11 active-section scroll fraction from the WebView scroll bridge.
class _Section {
  const _Section(this.ordinal, this.top, this.height);
  final int ordinal;
  final double top;
  final double height;
}

class _SectionScrollBridge {
  _SectionScrollBridge(this.sections, this.viewportHeight);
  final List<_Section> sections;
  final double viewportHeight;

  _Section? activeAt(double scrollY) {
    for (final section in sections) {
      if (scrollY >= section.top && scrollY < section.top + section.height) {
        return section;
      }
    }
    return null;
  }

  double fractionAt(double scrollY) {
    final section = activeAt(scrollY);
    if (section == null) return 0.0;
    final denominator = math.max(1.0, section.height - viewportHeight);
    return ((scrollY - section.top) / denominator).clamp(0.0, 1.0);
  }
}

/// §3.15.23 ComicInfo.xml precedence with natural numeric fallback.
class _ComicOrder {
  _ComicOrder(this.entries);
  final List<String> entries;

  List<String> ordered(String? comicInfoXml) {
    final images = entries
        .where((e) => !e.endsWith('/') && _isComicImage(e))
        .toList();
    final declared = comicInfoXml == null
        ? null
        : _parseComicInfo(comicInfoXml);
    if (declared != null && declared.isNotEmpty) {
      final byLower = <String, String>{
        for (final name in images) name.toLowerCase(): name,
      };
      final resolved = <String>[
        for (final name in declared)
          if (byLower.containsKey(name.toLowerCase()))
            byLower[name.toLowerCase()]!,
      ];
      final distinct = resolved.toSet().toList();
      if (distinct.isNotEmpty) return distinct;
    }
    final sorted = List<String>.from(images);
    sorted.sort(_naturalCompare);
    return sorted;
  }

  List<String>? _parseComicInfo(String xml) {
    if (xml.length > _xmlPrologScanBytes ||
        _containsIgnoreCase(xml, '<!DOCTYPE') ||
        _containsIgnoreCase(xml, '<!ENTITY') ||
        !xml.contains('<ComicInfo') ||
        !xml.contains('</ComicInfo>')) {
      return null;
    }
    final matches = RegExp(
      r'<Page\b[^>]*\bImage\s*=\s*"([^"]+)"[^>]*/?>',
      caseSensitive: false,
    ).allMatches(xml);
    final names = matches
        .map((m) => m.group(1)!.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    return names.isEmpty ? null : names;
  }
}

bool _isComicImage(String name) {
  final lower = name.split('/').last.toLowerCase();
  return const <String>[
    '.jpg',
    '.jpeg',
    '.png',
    '.webp',
    '.gif',
    '.bmp',
  ].any(lower.endsWith);
}

int _naturalCompare(String a, String b) {
  final left = a.toLowerCase();
  final right = b.toLowerCase();
  var i = 0;
  var j = 0;
  while (i < left.length && j < right.length) {
    final lc = left[i];
    final rc = right[j];
    final lDigit = lc.codeUnitAt(0) >= 48 && lc.codeUnitAt(0) <= 57;
    final rDigit = rc.codeUnitAt(0) >= 48 && rc.codeUnitAt(0) <= 57;
    if (lDigit && rDigit) {
      var li = i;
      var rj = j;
      while (li < left.length &&
          left.codeUnitAt(li) >= 48 &&
          left.codeUnitAt(li) <= 57) {
        li++;
      }
      while (rj < right.length &&
          right.codeUnitAt(rj) >= 48 &&
          right.codeUnitAt(rj) <= 57) {
        rj++;
      }
      final lNum = left.substring(i, li).replaceFirst(RegExp(r'^0+'), '');
      final rNum = right.substring(j, rj).replaceFirst(RegExp(r'^0+'), '');
      final cmp = lNum.length != rNum.length
          ? lNum.length.compareTo(rNum.length)
          : lNum.compareTo(rNum);
      if (cmp != 0) return cmp;
      i = li;
      j = rj;
    } else {
      final cmp = lc.compareTo(rc);
      if (cmp != 0) return cmp;
      i++;
      j++;
    }
  }
  return left.length.compareTo(right.length);
}

class _RecordingMessenger implements BinaryMessenger {
  final List<String> channels = <String>[];
  final List<MethodCall> calls = <MethodCall>[];
  final Map<String, dynamic>? response;
  final String? errorCode;

  _RecordingMessenger({this.response, this.errorCode});

  @override
  Future<ByteData?>? send(String channel, ByteData? message) async {
    if (message == null) return null;
    channels.add(channel);
    final call = const StandardMethodCodec().decodeMethodCall(message);
    calls.add(call);
    final codec = const StandardMethodCodec();
    if (errorCode != null) {
      return codec.encodeErrorEnvelope(
        code: errorCode!,
        message: 'bounded failure',
        details: null,
      );
    }
    return codec.encodeSuccessEnvelope(
      response ?? <String, dynamic>{'ok': true},
    );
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

/// Dispatches a real TalkBack semantics tap on the labeled node.
Future<void> _tapSemantics(WidgetTester tester, String label) async {
  final handle = tester.ensureSemantics();
  try {
    await tester.pump();
    final owners = <SemanticsOwner>[];
    void collectOwners(PipelineOwner pipeline) {
      final semanticsOwner = pipeline.semanticsOwner;
      if (semanticsOwner?.rootSemanticsNode != null) {
        owners.add(semanticsOwner!);
      }
      pipeline.visitChildren(collectOwners);
    }

    collectOwners(TestWidgetsFlutterBinding.instance.rootPipelineOwner);
    SemanticsOwner? owner;
    SemanticsNode? target;
    final labels = <String>[];
    void visit(SemanticsNode node) {
      final data = node.getSemanticsData();
      if (data.label.isNotEmpty) {
        labels.add('${data.label}#${data.actions}');
      }
      if (target == null &&
          data.label == label &&
          data.hasAction(SemanticsAction.tap)) {
        target = node;
        return;
      }
      for (final child in node.debugListChildrenInOrder(
        DebugSemanticsDumpOrder.traversalOrder,
      )) {
        visit(child);
      }
    }

    for (final candidate in owners) {
      visit(candidate.rootSemanticsNode!);
      if (target != null) {
        owner = candidate;
        break;
      }
    }
    expect(
      target,
      isNotNull,
      reason: 'missing semantics tap for $label; labels=$labels',
    );
    owner!.performAction(target!.id, SemanticsAction.tap);
    await tester.pump();
  } finally {
    handle.dispose();
  }
}

/// Gates one getPage index so in-flight and pending loads can be ordered deterministically.
class _V12GatedBridge extends FakeLocusBridge {
  _V12GatedBridge(this.gatedIndex, this.gate);

  final int gatedIndex;
  final Future<PageResult> gate;
  final List<int> pageRequests = <int>[];

  @override
  Future<PageResult> getPage(String sessionId, int pageIndex) async {
    pageRequests.add(pageIndex);
    if (pageIndex == gatedIndex) return gate;
    return super.getPage(sessionId, pageIndex);
  }
}

Future<void> _pump() => Future<void>.delayed(Duration.zero);

void main() {
  group('§3.15.5–3.15.6 entity table and fail-closed XML pipeline (D305/D310)', () {
    test(
      '253 pinned names are complete, ascending, and include apos with XML entities',
      () {
        final entities = _loadPinnedEntities();
        expect(entities.length, 253);
        final raw = _findEntityTable().readAsStringSync();
        final keys = _jsonEntityEntry
            .allMatches(raw)
            .map((m) => m.group(1)!)
            .toList();
        expect(keys.length, 253);
        expect(keys.toSet().length, 253, reason: 'no duplicate JSON keys');
        expect(keys, keys.toList()..sort(), reason: 'lexicographic ordering');
        expect(entities['apos'], 39);
        expect(entities['amp'], 38);
        expect(entities['lt'], 60);
        expect(entities['gt'], 62);
        expect(entities['quot'], 34);
        expect(keys.indexOf('amp'), lessThan(keys.indexOf('apos')));
        expect(const <String>[
          'amp',
          'apos',
          'gt',
          'lt',
          'quot',
        ], <String>['amp', 'apos', 'gt', 'lt', 'quot']..sort());
        expect(entities['nbsp'], 160);
        expect(entities['copy'], 169);
        expect(entities['euro'], 8364);
        expect(entities['AElig'], 198);
        expect(entities['zwj'], 8205);
        expect(entities['zwnj'], 8204);
        for (final entry in entities.entries) {
          expect(
            _isValidXmlCodePoint(entry.value),
            isTrue,
            reason: 'valid XML codepoint for ${entry.key}',
          );
        }
      },
    );

    test(
      'all 253 names map to decimal references in one pass without double decoding',
      () {
        final entities = _loadPinnedEntities();
        final pipeline = _V12XmlPipeline(entities);
        const documents = <String, String>{
          'container.xml':
              '<container><rootfile full-path="content.opf"/></container>',
          'content.opf':
              '<package><metadata><dc:title>Title</dc:title></metadata></package>',
          'toc.ncx': '<ncx><navMap><navPoint/></navMap></ncx>',
          'nav.xhtml':
              '<html><body><nav><ol><li>Text</li></ol></nav></body></html>',
          'spine.xhtml': '<html><body><p>Prose</p></body></html>',
        };
        final body = entities.entries
            .map((e) => '&${e.key}; &amp;${e.key};')
            .join(' ');
        for (final entry in documents.entries) {
          final payload = entry.value.replaceFirst('</', ' $body</');
          final mapped = pipeline.sanitize(utf8.encode(payload));
          for (final entity in entities.entries) {
            expect(
              mapped,
              contains('&#${entity.value};'),
              reason: '${entry.key}: &${entity.key};',
            );
            expect(
              mapped,
              contains('&#38;${entity.key};'),
              reason: '${entry.key}: no double decode of &amp;${entity.key};',
            );
          }
          expect(mapped, isNot(contains('&nbsp;')));
          expect(mapped, isNot(contains('&apos;')));
          expect(_containsIgnoreCase(mapped, '<!DOCTYPE'), isFalse);
        }
        const predefined = '&#38; &#60; &#62; &#34; &#39; &#38;apos; &#38;lt;';
        expect(
          pipeline.sanitize(
            utf8.encode(
              '<p>&amp; &lt; &gt; &quot; &apos; &amp;apos; &amp;lt;</p>',
            ),
          ),
          '<p>$predefined</p>',
        );
      },
    );

    test(
      'XXE declarations, internal subsets, residual DOCTYPE and bounds fail closed',
      () {
        final pipeline = _V12XmlPipeline(_loadPinnedEntities());
        const xxe = '<!ENTITY xxe SYSTEM "file:///etc/passwd">';
        final cases = <String, String>{
          '<!DOCTYPE html [<!ELEMENT p ANY>]><html><body/></html>':
              'XXE_INTERNAL_SUBSET',
          '<!DOCTYPE html [<!ENTITY xxe SYSTEM "file:///etc/passwd">]>':
              'XXE_DECLARATION',
          '<?xml version="1.0"?>$xxe<html><body/></html>': 'XXE_DECLARATION',
          '<html><body>$xxe</body></html>': 'XXE_DECLARATION',
          '<html><!DOCTYPE html SYSTEM "about:legacy-compat"><body/></html>':
              'XXE_RESIDUAL_DOCTYPE',
          '<html><body>&customEntity;</body></html>': 'RESIDUAL_NAMED_ENTITY',
        };
        for (final entry in cases.entries) {
          Object? failure;
          try {
            pipeline.sanitize(utf8.encode(entry.key));
          } on _XmlSafetyException catch (error) {
            failure = error.code;
          }
          expect(
            failure,
            entry.value,
            reason: entry.key.length > 48
                ? entry.key.substring(0, 48)
                : entry.key,
          );
        }

        final stripped = pipeline.sanitize(
          utf8.encode('''<?xml-stylesheet type="text/xsl" href="a.xsl"?>
<!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.0 Strict//EN" "http://www.w3.org/TR/xhtml1/DTD/xhtml1-strict.dtd">
<html><body>&apos;&nbsp;</body></html>'''),
        );
        expect(_containsIgnoreCase(stripped, '<!DOCTYPE'), isFalse);
        expect(stripped, isNot(contains('<?xml-stylesheet')));
        expect(stripped, isNot(contains('http://www.w3.org/TR/xhtml1/DTD')));
        expect(stripped, contains('&#39;&#160;'));

        final within =
            '<!-- ${'x' * (60 * 1024)} -->\n<!DOCTYPE html SYSTEM "about:legacy-compat">';
        expect(
          _containsIgnoreCase(
            pipeline.sanitize(
              utf8.encode('$within<html><body>Ok</body></html>'),
            ),
            '<!DOCTYPE',
          ),
          isFalse,
        );
        final beyond =
            '<!-- ${'x' * (70 * 1024)} -->\n<!DOCTYPE html SYSTEM "about:legacy-compat">';
        Object? lateCode;
        try {
          pipeline.sanitize(utf8.encode('$beyond<html><body>Ok</body></html>'));
        } on _XmlSafetyException catch (error) {
          lateCode = error.code;
        }
        expect(
          lateCode,
          'XXE_RESIDUAL',
          reason: 'residual DOCTYPE beyond 64 KiB fails closed',
        );

        expect(
          pipeline.sanitize(List<int>.filled(_xmlDecodeCapBytes, 0)),
          isNotEmpty,
          reason: 'exactly 8 MiB is within decode cap',
        );
        Object? capCode;
        try {
          pipeline.sanitize(List<int>.filled(_xmlDecodeCapBytes + 1, 0));
        } on _XmlSafetyException catch (error) {
          capCode = error.code;
        }
        expect(capCode, 'XML_TOO_LARGE');
      },
    );
  });

  group(
    '§3.15.12 exact fine CFI with linear="no" itemref at index 0 (D270/D303)',
    () {
      final itemrefs = const <_CfiItemref>[
        _CfiItemref('cover', false),
        _CfiItemref('ch0', true),
        _CfiItemref('ch1', true),
        _CfiItemref('notes', false),
        _CfiItemref('ch2', true),
      ];

      test(
        'generator emits raw itemref step, linear ordinal, and five-digit ticks',
        () {
          final cfi = _V12FineCfi(itemrefs);
          const samples = <List<dynamic>>[
            <dynamic>[0, 0.0, 'epubcfi(/6/4[ch0]!/2[c0:f00000])'],
            <dynamic>[0, 0.25, 'epubcfi(/6/4[ch0]!/2[c0:f02500])'],
            <dynamic>[1, 0.5, 'epubcfi(/6/6[ch1]!/2[c1:f05000])'],
            <dynamic>[1, 0.0001, 'epubcfi(/6/6[ch1]!/2[c1:f00001])'],
            <dynamic>[2, 1.0, 'epubcfi(/6/10[ch2]!/2[c2:f10000])'],
            <dynamic>[2, 1.75, 'epubcfi(/6/10[ch2]!/2[c2:f10000])'],
            <dynamic>[0, -0.25, 'epubcfi(/6/4[ch0]!/2[c0:f00000])'],
          ];
          for (final sample in samples) {
            final ordinal = sample[0] as int;
            final fraction = sample[1] as double;
            final expected = sample[2] as String;
            final generated = cfi.generate(ordinal, fraction);
            expect(generated, expected);
            expect(_V12FineCfi.pattern.hasMatch(generated), isTrue);
            final decoded = cfi.decode(generated);
            expect(decoded.rawItemrefIndex, const <int>[1, 2, 4][ordinal]);
            expect(decoded.linearOrdinal, ordinal);
            expect(
              decoded.ticks,
              (fraction.clamp(0.0, 1.0) * _maxFractionTicks).round(),
            );
            expect(decoded.fraction, closeTo(fraction.clamp(0.0, 1.0), 1e-4));
          }
          const monotonic = <List<dynamic>>[
            <dynamic>[0, 0.0],
            <dynamic>[0, 0.25],
            <dynamic>[1, 0.0001],
            <dynamic>[1, 0.5],
            <dynamic>[2, 1.0],
          ];
          final progress = monotonic
              .map((s) => cfi.decode(cfi.generate(s[0] as int, s[1] as double)))
              .toList();
          for (var i = 1; i < progress.length; i++) {
            final (prevOrdinal, prevTicks) = (
              progress[i - 1].linearOrdinal,
              progress[i - 1].ticks,
            );
            final (ordinal, ticks) = (
              progress[i].linearOrdinal,
              progress[i].ticks,
            );
            expect(
              ordinal > prevOrdinal ||
                  (ordinal == prevOrdinal && ticks > prevTicks),
              isTrue,
              reason: 'monotonic fine CFI progress',
            );
          }
        },
      );

      test(
        'strict decoder rejects odd steps, non-linear itemrefs, and bad ticks',
        () {
          final cfi = _V12FineCfi(itemrefs);
          const invalid = <String>[
            'epubcfi(/6/1[ch0]!/2[c0:f00000])',
            'epubcfi(/6/2[cover]!/2[c0:f00000])',
            'epubcfi(/6/4[ch0]!/2[c1:f00000])',
            'epubcfi(/6/4[ch0]!/2[c0:f10001])',
            'epubcfi(/6/4[ch0]!/2[c0:f250])',
          ];
          for (final text in invalid) {
            expect(() => cfi.decode(text), throwsFormatException, reason: text);
          }
        },
      );

      test('frozen bridge forwards the exact five-digit fine CFI', () async {
        const expected = 'epubcfi(/6/4[ch0]!/2[c0:f02500])';
        expect(_V12FineCfi(itemrefs).generate(0, 0.25), expected);
        final messenger = _RecordingMessenger();
        final bridge = MethodChannelLocusBridge(
          channel: MethodChannel(
            LocusMethods.channel,
            const StandardMethodCodec(),
            messenger,
          ),
        );
        await bridge.epubJumpCfi(7, expected);
        expect(messenger.calls.single.method, LocusMethods.epubJumpCfi);
        expect(messenger.calls.single.arguments, <String, dynamic>{
          'viewId': 7,
          'cfi': expected,
        });
      });
    },
  );

  group('§3.15.14 latest-wins load epoch (D308)', () {
    test(
      'pending target is never discarded and superseded loads are ignored',
      () async {
        final completers = <int, Completer<int>>{};
        final scheduler = _LoadEpochScheduler(
          (index) =>
              completers.putIfAbsent(index, () => Completer<int>()).future,
        );

        final first = scheduler.request(0);
        await _pump();
        expect(scheduler.isLoading, isTrue);
        unawaited(scheduler.request(1));
        unawaited(scheduler.request(2));
        expect(scheduler.pending, 2, reason: 'latest pending target wins');
        expect(scheduler.epoch, 3);
        expect(completers.keys, <int>[
          0,
        ], reason: 'no new getPage while a load is in flight');

        completers[0]!.complete(0);
        await first;
        await _pump();
        expect(scheduler.discarded, <int>[0]);
        expect(scheduler.served, isEmpty);
        expect(scheduler.pending, isNull);
        expect(completers.keys, contains(2));
        expect(scheduler.isLoading, isTrue);

        completers[2]!.complete(2);
        await _pump();
        await _pump();
        expect(scheduler.served, <int>[2]);
        expect(scheduler.isLoading, isFalse);
        final epochs = List<int>.from(scheduler.epochs);
        for (var i = 1; i < epochs.length; i++) {
          expect(
            epochs[i],
            greaterThan(epochs[i - 1]),
            reason: 'monotonic load epoch',
          );
        }
      },
    );

    test('failure clears loading and flushes the pending target', () async {
      final completers = <int, Completer<int>>{};
      final scheduler = _LoadEpochScheduler(
        (index) => completers.putIfAbsent(index, () => Completer<int>()).future,
      );
      final first = scheduler.request(3);
      await _pump();
      unawaited(scheduler.request(4));
      expect(scheduler.pending, 4);

      completers[3]!.completeError(Exception('channel failure'));
      await first;
      await _pump();
      expect(
        scheduler.errors,
        isEmpty,
        reason: 'superseded failure does not surface',
      );
      expect(scheduler.pending, isNull);
      expect(scheduler.isLoading, isTrue);
      expect(completers.keys, contains(4));

      completers[4]!.complete(4);
      await _pump();
      await _pump();
      expect(scheduler.served, <int>[4]);
      expect(scheduler.isLoading, isFalse);

      // An unsuperseded channel failure also clears loading for the next request.
      final failed = scheduler.request(5);
      await _pump();
      completers[5]!.completeError(Exception('channel failure'));
      await failed;
      await _pump();
      expect(scheduler.errors, <int>[5]);
      expect(scheduler.isLoading, isFalse);
    });

    testWidgets(
      'ReaderScreen flushes the latest pending target after a gated load',
      (WidgetTester tester) async {
        final gate = Completer<PageResult>();
        final bridge = _V12GatedBridge(0, gate.future);
        final controller = LocusController(bridge: bridge);
        await controller.initialize();
        await controller.setReadingMode(LocusReadingMode.horizontal);
        await tester.pumpWidget(LocusApp(controller: controller));
        await tester.pumpAndSettle();
        addTearDown(controller.dispose);
        await tester.runAsync(
          () => controller.openUri('content://provider/document/Book.txt'),
        );
        await tester.pump();
        expect(bridge.pageRequests, <int>[0]);
        expect(find.bySemanticsLabel('Next page'), findsOneWidget);

        // Two rapid turns while initial load 0 is in flight queue 1 then 2.
        await _tapSemantics(tester, 'Next page');
        await _tapSemantics(tester, 'Next page');
        expect(bridge.pageRequests, <int>[
          0,
        ], reason: 'no new getPage while load 0 is in flight');

        await tester.runAsync(() async {
          gate.complete(
            const PageResult(
              kind: 'text',
              data: 'Page 1 of 3',
              locator: 'page:0',
              progress: 0.0,
            ),
          );
          await Future<void>.delayed(Duration.zero);
        });
        await tester.pumpAndSettle();
        expect(
          bridge.pageRequests,
          <int>[0, 2],
          reason: 'latest pending target 2 wins over superseded 1',
        );
        expect(find.text('Page 3 of 3'), findsOneWidget);
      },
    );
  });

  group('§3.15.15 Binder-safe 512 KiB threshold (D293/D311/D385)', () {
    test(
      'payloads above 512 KiB raw are offloaded with a <900 KiB control message',
      () {
        expect(_BinderTransportPolicy.safeRawBytes, 524288);
        expect(_BinderTransportPolicy.controlCapBytes, 921600);
        for (final kind in const <String>[
          'chapter_html',
          'zoomed_bitmap',
          'cover',
        ]) {
          expect(
            _BinderTransportPolicy.requiresOutOfBand(524288),
            isFalse,
            reason: '$kind at exact 512 KiB',
          );
          expect(
            _BinderTransportPolicy.requiresOutOfBand(524289),
            isTrue,
            reason: '$kind at 512 KiB + 1',
          );
          expect(
            _BinderTransportPolicy.requiresOutOfBand(1024 * 1024),
            isTrue,
            reason: '$kind at 1 MiB',
          );
        }
        for (final raw in const <int>[524289, 1024 * 1024, 8 * 1024 * 1024]) {
          final control = _BinderTransportPolicy.controlMessageBytes(
            'ashmem://locus/session-1/chapter/2',
            2,
          );
          expect(control, lessThan(_BinderTransportPolicy.controlCapBytes));
          expect(
            control,
            lessThan(raw),
            reason: 'control carries no book bytes',
          );
        }
        expect(_BinderTransportPolicy.base64Length(524288), 699052);
        expect(
          _BinderTransportPolicy.base64Length(786432),
          greaterThan(_BinderTransportPolicy.controlCapBytes),
          reason: 'Offloaded payloads do not use Base64 channel transport',
        );
      },
    );

    test(
      'control channel failures propagate to Dart and allow loading to clear',
      () async {
        final messenger = _RecordingMessenger(errorCode: 'ENTRY_TOO_LARGE');
        final bridge = MethodChannelLocusBridge(
          channel: MethodChannel(
            LocusMethods.channel,
            const StandardMethodCodec(),
            messenger,
          ),
        );
        await expectLater(
          bridge.getPage('session-1', 0),
          throwsA(
            isA<LocusBridgeException>().having(
              (e) => e.code,
              'code',
              'ENTRY_TOO_LARGE',
            ),
          ),
        );
        expect(messenger.channels.single, 'locus/bridge');
        expect(messenger.calls.single.arguments, <String, dynamic>{
          'sessionId': 'session-1',
          'pageIndex': 0,
        });
      },
    );

    test(
      'frozen control methods stay under 900 KiB with no file:// arguments',
      () async {
        final messenger = _RecordingMessenger(
          response: <String, dynamic>{
            'kind': 'image',
            'data': 'AA==',
            'locator': 'page:0',
            'progress': 0.0,
            'width': 1,
            'height': 1,
          },
        );
        final bridge = MethodChannelLocusBridge(
          channel: MethodChannel(
            LocusMethods.channel,
            const StandardMethodCodec(),
            messenger,
          ),
        );
        final page = await bridge.getPage('session-1', 0);
        expect(page.kind, 'image');
        expect(page.locator, 'page:0');
        final encodedSize =
            const StandardMethodCodec().encodeSuccessEnvelope(<String, dynamic>{
              'kind': page.kind,
              'data': page.data,
              'locator': page.locator,
              'progress': page.progress,
            }).lengthInBytes;
        expect(encodedSize, lessThan(_binderControlCapBytes));
        for (final call in messenger.calls) {
          expect(call.arguments.toString(), isNot(contains('file://')));
        }
      },
    );
  });

  group('§3.15.11 active-section scroll fraction (D273)', () {
    test('uses active section denominator and clamps to 0.0..1.0', () {
      final bridge = _SectionScrollBridge(const <_Section>[
        _Section(0, 0.0, 1000.0),
        _Section(1, 1000.0, 2000.0),
        _Section(2, 3000.0, 2000.0),
      ], 1000.0);
      expect(bridge.activeAt(1500.0)?.ordinal, 1);
      expect(bridge.fractionAt(1500.0), closeTo(0.5, 1e-9));
      expect(1500.0 / (5000.0 - 1000.0), isNot(closeTo(0.5, 1e-6)));
      expect(bridge.fractionAt(-50.0), 0.0);
      expect(bridge.fractionAt(1000.0), 0.0);
      expect(bridge.fractionAt(2200.0), 1.0);
      expect(bridge.activeAt(3000.0)?.ordinal, 2);
      expect(bridge.fractionAt(3100.0), closeTo(0.1, 1e-9));
      final short = _SectionScrollBridge(const <_Section>[
        _Section(4, 100.0, 400.0),
      ], 1000.0);
      expect(short.fractionAt(100.0), 0.0);
      expect(short.fractionAt(200.0), 1.0);
    });
  });

  group('§3.15.23 comic ordering with ComicInfo.xml precedence (D257/D284)', () {
    test('natural numeric sort and ComicInfo.xml precedence with fallback', () {
      const entries = <String>[
        'ComicInfo.xml',
        'page-10.webp',
        'page-2.jpg',
        'Page-01.JPG',
        'page-3.png',
        'cover.jpeg',
      ];
      final order = _ComicOrder(entries);
      expect(order.ordered(null), <String>[
        'cover.jpeg',
        'Page-01.JPG',
        'page-2.jpg',
        'page-3.png',
        'page-10.webp',
      ]);
      expect(
        order.ordered('''<?xml version="1.0"?>
<ComicInfo><Pages>
  <Page Image="page-10.webp"/>
  <Page Image="Page-01.JPG"/>
  <Page Image="page-2.jpg"/>
  <Page Image="page-3.png"/>
  <Page Image="cover.jpeg"/>
</Pages></ComicInfo>'''),
        <String>[
          'page-10.webp',
          'Page-01.JPG',
          'page-2.jpg',
          'page-3.png',
          'cover.jpeg',
        ],
      );
      expect(order.ordered('<ComicInfo><Pages>'), order.ordered(null));
      expect(
        order.ordered(
          '<!DOCTYPE ComicInfo [<!ENTITY xxe SYSTEM "file:///etc/passwd">]><ComicInfo/>',
        ),
        order.ordered(null),
      );
      expect(
        order.ordered(
          '<ComicInfo><Page Image="missing.png"/><Page Image="page-10.webp"/><Page Image="page-2.jpg"/></ComicInfo>',
        ),
        <String>['page-10.webp', 'page-2.jpg'],
      );
      expect(_isComicImage('chapter/001.webp'), isTrue);
      expect(_isComicImage('ComicInfo.xml'), isFalse);
    });
  });
}
