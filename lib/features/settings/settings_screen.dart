import 'dart:async';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/theme.dart';
import 'format_handlers.dart';

/// D9/D70/D73: exactly six settings areas; no import-folder control (D56).
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  static const List<int> _cacheCapsMb = <int>[64, 128, 256, 512];

  @override
  Widget build(BuildContext context) {
    final controller = LocusScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
        leading: SizedBox(
          width: 48,
          height: 48,
          child: Semantics(
            button: true,
            label: 'Back to recently read',
            child: ExcludeSemantics(
              child: IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: controller.showPicker,
              ),
            ),
          ),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (controller.error != null)
                Container(
                  margin: const EdgeInsets.fromLTRB(24, 8, 24, 4),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: scheme.errorContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    controller.error!.message,
                    style: text.bodyMedium?.copyWith(
                      color: scheme.onErrorContainer,
                    ),
                  ),
                ),
              // 1. SD card access / folder grants
              _SettingsSection(
                title: 'SD card access / folder grants',
                description:
                    'Grant access to a folder so its images can be read in place without copying.',
                children: <Widget>[
                  Text(
                    controller.hasTreeGrant
                        ? 'A folder grant is active on this device.'
                        : 'No folder grant yet.',
                    style: text.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Semantics(
                    button: true,
                    label: 'Grant folder access',
                    child: OutlinedButton.icon(
                      onPressed: () => unawaited(controller.takeTreeGrant()),
                      icon: const Icon(Icons.folder_shared_outlined),
                      label: const Text('Grant folder access'),
                    ),
                  ),
                ],
              ),
              // 2. Format handlers
              _SettingsSection(
                title: 'Format handlers',
                description:
                    'Choose which claimed formats Locus Reader handles. OS share visibility is unchanged.',
                children: <Widget>[
                  for (final option in kFormatHandlers)
                    Semantics(
                      label: '${option.label} format handler',
                      toggled: controller.isFormatEnabled(option.keys),
                      child: ExcludeSemantics(
                        child: SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(option.label),
                          subtitle: Text(option.detail),
                          value: controller.isFormatEnabled(option.keys),
                          onChanged: (bool value) => unawaited(
                            controller.setFormatEnabled(
                              option.keys,
                              option.primaryKey,
                              value,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              // 3. Reading theme
              _SettingsSection(
                title: 'Reading theme',
                description:
                    'Follow system day/night, or choose a fixed theme.',
                children: <Widget>[
                  RadioGroup<ReadingTheme>(
                    groupValue: controller.readingTheme,
                    onChanged: (ReadingTheme? value) {
                      if (value != null) {
                        unawaited(controller.setReadingTheme(value));
                      }
                    },
                    child: Column(
                      children: <Widget>[
                        for (final mode in ReadingTheme.values)
                          Semantics(
                            label: 'Reading theme: ${mode.label}',
                            checked: mode == controller.readingTheme,
                            inMutuallyExclusiveGroup: true,
                            child: ExcludeSemantics(
                              child: RadioListTile<ReadingTheme>(
                                contentPadding: EdgeInsets.zero,
                                title: Text(mode.label),
                                value: mode,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              // 4. Session cache cap
              _SettingsSection(
                title: 'Session cache cap',
                description:
                    'Default 256 MB for streaming buffers. When the cap is reached, buffered pages stay readable.',
                children: <Widget>[
                  RadioGroup<int>(
                    groupValue: controller.cacheCapMb,
                    onChanged: (int? value) {
                      if (value != null) {
                        unawaited(controller.setCacheCapMb(value));
                      }
                    },
                    child: Column(
                      children: <Widget>[
                        for (final cap in _cacheCapsMb)
                          Semantics(
                            label: 'Session cache cap: $cap megabytes',
                            checked: cap == controller.cacheCapMb,
                            inMutuallyExclusiveGroup: true,
                            child: ExcludeSemantics(
                              child: RadioListTile<int>(
                                contentPadding: EdgeInsets.zero,
                                title: Text('$cap MB'),
                                subtitle: cap == 256
                                    ? const Text('Default')
                                    : null,
                                value: cap,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              // 5. Clear recent books (including metadata JSON export)
              _SettingsSection(
                title: 'Clear recent books',
                description:
                    'Export reading metadata as JSON, or clear recent book entries from this device.',
                children: <Widget>[
                  Semantics(
                    button: true,
                    label: 'Export metadata JSON',
                    child: OutlinedButton.icon(
                      onPressed: () => unawaited(_showExportDialog(context)),
                      icon: const Icon(Icons.save_alt_outlined),
                      label: const Text('Export metadata JSON'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Semantics(
                    button: true,
                    label: 'Clear all recent books',
                    child: TextButton.icon(
                      onPressed: () => unawaited(_confirmClear(context)),
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Clear recent books'),
                    ),
                  ),
                ],
              ),
              // 6. About / privacy (including local diagnostic log viewer)
              _SettingsSection(
                title: 'About / privacy',
                description:
                    'Locus Reader opens files read-only in place. No copies of book bytes are created, no network permission is requested, and no diagnostics leave this device.',
                children: <Widget>[
                  Text(
                    'Apache-2.0 with UnRAR and third-party notices shipped in the app.',
                    style: text.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Semantics(
                    button: true,
                    label: 'View local diagnostic log',
                    child: OutlinedButton.icon(
                      onPressed: () => unawaited(_showLogSheet(context)),
                      icon: const Icon(Icons.article_outlined),
                      label: const Text('View local diagnostic log'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showExportDialog(BuildContext context) async {
    final json = await LocusScope.of(context).exportMetadata();
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('Metadata JSON'),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(child: SelectableText(json)),
        ),
        actions: <Widget>[
          Semantics(
            button: true,
            label: 'Close metadata export',
            child: TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Close'),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmClear(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('Clear recent books?'),
        content: const Text(
          'Recent book entries are removed from this device. Your files are not changed.',
        ),
        actions: <Widget>[
          Semantics(
            button: true,
            label: 'Cancel clearing recent books',
            child: TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
          ),
          Semantics(
            button: true,
            label: 'Confirm clear recent books',
            child: TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Clear recent books'),
            ),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      await LocusScope.of(context).clearRecents();
    }
  }

  /// D44/AC-55: local-only log viewer inside About / privacy.
  Future<void> _showLogSheet(BuildContext context) async {
    final lines = await LocusScope.of(context).loadLogs();
    if (!context.mounted) return;
    await showModalBottomSheet<void>(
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
                      'Local diagnostic log',
                      style: Theme.of(sheetContext).textTheme.titleLarge,
                    ),
                  ),
                  SizedBox(
                    width: 48,
                    height: 48,
                    child: Semantics(
                      button: true,
                      label: 'Close diagnostic log',
                      child: ExcludeSemantics(
                        child: IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.of(sheetContext).pop(),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: lines.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('No diagnostic entries yet.'),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      itemCount: lines.length,
                      itemBuilder: (BuildContext context, int index) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: SelectableText(
                          lines[index],
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({
    required this.title,
    required this.description,
    required this.children,
  });

  final String title;
  final String description;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(title, style: text.titleMedium),
          const SizedBox(height: 4),
          Text(
            description,
            style: text.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          ...children,
          const SizedBox(height: 8),
          const Divider(),
        ],
      ),
    );
  }
}
