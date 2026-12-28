import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/add_meal/domain/voice/dictation_service.dart';
import 'package:opennutritracker/features/add_meal/presentation/voice/dictation_session.dart';

/// A recognizer the test drives, whose readiness can be held back.
class _FakeService implements DictationService {
  Completer<void>? ready;
  int segments = 0;
  void Function(DictationResult)? _onResult;
  void Function()? _onEnd;

  @override
  Future<void> ensureReady() => ready?.future ?? Future.value();

  @override
  Future<void> startSegment({
    required DictationLanguage language,
    required void Function(DictationResult result) onResult,
    required void Function() onSegmentEnd,
  }) async {
    segments++;
    _onResult = onResult;
    _onEnd = onSegmentEnd;
  }

  void hear(String words, {bool isFinal = false}) =>
      _onResult!(DictationResult(words, isFinal: isFinal));

  void endSegment() {
    final end = _onEnd;
    _onEnd = null;
    end?.call();
  }

  @override
  Future<void> stop() async => endSegment();

  @override
  Future<void> cancel() async => _onEnd = null;
}

void main() {
  late _FakeService service;
  late List<String> completed;

  setUp(() {
    service = _FakeService();
    completed = [];
  });

  // testWidgets for its fake clock: the session runs on timers.
  testWidgets('words heard before a segment ends without a final result are '
      'kept across the restart', (tester) async {
    final session = DictationSession(service);
    addTearDown(session.dispose);
    await session.start(
      language: DictationLanguage.english,
      existingText: '',
      onComplete: completed.add,
    );

    service
      ..hear('two eggs')
      ..endSegment();
    await tester.pump(const Duration(milliseconds: 300));
    expect(service.segments, 2);

    service.hear('and toast', isFinal: true);
    expect(session.text, 'two eggs and toast');
    await session.stop();
    expect(completed, ['two eggs and toast']);
  });

  testWidgets('disposing while the recognizer gets ready starts nothing', (
    tester,
  ) async {
    service.ready = Completer<void>();
    final session = DictationSession(service);
    final starting = session.start(
      language: DictationLanguage.english,
      existingText: '',
      onComplete: completed.add,
    );

    session.dispose();
    service.ready!.complete();
    await starting;

    expect(service.segments, 0);
    expect(session.isListening, isFalse);
  });

  testWidgets('a second start while the first gets ready starts one session', (
    tester,
  ) async {
    service.ready = Completer<void>();
    final session = DictationSession(service);
    addTearDown(session.dispose);
    final first = session.start(
      language: DictationLanguage.english,
      existingText: '',
      onComplete: completed.add,
    );
    final second = session.start(
      language: DictationLanguage.english,
      existingText: '',
      onComplete: completed.add,
    );

    service.ready!.complete();
    await Future.wait([first, second]);

    expect(service.segments, 1);
    await session.stop();
  });

  testWidgets('cancel ends the session without reporting it', (tester) async {
    final session = DictationSession(service);
    addTearDown(session.dispose);
    await session.start(
      language: DictationLanguage.english,
      existingText: '',
      onComplete: completed.add,
    );
    service.hear('two eggs');

    await session.cancel();
    await tester.pump(const Duration(seconds: 10));

    expect(session.isListening, isFalse);
    expect(completed, isEmpty);
  });

  // The permission dialogs are part of getting ready and may stay open for
  // as long as the user likes, so only the user ends that wait.
  group('a recognizer that does not answer', () {
    const denied = DictationUnavailableException(
      DictationUnavailable.permission,
    );

    Future<void> start(DictationSession session) => session.start(
      language: DictationLanguage.english,
      existingText: '',
      onComplete: completed.add,
    );

    /// A session whose first start has waited long enough to be given up.
    Future<(DictationSession, Completer<void>, Future<void>)> waiting(
      WidgetTester tester,
    ) async {
      final unanswered = service.ready = Completer<void>();
      final session = DictationSession(service);
      addTearDown(session.dispose);
      final starting = start(session);
      await tester.pump(DictationSession.waitingAfter);
      return (session, unanswered, starting);
    }

    testWidgets('can be given up after a moment, and is never timed out', (
      tester,
    ) async {
      service.ready = Completer<void>();
      final session = DictationSession(service);
      addTearDown(session.dispose);
      unawaited(start(session));

      await tester.pump(
        DictationSession.waitingAfter - const Duration(milliseconds: 1),
      );
      expect(session.isWaiting, isFalse);
      await tester.pump(const Duration(milliseconds: 1));
      expect(session.isWaiting, isTrue);

      await tester.pump(const Duration(minutes: 10));
      expect(session.isWaiting, isTrue);
      expect(session.isListening, isFalse);

      service.ready!.complete();
      await tester.pump();
      expect(session.isWaiting, isFalse);
      expect(session.isListening, isTrue, reason: 'a slow yes still counts');
      await session.cancel();
    });

    testWidgets('a quick answer never shows a wait', (tester) async {
      final session = DictationSession(service);
      addTearDown(session.dispose);
      var waits = 0;
      session.addListener(() => waits += session.isWaiting ? 1 : 0);

      await start(session);
      await tester.pump(DictationSession.waitingAfter * 2);

      expect(waits, 0);
      await session.cancel();
    });

    testWidgets('a cancel ends the wait and tells the button', (tester) async {
      final (session, _, _) = await waiting(tester);
      var changes = 0;
      session.addListener(() => changes++);

      await session.cancel();

      expect(session.isWaiting, isFalse);
      expect(changes, 1);
    });

    for (final (name, answer) in <(String, void Function(Completer<void>))>[
      ('yes', (c) => c.complete()),
      ('denial', (c) => c.completeError(denied)),
      ('error', (c) => c.completeError(StateError('late'))),
    ]) {
      testWidgets('a late $name after a cancel starts and reports nothing', (
        tester,
      ) async {
        final (session, unanswered, starting) = await waiting(tester);
        await session.cancel();

        answer(unanswered);
        await starting;
        await tester.pump(DictationSession.waitingAfter);

        expect(service.segments, 0);
        expect(session.isListening, isFalse);
        expect(session.isWaiting, isFalse);
      });

      testWidgets('a late $name leaves the next try alone', (tester) async {
        final (session, unanswered, starting) = await waiting(tester);
        await session.cancel();
        final second = service.ready = Completer<void>();
        final retrying = start(session);
        await tester.pump(DictationSession.waitingAfter);

        answer(unanswered);
        await starting;
        await tester.pump();
        expect(service.segments, 0);
        expect(session.isWaiting, isTrue, reason: 'the second still waits');

        second.complete();
        await retrying;
        expect(service.segments, 1);
        expect(session.isListening, isTrue);
        await session.cancel();
      });
    }

    testWidgets('a second try after a cancel starts without the first answer', (
      tester,
    ) async {
      final (session, _, _) = await waiting(tester);
      await session.cancel();

      service.ready = null;
      await start(session);

      expect(service.segments, 1);
      expect(session.isListening, isTrue);
      await session.cancel();
    });

    for (final (name, error) in <(String, Object)>[
      ('denial', denied),
      ('unexpected error', StateError('no')),
    ]) {
      testWidgets('a $name ends the wait, and a second try can start', (
        tester,
      ) async {
        final (session, unanswered, starting) = await waiting(tester);
        final reported = expectLater(starting, throwsA(same(error)));
        unanswered.completeError(error);
        await reported;
        expect(session.isWaiting, isFalse);

        service.ready = null;
        await start(session);

        expect(service.segments, 1);
        await session.cancel();
      });
    }
  });
}
