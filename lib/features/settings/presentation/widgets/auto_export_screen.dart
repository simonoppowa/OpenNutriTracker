import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/settings/data/auto_export_folder.dart';
import 'package:opennutritracker/features/settings/domain/auto_export_service.dart';
import 'package:opennutritracker/features/settings/domain/entity/auto_export_settings_entity.dart';
import 'package:opennutritracker/features/settings/domain/server_export_service.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/settings_rows.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The Settings row that opens [AutoExportScreen]. Shows a failed export
/// here already, so it does not wait for someone to open the page.
class AutoExportTile extends StatelessWidget {
  /// Null where the app cannot export to a folder.
  final AutoExportService? service;
  final ServerExportService server;
  final AppPalette palette;

  const AutoExportTile({
    super.key,
    required this.service,
    required this.server,
    required this.palette,
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([service, server]),
    builder: (context, _) => SettingsTile(
      identifier: 'settings-auto-export',
      palette: palette,
      icon: Icons.drive_folder_upload_rounded,
      title: S.of(context).autoExportLabel,
      subtitle: _subtitle(context),
      showChevron: true,
      onTap: () =>
          Navigator.of(context).pushNamed(NavigationOptions.autoExportRoute),
    ),
  );

  String _subtitle(BuildContext context) {
    final s = S.of(context);
    final active = [
      for (final target in [service, server])
        if (target != null && target.settings.isEnabled) target.settings,
    ];
    if (active.isEmpty) return s.autoExportOffLabel;
    if (active.any((settings) => settings.lastError != null)) {
      return s.autoExportFailedLabel;
    }
    // The older one: it says up to when every copy is complete.
    return _lastSuccess(
      context,
      active.reduce((a, b) {
        final first = a.lastSuccess;
        final second = b.lastSuccess;
        if (first == null || second == null) return first == null ? a : b;
        return first.isBefore(second) ? a : b;
      }),
    );
  }
}

/// Settings → Automatic export (#1356): the folder and the server (#585),
/// the last success and the last error of each, and what the user should
/// know before choosing one.
class AutoExportScreen extends StatefulWidget {
  /// Null where the app cannot export to a folder.
  final AutoExportService? service;
  final ServerExportService server;

  const AutoExportScreen({
    super.key,
    required this.service,
    required this.server,
  });

