import 'dart:async';

import 'package:flutter/material.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/features/recipes/data/mealie_client.dart';
import 'package:opennutritracker/features/recipes/data/mealie_connection_storage.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/mealie_error_text.dart';
import 'package:opennutritracker/features/settings/data/daily_totals_target_storage.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The address and API token of the user's Mealie server (#503). They are
/// stored only after the server accepted them.
class MealieConnectionScreen extends StatefulWidget {
  final MealieConnectionStorage storage;
  final MealieClient client;
  final String profileId;

  const MealieConnectionScreen({
    super.key,
    required this.storage,
    required this.client,
    required this.profileId,
  });

  @override
  State<MealieConnectionScreen> createState() => _MealieConnectionScreenState();
}

class _MealieConnectionScreenState extends State<MealieConnectionScreen> {
  final _address = TextEditingController();
  final _token = TextEditingController();
  String? _addressError;
  String? _tokenError;
  MealieConnection? _saved;

  /// True while the server is tested, or the connection stored or removed.
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadSaved());
  }

  @override
  void dispose() {
    _address.dispose();
    _token.dispose();
    super.dispose();
  }

  Future<void> _loadSaved() async {
    MealieConnection? saved;
    try {
      saved = await widget.storage.read(widget.profileId);
    } on Exception {
      // A keystore that cannot be read is like an address that is gone.
    }
    if (saved == null || !mounted) return;
    setState(() {
      _saved = saved;
      if (_address.text.isEmpty) _address.text = '${saved!.url}';
    });
  }

  /// The saved token, but only for the address it was typed for and never for
  /// an unencrypted connection it was not typed for. The path counts too: one
  /// host can serve several Mealies, each under its own.
  String? _savedTokenFor(Uri url) {
    final saved = _saved?.url;
    return saved != null &&
            saved.scheme == url.scheme &&
            saved.path == url.path &&
            AiCredentialStorage.sameServer('$saved', '$url')
        ? _saved!.token
        : null;
  }

  /// False from the moment the user leaves, while the page still slides away.
  /// Nothing is sent, stored or closed after that.
  bool get _isOpen => mounted && (ModalRoute.of(context)?.isCurrent ?? false);

  Future<void> _submit() async {
    final s = S.of(context);
    final typed = _address.text;
    final url = MealieConnection.parseUrl(typed);
    final typedToken = _token.text.trim();
    final token = typedToken.isNotEmpty
        ? typedToken
        : url == null
        ? null
        : _savedTokenFor(url);
    setState(() {
      _addressError = url != null
          ? null
          : (Uri.tryParse(typed.trim())?.userInfo ?? '').isEmpty
          ? s.aiAssistEndpointInvalidLabel
          : s.mealieAddressPassword;
      _tokenError = token == null
          ? (_saved == null || url == null
                ? s.mealieTokenRequired
                : s.mealieTokenRequiredAgain)
          : DailyTotalsTarget.isValidSecret(token)
          ? null
          : s.dailyTotalsSecretInvalidLabel;
    });
    if (url == null || token == null || _tokenError != null) return;

    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      // First without the token: only a server that answers like Mealie gets
      // to see it.
      final version = await widget.client.readVersion(url);
      if (!_isOpen) return;
      final connection = MealieConnection(url: url, token: token);
      if (!connection.isEncrypted) {
        setState(() => _busy = false);
        if (!await _confirmPlaintext() || !_isOpen) return;
        setState(() => _busy = true);
      }
      await widget.client.checkToken(connection);
      if (!_isOpen) return;
      await widget.storage.write(widget.profileId, connection);
      messenger.showSnackBar(
        SnackBar(content: Text(s.mealieConnectedLabel(version))),
      );
      if (_isOpen) navigator.pop();
    } on MealieException catch (e) {
      if (!mounted) return;
      final text = mealieErrorText(s, e.error);
      setState(() {
        if (e.error == MealieError.unauthorized) {
          _tokenError = text;
        } else {
          _addressError = text;
        }
      });
    } catch (_) {
      // Not bound: the error of a storage plugin may quote what it was given.
      if (mounted) _say(s.dailyTotalsSaveFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirmPlaintext() async {
    final s = S.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(s.mealiePlaintextTitle),
        content: Text(s.mealiePlaintextBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(s.dialogCancelLabel),
          ),
          Semantics(
            identifier: 'mealie-confirm-plaintext',
            child: TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(s.mealiePlaintextAction),
            ),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  Future<void> _remove() async {
    final s = S.of(context);
    final navigator = Navigator.of(context);
    setState(() => _busy = true);
    try {
      await widget.storage.delete(widget.profileId);
      if (_isOpen) navigator.pop();
    } catch (_) {
      if (mounted) _say(s.dailyTotalsTurnOffFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _say(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.mealieConnectionLabel)),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(Dimens.spacing16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(s.mealieConnectionDescription),
              const SizedBox(height: Dimens.spacing20),
              Semantics(
                identifier: 'mealie-address',
                child: TextField(
                  controller: _address,
                  enabled: !_busy,
                  autocorrect: false,
                  enableSuggestions: false,
                  keyboardType: TextInputType.url,
                  decoration: InputDecoration(
                    labelText: s.aiAssistEndpointFieldLabel,
                    hintText: 'https://mealie.example.com',
                    errorText: _addressError,
                    errorMaxLines: 12,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(height: Dimens.spacing16),
              Semantics(
                identifier: 'mealie-token',
                child: TextField(
                  controller: _token,
                  enabled: !_busy,
                  autocorrect: false,
                  enableSuggestions: false,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: s.mealieTokenFieldLabel,
                    helperText: _saved == null
                        ? s.mealieTokenHelper
                        : s.mealieTokenKeepHelper,
                    helperMaxLines: 20,
                    errorText: _tokenError,
                    errorMaxLines: 12,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(height: Dimens.spacing16),
              if (_busy) ...[
                const LinearProgressIndicator(),
                const SizedBox(height: Dimens.spacing16),
              ],
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Semantics(
                  identifier: 'mealie-submit',
                  child: FilledButton(
                    onPressed: _busy ? null : _submit,
                    child: Text(s.mealieSubmitLabel),
                  ),
                ),
              ),
              if (_saved != null)
                Semantics(
                  identifier: 'mealie-remove',
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.link_off_rounded),
                    title: Text(s.mealieRemoveLabel),
                    enabled: !_busy,
                    onTap: _remove,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
