import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:opennutritracker/core/domain/entity/shown_nutrients.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/core/utils/energy_macros_visibility.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/settings/data/daily_totals_target_storage.dart';
import 'package:opennutritracker/features/settings/domain/daily_totals_service.dart';
import 'package:opennutritracker/features/settings/domain/entity/daily_totals_status_entity.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/settings_rows.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The Settings row that opens [DailyTotalsScreen]. Shows a failure here
/// already, so it does not wait for someone to open the page.
class DailyTotalsTile extends StatelessWidget {
  final DailyTotalsService service;
  final AppPalette palette;

  const DailyTotalsTile({
    super.key,
    required this.service,
    required this.palette,
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: service,
    builder: (context, _) {
      final s = S.of(context);
      final state = service.state;
      return SettingsTile(
        identifier: 'settings-daily-totals',
        palette: palette,
        icon: Icons.send_rounded,
        title: s.dailyTotalsLabel,
        subtitle: !state.enabled
            ? s.dailyTotalsOffLabel
            : state.lastError != null
            ? s.dailyTotalsFailedLabel
            : _lastSent(context, state),
        showChevron: true,
        onTap: () =>
            Navigator.of(context).pushNamed(NavigationOptions.dailyTotalsRoute),
      );
    },
  );
}

/// Settings → Send daily totals (#1674): the address, a real example of what
/// is sent, the last success and the last error.
class DailyTotalsScreen extends StatefulWidget {
  final DailyTotalsService service;

  const DailyTotalsScreen({super.key, required this.service});

  @override
  State<DailyTotalsScreen> createState() => _DailyTotalsScreenState();
}

class _DailyTotalsScreenState extends State<DailyTotalsScreen> {
  final _address = TextEditingController();
  final _secret = TextEditingController();
  String? _addressError;
  String? _secretError;

  DailyTotalsTarget? _saved;
  late final Future<String> _example = _service.example();

  /// True while an address is checked, stored or removed.
  bool _busy = false;

  DailyTotalsService get _service => widget.service;

  @override
  void initState() {
    super.initState();
    unawaited(_loadSaved());
  }

  @override
  void dispose() {
    _address.dispose();
    _secret.dispose();
    super.dispose();
  }

  Future<void> _loadSaved() async {
    if (!_service.state.enabled) return;
    DailyTotalsTarget? saved;
    try {
      saved = await _service.readTarget();
    } on Exception {
      // A keystore that cannot be read is like an address that is gone.
    }
    if (saved == null || !mounted) return;
    setState(() {
      _saved = saved;
      if (_address.text.isEmpty) _address.text = '${saved!.url}';
    });
  }

  /// The saved secret, but only for the server it was typed for and never
  /// for an unencrypted connection it was not typed for.
  String? _savedSecretFor(Uri url) {
    final saved = _saved?.url;
    return saved != null &&
            saved.scheme == url.scheme &&
            AiCredentialStorage.sameServer('$saved', '$url')
        ? _saved!.secret
        : null;
  }

