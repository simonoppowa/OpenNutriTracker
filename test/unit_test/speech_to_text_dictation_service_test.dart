import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/add_meal/data/voice/speech_to_text_dictation_service.dart';
import 'package:opennutritracker/features/add_meal/domain/voice/dictation_service.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// The plugin, with its locale list held back and `listen` counted.
class _FakeSpeech extends Fake implements SpeechToText {
  final localesReply = Completer<List<LocaleName>>();
  int listens = 0;
  int initializations = 0;
  bool ready = true;

  @override
  SpeechErrorListener? errorListener;

  @override
  SpeechStatusListener? statusListener;

  @override
  Future<List<LocaleName>> locales() => localesReply.future;

  @override
  Future<LocaleName?> systemLocale() async => null;

  @override
  Future<bool> initialize({
    SpeechErrorListener? onError,
    SpeechStatusListener? onStatus,
    dynamic debugLogging = false,
    Duration finalTimeout = SpeechToText.defaultFinalTimeout,
    List<SpeechConfigOption>? options,
  }) async {
    initializations++;
    return ready;
  }

  @override
  Future<bool> get hasPermission async => true;

  @override
  Future<void> stop() async {}

  @override
  Future<void> cancel() async {}

  // `listen` has a long signature of deprecated parameters; counting the
  // call is all this needs.
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #listen) {
      listens++;
      return Future<void>.value();
    }
    return super.noSuchMethod(invocation);
  }
}

void main() {
  for (final (name, end) in [
    ('stop', (SpeechToTextDictationService s) => s.stop()),
    ('cancel', (SpeechToTextDictationService s) => s.cancel()),
  ]) {
    test('a $name while the language is looked up keeps the mic off', () async {
      final speech = _FakeSpeech();
      final service = SpeechToTextDictationService(speech);

      final starting = service.startSegment(
        language: DictationLanguage.english,
        onResult: (_) {},
        onSegmentEnd: () {},
      );
      await end(service);
      speech.localesReply.complete([LocaleName('en_US', 'English')]);
      await starting;

      expect(speech.listens, 0);
    });
  }

  test('without a stop the segment starts', () async {
    final speech = _FakeSpeech();
    final service = SpeechToTextDictationService(speech);

    final starting = service.startSegment(
      language: DictationLanguage.english,
      onResult: (_) {},
      onSegmentEnd: () {},
    );
    speech.localesReply.complete([LocaleName('en_US', 'English')]);
    await starting;

    expect(speech.listens, 1);
  });

  group('ensureReady', () {
    // A tablet without a microphone often still has a recognizer, so
    // `initialize` would succeed and the first segment fail silently.
    test('without a microphone reports dictation unavailable', () async {
      final speech = _FakeSpeech();
      final service = SpeechToTextDictationService(speech, () async => false);

      await expectLater(
        service.ensureReady(),
        throwsA(
          isA<DictationUnavailableException>().having(
            (e) => e.reason,
            'reason',
            DictationUnavailable.noRecognizer,
          ),
        ),
      );
      expect(
        speech.initializations,
        0,
        reason: 'no microphone permission prompt on a device without one',
      );
    });

    test('with a microphone initialises the recognizer', () async {
      final speech = _FakeSpeech();
      final service = SpeechToTextDictationService(speech, () async => true);

      await service.ensureReady();

      expect(speech.initializations, 1);
    });

    test('with a microphone but no recognizer still reports it', () async {
      final speech = _FakeSpeech()..ready = false;
      final service = SpeechToTextDictationService(speech, () async => true);

      await expectLater(
        service.ensureReady(),
        throwsA(
          isA<DictationUnavailableException>().having(
            (e) => e.reason,
            'reason',
            DictationUnavailable.noRecognizer,
          ),
        ),
      );
    });
  });

  // The real lookup, over the channel MainActivity answers. Only a plain
  // "no" may block dictation: iOS has no native side, and a lookup that
  // failed says nothing about the microphone.
  group('the default microphone lookup', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('com.opennutritracker/device');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <String>[];

    void answerWith(Object? Function() answer) =>
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          return answer();
        });

    setUp(calls.clear);
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('a device without a microphone stops before the recognizer', () async {
      answerWith(() => false);
      final speech = _FakeSpeech();

      await expectLater(
        SpeechToTextDictationService(speech).ensureReady(),
        throwsA(
          isA<DictationUnavailableException>().having(
            (e) => e.reason,
            'reason',
            DictationUnavailable.noRecognizer,
          ),
        ),
      );
      expect(calls, ['hasMicrophone']);
      expect(speech.initializations, 0);
    });

    for (final (name, answer) in <(String, Object? Function())>[
      ('a yes', () => true),
      ('a null answer', () => null),
      ('a platform error', () => throw PlatformException(code: 'error')),
    ]) {
      test('$name lets the recognizer decide', () async {
        answerWith(answer);
        final speech = _FakeSpeech();

        await SpeechToTextDictationService(speech).ensureReady();

        expect(calls, ['hasMicrophone']);
        expect(speech.initializations, 1);
      });
    }

    test('no native side, as on iOS, lets the recognizer decide', () async {
      final speech = _FakeSpeech();

      await SpeechToTextDictationService(speech).ensureReady();

      expect(speech.initializations, 1);
    });

    // A renamed channel or method would read as "no native side" above and
    // quietly bring the silent failure back.
    test('MainActivity answers the channel and method asked for', () {
      final activity = File(
        'android/app/src/main/kotlin/com/opennutritracker/ont/'
        'opennutritracker/MainActivity.kt',
      ).readAsStringSync();

      expect(activity, contains('"${channel.name}"'));
      expect(activity, contains('"hasMicrophone" ->'));
      expect(activity, contains('PackageManager.FEATURE_MICROPHONE'));
    });
  });
}
