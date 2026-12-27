import 'dart:async';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/chrome.dart';
import '../../core/contracts.dart';
import '../../core/errors.dart';
import '../../core/message_cards.dart';
import '../../core/theme.dart';
import 'format_handlers.dart';
import 'settings_controls.dart';
import 'theme_labels.dart';

/// D9/D70/D145: exactly six grouped beveled areas; no import-folder control (D10).
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen>
    with WidgetsBindingObserver {
  static const List<int> _cacheCapsMb = <int>[64, 128, 256, 512];

  bool _granting = false;
  bool _exporting = false;
  bool _loadingLogs = false;
  List<PinEntry> _pins = const <PinEntry>[];
  bool _pinsLoading = true;
  String? _pinsError;
  bool _storageSupported = true;
  bool _storageGranted = false;
  bool _storageLoading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_pinsLoading) _loadPins();
    if (_storageLoading) _loadStorageStatus();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_loadStorageStatus(silent: true));
    }
  }

  Future<void> _loadStorageStatus({bool silent = false}) async {
    final controller = LocusScope.of(context);
    if (!silent && mounted) setState(() => _storageLoading = true);
    try {
      final status = await controller.storageAccessStatus();
      if (!mounted) return;
      setState(() {
        _storageSupported = status.supported;
        _storageGranted = status.granted;
        _storageLoading = false;
      });
    } on Object {
      if (mounted) setState(() => _storageLoading = false);
    }
  }

  Future<void> _manageStorageAccess() async {
    final controller = LocusScope.of(context);
    await controller.requestStorageAccess();
  }

  Future<void> _loadPins() async {
    final controller = LocusScope.of(context);
    setState(() {
      _pinsLoading = true;
      _pinsError = null;
    });
    try {
      final pins = await controller.browserRoots();
      if (mounted) setState(() => _pins = pins);
    } on Object {
      if (mounted) {
        setState(
          () => _pinsError = 'Could not load pinned folders. Tap Retry.',
        );
      }
    } finally {
      if (mounted) setState(() => _pinsLoading = false);
    }
  }

  /// DC-10/D79/D85: tapping the error card's recovery button performs the
  /// named action; reload is gated on an active session and confirmation.
  void _handleErrorAction(
    BuildContext context,
    LocusUiError error,
    LocusController controller,
  ) {
    switch (error.action) {
      case LocusErrorAction.repick || LocusErrorAction.pickFile:
        unawaited(controller.pickFileAndOpen());
      case LocusErrorAction.reload:
        // D37/D79/D85: reload needs a live reader session; never silently no-op.
        final sessionId = controller.openResult?.sessionId;
        if (sessionId == null || sessionId.isEmpty) {
          controller.showPicker();
          return;
        }
        controller.requestReload();
        unawaited(_confirmReload(context, controller));
      case LocusErrorAction.closeBook:
        unawaited(controller.closeReader());
      case LocusErrorAction.none:
        controller.showPicker();
    }
  }

  Future<void> _confirmReload(
    BuildContext context,
    LocusController controller,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        final tokens = controller.tokens;
        return AlertDialog(
          backgroundColor: tokens.chrome,
          titlePadding: EdgeInsets.zero,
          // D162: align header, content and actions on the 16dp column.
          contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          actionsPadding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
          title: PinstripeHeader(
            tokens: tokens,
            height: 48,
            child: Text(
              'Reload this book?',
              style: Theme.of(dialogContext).textTheme.titleMedium?.copyWith(
                fontFamily: 'serif',
                color: tokens.onHeader,
              ),
            ),
          ),
          content: Text(
            'The source file changed on your device. Reloading updates your '
            'position, bookmarks, and notes.',
            style: TextStyle(
              fontFamily: 'sans-serif',
              fontSize: LocusChromeMetrics.helperSize,
              height: LocusChromeMetrics.helperHeight,
              color: tokens.onChrome,
            ),
          ),
          actions: <Widget>[
            BevelButton(
              label: 'Cancel reload',
              tokens: tokens,
              onPressed: () => Navigator.of(dialogContext).pop(false),
            ),
            BevelButton(
              label: 'Reload now',
              tokens: tokens,
              onPressed: () => Navigator.of(dialogContext).pop(true),
            ),
          ],
        );
      },
    );
    if (confirmed == true && mounted) {
      await controller.confirmReload();
    } else {
      // D79/D85: dismissing the dialog must clear the pending reload flag.
      controller.cancelReload();
    }
  }

  Future<void> _takeTreeGrant() async {
    if (_granting) return;
    setState(() => _granting = true);
    try {
      await LocusScope.of(context).takeTreeGrant();
    } finally {
      if (mounted) setState(() => _granting = false);
    }
  }

  Future<void> _showExportDialog() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    final controller = LocusScope.of(context);
    final tokens = controller.tokens;
    String? json;
    try {
      json = await controller.exportMetadata();
    } on LocusUiError {
      // DC-10: the failure is already surfaced through the controller's error card.
      json = null;
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
    if (!mounted || json == null) return;
    await showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        backgroundColor: tokens.chrome,
        titlePadding: EdgeInsets.zero,
        // D162: align header (16dp PinstripeHeader inset), content and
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
                json!,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: LocusChromeMetrics.helperSize,
                  height: LocusChromeMetrics.helperHeight,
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

  Future<void> _confirmClear() async {
    final controller = LocusScope.of(context);
    final tokens = controller.tokens;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        backgroundColor: tokens.chrome,
        titlePadding: EdgeInsets.zero,
        // D162: align header (16dp PinstripeHeader inset), content and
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
          style: TextStyle(
            fontFamily: 'sans-serif',
            fontSize: LocusChromeMetrics.helperSize,
            height: LocusChromeMetrics.helperHeight,
            color: tokens.onChrome,
          ),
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
    if (confirmed == true && mounted) {
      await controller.clearRecents();
    }
  }

  /// D44/AC-55: local-only log viewer inside About / privacy.
  Future<void> _showLogSheet() async {
    if (_loadingLogs) return;
    setState(() => _loadingLogs = true);
    final controller = LocusScope.of(context);
    final tokens = controller.tokens;
    List<String>? lines;
    try {
      lines = await controller.loadLogs();
    } finally {
      if (mounted) setState(() => _loadingLogs = false);
    }
    if (!mounted) return;
    final diagnosticLines = lines;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: tokens.chrome,
      builder: (BuildContext sheetContext) => BevelFrame(
        tokens: tokens,
        thick: true,
        // D106/D160: SafeArea sits inside the outer bevel so it wraps only content.
        child: SafeArea(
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
                child: diagnosticLines.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 24,
                        ),
                        child: Text(
                          'No diagnostic entries yet.',
                          style: TextStyle(
                            fontFamily: 'sans-serif',
                            fontSize: LocusChromeMetrics.helperSize,
                            color: tokens.onChrome,
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        itemCount: diagnosticLines.length,
                        itemBuilder: (BuildContext context, int index) =>
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: SelectableText(
                                diagnosticLines[index],
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: LocusChromeMetrics.helperSize,
                                  height: LocusChromeMetrics.helperHeight,
                                  color: tokens.onChrome,
                                ),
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

  @override
  Widget build(BuildContext context) {
    final controller = LocusScope.of(context);
    final tokens = controller.tokens;
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: PreferredSize(
        // D160/DC-19: PinstripeHeader adds the status-bar inset via SafeArea.
        preferredSize: Size.fromHeight(
          LocusChromeMetrics.appBarHeight + MediaQuery.paddingOf(context).top,
        ),
        child: PinstripeHeader(
          tokens: tokens,
          height: LocusChromeMetrics.appBarHeight,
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
        // D106/D109/D152/D160: flat backdrop with a single 2px outer chrome bevel.
        child: BevelFrame(
          tokens: tokens,
          thick: true,
          child: SafeArea(
            child: SingleChildScrollView(
              // D160: bottom clearance below the last section.
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  // DC-10/D79/D85: share the Picker error card and its recovery action.
                  if (controller.error != null)
                    LocusErrorCard(
                      error: controller.error!,
                      onAction: () => _handleErrorAction(
                        context,
                        controller.error!,
                        controller,
                      ),
                    ),
                  // 1. SD card access / folder grants (D178/D204/D222)
                  _SettingsSection(
                    tokens: tokens,
                    title: 'SD card access / folder grants',
                    description:
                        'Browse books directly with All files access, or add read-only folders to browse in place without copying.',
                    children: <Widget>[
                      if (_storageSupported) ...<Widget>[
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              'All files access',
                              style: text.bodyMedium?.copyWith(
                                fontSize: LocusChromeMetrics.helperSize,
                                fontWeight: FontWeight.w600,
                                color: tokens.onChrome,
                              ),
                            ),
                            Text(
                              _storageGranted ? 'On' : 'Off',
                              style: text.bodyMedium?.copyWith(
                                fontSize: LocusChromeMetrics.helperSize,
                                color: tokens.onChrome,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: BevelButton(
                                label: 'Manage file access',
                                icon: Icons.folder_shared_outlined,
                                tokens: tokens,
                                onPressed: _storageLoading
                                    ? null
                                    : _manageStorageAccess,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (_pinsLoading)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 8),
                          child: LinearProgressIndicator(
                            semanticsLabel: 'Loading pinned folders',
                          ),
                        )
                      else if (_pinsError != null)
                        Text(
                          _pinsError!,
                          style: text.bodyMedium?.copyWith(
                            fontSize: LocusChromeMetrics.helperSize,
                            color: tokens.onChrome,
                          ),
                        )
                      else if (_pins.isEmpty)
                        Text(
                          'No added folders yet.',
                          style: text.bodyMedium?.copyWith(
                            fontSize: LocusChromeMetrics.helperSize,
                            color: tokens.onChrome,
                          ),
                        )
                      else
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            for (final pin in _pins)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Row(
                                  children: <Widget>[
                                    Expanded(
                                      child: Semantics(
                                        label: 'Added folder ${pin.label}',
                                        child: Text(
                                          pin.label,
                                          style: text.bodyMedium?.copyWith(
                                            fontSize:
                                                LocusChromeMetrics.helperSize,
                                            color: tokens.onChrome,
                                          ),
                                        ),
                                      ),
                                    ),
                                    SizedBox(
                                      height: 48,
                                      child: BevelButton(
                                        label: 'Unpin',
                                        icon: Icons.link_off_outlined,
                                        tokens: tokens,
                                        onPressed: () async {
                                          await controller.unpinTree(pin.uri);
                                          if (mounted) await _loadPins();
                                        },
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      const SizedBox(height: 12),
                      if (_granting)
                        _SettingsBusyBar(
                          label: 'Granting folder access',
                          tokens: tokens,
                        ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: BevelButton(
                          label: 'Grant folder access',
                          icon: Icons.folder_shared_outlined,
                          tokens: tokens,
                          onPressed: _granting ? null : _takeTreeGrant,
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
                                // D162: 28dp mark column + 12dp gap aligns
                                // titles with the radio rows; the switch is
                                // the sole state indicator.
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
                                    fontSize: LocusChromeMetrics.helperSize,
                                    color: tokens.onChrome,
                                  ),
                                ),
                                value: controller.isFormatEnabled(
                                  kFormatHandlers[i].keys,
                                ),
                                // AC-170: >=3:1 thumb/track in dark, light and sepia.
                                activeThumbColor: tokens.accentOnSurface,
                                activeTrackColor: tokens.accentOnSurface
                                    .withValues(alpha: 0.35),
                                inactiveThumbColor: tokens.onChrome,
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
                      // D162/AC-161: equal-width 2-column swatch tiles with
                      // intrinsic height so 2x text never overflows.
                      LayoutBuilder(
                        builder:
                            (BuildContext context, BoxConstraints constraints) {
                              final tileWidth = (constraints.maxWidth - 8) / 2;
                              return Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: <Widget>[
                                  for (final accent in LocusAccent.values)
                                    SizedBox(
                                      width: tileWidth,
                                      child: SettingsAccentSwatch(
                                        accent: accent,
                                        selected: accent == controller.accent,
                                        tokens: tokens,
                                        onTap: () => unawaited(
                                          controller.setAccent(accent),
                                        ),
                                      ),
                                    ),
                                ],
                              );
                            },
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
                      if (_exporting)
                        _SettingsBusyBar(
                          label: 'Exporting metadata',
                          tokens: tokens,
                        ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: BevelButton(
                          label: 'Export metadata JSON',
                          icon: Icons.save_alt_outlined,
                          tokens: tokens,
                          onPressed: _exporting ? null : _showExportDialog,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: BevelButton(
                          label: 'Clear recent books',
                          icon: Icons.delete_outline,
                          tokens: tokens,
                          onPressed: () => unawaited(_confirmClear()),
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
                          fontSize: LocusChromeMetrics.helperSize,
                          color: tokens.onChrome,
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (_loadingLogs)
                        _SettingsBusyBar(
                          label: 'Loading diagnostic log',
                          tokens: tokens,
                        ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: BevelButton(
                          label: 'View local diagnostic log',
                          icon: Icons.article_outlined,
                          tokens: tokens,
                          onPressed: _loadingLogs ? null : _showLogSheet,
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
      // D160/D162: 24dp between sections; 24dp outer inset matches
      // LocusMessageCardStyle.margin so section and error-card panels share a
      // column, while 16dp content padding matches PinstripeHeader.
      padding: const EdgeInsets.symmetric(
        horizontal: LocusChromeMetrics.appBarInset,
        vertical: 12,
      ),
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
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    description,
                    style: text.bodyMedium?.copyWith(
                      fontSize: LocusChromeMetrics.helperSize,
                      fontFamily: 'sans-serif',
                      color: tokens.onChrome,
                    ),
                  ),
                  const SizedBox(height: 12),
                  ...children,
                ],
              ),
            ),
            // D160: BevelFrame's bottom border alone closes the section
            // (12dp clearance above; no doubled visible border).
          ],
        ),
      ),
    );
  }
}

/// DC-5/D161: labeled, token-only busy bar for an in-flight Settings action.
class _SettingsBusyBar extends StatelessWidget {
  const _SettingsBusyBar({required this.label, required this.tokens});

  final String label;
  final LocusTokens tokens;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: BevelFrame(
      tokens: tokens,
      raised: false,
      padding: const EdgeInsets.all(2),
      background: tokens.progressTrack,
      child: LinearProgressIndicator(
        color: tokens.accentOnSurface,
        backgroundColor: tokens.progressTrack,
        semanticsLabel: label,
      ),
    ),
  );
}