  Future<void> _submit() async {
    final s = S.of(context);
    final typed = _address.text;
    final url = DailyTotalsTarget.parseUrl(typed);
    final secret = _secret.text.trim();
    setState(() {
      _addressError = url != null
          ? null
          : (Uri.tryParse(typed.trim())?.userInfo ?? '').isEmpty
          ? s.aiAssistEndpointInvalidLabel
          : s.dailyTotalsAddressPasswordLabel;
      _secretError = secret.isEmpty || DailyTotalsTarget.isValidSecret(secret)
          ? null
          : s.dailyTotalsSecretInvalidLabel;
    });
    if (url == null || _secretError != null) return;

    setState(() => _busy = true);
    try {
      if (!await _service.isAllowed(url)) {
        if (!mounted) return;
        setState(() => _addressError = s.aiAssistEndpointPublicPlaintextLabel);
        return;
      }
      final target = DailyTotalsTarget(
        url: url,
        secret: secret.isEmpty ? _savedSecretFor(url) : secret,
      );
      final example = await _service.example();
      if (!mounted || !await _confirm(target, example)) return;
      await _service.turnOn(target);
      if (!mounted) return;
      _secret.clear();
      _saved = target;
    } catch (_) {
      // Not bound: the error of a storage plugin may quote what it was given.
      if (mounted) _say(s.dailyTotalsSaveFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm(DailyTotalsTarget target, String example) async {
    final s = S.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(s.dailyTotalsConfirmTitle(target.host)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(s.dailyTotalsConfirmBody),
            const SizedBox(height: Dimens.spacing12),
            Text(
              target.isEncrypted
                  ? s.dailyTotalsEncryptedNote
                  : s.dailyTotalsPlaintextNote,
            ),
            const SizedBox(height: Dimens.spacing12),
            _Payload(example),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(s.dialogCancelLabel),
          ),
          Semantics(
            identifier: 'daily-totals-confirm',
            child: TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(s.dailyTotalsTurnOnLabel),
            ),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  Future<void> _turnOff() async {
    final s = S.of(context);
    setState(() => _busy = true);
    try {
      await _service.turnOff();
      if (!mounted) return;
      _saved = null;
      _address.clear();
      _secret.clear();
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
      appBar: AppBar(title: Text(s.dailyTotalsLabel)),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: _service,
          builder: (context, _) => ListView(
            padding: const EdgeInsets.only(bottom: Dimens.spacing20),
            children: [
              _note(s.dailyTotalsDescription),
              if (_service.state.enabled) ..._status(context),
              ..._form(context),
              ListTile(title: Text(s.dailyTotalsExampleTitle)),
              _padded(
                FutureBuilder(
                  future: _example,
                  builder: (context, example) => example.hasError
                      ? Text(s.dailyTotalsExampleFailed)
                      : _Payload(example.data ?? ''),
                ),
              ),
              _note(s.dailyTotalsExampleNote),
              _note(s.dailyTotalsTimingNote),
              _note(s.dailyTotalsProfileNote),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _status(BuildContext context) {
    final s = S.of(context);
    final state = _service.state;
    final error = state.lastError;
    final color = Theme.of(context).colorScheme.error;
    return [
      Semantics(
        identifier: 'daily-totals-send-now',
        child: ListTile(
          leading: const Icon(Icons.send_rounded),
          title: Text(s.dailyTotalsSendNowLabel),
          subtitle: Text(
            _service.isSending
                ? s.dailyTotalsSendingLabel
                : _lastSent(context, state),
          ),
          enabled: !_busy && !_service.isSending,
          onTap: () => unawaited(_service.sendNow()),
        ),
      ),
      if (error != null)
        ListTile(
          leading: Icon(Icons.error_outline_rounded, color: color),
          title: Text(s.dailyTotalsFailedLabel, style: TextStyle(color: color)),
          subtitle: Text(_errorText(s, error)),
        ),
      Semantics(
        identifier: 'daily-totals-turn-off',
        child: ListTile(
          leading: const Icon(Icons.link_off_rounded),
          title: Text(s.dailyTotalsTurnOffLabel),
          enabled: !_busy,
          onTap: _turnOff,
        ),
      ),
    ];
  }

  List<Widget> _form(BuildContext context) {
    final s = S.of(context);
    return [
      _padded(
        Semantics(
          identifier: 'daily-totals-address',
          child: TextField(
            controller: _address,
            enabled: !_busy,
            autocorrect: false,
            enableSuggestions: false,
            keyboardType: TextInputType.url,
            decoration: InputDecoration(
              labelText: s.aiAssistEndpointFieldLabel,
              hintText: 'https://example.com/nutrition',
              errorText: _addressError,
              errorMaxLines: 4,
              border: const OutlineInputBorder(),
            ),
          ),
        ),
      ),
      _padded(
        Semantics(
          identifier: 'daily-totals-secret',
          child: TextField(
            controller: _secret,
            enabled: !_busy,
            autocorrect: false,
            enableSuggestions: false,
            obscureText: true,
            decoration: InputDecoration(
              labelText: s.dailyTotalsSecretFieldLabel,
              helperText: _saved?.secret == null
                  ? s.dailyTotalsSecretHelper
                  : s.dailyTotalsSecretKeepHelper,
              helperMaxLines: 4,
              errorText: _secretError,
              errorMaxLines: 4,
              border: const OutlineInputBorder(),
            ),
          ),
        ),
      ),
      _padded(
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Semantics(
            identifier: 'daily-totals-submit',
            child: FilledButton(
              onPressed: _busy ? null : _submit,
              child: Text(
                _service.state.enabled
                    ? s.buttonSaveLabel
                    : s.dailyTotalsTurnOnLabel,
              ),
            ),
          ),
        ),
      ),
    ];
  }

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

/// The JSON as it is sent. Left to right in every language.
///
/// The fields of a nutrient the user hides (#1312) are named without the
/// figures, and a note says that the figures are sent all the same.
class _Payload extends StatelessWidget {
  final String json;

  const _Payload(this.json);

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final shown = shownNutrients(context);
    // The fields start with the nutrient's key: `carbs_g`, `energy_goal_kcal`.
    final hidden = [
      for (final key in ShownNutrients.macroKeys)
        if (!shown.shows(key)) key,
    ];
    final hiddenFigure = RegExp('("(?:${hidden.join('|')})_\\w+": )[^,\\s]+');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          hidden.isEmpty
              ? json
              : json.replaceAllMapped(hiddenFigure, (m) => '${m[1]}…'),
          textDirection: TextDirection.ltr,
          style: text.bodySmall?.copyWith(fontFamily: 'monospace'),
        ),
        if (hidden.isNotEmpty) ...[
          const SizedBox(height: Dimens.spacing8),
          Text(S.of(context).dailyTotalsHiddenFiguresNote),
        ],
      ],
    );
  }
}

String _lastSent(BuildContext context, DailyTotalsStatusEntity state) {
  final at = state.lastSuccess;
  if (at == null) return S.of(context).dailyTotalsNeverSentLabel;
  final locale = Localizations.localeOf(context).toLanguageTag();
  return S
      .of(context)
      .dailyTotalsLastSentLabel(DateFormat.yMMMd(locale).add_Hm().format(at));
}

String _errorText(S s, DailyTotalsError error) => switch (error) {
  DailyTotalsError.unreachable => s.dailyTotalsErrorUnreachable,
  DailyTotalsError.timeout => s.dailyTotalsErrorTimeout,
  DailyTotalsError.certificate => s.dailyTotalsErrorCertificate,
  DailyTotalsError.insecureDestination =>
    s.aiAssistEndpointPublicPlaintextLabel,
  DailyTotalsError.redirected => s.dailyTotalsErrorRedirected,
  DailyTotalsError.unauthorized => s.dailyTotalsErrorUnauthorized,
  DailyTotalsError.rejected => s.dailyTotalsErrorRejected,
  DailyTotalsError.serverError => s.dailyTotalsErrorServer,
  DailyTotalsError.targetMissing => s.dailyTotalsErrorTargetMissing,
  DailyTotalsError.failed => s.dailyTotalsErrorFailed,
};
