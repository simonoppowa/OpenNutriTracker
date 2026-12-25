import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/settings/data/auto_export_folder.dart';
import 'package:opennutritracker/features/settings/domain/auto_export_service.dart';
import 'package:opennutritracker/features/settings/domain/entity/auto_export_settings_entity.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/settings_rows.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The Settings row that opens [AutoExportScreen]. Shows a failed export
/// here already, so it does not wait for someone to open the page.
class AutoExportTile extends StatelessWidget {
  final AutoExportService service;
  final AppPalette palette;

  const AutoExportTile({
    super.key,
    required this.service,
    required this.palette,
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: service,
    builder: (context, _) => SettingsTile(
      identifier: 'settings-auto-export',
      palette: palette,
      icon: Icons.drive_folder_upload_rounded,
      title: S.of(context).autoExportLabel,
      subtitle: _subtitle(context, service.settings),
      showChevron: true,
      onTap: () =>
          Navigator.of(context).pushNamed(NavigationOptions.autoExportRoute),
    ),
  );

  String _subtitle(BuildContext context, AutoExportSettingsEntity settings) {
    final s = S.of(context);
    if (!settings.isEnabled) return s.autoExportOffLabel;
    if (settings.lastError != null) return s.autoExportFailedLabel;
    return _lastSuccess(context, settings);
  }
}

/// Settings → Automatic export (#1356): the folder, the last success, the
/// last error, and what the user should know before choosing a folder.
class AutoExportScreen extends StatefulWidget {
  final AutoExportService service;

  const AutoExportScreen({super.key, required this.service});

  @override
  State<AutoExportScreen> createState() => _AutoExportScreenState();
}

class _AutoExportScreenState extends State<AutoExportScreen> {
  /// True while the picker is open or a change of the setting is stored.
  bool _busy = false;

  AutoExportService get _service => widget.service;

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } on AutoExportFolderException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_errorText(S.of(context), error.error))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _onSwitched(bool on) async {
    if (!on) {
      await _run(_service.turnOff);
      return;
    }
    final s = S.of(context);
    // The page says the same, but turning the export on is the moment that
    // writes readable data outside the app, so it takes an explicit yes.
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(s.autoExportWarningTitle),
        content: Text(s.autoExportWarningBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(s.dialogCancelLabel),
          ),
          Semantics(
            identifier: 'auto-export-choose-folder',
            child: TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(s.autoExportChooseFolderAction),
            ),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted) return;
    await _run(_service.chooseFolder);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.autoExportLabel)),
      body: ListenableBuilder(
        listenable: _service,
        builder: (context, _) => ListView(
          children: [
            _note(context, s.autoExportDescription),
            _warning(context),
            Semantics(
              identifier: 'auto-export-enabled',
              child: SwitchListTile(
                secondary: const Icon(Icons.drive_folder_upload_rounded),
                title: Text(s.autoExportLabel),
                value: _service.settings.isEnabled,
                onChanged: _busy ? null : _onSwitched,
              ),
            ),
            if (_service.settings.isEnabled) ..._status(context),
            _note(context, s.autoExportTimingNote),
            _note(context, s.autoExportOneWayNote),
            _note(context, s.autoExportProfileNote),
          ],
        ),
      ),
    );
  }

  List<Widget> _status(BuildContext context) {
    final s = S.of(context);
    final settings = _service.settings;
    final error = settings.lastError;
    final exporting = _service.isExporting;
    final where = [settings.folderName, settings.fileName].nonNulls;
    return [
      Semantics(
        identifier: 'auto-export-folder',
        child: ListTile(
          leading: const Icon(Icons.folder_outlined),
          title: Text(s.autoExportFolderLabel),
          subtitle: Text(where.where((part) => part.isNotEmpty).join('\n')),
          enabled: !_busy,
          onTap: () => _run(_service.chooseFolder),
        ),
      ),
      Semantics(
        identifier: 'auto-export-now',
        child: ListTile(
          leading: const Icon(Icons.save_alt_rounded),
          title: Text(s.autoExportNowLabel),
          subtitle: Text(
            exporting
                ? s.autoExportRunningLabel
                : _lastSuccess(context, settings),
          ),
          enabled: !_busy && !exporting,
          onTap: () => unawaited(_service.exportNow()),
        ),
      ),
      if (error != null) _error(context, error),
    ];
  }

  Widget _error(BuildContext context, AutoExportError error) {
    final s = S.of(context);
    final color = Theme.of(context).colorScheme.error;
    return ListTile(
      leading: Icon(Icons.error_outline_rounded, color: color),
      title: Text(s.autoExportFailedLabel, style: TextStyle(color: color)),
      subtitle: Text(_errorText(s, error)),
    );
  }

  Widget _warning(BuildContext context) {
    final s = S.of(context);
    return ListTile(
      leading: const Icon(Icons.lock_open_rounded),
      title: Text(s.autoExportWarningTitle),
      subtitle: Text(s.autoExportWarningBody),
    );
  }

  Widget _note(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: Dimens.spacing16,
      vertical: Dimens.spacing8,
    ),
    child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
  );
}

String _lastSuccess(BuildContext context, AutoExportSettingsEntity settings) {
  final at = settings.lastSuccess;
  if (at == null) return S.of(context).autoExportNeverLabel;
  final locale = Localizations.localeOf(context).toLanguageTag();
  return S
      .of(context)
      .autoExportLastSuccessLabel(DateFormat.yMMMd(locale).add_Hm().format(at));
}

String _errorText(S s, AutoExportError error) => switch (error) {
  AutoExportError.accessLost => s.autoExportErrorAccessLost,
  AutoExportError.folderMissing => s.autoExportErrorFolderMissing,
  AutoExportError.storageFull => s.autoExportErrorStorageFull,
  AutoExportError.noFolderPicker => s.autoExportErrorNoFolderPicker,
  AutoExportError.unsupportedFolder => s.autoExportErrorUnsupportedFolder,
  AutoExportError.writeFailed => s.autoExportErrorWriteFailed,
  AutoExportError.exportFailed => s.autoExportErrorExportFailed,
};
