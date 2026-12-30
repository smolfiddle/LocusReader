import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/chrome.dart';
import '../../core/contracts.dart';
import '../../core/errors.dart';
import '../../core/icons.dart';
import '../../core/theme.dart';
import 'reader_bevel_button.dart';
import 'reader_progress.dart';

/// D160/DC-19: 9dp frame inset + 3dp bevel + 12dp well/row padding = 24dp text column.
const double _sheetFrameInset = LocusChromeMetrics.appBarInset - 15;
const double _sheetTextInset = 15;

TextStyle _sheetProse(LocusTokens tokens, {bool onChrome = false}) => TextStyle(
  fontFamily: 'sans-serif',
  fontSize: LocusChromeMetrics.helperSize,
  height: LocusChromeMetrics.helperHeight,
  color: onChrome ? tokens.onChrome : tokens.onPage,
);

/// D251/D252/D292: one labeled bookmark with its chapter ordinal and fraction.
class ChapterBookmark {
  const ChapterBookmark({
    required this.locator,
    required this.label,
    required this.chapterOrdinal,
    required this.fraction,
  });

  final String locator;
  final String label;
  final int chapterOrdinal;
  final double fraction;
}

/// D251: literal, regex-safe substring offsets in [text], including CJK.
/// Case folding is applied per code point so returned offsets always index
/// into the original [text]; matches are non-overlapping and bounded.
@visibleForTesting
List<int> findChapterMatches(String text, String query) {
  final needle = query.trim();
  if (needle.isEmpty) return const <int>[];
  const int maxScan = 2 * 1024 * 1024;
  const int maxMatches = 500;
  final bounded = text.length > maxScan ? text.substring(0, maxScan) : text;
  final folded = needle.toLowerCase();
  final hits = <int>[];
  var i = 0;
  while (i <= bounded.length - needle.length && hits.length < maxMatches) {
    final candidate = bounded.substring(i, i + needle.length);
    final isLow =
        i + 1 < bounded.length &&
        bounded.codeUnitAt(i) >= 0xDC00 &&
        bounded.codeUnitAt(i) <= 0xDFFF;
    if (candidate == needle || (!isLow && candidate.toLowerCase() == folded)) {
      hits.add(i);
      i += needle.length;
    } else {
      i += 1;
    }
  }
  return hits;
}

/// D251: highlight literal matches in [text] with an AA-safe active span.
@visibleForTesting
List<TextSpan> buildChapterHighlightSpans(
  String text,
  String query,
  int activeIndex,
  LocusTokens tokens, {
  int snippetStart = 0,
  int snippetLength = 240,
}) {
  final needle = query.trim();
  final hits = findChapterMatches(text, needle);
  if (needle.isEmpty || hits.isEmpty) {
    return <TextSpan>[TextSpan(text: text, style: _sheetProse(tokens))];
  }
  final start = snippetStart.clamp(0, text.length);
  final end = (start + snippetLength.clamp(1, 1000)).clamp(0, text.length);
  final spans = <TextSpan>[];
  var cursor = start;
  for (var i = 0; i < hits.length; i++) {
    final hit = hits[i];
    if (hit + needle.length <= start) continue;
    if (hit >= end) break;
    final matchStart = hit < cursor ? cursor : hit;
    if (matchStart > cursor) {
      spans.add(
        TextSpan(
          text: text.substring(cursor, matchStart),
          style: _sheetProse(tokens),
        ),
      );
    }
    final highlightEnd = (hit + needle.length).clamp(matchStart, end);
    if (highlightEnd > matchStart) {
      spans.add(
        TextSpan(
          text: text.substring(matchStart, highlightEnd),
          style: _sheetProse(tokens).copyWith(
            color: i == activeIndex ? tokens.page : tokens.onPage,
            backgroundColor: i == activeIndex
                ? tokens.accentOnSurface
                : tokens.progressTrack,
            fontWeight: i == activeIndex ? FontWeight.w600 : FontWeight.normal,
          ),
        ),
      );
    }
    cursor = highlightEnd;
  }
  if (cursor < end) {
    spans.add(
      TextSpan(text: text.substring(cursor, end), style: _sheetProse(tokens)),
    );
  }
  return spans;
}

/// D251/D252/D292: in-chapter literal search lives inside an existing sheet.
Future<void> showChapterSearchSheet(
  BuildContext context, {
  required String chapterText,
  required LocusTokens tokens,
  ValueChanged<int>? onActiveMatchChanged,
  ValueChanged<String>? onQueryChanged,
}) {
  final t = tokens;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (BuildContext sheetContext) => _ChapterSearchSheetBody(
      tokens: t,
      chapterText: chapterText,
      onActiveMatchChanged: onActiveMatchChanged,
      onQueryChanged: onQueryChanged,
    ),
  );
}

class _ChapterSearchSheetBody extends StatefulWidget {
  const _ChapterSearchSheetBody({
    required this.tokens,
    required this.chapterText,
    this.onActiveMatchChanged,
    this.onQueryChanged,
  });

  final LocusTokens tokens;
  final String chapterText;
  final ValueChanged<int>? onActiveMatchChanged;
  final ValueChanged<String>? onQueryChanged;

  @override
  State<_ChapterSearchSheetBody> createState() =>
      _ChapterSearchSheetBodyState();
}

class _ChapterSearchSheetBodyState extends State<_ChapterSearchSheetBody> {
  final TextEditingController _query = TextEditingController();
  int _active = 0;

  @override
  void initState() {
    super.initState();
    _query.addListener(_onQueryChanged);
  }

  void _onQueryChanged() {
    _active = 0;
    setState(() {});
    widget.onActiveMatchChanged?.call(_active);
    widget.onQueryChanged?.call(_query.text.trim());
  }

