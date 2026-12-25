import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/contracts.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../picker_recent/locus_message_cards.dart';

/// D41/D71: table of contents is a sheet, not an additional surface.
Future<void> showTocSheet(
  BuildContext context,
  List<TocEntry> entries,
  ValueChanged<TocEntry> onSelect,
) {
  return showModalBottomSheet<void>(
    context: context,
    builder: (BuildContext sheetContext) => SafeArea(
      child: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    'Table of contents',
                    style: Theme.of(sheetContext).textTheme.titleLarge,
                  ),
                ),
                _SheetCloseButton(
                  onPressed: () => Navigator.of(sheetContext).pop(),
                ),
              ],
            ),
          ),
          Expanded(
            child: entries.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('This book has no table of contents.'),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    itemCount: entries.length,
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
                            contentPadding: EdgeInsets.zero,
                            title: Text(entry.title),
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
        ],
      ),
    ),
  );
}

/// D26/D41: bookmarks and annotations are managed from sheets.
Future<void> showAnnotationSheet(
  BuildContext context, {
  required Future<List<AnnotationRecord>> Function() loadAnnotations,
  required Future<void> Function(String highlight, String note) onSave,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (BuildContext sheetContext) =>
        _AnnotationSheetBody(loadAnnotations: loadAnnotations, onSave: onSave),
  );
}

class _AnnotationSheetBody extends StatefulWidget {
  const _AnnotationSheetBody({
    required this.loadAnnotations,
    required this.onSave,
  });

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
    _existing = widget.loadAnnotations();
  }

  void _reloadAnnotations() {
    setState(() => _existing = widget.loadAnnotations());
  }

  @override
  void dispose() {
    _highlight.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _error = null);
    try {
      await widget.onSave(_highlight.text.trim(), _note.text.trim());
      if (mounted) Navigator.of(context).pop();
    } on Object catch (error) {
      if (mounted) {
        setState(() => _error = LocusUiError.from(error).message);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      'Highlight & note',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  _SheetCloseButton(
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _highlight,
                minLines: 1,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Highlight',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _note,
                minLines: 1,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Note',
                  border: OutlineInputBorder(),
                ),
              ),
              if (_error != null) ...<Widget>[
                const SizedBox(height: 8),
                Container(
                  padding: LocusMessageCardStyle.padding,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(
                      LocusMessageCardStyle.radius,
                    ),
                    border: Border.all(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                  ),
                  child: Text(
                    _error!,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onErrorContainer,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Semantics(
                button: true,
                label: 'Save annotation',
                onTap: () => unawaited(_save()),
                child: ExcludeSemantics(
                  child: FilledButton.icon(
                    onPressed: () => unawaited(_save()),
                    icon: const Icon(Icons.check),
                    label: const Text('Save annotation'),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'Saved annotations',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              FutureBuilder<List<AnnotationRecord>>(
                future: _existing,
                builder:
                    (
                      BuildContext context,
                      AsyncSnapshot<List<AnnotationRecord>> snapshot,
                    ) {
                      // DC-5: loading and failure must not read as an empty list.
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: LinearProgressIndicator(
                            semanticsLabel: 'Loading annotations',
                          ),
                        );
                      }
                      if (snapshot.hasError) {
                        final message = LocusUiError.from(
                          snapshot.error!,
                        ).message;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            const SizedBox(height: 8),
                            Text(
                              message,
                              style: Theme.of(context).textTheme.bodyMedium
                                  ?.copyWith(
                                    color: Theme.of(context).colorScheme.error,
                                  ),
                            ),
                            Semantics(
                              button: true,
                              label: 'Retry loading annotations',
                              onTap: _reloadAnnotations,
                              child: ExcludeSemantics(
                                child: TextButton(
                                  onPressed: _reloadAnnotations,
                                  child: const Text('Retry'),
                                ),
                              ),
                            ),
                          ],
                        );
                      }
                      final items = snapshot.data ?? const <AnnotationRecord>[];
                      if (items.isEmpty) {
                        return const Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: Text('No annotations yet.'),
                        );
                      }
                      return Column(
                        children: <Widget>[
                          for (final item in items)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                item.highlight.isEmpty
                                    ? (item.note.isEmpty
                                          ? 'Annotation'
                                          : item.note)
                                    : '“${item.highlight}”',
                              ),
                              subtitle:
                                  item.highlight.isNotEmpty &&
                                      item.note.isNotEmpty
                                  ? Text(item.note)
                                  : null,
                            ),
                        ],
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

/// D25/D72: quick reading theme selection from the reader toolbar.
Future<void> showReadingThemeSheet(
  BuildContext context,
  ReadingTheme current,
  ValueChanged<ReadingTheme> onSelect,
) {
  return showModalBottomSheet<void>(
    context: context,
    builder: (BuildContext sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    'Reading theme',
                    style: Theme.of(sheetContext).textTheme.titleLarge,
                  ),
                ),
                _SheetCloseButton(
                  onPressed: () => Navigator.of(sheetContext).pop(),
                ),
              ],
            ),
          ),
          RadioGroup<ReadingTheme>(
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
                    label: 'Reading theme: ${mode.label}',
                    checked: mode == current,
                    inMutuallyExclusiveGroup: true,
                    onTap: () {
                      onSelect(mode);
                      Navigator.of(sheetContext).pop();
                    },
                    child: ExcludeSemantics(
                      child: RadioListTile<ReadingTheme>(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 24,
                        ),
                        title: Text(mode.label),
                        value: mode,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
      ),
    ),
  );
}

