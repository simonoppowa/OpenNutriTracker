import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/add_meal/data/voice/speech_to_text_dictation_service.dart';
import 'package:opennutritracker/features/add_meal/domain/voice/dictation_service.dart';
import 'package:opennutritracker/features/add_meal/presentation/voice/dictation_session.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// The plugin, with its locale list held back and `listen` counted.
class _FakeSpeech extends Fake implements SpeechToText {
  var localesReply = Completer<List<LocaleName>>();

  /// Holds back the system locale as well when set.
  Completer<LocaleName?>? systemLocaleReply;
  int localeLookups = 0;

  /// The recognizer locale of every `listen`.
  final listenedIn = <String?>[];
  int get listens => listenedIn.length;
  SpeechResultListener? resultListener;
  int initializations = 0;
  bool ready = true;
  bool permitted = true;

  /// Holds back the answer to `initialize` while set.
  Completer<bool>? initializeReply;

  /// Android refuses a second `initialize` while one is unanswered; iOS
  /// asks again.
  bool oneAtATime = true;
  bool _asking = false;

  @override
  SpeechErrorListener? errorListener;

  @override
  SpeechStatusListener? statusListener;

  @override
  Future<List<LocaleName>> locales() {
    localeLookups++;
    return localesReply.future;
  }

  @override
  Future<LocaleName?> systemLocale() async => systemLocaleReply?.future;

  @override
  Future<bool> initialize({
    SpeechErrorListener? onError,
    SpeechStatusListener? onStatus,
    dynamic debugLogging = false,
    Duration finalTimeout = SpeechToText.defaultFinalTimeout,
    List<SpeechConfigOption>? options,
  }) async {
    initializations++;
    if (_asking && oneAtATime) {
      throw PlatformException(code: 'multipleRequests');
    }
    final reply = initializeReply;
    if (reply == null) return ready;
    _asking = true;
    try {
      return await reply.future;
    } finally {
      _asking = false;
    }
  }

  @override
  Future<bool> get hasPermission async => permitted;

  @override
  Future<void> stop() async {}

  @override
  Future<void> cancel() async {}

