import 'dart:async';

import 'package:flutter/material.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/utils/secure_app_storage_provider.dart';
import 'package:opennutritracker/features/add_meal/data/voice/speech_to_text_dictation_service.dart';
import 'package:opennutritracker/features/add_meal/domain/voice/dictation_service.dart';
import 'package:opennutritracker/features/add_meal/presentation/voice/dictation_session.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// A language chip and a microphone for a meal-description field.
///
/// Tap the mic, say the meal, pause: the transcript is written into
/// [controller] as it is heard, and [onDictated] runs once with the full
/// text so the screen can match it straight away. What was already typed is
/// kept, and dictation appends to it.
///
/// The chip offers the app language, the device languages and English, so a
/// bilingual user can switch without changing either setting. The choice is
/// remembered.
///
/// Meant as a `TextField.suffixIcon`.
class VoiceInputButton extends StatefulWidget {
  final TextEditingController controller;
  final ValueChanged<String> onDictated;

  /// Replaced in tests. Defaults to the platform recognizer.
  final DictationService? service;

  /// Stands in for the platform recognizer in every button built while it
  /// is set, for tests of the screens that build one.
  @visibleForTesting
  static DictationService? debugServiceOverride;

  const VoiceInputButton({
    super.key,
    required this.controller,
    required this.onDictated,
    this.service,
  });

  @override
  State<VoiceInputButton> createState() => VoiceInputButtonState();
}

/// Public so a screen can end dictation from its own submit button, through
/// a `GlobalKey<VoiceInputButtonState>`.
class VoiceInputButtonState extends State<VoiceInputButton> {
  static final _log = Logger('VoiceInputButton');
  static const _languageKey = 'VoiceInputLanguage';

  /// One per app run: the platform recognizer is a singleton anyway, and
  /// the adapter caches resolved locales.
  static final _defaultService = SpeechToTextDictationService();

  late final DictationSession _session = DictationSession(
    widget.service ?? VoiceInputButton.debugServiceOverride ?? _defaultService,
  )..addListener(_onSessionChanged);

  DictationLanguage? _language;

  /// The text this button last wrote into the field, or found there when
  /// the mic was tapped. Anything else seen there while waiting or listening
  /// is the user's own edit.
  String? _written;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
    _loadLanguage();
  }

  @override
  void didUpdateWidget(VoiceInputButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
    }
  }

  /// Ends dictation without reporting it, keeping the field as it is. For a
  /// submit button beside the field: submitting mid-dictation would
  /// otherwise be followed by the session's own submission.
  Future<void> cancel() => _session.cancel();

  /// An edit by the user while listening ends dictation and keeps the edit:
  /// the next result would rewrite the field from the text captured at the
  /// start, and the completion would overwrite it again. The same goes for
  /// an edit while waiting for the recognizer.
  void _onControllerChanged() {
    if ((_session.isListening || _session.isStarting) &&
        widget.controller.text != _written) {
      unawaited(_session.cancel());
    }
  }

  /// A screen opened over the field — "Find foods" pressed mid-dictation
  /// opens the review itself — ends dictation without reporting it.
  /// Otherwise the mic would stay on behind that screen, and the session's
  /// own completion would open a second review over it.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.isCurrentOf(context) == false) unawaited(_session.cancel());
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _session
      ..removeListener(_onSessionChanged)
      ..dispose();
    super.dispose();
  }

  Future<void> _loadLanguage() async {
    String? stored;
    try {
      stored = await SecureAppStorageProvider.secureAppStorage.read(
        key: _languageKey,
      );
    } catch (e) {
      _log.fine('Could not read the dictation language: $e');
    }
    if (!mounted) return;
    if (stored == null || stored.isEmpty) return;
    setState(() => _language = DictationLanguage(stored!));
  }

  /// The app language, every language in the device's preference list,
  /// and English, without repeats.
  ///
  /// The whole list rather than the first entry: a phone set to "English,
  /// Spanish" is exactly the bilingual user this chip is for, and reading
  /// only the first language left them with nothing to switch to.
  List<DictationLanguage> _offered(BuildContext context) => {
    DictationLanguage(Localizations.localeOf(context).languageCode),
    for (final locale in WidgetsBinding.instance.platformDispatcher.locales)
      DictationLanguage(locale.languageCode),
    DictationLanguage.english,
  }.toList();

  /// The stored choice while it is still on offer, else the app language.
  DictationLanguage _effectiveLanguage(BuildContext context) {
    final offered = _offered(context);
    final stored = _language;
    return stored != null && offered.contains(stored) ? stored : offered.first;
  }

  Future<void> _toggleLanguage() async {
    final offered = _offered(context);
    final next =
        offered[(offered.indexOf(_effectiveLanguage(context)) + 1) %
            offered.length];
    setState(() => _language = next);
    try {
      await SecureAppStorageProvider.secureAppStorage.write(
        key: _languageKey,
        value: next.code,
      );
    } catch (e) {
      _log.fine('Could not store the dictation language: $e');
    }
  }

  void _onSessionChanged() {
    if (!mounted) return;
    if (_session.isListening) {
      final text = _written = _session.text;
      widget.controller.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
    setState(() {});
  }

  Future<void> _onMicPressed() async {
    if (_session.isListening) {
      await _session.stop();
      return;
    }
    if (_session.isWaiting) {
      await _session.cancel();
      return;
    }
    FocusScope.of(context).unfocus();
    final s = S.of(context);
    final messenger = ScaffoldMessenger.of(context);
    _written = widget.controller.text;
    try {
      await _session.start(
        language: _effectiveLanguage(context),
        existingText: widget.controller.text,
        onComplete: (text) {
          if (!mounted) return;
          widget.controller.value = TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: text.length),
          );
          widget.onDictated(text);
        },
      );
    } on DictationUnavailableException catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(switch (e.reason) {
            DictationUnavailable.permission => s.voiceInputPermissionDenied,
            DictationUnavailable.noRecognizer => s.voiceInputUnavailable,
          }),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final colors = Theme.of(context).colorScheme;
    final language = _effectiveLanguage(context);
    final listening = _session.isListening;
    final waiting = _session.isWaiting;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          identifier: 'voice-input-language',
          child: TextButton(
            onPressed: listening || waiting ? null : _toggleLanguage,
            style: TextButton.styleFrom(
              minimumSize: const Size(40, 40),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              visualDensity: VisualDensity.compact,
            ),
            child: Tooltip(
              message: s.voiceInputLanguageTooltip(language.code.toUpperCase()),
              child: Text(language.code.toUpperCase()),
            ),
          ),
        ),
        Semantics(
          identifier: 'voice-input-mic',
          child: IconButton(
            onPressed: _onMicPressed,
            tooltip: waiting
                ? s.bulkAddWaitCancelLabel
                : listening
                ? s.voiceInputStopTooltip
                : s.voiceInputStartTooltip,
            isSelected: listening,
            style: listening
                ? IconButton.styleFrom(
                    backgroundColor: colors.error,
                    foregroundColor: colors.onError,
                  )
                : null,
            icon: waiting
                ? const Stack(
                    alignment: Alignment.center,
                    children: [
                      SizedBox.square(
                        dimension: 24,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      Icon(Icons.close_rounded, size: 16),
                    ],
                  )
                : Icon(listening ? Icons.stop_rounded : Icons.mic_rounded),
          ),
        ),
        const SizedBox(width: 4),
      ],
    );
  }
}
