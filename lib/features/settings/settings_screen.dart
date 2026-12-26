import 'dart:async';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/chrome.dart';
import '../../core/errors.dart';
import '../../core/theme.dart';
import '../picker_recent/locus_message_cards.dart';
import 'format_handlers.dart';
import 'settings_controls.dart';
import 'theme_labels.dart';

/// D9/D70/D145: exactly six grouped beveled areas; no import-folder control (D10).
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  static const List<int> _cacheCapsMb = <int>[64, 128, 256, 512];

  /// DC-10/V-07: tapping the error card's recovery button performs the named action.
  void _handleErrorAction(LocusUiError error, LocusController controller) {
    switch (error.action) {
      case LocusErrorAction.repick || LocusErrorAction.pickFile:
        unawaited(controller.pickFileAndOpen());
      case LocusErrorAction.reload:
        unawaited(controller.confirmReload());
      case LocusErrorAction.closeBook:
        unawaited(controller.closeReader());
      case LocusErrorAction.none:
        controller.showPicker();
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = LocusScope.of(context);
    final tokens = controller.tokens;
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(64),
        child: PinstripeHeader(
          tokens: tokens,
          height: 64,
          child: Row(
            children: <Widget>[
              SizedBox(
                width: 48,
                height: 48,
                child: Semantics(
                  button: true,
                  label: 'Back to recently read',
                  onTap: controller.showPicker,
                  child: ExcludeSemantics(
                    child: GestureDetector(
                      onTap: controller.showPicker,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: tokens.onHeader.withValues(alpha: 0.7),
                            width: 1,
                          ),
                        ),
                        child: Center(
                          child: Icon(
                            Icons.arrow_back,
                            color: tokens.onHeader,
                            size: 22,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Settings',
                  style: text.titleLarge?.copyWith(color: tokens.onHeader),
                ),
              ),
            ],
          ),
        ),
      ),
      body: Container(
        color: tokens.chrome,
        // D106/D109/D152: flat backdrop with 2px outer chrome bevel and 1px inner frame.
        child: BevelFrame(
          tokens: tokens,
          thick: true,
          child: SafeArea(
            child: BevelFrame(
              tokens: tokens,
              raised: false,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    // DC-10/V-07: share the Picker error card and its recovery action.
                    if (controller.error != null)
                      LocusErrorCard(
                        error: controller.error!,
                        onAction: () =>
                            _handleErrorAction(controller.error!, controller),
                      ),
                    // 1. SD card access / folder grants
                    _SettingsSection(
                      tokens: tokens,
                      title: 'SD card access / folder grants',
                      description:
                          'Grant access to a folder so its images can be read in place without copying.',
                      children: <Widget>[
                        Text(
                          controller.hasTreeGrant
                              ? 'A folder grant is active on this device.'
                              : 'No folder grant yet.',
                          style: text.bodyMedium?.copyWith(
                            color: tokens.onChrome,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: BevelButton(
                            label: 'Grant folder access',
                            icon: Icons.folder_shared_outlined,
                            tokens: tokens,
                            onPressed: () =>
                                unawaited(controller.takeTreeGrant()),
                          ),
                        ),
                      ],
                    ),
                    // 2. Format handlers
                    _SettingsSection(
                      tokens: tokens,
                      title: 'Format handlers',
                      description:
                          'Choose which claimed formats Locus Reader handles. OS share visibility is unchanged.',
                      children: <Widget>[
                        for (final option in kFormatHandlers) ...<Widget>[
                          Semantics(
                            label: '${option.label} format handler',
                            toggled: controller.isFormatEnabled(option.keys),
                            // D42/AC-75: ExcludeSemantics hides SwitchListTile's
                            // own action, so TalkBack needs this outer tap handler.
                            onTap: () => unawaited(
                              controller.setFormatEnabled(
                                option.keys,
                                option.primaryKey,
                                !controller.isFormatEnabled(option.keys),
                              ),
                            ),
                            child: ExcludeSemantics(
                              child: BevelFrame(
                                tokens: tokens,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                                child: SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  secondary: SettingsBevelCheckbox(
                                    checked: controller.isFormatEnabled(
                                      option.keys,
                                    ),
                                    tokens: tokens,
                                  ),
                                  title: Text(
                                    option.label,
                                    style: text.bodyLarge?.copyWith(
                                      fontFamily: 'sans-serif',
                                      color: tokens.onChrome,
                                    ),
                                  ),
                                  subtitle: Text(
                                    option.detail,
                                    style: text.bodyMedium?.copyWith(
                                      fontFamily: 'sans-serif',
                                      color: tokens.onChrome,
                                    ),
                                  ),
                                  value: controller.isFormatEnabled(
                                    option.keys,
                                  ),
                                  activeThumbColor: tokens.accentOnSurface,
                                  activeTrackColor: tokens.accentOnSurface
                                      .withValues(alpha: 0.45),
                                  inactiveThumbColor: tokens.bevelLight,
                                  inactiveTrackColor: tokens.progressTrack,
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
                          ),
                          const SizedBox(height: 6),
                        ],
                      ],
                    ),
                    // 3. Reading theme, including the four accent swatches (D145).
                    _SettingsSection(
                      tokens: tokens,
                      title: 'Reading theme',
                      description:
                          'Choose dark (default), light, or sepia. The app does not follow system night mode.',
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
                              for (final mode
                                  in ReadingTheme.values) ...<Widget>[
                                SettingsBevelRadio<ReadingTheme>(
                                  semanticsLabel:
                                      'Reading theme: ${locusReadingThemeLabel(mode)}',
                                  title: locusReadingThemeLabel(mode),
                                  value: mode,
                                  groupValue: controller.readingTheme,
                                  tokens: tokens,
                                  onTap: () => unawaited(
                                    controller.setReadingTheme(mode),
                                  ),
                                ),
                                const SizedBox(height: 6),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Accent swatch',
                          style: text.titleMedium?.copyWith(
                            fontFamily: 'serif',
                            color: tokens.onChrome,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: <Widget>[
                            for (final accent in LocusAccent.values)
                              SettingsAccentSwatch(
                                accent: accent,
                                selected: accent == controller.accent,
                                tokens: tokens,
                                onTap: () =>
                                    unawaited(controller.setAccent(accent)),
                              ),
                          ],
                        ),
                      ],
                    ),
                    // 4. Session cache cap
                    _SettingsSection(
                      tokens: tokens,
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
                              for (final cap in _cacheCapsMb) ...<Widget>[
                                SettingsBevelRadio<int>(
                                  semanticsLabel:
                                      'Session cache cap: $cap megabytes',
                                  title: '$cap MB',
                                  subtitle: cap == 256 ? 'Default' : null,
                                  value: cap,
                                  groupValue: controller.cacheCapMb,
                                  tokens: tokens,
                                  onTap: () =>
                                      unawaited(controller.setCacheCapMb(cap)),
                                ),
                                const SizedBox(height: 6),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                    // 5. Clear recent books (including metadata JSON export)
                    _SettingsSection(
                      tokens: tokens,
                      title: 'Clear recent books',
                      description:
                          'Export reading metadata as JSON, or clear recent book entries from this device.',
                      children: <Widget>[
                        Align(
                          alignment: Alignment.centerLeft,
                          child: BevelButton(
                            label: 'Export metadata JSON',
                            icon: Icons.save_alt_outlined,
                            tokens: tokens,
                            onPressed: () =>
                                unawaited(_showExportDialog(context)),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: BevelButton(
                            label: 'Clear recent books',
                            icon: Icons.delete_outline,
                            tokens: tokens,
                            onPressed: () => unawaited(_confirmClear(context)),
                          ),
                        ),
                      ],
                    ),
                    // 6. About / privacy (including local diagnostic log viewer)
                    _SettingsSection(
                      tokens: tokens,
                      title: 'About / privacy',
                      description:
                          'Locus Reader opens files read-only in place. No copies of book bytes are created, no network permission is requested, and no diagnostics leave this device.',
                      children: <Widget>[
                        Text(
                          'Apache-2.0 with UnRAR and third-party notices shipped in the app.',
                          style: text.bodyMedium?.copyWith(
                            color: tokens.onChrome,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: BevelButton(
                            label: 'View local diagnostic log',
                            icon: Icons.article_outlined,
                            tokens: tokens,
                            onPressed: () => unawaited(_showLogSheet(context)),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showExportDialog(BuildContext context) async {
    final controller = LocusScope.of(context);
    final tokens = controller.tokens;
    final json = await controller.exportMetadata();
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        backgroundColor: tokens.chrome,
        titlePadding: EdgeInsets.zero,
        contentPadding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
        actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        title: PinstripeHeader(
          tokens: tokens,
          height: 48,
          child: Text(
            'Metadata JSON',
            style: Theme.of(dialogContext).textTheme.titleMedium?.copyWith(
              fontFamily: 'serif',
              color: tokens.onHeader,
            ),
          ),
        ),
        content: BevelFrame(
          tokens: tokens,
          child: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: SelectableText(
                json,
                style: TextStyle(
                  fontFamily: 'sans-serif',
                  color: tokens.onChrome,
                ),
              ),
            ),
          ),
        ),
        actions: <Widget>[
          BevelButton(
            label: 'Close metadata export',
            tokens: tokens,
            onPressed: () => Navigator.of(dialogContext).pop(),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmClear(BuildContext context) async {
    final controller = LocusScope.of(context);
    final tokens = controller.tokens;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        backgroundColor: tokens.chrome,
        titlePadding: EdgeInsets.zero,
        contentPadding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
        actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        title: PinstripeHeader(
          tokens: tokens,
          height: 48,
          child: Text(
            'Clear recent books?',
            style: Theme.of(dialogContext).textTheme.titleMedium?.copyWith(
              fontFamily: 'serif',
              color: tokens.onHeader,
            ),
          ),
        ),
        content: Text(
          'Recent book entries are removed from this device. Your files are not changed.',
          style: TextStyle(fontFamily: 'sans-serif', color: tokens.onChrome),
        ),
        actions: <Widget>[
          BevelButton(
            label: 'Cancel clearing recent books',
            tokens: tokens,
            onPressed: () => Navigator.of(dialogContext).pop(false),
          ),
          BevelButton(
            label: 'Confirm clear recent books',
            tokens: tokens,
            onPressed: () => Navigator.of(dialogContext).pop(true),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      await controller.clearRecents();
    }
  }

  /// D44/AC-55: local-only log viewer inside About / privacy.
  Future<void> _showLogSheet(BuildContext context) async {
    final controller = LocusScope.of(context);
    final tokens = controller.tokens;
    final lines = await controller.loadLogs();
    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: tokens.chrome,
      builder: (BuildContext sheetContext) => SafeArea(
        child: BevelFrame(
          tokens: tokens,
          thick: true,
          child: Column(
            children: <Widget>[
              PinstripeHeader(
                tokens: tokens,
                height: 64,
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        'Local diagnostic log',
                        style: Theme.of(sheetContext).textTheme.titleLarge
                            ?.copyWith(
                              fontFamily: 'serif',
                              color: tokens.onHeader,
                            ),
                      ),
                    ),
                    SizedBox(
                      width: 48,
                      height: 48,
                      child: Semantics(
                        button: true,
                        label: 'Close diagnostic log',
                        onTap: () => Navigator.of(sheetContext).pop(),
                        child: ExcludeSemantics(
                          child: GestureDetector(
                            onTap: () => Navigator.of(sheetContext).pop(),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: tokens.onHeader.withValues(alpha: 0.7),
                                  width: 1,
                                ),
                              ),
                              child: Center(
                                child: Icon(
                                  Icons.close,
                                  color: tokens.onHeader,
                                  size: 22,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: lines.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          'No diagnostic entries yet.',
                          style: TextStyle(
                            fontFamily: 'sans-serif',
                            color: tokens.onChrome,
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        itemCount: lines.length,
                        itemBuilder: (BuildContext context, int index) =>
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: SelectableText(
                                lines[index],
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(color: tokens.onChrome),
                              ),
                            ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// D119/D133/D152: one grouped 1px bevel panel with a pinstriped section header.
class _SettingsSection extends StatelessWidget {
  const _SettingsSection({
    required this.tokens,
    required this.title,
    required this.description,
    required this.children,
  });

  final LocusTokens tokens;
  final String title;
  final String description;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: BevelFrame(
        tokens: tokens,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            PinstripeHeader(
              tokens: tokens,
              height: 44,
              child: Text(
                title,
                style: text.titleMedium?.copyWith(
                  fontFamily: 'serif',
                  color: tokens.onHeader,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    description,
                    style: text.bodyMedium?.copyWith(
                      fontFamily: 'sans-serif',
                      color: tokens.onChrome,
                    ),
                  ),
                  const SizedBox(height: 12),
                  ...children,
                ],
              ),
            ),
            Divider(height: 1, thickness: 1, color: tokens.outline),
          ],
        ),
      ),
    );
  }
}
