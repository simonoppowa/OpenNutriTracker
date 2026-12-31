import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:opennutritracker/features/add_meal/domain/voice/dictation_service.dart';
import 'package:opennutritracker/features/add_meal/domain/voice/dictation_transcript.dart';

/// Strings recognizer segments into one dictation the user experiences as a
/// single "tap, speak, pause" action.
///
/// The session ends when the user taps stop, when they have been quiet for
/// [silence] after speaking (or [initialSilence] before saying anything), or
/// when a fresh segment hears nothing at all. It then reports the whole
/// transcript once through [onComplete] — only if something was said.
///
/// Idea borrowed from fud-ai (MIT, © 2026 Apoorv Darshan): Android's
/// recognizer stops after every short pause, so the segments are kept and
/// the recognizer restarted until the user is actually done.
class DictationSession extends ChangeNotifier {
  final DictationService _service;
  final Duration silence;
  final Duration initialSilence;
  final Duration maxDuration;

  /// Time allowed between asking a segment to stop and it reporting its end.
  final Duration stopGrace;

  /// Gap before restarting the recognizer. Restarting immediately makes
  /// some Android recognizers report "busy".
  final Duration restartDelay;

  DictationSession(
    this._service, {
    this.silence = const Duration(milliseconds: 2500),
    this.initialSilence = const Duration(seconds: 8),
    this.maxDuration = const Duration(seconds: 90),
    this.stopGrace = const Duration(seconds: 2),
    this.restartDelay = const Duration(milliseconds: 250),
  });

  DictationTranscript? _transcript;
  bool _listening = false;
  bool _starting = false;
  bool _waiting = false;
  bool _stopping = false;
  bool _segmentHeard = false;
  Timer? _waitingTimer;
  Timer? _silenceTimer;
  Timer? _maxTimer;
  Timer? _graceTimer;
  void Function(String text)? _onComplete;

  /// Increments per session so callbacks from an ended session (a late
  /// result, a delayed restart) are ignored.
  int _generation = 0;

  bool get isListening => _listening;

  /// Whether a [start] is still waiting for the recognizer to get ready, from
  /// the first moment on. [isWaiting] says so only after a while.
  bool get isStarting => _starting;

  /// How long [start] waits for the recognizer before [isWaiting] says so.
  /// Most answers come at once, and a hasty second tap belongs to the first.
  static const waitingAfter = Duration(seconds: 1);

  /// Whether a start is still waiting for the recognizer to get ready, and
  /// has for long enough that the user may want to [cancel] it. Never timed
  /// out: the system's permission dialogs are part of that wait.
  bool get isWaiting => _waiting;

  /// What the text field should show while listening.
  String get text => _transcript?.text ?? '';

  /// Starts listening. Throws [DictationUnavailableException] when the
  /// recognizer cannot run; the caller tells the user why.
  Future<void> start({
    required DictationLanguage language,
    required String existingText,
    required void Function(String text) onComplete,
  }) async {
    if (_listening || _starting) return;
    // Taken before the wait, so that a dispose or cancel while the
    // recognizer gets ready abandons this start rather than resuming it.
    final generation = ++_generation;
    _starting = true;
    _waitingTimer = Timer(waitingAfter, () {
      _waiting = true;
      notifyListeners();
    });
    try {
      await _service.ensureReady();
    } catch (_) {
      // Given up: the user is not waiting to hear why it failed.
      if (generation != _generation) return;
      rethrow;
    } finally {
      // An abandoned start must not end the wait of the one after it.
      if (generation == _generation) _endStarting();
    }
    if (generation != _generation) return;
    _transcript = DictationTranscript(prefix: existingText);
    _onComplete = onComplete;
    _listening = true;
    _stopping = false;
    _maxTimer = Timer(maxDuration, stop);
    notifyListeners();
    await _startSegment(language, generation);
  }

  /// Ends the session as soon as the current segment has delivered what it
  /// heard.
  Future<void> stop() async {
    if (!_listening || _stopping) return;
    _stopping = true;
    _silenceTimer?.cancel();
    final generation = _generation;
    _graceTimer = Timer(stopGrace, () {
      if (generation == _generation) _finish();
    });
    await _service.stop();
  }

  /// Ends the session at once without reporting it: the mic goes off and
  /// [start]'s `onComplete` is not called. Also abandons a start still
  /// waiting for the recognizer, so that [start] can be called again.
  Future<void> cancel() async {
    _generation++;
    _endStarting();
    if (!_listening) return;
    _listening = false;
    _stopping = false;
    _silenceTimer?.cancel();
    _maxTimer?.cancel();
    _graceTimer?.cancel();
    _onComplete = null;
    notifyListeners();
    await _service.cancel();
  }

  void _endStarting() {
    _starting = false;
    _waitingTimer?.cancel();
    if (!_waiting) return;
    _waiting = false;
    notifyListeners();
  }

  Future<void> _startSegment(DictationLanguage language, int generation) async {
    _segmentHeard = false;
    _armSilence(_transcript!.hasSpeech ? silence : initialSilence);
    try {
      await _service.startSegment(
        language: language,
        onResult: (result) {
          if (generation != _generation) return;
          _transcript!.update(result.words, isFinal: result.isFinal);
          if (result.words.trim().isNotEmpty) {
            _segmentHeard = true;
            if (!_stopping) _armSilence(silence);
          }
          notifyListeners();
        },
        onSegmentEnd: () {
          if (generation != _generation) return;
          if (_stopping || !_segmentHeard) {
            _finish();
          } else {
            // A segment can end without a final result; its words would
            // otherwise be replaced by the next segment's first partial.
            _transcript!.commitPartial();
            Timer(restartDelay, () {
              if (generation == _generation && !_stopping) {
                _startSegment(language, generation);
              }
            });
          }
        },
      );
    } catch (_) {
      if (generation == _generation) _finish();
    }
  }

  void _armSilence(Duration after) {
    _silenceTimer?.cancel();
    _silenceTimer = Timer(after, stop);
  }

  void _finish() {
    if (!_listening) return;
    _generation++;
    _listening = false;
    _stopping = false;
    _silenceTimer?.cancel();
    _maxTimer?.cancel();
    _graceTimer?.cancel();
    final transcript = _transcript!..commitPartial();
    final onComplete = _onComplete;
    _onComplete = null;
    notifyListeners();
    if (transcript.hasSpeech) onComplete?.call(transcript.text);
  }

  @override
  void dispose() {
    _generation++;
    _waitingTimer?.cancel();
    _silenceTimer?.cancel();
    _maxTimer?.cancel();
    _graceTimer?.cancel();
    if (_listening) unawaited(_service.cancel());
    super.dispose();
  }
}
