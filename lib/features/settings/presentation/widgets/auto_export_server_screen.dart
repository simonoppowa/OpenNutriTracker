import 'dart:async';

import 'package:flutter/material.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/features/settings/data/auto_export_folder.dart';
import 'package:opennutritracker/features/settings/data/web_dav_connection_storage.dart';
import 'package:opennutritracker/features/settings/domain/server_export_service.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/auto_export_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Settings → Automatic export → Nextcloud or WebDAV server (#585): the
/// address and the login. Nothing is stored or turned on before the user
/// agreed and a test found the server working.
class AutoExportServerScreen extends StatefulWidget {
  final ServerExportService service;

  const AutoExportServerScreen({super.key, required this.service});

  @override
  State<AutoExportServerScreen> createState() => _AutoExportServerScreenState();
}

class _AutoExportServerScreenState extends State<AutoExportServerScreen> {
  final _address = TextEditingController();
  final _user = TextEditingController();
  final _password = TextEditingController();
  String? _addressError;
  String? _userError;
  String? _passwordError;

  /// Why the last test failed.
  String? _failure;
  WebDavConnection? _saved;
  bool _busy = false;
  bool _testing = false;

  ServerExportService get _service => widget.service;

  @override
  void initState() {
    super.initState();
    unawaited(_loadSaved());
  }

  @override
  void dispose() {
    _address.dispose();
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _loadSaved() async {
    if (!_service.settings.isEnabled) return;
    WebDavConnection? saved;
    try {
      saved = await _service.readConnection();
    } catch (_) {
      // A keystore that cannot be read is like a login that is gone.
    }
    if (saved == null || !mounted) return;
    setState(() {
      _saved = saved;
      if (_address.text.isEmpty) _address.text = '${saved!.folder}';
      if (_user.text.isEmpty) _user.text = saved!.user;
    });
  }

  /// The saved password, but only for the server and the user it was typed
  /// for, and never for an unencrypted connection it was not typed for.
  String? _savedPasswordFor(Uri folder, String user) {
    final saved = _saved;
    return saved != null &&
            saved.user == user &&
            saved.folder.scheme == folder.scheme &&
            AiCredentialStorage.sameServer('${saved.folder}', '$folder')
        ? saved.password
        : null;
  }

  Future<void> _submit() async {
    final s = S.of(context);
    final folder = WebDavConnection.parseFolder(_address.text);
    final user = _user.text.trim();
    final typed = _password.text.trim();
    final password = typed.isEmpty && folder != null
        ? _savedPasswordFor(folder, user) ?? ''
        : typed;
    setState(() {
      _failure = null;
      _addressError = folder != null
          ? null
          : _address.text.contains('@')
          ? s.autoExportServerAddressLoginLabel
          : s.aiAssistEndpointInvalidLabel;
      _userError = WebDavConnection.isValidUser(user)
          ? null
          : s.autoExportServerUserInvalidLabel;
      _passwordError = WebDavConnection.isValidPassword(password)
          ? null
          : s.autoExportServerPasswordInvalidLabel;
    });
    if (folder == null || _userError != null || _passwordError != null) return;

    setState(() => _busy = true);
    try {
      if (!await _service.isAllowed(folder)) {
        if (!mounted) return;
        setState(() => _addressError = s.aiAssistEndpointPublicPlaintextLabel);
        return;
      }
      final connection = WebDavConnection(
        folder: folder,
        user: user,
        password: password,
      );
      if (!mounted || !await _confirm(connection)) return;
      if (!mounted) return;
      setState(() => _testing = true);
      await _service.connect(connection);
      if (mounted) Navigator.of(context).pop();
    } on AutoExportFolderException catch (error) {
      if (!mounted) return;
      setState(() => _failure = autoExportServerErrorText(s, error.error));
    } catch (_) {
      // Not bound: the error of a storage plugin may quote what it was given.
      if (!mounted) return;
      setState(() => _failure = s.autoExportServerSaveFailed);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _testing = false;
        });
      }
    }
  }

  Future<bool> _confirm(WebDavConnection connection) async {
    final s = S.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(s.autoExportServerConfirmTitle(connection.host)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(s.autoExportServerConfirmBody),
            if (!connection.isEncrypted) ...[
              const SizedBox(height: Dimens.spacing12),
              Text(s.autoExportServerPlaintextNote),
            ],
            const SizedBox(height: Dimens.spacing12),
            Text(s.autoExportServerDataNote),
            const SizedBox(height: Dimens.spacing12),
            Text(s.autoExportServerConfirmTestNote),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(s.dialogCancelLabel),
          ),
          Semantics(
            identifier: 'auto-export-server-confirm',
            child: TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(s.autoExportServerTestAction),
            ),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final color = Theme.of(context).colorScheme.error;
    return Scaffold(
      appBar: AppBar(title: Text(s.autoExportServerLabel)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: Dimens.spacing20),
          children: [
            _note(s.autoExportServerDescription),
            _field(
              'auto-export-server-address',
              _address,
              label: s.aiAssistEndpointFieldLabel,
              helper: s.autoExportServerAddressHelper,
              error: _addressError,
              hint: 'https://example.com/remote.php/dav/files/name/Backup/',
              keyboard: TextInputType.url,
            ),
            _field(
              'auto-export-server-user',
              _user,
              label: s.autoExportServerUserLabel,
              error: _userError,
            ),
            _field(
              'auto-export-server-password',
              _password,
              label: s.autoExportServerPasswordLabel,
              helper: _saved == null
                  ? s.autoExportServerPasswordHelper
                  : s.autoExportServerPasswordKeepHelper,
              error: _passwordError,
              obscure: true,
            ),
            if (_failure case final failure?)
              ListTile(
                leading: Icon(Icons.error_outline_rounded, color: color),
                title: Text(failure, style: TextStyle(color: color)),
              ),
            _padded(
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Semantics(
                  identifier: 'auto-export-server-submit',
                  child: FilledButton(
                    onPressed: _busy ? null : _submit,
                    child: Text(
                      _testing
                          ? s.autoExportServerTestingLabel
                          : s.autoExportServerTestAction,
                    ),
                  ),
                ),
              ),
            ),
            _note(s.autoExportServerConfirmBody),
            _note(s.autoExportServerDataNote),
            _note(s.autoExportServerStorageNote),
          ],
        ),
      ),
    );
  }

  Widget _field(
    String identifier,
    TextEditingController controller, {
    required String label,
    String? helper,
    String? error,
    String? hint,
    TextInputType? keyboard,
    bool obscure = false,
  }) => _padded(
    Semantics(
      identifier: identifier,
      child: TextField(
        controller: controller,
        enabled: !_busy,
        autocorrect: false,
        enableSuggestions: false,
        obscureText: obscure,
        keyboardType: keyboard,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          helperText: helper,
          helperMaxLines: 6,
          errorText: error,
          errorMaxLines: 4,
          border: const OutlineInputBorder(),
        ),
      ),
    ),
  );

  Widget _padded(Widget child) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: Dimens.spacing16,
      vertical: Dimens.spacing8,
    ),
    child: child,
  );

  Widget _note(String text) =>
      _padded(Text(text, style: Theme.of(context).textTheme.bodyMedium));
}