  @override
  void dispose() {
    _query.removeListener(_onQueryChanged);
    _query.dispose();
    super.dispose();
  }

  List<int> get _matches => findChapterMatches(widget.chapterText, _query.text);

  void _step(int delta) {
    final matches = _matches;
    if (matches.isEmpty) return;
    setState(() => _active = (_active + delta) % matches.length);
    widget.onActiveMatchChanged?.call(_active);
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tokens;
    final matches = _matches;
    final query = _query.text.trim();
    final active = matches.isEmpty ? 0 : _active % matches.length;
    final start = matches.isEmpty
        ? 0
        : (matches[active] - 60).clamp(0, widget.chapterText.length);
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      child: _SheetShell(
        tokens: t,
        title: 'Search in chapter',
        onClose: () => Navigator.of(context).pop(),
        scrollable: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: _sheetFrameInset),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              InsetWell(
                tokens: t,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    TextField(
                      controller: _query,
                      style: _sheetProse(t),
                      decoration: _fieldDecoration(t, 'Find in this chapter'),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Semantics(
                            liveRegion: true,
                            child: Text(
                              matches.isEmpty
                                  ? (query.isEmpty
                                        ? 'Enter text to search this chapter'
                                        : 'No matches in this chapter')
                                  : 'Match ${active + 1} of ${matches.length}',
                              style: _sheetProse(t),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ReaderBevelButton(
                          icon: Icons.arrow_upward,
                          label: 'Previous match',
                          tokens: t,
                          onPressed: matches.isEmpty ? null : () => _step(-1),
                        ),
                        const SizedBox(width: 8),
                        ReaderBevelButton(
                          icon: Icons.arrow_downward,
                          label: 'Next match',
                          tokens: t,
                          onPressed: matches.isEmpty ? null : () => _step(1),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (matches.isNotEmpty) ...<Widget>[
                const SizedBox(height: 12),
                InsetWell(
                  tokens: t,
                  child: Semantics(
                    label: 'Search result ${active + 1} of ${matches.length}',
                    child: RichText(
                      text: TextSpan(
                        children: buildChapterHighlightSpans(
                          widget.chapterText,
                          query,
                          active,
                          t,
                          snippetStart: start,
                          snippetLength: 240,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// D41/D71: table of contents is a sheet, not an additional surface.
Future<void> showTocSheet(
  BuildContext context,
  List<TocEntry> entries,
  ValueChanged<TocEntry> onSelect, {
  LocusTokens? tokens,
  List<ChapterBookmark> bookmarks = const <ChapterBookmark>[],
  ValueChanged<ChapterBookmark>? onSelectBookmark,
}) {
  final t = tokens ?? resolveLocusTokens(ReadingTheme.light, LocusAccent.ice);
  List<Widget> rows(BuildContext sheetContext) => <Widget>[
    if (bookmarks.isNotEmpty) ...<Widget>[
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Text(
          'Chapter bookmarks',
          style: TextStyle(
            fontFamily: 'serif',
            fontSize: LocusChromeMetrics.sectionTitleSize,
            fontWeight: FontWeight.w600,
            color: t.onChrome,
          ),
        ),
      ),
      for (final bookmark in bookmarks)
        Semantics(
          button: true,
          label: 'Go to bookmark ${bookmark.label}',
          onTap: () {
            Navigator.of(sheetContext).pop();
            onSelectBookmark?.call(bookmark);
          },
          child: ExcludeSemantics(
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 12),
              title: Text(
                bookmark.label,
                style: TextStyle(fontFamily: 'serif', color: t.onPage),
              ),
              onTap: () {
                Navigator.of(sheetContext).pop();
                onSelectBookmark?.call(bookmark);
              },
            ),
          ),
        ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Text(
          'Contents',
          style: TextStyle(
            fontFamily: 'serif',
            fontSize: LocusChromeMetrics.sectionTitleSize,
            fontWeight: FontWeight.w600,
            color: t.onChrome,
          ),
        ),
      ),
    ],
    for (final entry in entries)
      Semantics(
        button: true,
        label: 'Go to ${entry.title}',
        onTap: () {
          Navigator.of(sheetContext).pop();
          onSelect(entry);
        },
        child: ExcludeSemantics(
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            title: Text(
              entry.title,
              style: TextStyle(fontFamily: 'serif', color: t.onPage),
            ),
            onTap: () {
              Navigator.of(sheetContext).pop();
              onSelect(entry);
            },
          ),
        ),
      ),
  ];
  return showModalBottomSheet<void>(
    context: context,
    builder: (BuildContext sheetContext) => _SheetShell(
      tokens: t,
      title: 'Table of contents',
      onClose: () => Navigator.of(sheetContext).pop(),
      child: Expanded(
        child: rows(sheetContext).isEmpty
            ? Padding(
                padding: const EdgeInsets.all(LocusChromeMetrics.appBarInset),
                child: Text(
                  'This book has no table of contents.',
                  style: _sheetProse(t, onChrome: true),
                ),
              )
            : Padding(
                padding: const EdgeInsets.fromLTRB(
                  _sheetFrameInset,
                  12,
                  _sheetFrameInset,
                  16,
                ),
                child: InsetWell(
                  tokens: t,
                  padding: EdgeInsets.zero,
                  child: ListView.separated(
                    padding: EdgeInsets.zero,
                    itemCount: rows(sheetContext).length,
                    separatorBuilder: (BuildContext context, int index) =>
                        Container(height: 1, color: t.separation),
                    itemBuilder: (BuildContext context, int index) =>
                        rows(sheetContext)[index],
                  ),
                ),
              ),
      ),
    ),
  );
}

/// D26/D41: bookmarks and annotations are managed from sheets.
Future<void> showAnnotationSheet(
  BuildContext context, {
  required Future<List<AnnotationRecord>> Function() loadAnnotations,
  required Future<void> Function(String highlight, String note) onSave,
  LocusTokens? tokens,
}) {
  final t = tokens ?? resolveLocusTokens(ReadingTheme.light, LocusAccent.ice);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (BuildContext sheetContext) => _AnnotationSheetBody(
      tokens: t,
      loadAnnotations: loadAnnotations,
      onSave: onSave,
    ),
  );
}

class _AnnotationSheetBody extends StatefulWidget {
  const _AnnotationSheetBody({
    required this.tokens,
    required this.loadAnnotations,
    required this.onSave,
  });

  final LocusTokens tokens;
  final Future<List<AnnotationRecord>> Function() loadAnnotations;
  final Future<void> Function(String highlight, String note) onSave;

  @override
  State<_AnnotationSheetBody> createState() => _AnnotationSheetBodyState();
}

class _AnnotationSheetBodyState extends State<_AnnotationSheetBody> {
  final TextEditingController _highlight = TextEditingController();
  final TextEditingController _note = TextEditingController();
  late Future<List<AnnotationRecord>> _existing;
  String? _error;

  @override
  void initState() {
    super.initState();
    _highlight.addListener(_onInputChanged);
    _note.addListener(_onInputChanged);
    _existing = widget.loadAnnotations();
  }

  void _onInputChanged() => setState(() {});

  Future<void> _reloadAnnotations() async {
    final future = widget.loadAnnotations();
    if (mounted) setState(() => _existing = future);
    await future;
  }

  @override
  void dispose() {
    _highlight.removeListener(_onInputChanged);
    _note.removeListener(_onInputChanged);
    _highlight.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _error = null);
    try {
      await widget.onSave(_highlight.text.trim(), _note.text.trim());
      if (mounted) {
        await _reloadAnnotations();
        if (mounted) Navigator.of(context).pop();
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() => _error = LocusUiError.from(error).message);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tokens;
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      child: _SheetShell(
        tokens: t,
        title: 'Highlight & note',
        onClose: () => Navigator.of(context).pop(),
        scrollable: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: _sheetFrameInset),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              InsetWell(
                tokens: t,
                child: Column(
                  children: <Widget>[
                    TextField(
                      controller: _highlight,
                      minLines: 1,
                      maxLines: 3,
                      style: _sheetProse(t),
                      decoration: _fieldDecoration(t, 'Highlight'),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _note,
                      minLines: 1,
                      maxLines: 3,
                      style: _sheetProse(t),
                      decoration: _fieldDecoration(t, 'Note'),
                    ),
                  ],
                ),
              ),
              if (_error != null) ...<Widget>[
                const SizedBox(height: 8),
                RetroNoticeCard(message: _error!, tokens: t, glass: false),
              ],
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: BevelButton(
                  label: 'Save annotation',
                  icon: Icons.check,
                  primary: true,
                  tokens: t,
                  onPressed:
                      _highlight.text.trim().isEmpty &&
                          _note.text.trim().isEmpty
                      ? null
                      : () => unawaited(_save()),
                ),
              ),
              const SizedBox(height: 20),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: _sheetTextInset,
                ),
                child: Text(
                  'Saved annotations',
                  style: TextStyle(
                    fontFamily: 'serif',
                    fontSize: LocusChromeMetrics.sectionTitleSize,
                    fontWeight: FontWeight.w600,
                    color: t.onChrome,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              FutureBuilder<List<AnnotationRecord>>(
                future: _existing,
                builder:
                    (
                      BuildContext context,
                      AsyncSnapshot<List<AnnotationRecord>> snapshot,
                    ) {
                      // DC-5: loading and failure must not read as an empty list.
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: _sheetTextInset,
                            vertical: 12,
                          ),
                          child: LinearProgressIndicator(
                            semanticsLabel: 'Loading annotations',
                            color: t.accentOnSurface,
                            backgroundColor: t.progressTrack,
                          ),
                        );
                      }
                      if (snapshot.hasError) {
                        final message = LocusUiError.from(
                          snapshot.error!,
                        ).message;
                        return Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: _sheetTextInset,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              const SizedBox(height: 8),
                              Text(message, style: _sheetProse(t)),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: BevelButton(
                                  label: 'Retry',
                                  tokens: t,
                                  onPressed: () =>
                                      unawaited(_reloadAnnotations()),
                                ),
                              ),
                            ],
                          ),
                        );
                      }
                      final items = snapshot.data ?? const <AnnotationRecord>[];
                      if (items.isEmpty) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: _sheetTextInset,
                            vertical: 12,
                          ),
                          child: Text(
                            'No annotations yet.',
                            style: _sheetProse(t),
                          ),
                        );
                      }
                      return InsetWell(
                        tokens: t,
                        padding: EdgeInsets.zero,
                        child: Column(
                          children: <Widget>[
                            for (final item in items)
                              ListTile(
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                title: Text(
                                  item.highlight.isEmpty
                                      ? (item.note.isEmpty
                                            ? 'Annotation'
                                            : item.note)
                                      : '“${item.highlight}”',
                                  style: TextStyle(
                                    fontFamily: 'serif',
                                    color: t.onPage,
                                  ),
                                ),
                                subtitle:
                                    item.highlight.isNotEmpty &&
                                        item.note.isNotEmpty
                                    ? Text(item.note, style: _sheetProse(t))
                                    : null,
                              ),
                          ],
                        ),
                      );
                    },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

InputDecoration _fieldDecoration(LocusTokens tokens, String label) {
  final border = OutlineInputBorder(
    borderSide: BorderSide(color: tokens.outline, width: 1),
  );
  return InputDecoration(
    labelText: label,
    labelStyle: _sheetProse(tokens),
    filled: true,
    fillColor: tokens.page,
    border: border,
    enabledBorder: border,
    focusedBorder: OutlineInputBorder(
      borderSide: BorderSide(color: tokens.accentOnSurface, width: 2),
    ),
  );
}

/// D100/D101/D102/D146: quick reading theme selection from the reader toolbar.
Future<void> showReadingThemeSheet(
  BuildContext context,
  ReadingTheme current,
  ValueChanged<ReadingTheme> onSelect, {
  LocusTokens? tokens,
}) {
  final t = tokens ?? resolveLocusTokens(ReadingTheme.light, LocusAccent.ice);
  return showModalBottomSheet<void>(
    context: context,
    builder: (BuildContext sheetContext) => _SheetShell(
      tokens: t,
      title: 'Reading theme',
      onClose: () => Navigator.of(sheetContext).pop(),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          _sheetFrameInset,
          12,
          _sheetFrameInset,
          16,
        ),
        child: InsetWell(
          tokens: t,
          padding: EdgeInsets.zero,
          child: RadioGroup<ReadingTheme>(
            groupValue: current,
            onChanged: (ReadingTheme? value) {
              if (value != null) {
                onSelect(value);
                Navigator.of(sheetContext).pop();
              }
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                for (final mode in ReadingTheme.values)
                  Semantics(
                    label: 'Reading theme: ${_themeLabel(mode)}',
                    checked: mode == current,
                    inMutuallyExclusiveGroup: true,
                    onTap: () {
                      onSelect(mode);
                      Navigator.of(sheetContext).pop();
                    },
                    child: ExcludeSemantics(
                      child: _BevelRadioRow(
                        title: _themeLabel(mode),
                        selected: mode == current,
                        tokens: t,
                        onTap: () {
                          onSelect(mode);
                          Navigator.of(sheetContext).pop();
                        },
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// D25/AC-127: stable TalkBack and row labels for the three themes.
String _themeLabel(ReadingTheme mode) => switch (mode) {
  ReadingTheme.dark => 'Dark',
  ReadingTheme.light => 'Light',
  ReadingTheme.sepia => 'Sepia',
};

/// D120/D134: classic 1px bevel radio row with an AA-safe accent fill.
class _BevelRadioRow extends StatelessWidget {
  const _BevelRadioRow({
    required this.title,
    required this.selected,
    required this.tokens,
    required this.onTap,
  });

  final String title;
  final bool selected;
  final LocusTokens tokens;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: ConstrainedBox(
        // D199/§3.14.16: >=48dp target that grows with 2x/3x dynamic type.
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          children: <Widget>[
            const SizedBox(width: 12),
            BevelFrame(
              tokens: tokens,
              raised: false,
              padding: const EdgeInsets.all(3),
              background: tokens.page,
              child: SizedBox(
                width: 14,
                height: 14,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: selected ? tokens.accentOnSurface : tokens.page,
                    border: selected
                        ? null
                        : Border.all(color: tokens.outline, width: 1),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontFamily: 'sans-serif',
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: tokens.onPage,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// D355/D367: two equal square bevel reading-mode segments shared by the
/// Reader settings sheet and the toolbar mode selector sheet.
class ReaderModeSelector extends StatelessWidget {
  const ReaderModeSelector({
    super.key,
    required this.tokens,
    required this.value,
    required this.onChanged,
  });

  final LocusTokens tokens;
  final LocusReadingMode value;
  final ValueChanged<LocusReadingMode> onChanged;

  static String label(LocusReadingMode mode) =>
      mode == LocusReadingMode.horizontal ? 'Horizontal' : 'Vertical';

  static IconData icon(LocusReadingMode mode) =>
      mode == LocusReadingMode.horizontal ? Icons.swap_horiz : Icons.swap_vert;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        for (var i = 0; i < LocusReadingMode.values.length; i++) ...<Widget>[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: Semantics(
              button: true,
              checked: value == LocusReadingMode.values[i],
              inMutuallyExclusiveGroup: true,
              label: 'Reading mode: ${label(LocusReadingMode.values[i])}',
              onTap: () => onChanged(LocusReadingMode.values[i]),
              child: ExcludeSemantics(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onChanged(LocusReadingMode.values[i]),
                  child: BevelFrame(
                    tokens: tokens,
                    raised: value != LocusReadingMode.values[i],
                    background: value == LocusReadingMode.values[i]
                        ? tokens.progressTrack.withValues(alpha: 0.25)
                        : tokens.chrome,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 12,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Center(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            RetroIcon(
                              icon(LocusReadingMode.values[i]),
                              tokens: tokens,
                              size: 18,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                label(LocusReadingMode.values[i]),
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'sans-serif',
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: tokens.onChrome,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// D367: toolbar mode button opens the same labeled selector as Reader settings.
Future<void> showReaderModeSheet(
  BuildContext context,
  LocusReadingMode current,
  ValueChanged<LocusReadingMode> onChanged, {
  LocusTokens? tokens,
}) {
  final t = tokens ?? resolveLocusTokens(ReadingTheme.light, LocusAccent.ice);
  return showModalBottomSheet<void>(
    context: context,
    builder: (BuildContext sheetContext) => _SheetShell(
      tokens: t,
      title: 'Reading mode',
      onClose: () => Navigator.of(sheetContext).pop(),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: _sheetFrameInset),
        child: InsetWell(
          tokens: t,
          child: ReaderModeSelector(
            tokens: t,
            value: current,
            onChanged: (LocusReadingMode mode) {
              Navigator.of(sheetContext).pop();
              if (mode != current) onChanged(mode);
            },
          ),
        ),
      ),
    ),
  );
}

/// D366: compact numeric entry dialog for typography and padding values.
Future<double?> showLocusNumberEntryDialog(
  BuildContext context, {
  required String title,
  required double initial,
  required double min,
  required double max,
  required bool decimal,
  required LocusTokens tokens,
}) {
  return showDialog<double>(
    context: context,
    builder: (BuildContext dialogContext) => _LocusNumberEntryDialog(
      title: title,
      initial: initial,
      min: min,
      max: max,
      decimal: decimal,
      tokens: tokens,
    ),
  );
}

class _LocusNumberEntryDialog extends StatefulWidget {
  const _LocusNumberEntryDialog({
    required this.title,
    required this.initial,
    required this.min,
    required this.max,
    required this.decimal,
    required this.tokens,
  });

  final String title;
  final double initial;
  final double min;
  final double max;
  final bool decimal;
  final LocusTokens tokens;

  @override
  State<_LocusNumberEntryDialog> createState() =>
      _LocusNumberEntryDialogState();
}

class _LocusNumberEntryDialogState extends State<_LocusNumberEntryDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.decimal
        ? widget.initial.toStringAsFixed(2)
        : widget.initial.round().toString(),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final parsed = double.tryParse(_controller.text.trim());
    if (parsed == null || !parsed.isFinite) {
      Navigator.of(context).pop(widget.initial.clamp(widget.min, widget.max));
      return;
    }
    final clamped = parsed.clamp(widget.min, widget.max).toDouble();
    Navigator.of(context).pop(
      widget.decimal
          ? double.parse(clamped.toStringAsFixed(2))
          : clamped.roundToDouble(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tokens;
    return Theme(
      data: buildLocusTheme(t.theme, t.accent),
      child: AlertDialog(
        backgroundColor: t.chrome,
        title: Text(
          widget.title,
          style: TextStyle(
            fontFamily: 'serif',
            fontFamilyFallback: const <String>['Noto Serif', 'Georgia'],
            fontWeight: FontWeight.w600,
            fontSize: LocusChromeMetrics.controlTitleSize,
            color: t.onChrome,
          ),
        ),
        content: TextField(
          controller: _controller,
          autofocus: true,
          style: TextStyle(color: t.onPage),
          keyboardType: TextInputType.numberWithOptions(
            decimal: widget.decimal,
          ),
          inputFormatters: <TextInputFormatter>[
            FilteringTextInputFormatter.allow(
              widget.decimal ? RegExp(r'[0-9.]') : RegExp(r'[0-9]'),
            ),
          ],
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(
            helperText: widget.decimal
                ? 'Enter a value from ${widget.min.toStringAsFixed(1)} to ${widget.max.toStringAsFixed(1)}'
                : 'Enter a value from ${widget.min.round()} to ${widget.max.round()}',
            helperStyle: TextStyle(
              fontFamily: 'sans-serif',
              fontSize: LocusChromeMetrics.helperSize,
              height: LocusChromeMetrics.helperHeight,
              color: t.onChrome,
            ),
            enabledBorder: OutlineInputBorder(
              borderSide: BorderSide(color: t.outline),
            ),
            focusedBorder: OutlineInputBorder(
              borderSide: BorderSide(color: t.accentOnSurface),
            ),
          ),
        ),
        actions: <Widget>[
          SizedBox(
            width: double.maxFinite,
            child: LocusConfirmCancelBar(
              tokens: t,
              cancelLabel: 'Cancel entry',
              confirmLabel: 'Save entry',
              onCancel: () => Navigator.of(context).pop(),
              onConfirm: _submit,
            ),
          ),
        ],
      ),
    );
  }
}

/// D186/D187/D199/§3.13.22/§3.14.16/§3.14.17: TalkBack-safe zoom controls
/// with >=48dp bevel targets, zoom-level and bound announcements, pan actions
/// above 1x, and an explicit >=48dp zoom-reset control while zoom > 1x.
class ReaderZoomControls extends StatelessWidget {
  const ReaderZoomControls({
    super.key,
    required this.tokens,
    required this.zoom,
    required this.onZoomChange,
    required this.onZoomReset,
    this.minZoom = 1.0,
    this.maxZoom = 4.0,
    this.zoomStep = 0.5,
    this.onPanLeft,
    this.onPanRight,
    this.onPanUp,
    this.onPanDown,
  });

  final LocusTokens tokens;
  final double zoom;
  final ValueChanged<double> onZoomChange;
  final VoidCallback onZoomReset;
  final double minZoom;
  final double maxZoom;
  final double zoomStep;
  final VoidCallback? onPanLeft;
  final VoidCallback? onPanRight;
  final VoidCallback? onPanUp;
  final VoidCallback? onPanDown;

  @override
  Widget build(BuildContext context) {
    final t = tokens;
    final min = minZoom.clamp(1.0, 4.0);
    final max = maxZoom.clamp(min, 4.0);
    final value = zoom.clamp(min, max);
    final atMin = value <= min + 0.001;
    final atMax = value >= max - 0.001;
    final bound = atMin
        ? 'Minimum zoom ${min.toStringAsFixed(0)}x reached'
        : atMax
        ? 'Maximum zoom ${max.toStringAsFixed(0)}x reached'
        : 'Pan enabled at ${value.toStringAsFixed(1)}x';
    final canPan = !atMin;
    return InsetWell(
      tokens: t,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Semantics(
            liveRegion: true,
            label: 'Page zoom ${value.toStringAsFixed(1)}x. $bound',
            child: ExcludeSemantics(
              child: Text(
                'Page zoom: ${value.toStringAsFixed(1)}x — $bound',
                style: _sheetProse(t),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              ReaderBevelButton(
                icon: Icons.zoom_out,
                label: atMin ? 'Zoom out, $bound' : 'Zoom out',
                semanticsValue: 'Current zoom ${value.toStringAsFixed(1)}x',
                tokens: t,
                onPressed: atMin
                    ? null
                    : () => onZoomChange(math.max(min, value - zoomStep)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '${value.toStringAsFixed(1)}x',
                    style: TextStyle(
                      fontFamily: 'sans-serif',
                      fontSize: LocusChromeMetrics.controlTitleSize,
                      fontWeight: FontWeight.w600,
                      color: t.onPage,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ReaderBevelButton(
                icon: Icons.zoom_in,
                label: atMax ? 'Zoom in, $bound' : 'Zoom in',
                semanticsValue: 'Current zoom ${value.toStringAsFixed(1)}x',
                tokens: t,
                onPressed: atMax
                    ? null
                    : () => onZoomChange(math.min(max, value + zoomStep)),
              ),
              const SizedBox(width: 8),
              ReaderZoomResetButton(
                zoom: value,
                tokens: t,
                onPressed: onZoomReset,
              ),
            ],
          ),
          if (canPan &&
              (onPanLeft != null ||
                  onPanRight != null ||
                  onPanUp != null ||
                  onPanDown != null))
            // D187/§3.14.17: accessibility pan actions above 1x; page-turn
            // semantics are suppressed by the caller while zoomed.
            Semantics(
              container: true,
              label: 'Pan zoomed page',
              value: bound,
              onScrollLeft: onPanLeft,
              onScrollRight: onPanRight,
              onScrollUp: onPanUp,
              onScrollDown: onPanDown,
              child: const SizedBox(width: 48, height: 48),
            ),
        ],
      ),
    );
  }
}

class _ReaderSettingsSheetState {
  _ReaderSettingsSheetState({
    required this.progress,
    required this.fontSize,
    required this.lineHeight,
    required this.padding,
    required this.mode,
    required this.native,
    required this.zoom,
  });

  double progress;
  double fontSize;
  double lineHeight;
  double padding;
  LocusReadingMode? mode;
  bool native;
  double? zoom;
}

/// D41/D71/D185/D199/D357/D366/D368: reader display settings appear as a sheet
/// whose controls update live while the sheet remains open.
Future<void> showReaderSettingsSheet(
  BuildContext context, {
  required double progress,
  required bool isEpub,
  required bool nativeEpubView,
  required ValueChanged<bool> onNativeEpubViewChange,
  required VoidCallback onReload,
  LocusTokens? tokens,
  double readingFontSize = 16,
  ValueChanged<double>? onReadingFontSizeChange,
  bool readingFontSizeVisible = true,
  bool showEpubTypography = false,
  double epubLineHeight = 1.55,
  ValueChanged<double>? onEpubLineHeightChange,
  double readingPadding = 24,
  ValueChanged<double>? onReadingPaddingChange,
  VoidCallback? onSearchChapter,
  ValueChanged<double>? onScrub,
  double? zoom,
  ValueChanged<double>? onZoomChange,
  VoidCallback? onZoomReset,
  double minZoom = 1.0,
  double maxZoom = 4.0,
  double zoomStep = 0.5,
  VoidCallback? onPanLeft,
  VoidCallback? onPanRight,
  VoidCallback? onPanUp,
  VoidCallback? onPanDown,
  LocusReadingMode? readingMode,
  ValueChanged<LocusReadingMode>? onReadingModeChange,
}) {
  final t = tokens ?? resolveLocusTokens(ReadingTheme.light, LocusAccent.ice);
  final sheet = _ReaderSettingsSheetState(
    progress: progress.clamp(0.0, 1.0),
    fontSize: readingFontSize,
    lineHeight: epubLineHeight,
    padding: readingPadding,
    mode: readingMode,
    native: nativeEpubView,
    zoom: zoom,
  );
  return showModalBottomSheet<void>(
    context: context,
    builder: (BuildContext sheetContext) {
      return StatefulBuilder(
        builder: (BuildContext context, StateSetter setSheetState) {
          final clamped = sheet.progress.clamp(0.0, 1.0);
          Future<void> editNumber({
            required String title,
            required double current,
            required double min,
            required double max,
            required bool decimal,
            required ValueChanged<double> onChanged,
          }) async {
            final next = await showLocusNumberEntryDialog(
              sheetContext,
              title: title,
              initial: current,
              min: min,
              max: max,
              decimal: decimal,
              tokens: t,
            );
            if (next == null || !sheetContext.mounted) return;
            setSheetState(() => onChanged(next));
          }

          return _SheetShell(
            tokens: t,
            title: 'Reader settings',
            onClose: () => Navigator.of(sheetContext).pop(),
            scrollable: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: _sheetFrameInset),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (sheet.mode != null &&
                      onReadingModeChange != null) ...<Widget>[
                    InsetWell(
                      tokens: t,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Text('Reading mode', style: _sheetProse(t)),
                          const SizedBox(height: 8),
                          ReaderModeSelector(
                            tokens: t,
                            value: sheet.mode!,
                            onChanged: (LocusReadingMode mode) {
                              setSheetState(() => sheet.mode = mode);
                              onReadingModeChange(mode);
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  InsetWell(
                    tokens: t,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Text(
                          'Reading progress: ${(clamped * 100).round()}%',
                          style: _sheetProse(t),
                        ),
                        const SizedBox(height: 8),
                        // D185/D199: the interactive scrubber owns slider semantics
                        // (valueText + increase/decrease); display-only keeps one
                        // caller-provided Semantics node.
                        if (onScrub != null)
                          ReaderFramedProgress(
                            progress: clamped,
                            tokens: t,
                            onChanged: (double value) {
                              setSheetState(() => sheet.progress = value);
                              onScrub(value);
                            },
                          )
                        else
                          Semantics(
                            label: 'Reading progress',
                            value: '${(clamped * 100).round()}%',
                            child: ReaderFramedProgress(
                              progress: clamped,
                              tokens: t,
                            ),
                          ),
                        if (onSearchChapter != null) ...<Widget>[
                          const SizedBox(height: 12),
                          Align(
                            alignment: Alignment.centerLeft,
                            // D395: header fill needs header-scoped glyph tokens.
                            child: LocusHeaderScope(
                              child: ReaderBevelButton(
                                icon: Icons.search,
                                label: 'Search in chapter',
                                tokens: t,
                                background: t.headerStart,
                                onPressed: () {
                                  Navigator.of(sheetContext).pop();
                                  onSearchChapter();
                                },
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        Text(
                          'Text size combines your reading size and device accessibility scale.',
                          style: _sheetProse(t),
                        ),
                        const SizedBox(height: 12),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: BevelButton(
                            label: 'Reload source',
                            icon: Icons.refresh,
                            tokens: t,
                            onPressed: () {
                              Navigator.of(sheetContext).pop();
                              onReload();
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (sheet.zoom != null &&
                      onZoomChange != null &&
                      onZoomReset != null) ...<Widget>[
                    const SizedBox(height: 12),
                    ReaderZoomControls(
                      tokens: t,
                      zoom: sheet.zoom!,
                      onZoomChange: (double value) {
                        setSheetState(() => sheet.zoom = value);
                        onZoomChange(value);
                      },
                      onZoomReset: () {
                        setSheetState(() => sheet.zoom = 1.0);
                        onZoomReset();
                      },
                      minZoom: minZoom,
                      maxZoom: maxZoom,
                      zoomStep: zoomStep,
                      onPanLeft: onPanLeft,
                      onPanRight: onPanRight,
                      onPanUp: onPanUp,
                      onPanDown: onPanDown,
                    ),
                  ],
                  if (readingFontSizeVisible &&
                      onReadingFontSizeChange != null) ...<Widget>[
                    const SizedBox(height: 12),
                    InsetWell(
                      tokens: t,
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Semantics(
                              button: true,
                              label:
                                  '${showEpubTypography ? 'Serif text size' : 'Reading text size'}, ${sheet.fontSize.round()}. Edit value',
                              onTap: () => editNumber(
                                title: showEpubTypography
                                    ? 'Serif text size'
                                    : 'Reading text size',
                                current: sheet.fontSize,
                                min: 10,
                                max: 48,
                                decimal: false,
                                onChanged: (double value) {
                                  sheet.fontSize = value;
                                  onReadingFontSizeChange(value);
                                },
                              ),
                              child: ExcludeSemantics(
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => editNumber(
                                    title: showEpubTypography
                                        ? 'Serif text size'
                                        : 'Reading text size',
                                    current: sheet.fontSize,
                                    min: 10,
                                    max: 48,
                                    decimal: false,
                                    onChanged: (double value) {
                                      sheet.fontSize = value;
                                      onReadingFontSizeChange(value);
                                    },
                                  ),
                                  child: Row(
                                    children: <Widget>[
                                      Flexible(
                                        child: Text(
                                          showEpubTypography
                                              ? 'Serif text size: ${sheet.fontSize.round()}'
                                              : 'Reading text size: ${sheet.fontSize.round()}',
                                          style: _sheetProse(t),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      RetroIcon(
                                        Icons.edit_outlined,
                                        tokens: t,
                                        size: 16,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          ReaderBevelButton(
                            icon: Icons.remove,
                            label: showEpubTypography
                                ? 'Decrease serif text size'
                                : 'Decrease reading text size',
                            tokens: t,
                            iconSize: 28,
                            onPressed: () {
                              final next = (sheet.fontSize - 2).clamp(
                                10.0,
                                48.0,
                              );
                              setSheetState(() => sheet.fontSize = next);
                              onReadingFontSizeChange(next);
                            },
                          ),
                          const SizedBox(width: 8),
                          ReaderBevelButton(
                            icon: Icons.add,
                            label: showEpubTypography
                                ? 'Increase serif text size'
                                : 'Increase reading text size',
                            tokens: t,
                            iconSize: 28,
                            onPressed: () {
                              final next = (sheet.fontSize + 2).clamp(
                                10.0,
                                48.0,
                              );
                              setSheetState(() => sheet.fontSize = next);
                              onReadingFontSizeChange(next);
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                  // D294/D295/§3.15.16/D366: line height updates live in the sheet.
                  if (showEpubTypography &&
                      onEpubLineHeightChange != null) ...<Widget>[
                    const SizedBox(height: 12),
                    InsetWell(
                      tokens: t,
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Semantics(
                              button: true,
                              label:
                                  'Line spacing, ${sheet.lineHeight.toStringAsFixed(2)}. Edit value',
                              onTap: () => editNumber(
                                title: 'Line spacing',
                                current: sheet.lineHeight,
                                min: 1.0,
                                max: 2.4,
                                decimal: true,
                                onChanged: (double value) {
                                  sheet.lineHeight = value;
                                  onEpubLineHeightChange(value);
                                },
                              ),
                              child: ExcludeSemantics(
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => editNumber(
                                    title: 'Line spacing',
                                    current: sheet.lineHeight,
                                    min: 1.0,
                                    max: 2.4,
                                    decimal: true,
                                    onChanged: (double value) {
                                      sheet.lineHeight = value;
                                      onEpubLineHeightChange(value);
                                    },
                                  ),
                                  child: Row(
                                    children: <Widget>[
                                      Flexible(
                                        child: Text(
                                          'Line spacing: ${sheet.lineHeight.toStringAsFixed(2)}',
                                          style: _sheetProse(t),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      RetroIcon(
                                        Icons.edit_outlined,
                                        tokens: t,
                                        size: 16,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          ReaderBevelButton(
                            icon: Icons.remove,
                            label: 'Decrease line spacing',
                            tokens: t,
                            iconSize: 28,
                            onPressed: () {
                              final next = double.parse(
                                (sheet.lineHeight - 0.1)
                                    .clamp(1.0, 2.4)
                                    .toStringAsFixed(2),
                              );
                              setSheetState(() => sheet.lineHeight = next);
                              onEpubLineHeightChange(next);
                            },
                          ),
                          const SizedBox(width: 8),
                          ReaderBevelButton(
                            icon: Icons.add,
                            label: 'Increase line spacing',
                            tokens: t,
                            iconSize: 28,
                            onPressed: () {
                              final next = double.parse(
                                (sheet.lineHeight + 0.1)
                                    .clamp(1.0, 2.4)
                                    .toStringAsFixed(2),
                              );
                              setSheetState(() => sheet.lineHeight = next);
                              onEpubLineHeightChange(next);
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (onReadingPaddingChange != null) ...<Widget>[
                    const SizedBox(height: 12),
                    InsetWell(
                      tokens: t,
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Semantics(
                              button: true,
                              label:
                                  'Text side padding, ${sheet.padding.round()} dp. Edit value',
                              onTap: () => editNumber(
                                title: 'Text side padding',
                                current: sheet.padding,
                                min: 16,
                                max: 48,
                                decimal: false,
                                onChanged: (double value) {
                                  sheet.padding = value;
                                  onReadingPaddingChange(value);
                                },
                              ),
                              child: ExcludeSemantics(
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => editNumber(
                                    title: 'Text side padding',
                                    current: sheet.padding,
                                    min: 16,
                                    max: 48,
                                    decimal: false,
                                    onChanged: (double value) {
                                      sheet.padding = value;
                                      onReadingPaddingChange(value);
                                    },
                                  ),
                                  child: Row(
                                    children: <Widget>[
                                      Flexible(
                                        child: Text(
                                          'Text side padding: ${sheet.padding.round()}dp',
                                          style: _sheetProse(t),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      RetroIcon(
                                        Icons.edit_outlined,
                                        tokens: t,
                                        size: 16,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          ReaderBevelButton(
                            icon: Icons.remove,
                            label: 'Decrease text side padding',
                            tokens: t,
                            iconSize: 28,
                            onPressed: () {
                              final next = (sheet.padding - 4).clamp(
                                16.0,
                                48.0,
                              );
                              setSheetState(() => sheet.padding = next);
                              onReadingPaddingChange(next);
                            },
                          ),
                          const SizedBox(width: 8),
                          ReaderBevelButton(
                            icon: Icons.add,
                            label: 'Increase text side padding',
                            tokens: t,
                            iconSize: 28,
                            onPressed: () {
                              final next = (sheet.padding + 4).clamp(
                                16.0,
                                48.0,
                              );
                              setSheetState(() => sheet.padding = next);
                              onReadingPaddingChange(next);
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (isEpub) ...<Widget>[
                    const SizedBox(height: 12),
                    InsetWell(
                      tokens: t,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          // D18/AC-17/DC-10: ON = native styled WebView, OFF = Flutter page view.
                          Semantics(
                            label: 'Embedded EPUB view',
                            toggled: sheet.native,
                            onTap: () {
                              final next = !sheet.native;
                              setSheetState(() => sheet.native = next);
                              onNativeEpubViewChange(next);
                            },
                            child: ExcludeSemantics(
                              child: GestureDetector(
                                onTap: () {
                                  final next = !sheet.native;
                                  setSheetState(() => sheet.native = next);
                                  onNativeEpubViewChange(next);
                                },
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    minHeight: 48,
                                  ),
                                  child: Row(
                                    children: <Widget>[
                                      BevelFrame(
                                        tokens: t,
                                        padding: const EdgeInsets.all(10),
                                        child: RetroIcon(
                                          sheet.native
                                              ? Icons.check_box
                                              : Icons.check_box_outline_blank,
                                          tokens: t,
                                          size: 24,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: <Widget>[
                                            Text(
                                              'Embedded EPUB view',
                                              style: TextStyle(
                                                fontFamily: 'sans-serif',
                                                fontSize: 16,
                                                fontWeight: FontWeight.w600,
                                                color: t.onPage,
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              'On: render EPUB XHTML/CSS in the native styled WebView; off: use the Flutter page view',
                                              style: _sheetProse(t),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

/// D109/D117/D119/D150: 2px raised bevel frame, pinstriped header, matte chrome.
class _SheetShell extends StatelessWidget {
  const _SheetShell({
    required this.tokens,
    required this.title,
    required this.onClose,
    required this.child,
    this.scrollable = false,
  });

  final LocusTokens tokens;
  final String title;
  final VoidCallback onClose;
  final Widget child;
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    // D199/AC-378: grow the 56dp sheet header with 2x/3x dynamic type.
    final scale = MediaQuery.textScalerOf(context).scale(1.0);
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        PinstripeHeader(
          tokens: tokens,
          height: 56 * scale,
          verticalPadding: 4,
          applyTopSafeArea: false,
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontSize: LocusChromeMetrics.appBarTitleSize,
                    color: tokens.onHeader,
                  ),
                ),
              ),
              _SheetCloseButton(onPressed: onClose, tokens: tokens),
            ],
          ),
        ),
        if (scrollable)
          Flexible(child: SingleChildScrollView(child: child))
        else
          child,
      ],
    );
    return BevelFrame(
      tokens: tokens,
      raised: true,
      thick: true,
      background: tokens.chrome,
      child: SafeArea(child: body),
    );
  }
}

class _SheetCloseButton extends StatelessWidget {
  const _SheetCloseButton({required this.onPressed, required this.tokens});

  final VoidCallback onPressed;
  final LocusTokens tokens;

  @override
  Widget build(BuildContext context) {
    return ReaderBevelButton(
      icon: Icons.close,
      label: 'Close sheet',
      tokens: tokens,
      background: tokens.headerStart,
      iconSize: 28,
      iconBuilder: (LocusTokens t) =>
          RetroIcon(Icons.close, tokens: t, size: 28),
      onPressed: onPressed,
    );
  }
}