/// D41/D71: reader display settings appear as a sheet.
Future<void> showReaderSettingsSheet(
  BuildContext context, {
  required double progress,
  required bool isEpub,
  required bool nativeEpubView,
  required ValueChanged<bool> onNativeEpubViewChange,
  required VoidCallback onReload,
}) {
  return showModalBottomSheet<void>(
    context: context,
    builder: (BuildContext sheetContext) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    'Reader settings',
                    style: Theme.of(sheetContext).textTheme.titleLarge,
                  ),
                ),
                _SheetCloseButton(
                  onPressed: () => Navigator.of(sheetContext).pop(),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'Reading progress: ${(progress.clamp(0.0, 1.0) * 100).round()}%',
              style: Theme.of(sheetContext).textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            Text(
              'Text size follows your device accessibility settings.',
              style: Theme.of(sheetContext).textTheme.bodyMedium?.copyWith(
                color: Theme.of(sheetContext).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Semantics(
              button: true,
              label: 'Reload source',
              onTap: () {
                Navigator.of(sheetContext).pop();
                onReload();
              },
              child: ExcludeSemantics(
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(sheetContext).pop();
                    onReload();
                  },
                  icon: const Icon(Icons.refresh),
                  label: const Text('Reload source'),
                ),
              ),
            ),
            if (isEpub) ...<Widget>[
              const Divider(height: 32),
              // D18/AC-17/DC-10: ON = native styled WebView, OFF = Flutter page view.
              Semantics(
                label: 'Embedded EPUB view',
                toggled: nativeEpubView,
                onTap: () => onNativeEpubViewChange(!nativeEpubView),
                child: ExcludeSemantics(
                  child: SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Embedded EPUB view'),
                    subtitle: const Text(
                      'On: render EPUB XHTML/CSS in the native styled WebView; off: use the Flutter page view',
                    ),
                    value: nativeEpubView,
                    onChanged: onNativeEpubViewChange,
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

class _SheetCloseButton extends StatelessWidget {
  const _SheetCloseButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 48,
      height: 48,
      child: Semantics(
        button: true,
        label: 'Close sheet',
        onTap: onPressed,
        child: ExcludeSemantics(
          child: IconButton(
            icon: const Icon(Icons.close),
            onPressed: onPressed,
          ),
        ),
      ),
    );
  }
}
