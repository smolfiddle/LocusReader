import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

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

/// D41/D71: table of contents is a sheet, not an additional surface.
Future<void> showTocSheet(
  BuildContext context,
  List<TocEntry> entries,
  ValueChanged<TocEntry> onSelect, {
  LocusTokens? tokens,
}) {
  final t = tokens ?? resolveLocusTokens(ReadingTheme.dark, LocusAccent.ice);
  return showModalBottomSheet<void>(
    context: context,
    builder: (BuildContext sheetContext) => _SheetShell(
      tokens: t,
      title: 'Table of contents',
      onClose: () => Navigator.of(sheetContext).pop(),
      child: Expanded(
        child: entries.isEmpty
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
                    itemCount: entries.length,
                    separatorBuilder: (BuildContext context, int index) =>
                        Container(height: 1, color: t.separation),
                    itemBuilder: (BuildContext context, int index) {
                      final entry = entries[index];
                      return Semantics(
                        button: true,
                        label: 'Go to ${entry.title}',
                        onTap: () {
                          Navigator.of(sheetContext).pop();
                          onSelect(entry);
                        },
                        child: ExcludeSemantics(
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                            ),
                            title: Text(
                              entry.title,
                              style: TextStyle(
                                fontFamily: 'serif',
                                color: t.onPage,
                              ),
                            ),
                            onTap: () {
                              Navigator.of(sheetContext).pop();
                              onSelect(entry);
                            },
                          ),
                        ),
                      );
                    },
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
  final t = tokens ?? resolveLocusTokens(ReadingTheme.dark, LocusAccent.ice);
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
  final t = tokens ?? resolveLocusTokens(ReadingTheme.dark, LocusAccent.ice);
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
                      color: t.onChrome,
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

/// D41/D71/D185/D199: reader display settings appear as a sheet.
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
}) {
  final t = tokens ?? resolveLocusTokens(ReadingTheme.dark, LocusAccent.ice);
  final clamped = progress.clamp(0.0, 1.0);
  return showModalBottomSheet<void>(
    context: context,
    builder: (BuildContext sheetContext) => _SheetShell(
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
                      onChanged: onScrub,
                    )
                  else
                    Semantics(
                      label: 'Reading progress',
                      value: '${(clamped * 100).round()}%',
                      child: ReaderFramedProgress(progress: clamped, tokens: t),
                    ),
                  const SizedBox(height: 12),
                  Text(
                    'Text size follows your device accessibility settings.',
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
            if (zoom != null &&
                onZoomChange != null &&
                onZoomReset != null) ...<Widget>[
              const SizedBox(height: 12),
              ReaderZoomControls(
                tokens: t,
                zoom: zoom,
                onZoomChange: onZoomChange,
                onZoomReset: onZoomReset,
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
                      child: Text(
                        'Reading text size: ${readingFontSize.round()}',
                        style: _sheetProse(t),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ReaderBevelButton(
                      icon: Icons.remove,
                      label: 'Decrease reading text size',
                      tokens: t,
                      iconSize: 28,
                      onPressed: () => onReadingFontSizeChange(
                        (readingFontSize - 2).clamp(14.0, 30.0),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ReaderBevelButton(
                      icon: Icons.add,
                      label: 'Increase reading text size',
                      tokens: t,
                      iconSize: 28,
                      onPressed: () => onReadingFontSizeChange(
                        (readingFontSize + 2).clamp(14.0, 30.0),
                      ),
                    ),
                  ],
                ),
              ),
            ] else if (!readingFontSizeVisible) ...<Widget>[
              const SizedBox(height: 12),
              InsetWell(
                tokens: t,
                child: Text(
                  'Reading text size is unavailable while the embedded EPUB view is on: the native WebView uses its own fixed typography.',
                  style: _sheetProse(t),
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
                      toggled: nativeEpubView,
                      onTap: () => onNativeEpubViewChange(!nativeEpubView),
                      child: ExcludeSemantics(
                        child: GestureDetector(
                          onTap: () => onNativeEpubViewChange(!nativeEpubView),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 48),
                            child: Row(
                              children: <Widget>[
                                BevelFrame(
                                  tokens: t,
                                  padding: const EdgeInsets.all(10),
                                  child: RetroIcon(
                                    nativeEpubView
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
    ),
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