  // `listen` has a long signature of deprecated parameters; the locale and
  // the result listener are all this needs.
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #listen) {
      final options =
          invocation.namedArguments[#listenOptions] as SpeechListenOptions;
      listenedIn.add(options.localeId);
      resultListener =
          invocation.namedArguments[#onResult] as SpeechResultListener?;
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

  // Android 13+ never answers the locale list when it has no on-device
  // recognition, or when asking for its languages fails.
  group('a language lookup that is not answered', () {
    const german = DictationLanguage('de');
    const limit = SpeechToTextDictationService.localeLookupLimit;
    const almost = Duration(milliseconds: 1);

    Future<void> start(SpeechToTextDictationService service) => service
        .startSegment(language: german, onResult: (_) {}, onSegmentEnd: () {});

    testWidgets('starts in the fallback locale after the limit', (
      tester,
    ) async {
      final speech = _FakeSpeech();
      unawaited(start(SpeechToTextDictationService(speech)));

      await tester.pump(limit - almost);
      expect(speech.listenedIn, isEmpty);

      await tester.pump(almost);
      expect(speech.listenedIn, ['de_DE']);
    });

    testWidgets('has one limit for the list and the system locale', (
      tester,
    ) async {
      final speech = _FakeSpeech()..systemLocaleReply = Completer();
      unawaited(start(SpeechToTextDictationService(speech)));

      await tester.pump(limit * 0.75);
      speech.localesReply.complete([LocaleName('de_AT', 'German')]);
      await tester.pump(limit * 0.25);

      expect(speech.listenedIn, ['de_DE']);
    });

    testWidgets('is asked again by the next segment', (tester) async {
      final speech = _FakeSpeech();
      final service = SpeechToTextDictationService(speech);
      unawaited(start(service));
      await tester.pump(limit);

      speech.localesReply = Completer()
        ..complete([LocaleName('de_AT', 'German')]);
      unawaited(start(service));
      await tester.pump();

      expect(speech.localeLookups, 2);
      expect(speech.listenedIn, ['de_DE', 'de_AT']);
    });

    for (final (name, reply) in <(String, void Function(_FakeSpeech))>[
      (
        'a late answer',
        (s) => s.localesReply.complete([LocaleName('de_AT', 'German')]),
      ),
      (
        'a late error',
        (s) => s.localesReply.completeError(PlatformException(code: 'late')),
      ),
    ]) {
      testWidgets('$name neither starts nor changes anything', (tester) async {
        final speech = _FakeSpeech();
        final service = SpeechToTextDictationService(speech);
        unawaited(start(service));
        await tester.pump(limit);

        reply(speech);
        await tester.pump();
        expect(speech.listenedIn, ['de_DE']);

        speech.localesReply = Completer();
        unawaited(start(service));
        await tester.pump();
        expect(speech.localeLookups, 2, reason: 'nothing was remembered');
        await tester.pump(limit);
        expect(speech.listenedIn, ['de_DE', 'de_DE']);
      });
    }

    for (final (name, end) in [
      ('stop', (SpeechToTextDictationService s) => s.stop()),
      ('cancel', (SpeechToTextDictationService s) => s.cancel()),
    ]) {
      testWidgets('keeps the mic off after a $name', (tester) async {
        final speech = _FakeSpeech();
        final service = SpeechToTextDictationService(speech);
        var started = false;
        unawaited(start(service).then((_) => started = true));
        await tester.pump(limit - almost);
        await end(service);

        await tester.pump(almost);
        expect(started, isTrue, reason: 'the wait is over');
        speech.localesReply.complete([LocaleName('de_AT', 'German')]);
        await tester.pump();

        expect(speech.listenedIn, isEmpty);
      });
    }

    // The session stops itself when it hears nothing for a while, and that
    // clock runs during the lookup.
    testWidgets('leaves a session time to listen, also after a pause', (
      tester,
    ) async {
      final speech = _FakeSpeech();
      final session = DictationSession(
        SpeechToTextDictationService(speech, () async => true),
      );
      addTearDown(session.dispose);
      unawaited(
        session.start(language: german, existingText: '', onComplete: (_) {}),
      );
      await tester.pump(limit);
      expect(speech.listens, 1);

      speech.resultListener!(
        SpeechRecognitionResult([
          SpeechRecognitionWords('zwei Eier', null, 0.9),
        ], ResultType.finalResult.value),
      );
      speech.statusListener!(SpeechToText.doneStatus);
      await tester.pump(session.restartDelay);
      await tester.pump(limit);

      expect(speech.listens, 2);
      expect(session.isListening, isTrue);
      await session.cancel();
    });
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

  group('an initialize that is not answered', () {
    Matcher unavailable(DictationUnavailable reason) => throwsA(
      isA<DictationUnavailableException>().having(
        (e) => e.reason,
        'reason',
        reason,
      ),
    );

    late _FakeSpeech speech;
    late SpeechToTextDictationService service;
    late Completer<bool> answer;

    void setUpUnanswered() {
      answer = Completer<bool>();
      speech = _FakeSpeech()..initializeReply = answer;
      service = SpeechToTextDictationService(speech, () async => true);
    }

    setUp(setUpUnanswered);

    for (final (name, permitted) in [('yes', true), ('denial', false)]) {
      test('Android: later tries wait for the same $name', () async {
        final tries = [for (var i = 0; i < 3; i++) service.ensureReady()]
            .map(
              (t) => expectLater(
                t,
                permitted
                    ? completes
                    : unavailable(DictationUnavailable.permission),
              ),
            )
            .toList();
        await pumpEventQueue();
        expect(speech.initializations, 3);

        speech.permitted = permitted;
        answer.complete(permitted);
        await Future.wait(tries);
      });
    }

    test('Android: a try after the late answer asks afresh', () async {
      final first = expectLater(
        service.ensureReady(),
        unavailable(DictationUnavailable.permission),
      );
      await pumpEventQueue();
      speech.permitted = false;
      answer.complete(false);
      await first;

      speech
        ..initializeReply = null
        ..permitted = true;
      await service.ensureReady();
    });

    test('iOS: the next try asks again and can succeed on its own', () async {
      speech.oneAtATime = false;
      unawaited(service.ensureReady());
      await pumpEventQueue();

      speech.initializeReply = null;
      await service.ensureReady();

      expect(speech.initializations, 2);
    });

    test('refused with nothing to wait for reports it', () async {
      speech._asking = true;
      await expectLater(
        service.ensureReady(),
        unavailable(DictationUnavailable.noRecognizer),
      );
    });

    test('an error is reported, and the next try can succeed', () async {
      final first = expectLater(
        service.ensureReady(),
        unavailable(DictationUnavailable.noRecognizer),
      );
      answer.completeError(PlatformException(code: 'recognizerNotAvailable'));
      await first;

      speech.initializeReply = null;
      await service.ensureReady();
    });

    // The whole way from the tap: the plugin's one pending question is
    // shared, but only the try the user still wants may use its answer.
    testWidgets('given up and tried again, one late yes starts once', (
      tester,
    ) async {
      setUpUnanswered(); // Again, inside the fake clock.
      final session = DictationSession(service);
      addTearDown(session.dispose);
      Future<void> tap() => session.start(
        language: const DictationLanguage('de'),
        existingText: '',
        onComplete: (_) {},
      );
      speech.localesReply.complete([LocaleName('de_DE', 'German')]);

      unawaited(tap());
      await tester.pump(DictationSession.waitingAfter);
      await session.cancel();
      unawaited(tap());
      await tester.pump(DictationSession.waitingAfter);
      expect(session.isWaiting, isTrue);

      answer.complete(true);
      await tester.pump();
      expect(speech.listens, 1);
      await session.cancel();
    });

    testWidgets('given up, a late yes never opens the microphone', (
      tester,
    ) async {
      setUpUnanswered(); // Again, inside the fake clock.
      final session = DictationSession(service);
      addTearDown(session.dispose);
      unawaited(
        session.start(
          language: const DictationLanguage('de'),
          existingText: '',
          onComplete: (_) {},
        ),
      );
      await tester.pump(DictationSession.waitingAfter);
      await session.cancel();

      answer.complete(true);
      await tester.pump(const Duration(seconds: 10));

      expect(speech.localeLookups, 0);
      expect(speech.listens, 0);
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