  @override
  State<AutoExportScreen> createState() => _AutoExportScreenState();
}

class _AutoExportScreenState extends State<AutoExportScreen> {
  /// True while the picker is open or a change of the setting is stored.
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } on AutoExportFolderException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(autoExportErrorText(S.of(context), error.error)),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _onServerSwitched(bool on) async {
    if (on) return _openServer();
    await _run(() async {
      try {
        await widget.server.turnOff();
      } catch (_) {
        // Not bound: the error of a storage plugin may quote what it holds.
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(S.of(context).autoExportServerTurnOffFailed)),
        );
      }
    });
  }

  void _openServer() =>
      Navigator.of(context).pushNamed(NavigationOptions.autoExportServerRoute);

  Future<void> _onSwitched(AutoExportService service, bool on) async {
    if (!on) {
      await _run(service.turnOff);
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
    await _run(service.chooseFolder);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final service = widget.service;
    final server = widget.server;
    return Scaffold(
      appBar: AppBar(title: Text(s.autoExportLabel)),
      body: ListenableBuilder(
        listenable: Listenable.merge([service, server]),
        builder: (context, _) => ListView(
          children: [
            if (service != null) _note(context, s.autoExportDescription),
            _warning(context),
            if (service != null) ...[
              Semantics(
                identifier: 'auto-export-enabled',
                child: SwitchListTile(
                  secondary: const Icon(Icons.drive_folder_upload_rounded),
                  title: Text(s.autoExportToFolderLabel),
                  value: service.settings.isEnabled,
                  onChanged: _busy ? null : (on) => _onSwitched(service, on),
                ),
              ),
              if (service.settings.isEnabled)
                ..._status(
                  context,
                  service,
                  identifier: 'auto-export',
                  title: s.autoExportFolderLabel,
                  icon: Icons.folder_outlined,
                  onChange: () => _run(service.chooseFolder),
                ),
            ],
            Semantics(
              identifier: 'auto-export-server-enabled',
              child: SwitchListTile(
                secondary: const Icon(Icons.cloud_upload_outlined),
                title: Text(s.autoExportServerLabel),
                subtitle: Text(s.autoExportServerDescription),
                value: server.settings.isEnabled,
                onChanged: _busy ? null : _onServerSwitched,
              ),
            ),
            if (server.settings.isEnabled)
              ..._status(
                context,
                server,
                identifier: 'auto-export-server',
                title: s.aiAssistEndpointFieldLabel,
                icon: Icons.dns_outlined,
                onChange: _openServer,
              ),
            _note(context, s.autoExportTimingNote),
            _note(context, s.autoExportOneWayNote),
            _note(context, s.autoExportRestoreNote),
            _note(context, s.autoExportProfileNote),
          ],
        ),
      ),
    );
  }

  List<Widget> _status(
    BuildContext context,
    AutoExportService service, {
    required String identifier,
    required String title,
    required IconData icon,
    required VoidCallback onChange,
  }) {
    final s = S.of(context);
    final settings = service.settings;
    final error = settings.lastError;
    final exporting = service.isExporting;
    final where = [settings.folderName, settings.fileName].nonNulls;
    return [
      Semantics(
        identifier: '$identifier-folder',
        child: ListTile(
          leading: Icon(icon),
          title: Text(title),
          subtitle: Text(where.where((part) => part.isNotEmpty).join('\n')),
          enabled: !_busy,
          onTap: onChange,
        ),
      ),
      Semantics(
        identifier: '$identifier-now',
        child: ListTile(
          leading: const Icon(Icons.save_alt_rounded),
          title: Text(s.autoExportNowLabel),
          subtitle: Text(
            exporting
                ? s.autoExportRunningLabel
                : _lastSuccess(context, settings),
          ),
          enabled: !_busy && !exporting,
          onTap: () => unawaited(service.exportNow()),
        ),
      ),
      if (error != null)
        _error(
          context,
          service.target == AutoExportTarget.server
              ? autoExportServerErrorText(s, error)
              : autoExportErrorText(s, error),
        ),
    ];
  }

  Widget _error(BuildContext context, String text) {
    final s = S.of(context);
    final color = Theme.of(context).colorScheme.error;
    return ListTile(
      leading: Icon(Icons.error_outline_rounded, color: color),
      title: Text(s.autoExportFailedLabel, style: TextStyle(color: color)),
      subtitle: Text(text),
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

String autoExportErrorText(S s, AutoExportError error) => switch (error) {
  AutoExportError.accessLost => s.autoExportErrorAccessLost,
  AutoExportError.folderMissing => s.autoExportErrorFolderMissing,
  AutoExportError.storageFull => s.autoExportErrorStorageFull,
  AutoExportError.noFolderPicker => s.autoExportErrorNoFolderPicker,
  AutoExportError.unsupportedFolder => s.autoExportErrorUnsupportedFolder,
  AutoExportError.writeFailed => s.autoExportErrorWriteFailed,
  AutoExportError.exportFailed => s.autoExportErrorExportFailed,
  _ => autoExportServerErrorText(s, error),
};

/// The same failure reads differently for a server (#585).
String autoExportServerErrorText(S s, AutoExportError error) => switch (error) {
  AutoExportError.accessLost => s.autoExportServerErrorAccess,
  AutoExportError.folderMissing => s.autoExportServerErrorFolderMissing,
  AutoExportError.storageFull => s.autoExportServerErrorFull,
  AutoExportError.unsupportedFolder => s.autoExportServerErrorNoRename,
  AutoExportError.loginRefused => s.autoExportServerErrorLogin,
  AutoExportError.loginNotSupported => s.autoExportServerErrorLoginKind,
  AutoExportError.unreachable => s.dailyTotalsErrorUnreachable,
  AutoExportError.timeout => s.dailyTotalsErrorTimeout,
  AutoExportError.certificate => s.dailyTotalsErrorCertificate,
  AutoExportError.insecureDestination => s.aiAssistEndpointPublicPlaintextLabel,
  AutoExportError.redirected => s.dailyTotalsErrorRedirected,
  AutoExportError.notWebDav => s.autoExportServerErrorNotWebDav,
  AutoExportError.fileTooLarge => s.autoExportServerErrorTooLarge,
  AutoExportError.serverError => s.dailyTotalsErrorServer,
  AutoExportError.exportFailed => s.autoExportErrorExportFailed,
  AutoExportError.noFolderPicker ||
  AutoExportError.writeFailed => s.autoExportErrorWriteFailed,
};
