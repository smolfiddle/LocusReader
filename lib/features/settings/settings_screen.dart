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
                  style: text.titleLarge?.copyWith(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    color: tokens.onHeader,
                  ),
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
                // S13/D160: bottom clearance below the last section.
                padding: const EdgeInsets.only(bottom: 16),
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
                            fontSize: 13,
                            color: tokens.onChrome,
                          ),
                        ),
                        const SizedBox(height: 12),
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
                        for (
                          var i = 0;
                          i < kFormatHandlers.length;
                          i++
                        ) ...<Widget>[
                          Semantics(
                            label: '${kFormatHandlers[i].label} format handler',
                            toggled: controller.isFormatEnabled(
                              kFormatHandlers[i].keys,
                            ),
                            // D42/AC-75: ExcludeSemantics hides SwitchListTile's
                            // own action, so TalkBack needs this outer tap handler.
                            onTap: () => unawaited(
                              controller.setFormatEnabled(
                                kFormatHandlers[i].keys,
                                kFormatHandlers[i].primaryKey,
                                !controller.isFormatEnabled(
                                  kFormatHandlers[i].keys,
                                ),
                              ),
                            ),
                            child: ExcludeSemantics(
                              child: BevelFrame(
                                tokens: tokens,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                child: SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  // VP-10/D162: 28dp mark column + 12dp gap
                                  // aligns titles with the radio rows; the
                                  // switch is the sole state indicator (VP-15).
                                  secondary: const SizedBox(
                                    width: 28,
                                    height: 28,
                                  ),
                                  minLeadingWidth: 28,
                                  horizontalTitleGap: 12,
                                  title: Text(
                                    kFormatHandlers[i].label,
                                    style: text.bodyLarge?.copyWith(
                                      fontFamily: 'sans-serif',
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                      color: tokens.onChrome,
                                    ),
                                  ),
                                  subtitle: Text(
                                    kFormatHandlers[i].detail,
                                    style: text.bodyMedium?.copyWith(
                                      fontFamily: 'sans-serif',
                                      fontSize: 12,
                                      color: tokens.onChrome,
                                    ),
                                  ),
                                  value: controller.isFormatEnabled(
                                    kFormatHandlers[i].keys,
                                  ),
                                  activeThumbColor: tokens.accentOnSurface,
                                  activeTrackColor: tokens.accentOnSurface
                                      .withValues(alpha: 0.45),
                                  inactiveThumbColor: tokens.bevelLight,
                                  inactiveTrackColor: tokens.progressTrack,
                                  onChanged: (bool value) => unawaited(
                                    controller.setFormatEnabled(
                                      kFormatHandlers[i].keys,
                                      kFormatHandlers[i].primaryKey,
                                      value,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (i < kFormatHandlers.length - 1)
                            const SizedBox(height: 12),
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
                              for (
                                var i = 0;
                                i < ReadingTheme.values.length;
                                i++
                              ) ...<Widget>[
                                SettingsBevelRadio<ReadingTheme>(
                                  semanticsLabel:
                                      'Reading theme: ${locusReadingThemeLabel(ReadingTheme.values[i])}',
                                  title: locusReadingThemeLabel(
                                    ReadingTheme.values[i],
                                  ),
                                  value: ReadingTheme.values[i],
                                  groupValue: controller.readingTheme,
                                  tokens: tokens,
                                  onTap: () => unawaited(
                                    controller.setReadingTheme(
                                      ReadingTheme.values[i],
                                    ),
                                  ),
                                ),
                                if (i < ReadingTheme.values.length - 1)
                                  const SizedBox(height: 12),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Accent swatch',
                          style: text.titleMedium?.copyWith(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            fontFamily: 'serif',
                            color: tokens.onChrome,
                          ),
                        ),
                        const SizedBox(height: 8),
                        // D162/VP-12: equal-width 2-column swatch tiles; row
                        // height scales with text scale to prevent 2x overflow.
                        GridView.count(
                          crossAxisCount: 2,
                          crossAxisSpacing: 8,
                          mainAxisSpacing: 8,
                          childAspectRatio:
                              2.0 / MediaQuery.textScalerOf(context).scale(1.0),
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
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
                              for (
                                var i = 0;
                                i < _cacheCapsMb.length;
                                i++
                              ) ...<Widget>[
                                SettingsBevelRadio<int>(
                                  semanticsLabel:
                                      'Session cache cap: ${_cacheCapsMb[i]} megabytes',
                                  title: '${_cacheCapsMb[i]} MB',
                                  subtitle: _cacheCapsMb[i] == 256
                                      ? 'Default'
                                      : null,
                                  value: _cacheCapsMb[i],
                                  groupValue: controller.cacheCapMb,
                                  tokens: tokens,
                                  onTap: () => unawaited(
                                    controller.setCacheCapMb(_cacheCapsMb[i]),
                                  ),
                                ),
                                if (i < _cacheCapsMb.length - 1)
                                  const SizedBox(height: 12),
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
                        const SizedBox(height: 12),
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
                            fontSize: 13,
                            color: tokens.onChrome,
                          ),
                        ),
                        const SizedBox(height: 12),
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
        // S18/D162: align header (16dp PinstripeHeader inset), content and
        // actions on the same 16dp column, with top breathing room on actions.
        contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        actionsPadding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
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
        // S18/D162: align header (16dp PinstripeHeader inset), content and
        // actions on the same 16dp column, with top breathing room on actions.
        contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        actionsPadding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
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
                              fontSize: 20,
                              fontWeight: FontWeight.w600,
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
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 24,
                        ),
                        child: Text(
                          'No diagnostic entries yet.',
                          style: TextStyle(
                            fontFamily: 'sans-serif',
                            color: tokens.onChrome,
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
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
      // D160/VP-10: 24dp between sections and 12dp outer inset so nested
      // row padding does not produce a doubled ~52dp left gutter.
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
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
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  fontFamily: 'serif',
                  color: tokens.onHeader,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    description,
                    style: text.bodyMedium?.copyWith(
                      fontSize: 13,
                      fontFamily: 'sans-serif',
                      color: tokens.onChrome,
                    ),
                  ),
                  const SizedBox(height: 12),
                  ...children,
                ],
              ),
            ),
            // VP-06/S12: BevelFrame's bottom border alone closes the section
            // (12dp clearance above; no doubled visible border).
          ],
        ),
      ),
    );
  }
}
