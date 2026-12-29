import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/add_meal/domain/voice/dictation_service.dart';
import 'package:opennutritracker/features/add_meal/presentation/voice/dictation_session.dart';
import 'package:opennutritracker/features/add_meal/presentation/voice/voice_input_button.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../helpers/fake_dictation_service.dart';

void main() {
  late FakeDictationService service;
  late TextEditingController controller;
  late List<String> dictated;

  Future<void> pump(WidgetTester tester, {Locale locale = const Locale('es')}) {
    return tester.pumpWidget(
      MaterialApp(
        locale: locale,
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: S.supportedLocales,
        home: Scaffold(
          body: TextField(
            controller: controller,
            decoration: InputDecoration(
              suffixIcon: VoiceInputButton(
                controller: controller,
                onDictated: dictated.add,
                service: service,
              ),
            ),
          ),
        ),
      ),
    );
  }

  setUp(() {
    service = FakeDictationService();
    controller = TextEditingController();
    dictated = [];
  });

  testWidgets('segments are joined and submitted once after a pause', (
    tester,
  ) async {
    await pump(tester);
    await tester.pumpAndSettle();
    expect(find.text('ES'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.mic_rounded));
    await tester.pump();
    expect(service.languages.single, const DictationLanguage('es'));
    expect(find.byIcon(Icons.stop_rounded), findsOneWidget);

    service.hear('dos huevos');
    await tester.pump();
    expect(controller.text, 'dos huevos');

    // Android ends the segment on a short pause; the session restarts it.
    service
      ..hear('dos huevos', isFinal: true)
      ..endSegment();
    await tester.pump(const Duration(milliseconds: 300));
    expect(service.segments, 2);

    service.hear('y una tostada', isFinal: true);
    await tester.pump();
    expect(controller.text, 'dos huevos y una tostada');
    expect(dictated, isEmpty);

    // Quiet long enough: the session stops and submits.
    await tester.pump(const Duration(seconds: 3));
    expect(dictated, ['dos huevos y una tostada']);
    expect(find.byIcon(Icons.mic_rounded), findsOneWidget);
  });

  testWidgets('tapping stop submits what was heard so far', (tester) async {
    controller.text = 'black coffee';
    await pump(tester, locale: const Locale('en'));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.mic_rounded));
    await tester.pump();
    service.hear('two eggs');
    await tester.pump();

    await tester.tap(find.byIcon(Icons.stop_rounded));
    await tester.pump();
    expect(dictated, ['black coffee two eggs']);
  });

  testWidgets('a screen opened over the field ends dictation unreported', (
    tester,
  ) async {
    // "Find foods" pressed mid-dictation opens the review itself; the
    // session's own completion must not open a second one, and the mic
    // must not stay on behind it.
    await pump(tester, locale: const Locale('en'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.mic_rounded));
    await tester.pump();
    service.hear('two eggs');
    await tester.pump();

    tester
        .state<NavigatorState>(find.byType(Navigator))
        .push(MaterialPageRoute<void>(builder: (_) => const Text('review')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 10));

    expect(dictated, isEmpty);
    expect(service.cancels, 1);
  });

  testWidgets('typing during dictation ends it and keeps what was typed', (
    tester,
  ) async {
    await pump(tester, locale: const Locale('en'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.mic_rounded));
    await tester.pump();
    service.hear('two eggs');
    await tester.pump();

    await tester.enterText(find.byType(TextField), 'two eggs and toast');
    await tester.pump();
    expect(service.cancels, 1);

    // A late result from the cancelled segment changes nothing.
    service.hear('two eggs please');
    await tester.pump(const Duration(seconds: 10));
    expect(controller.text, 'two eggs and toast');
    expect(dictated, isEmpty);
    expect(find.byIcon(Icons.mic_rounded), findsOneWidget);
  });

  testWidgets('nothing said submits nothing', (tester) async {
    await pump(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.mic_rounded));
    await tester.pump();

    service.endSegment();
    await tester.pump(const Duration(seconds: 1));
    expect(dictated, isEmpty);
    expect(service.segments, 1);
    expect(find.byIcon(Icons.mic_rounded), findsOneWidget);
  });

  testWidgets('the language chip switches the recognizer language', (
    tester,
  ) async {
    await pump(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('ES'));
    await tester.pumpAndSettle();
    expect(find.text('EN'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.mic_rounded));
    await tester.pump();
    expect(service.languages.single, DictationLanguage.english);
    service.endSegment();
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('offers the app language beside English, not a fixed list', (
    tester,
  ) async {
    tester.platformDispatcher.localesTestValue = const [Locale('en', 'US')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    await pump(tester, locale: const Locale('de'));
    await tester.pumpAndSettle();
    expect(find.text('DE'), findsOneWidget);
    await tester.tap(find.text('DE'));
    await tester.pumpAndSettle();
    expect(find.text('EN'), findsOneWidget);
    await tester.tap(find.text('EN'));
    await tester.pumpAndSettle();
    // The test device is en_US, so German and English are the whole cycle.
    expect(find.text('DE'), findsOneWidget);
  });

  testWidgets('offers every device language, not only the first', (
    tester,
  ) async {
    // The phone this was found on: "English (Germany), Spanish (US)", app
    // in English. Reading only the first device language left the chip with
    // nothing to switch to.
    tester.platformDispatcher.localesTestValue = const [
      Locale('en', 'DE'),
      Locale('es', 'US'),
    ];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);

    await pump(tester, locale: const Locale('en'));
    await tester.pumpAndSettle();
    expect(find.text('EN'), findsOneWidget);
    await tester.tap(find.text('EN'));
    await tester.pumpAndSettle();
    expect(find.text('ES'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.mic_rounded));
    await tester.pump();
    expect(service.languages.single, const DictationLanguage('es'));
    service.endSegment();
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a denied permission is explained', (tester) async {
    service.unavailable = DictationUnavailable.permission;
    await pump(tester, locale: const Locale('en'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.mic_rounded));
    await tester.pump();
    expect(
      find.text(
        'Allow microphone and speech recognition access to dictate a meal.',
      ),
      findsOneWidget,
    );
  });

  group('while the recognizer does not answer', () {
    /// Taps the mic and waits until the button offers to give up.
    Future<Completer<void>> tapAndWait(WidgetTester tester) async {
      final unanswered = service.ready = Completer<void>();
      await pump(tester, locale: const Locale('en'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.mic_rounded));
      await tester.pump(DictationSession.waitingAfter);
      return unanswered;
    }

    testWidgets('a tap gives up, and a late yes keeps the mic off', (
      tester,
    ) async {
      final unanswered = await tapAndWait(tester);
      expect(find.byIcon(Icons.mic_rounded), findsNothing);
      expect(find.byTooltip('Cancel'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pump();
      expect(find.byIcon(Icons.mic_rounded), findsOneWidget);

      unanswered.complete();
      await tester.pump(const Duration(seconds: 10));
      expect(service.segments, 0);
      expect(find.byIcon(Icons.mic_rounded), findsOneWidget);
      expect(dictated, isEmpty);
    });

    testWidgets('a tap gives up, and the next one tries again', (tester) async {
      final unanswered = await tapAndWait(tester);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pump();

      service.ready = null;
      await tester.tap(find.byIcon(Icons.mic_rounded));
      await tester.pump();
      expect(service.segments, 1);
      expect(find.byIcon(Icons.stop_rounded), findsOneWidget);

      unanswered.completeError(
        const DictationUnavailableException(DictationUnavailable.permission),
      );
      await tester.pump();
      expect(find.byType(SnackBar), findsNothing);
      expect(find.byIcon(Icons.stop_rounded), findsOneWidget);
      service.endSegment();
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('a denial is explained and the mic can be tapped again', (
      tester,
    ) async {
      final unanswered = await tapAndWait(tester);
      unanswered.completeError(
        const DictationUnavailableException(DictationUnavailable.permission),
      );
      await tester.pump();
      expect(find.byType(SnackBar), findsOneWidget);

      service.ready = null;
      await tester.tap(find.byIcon(Icons.mic_rounded));
      await tester.pump();
      expect(service.segments, 1);
      service.endSegment();
      await tester.pump(const Duration(seconds: 1));
    });

    // Typed instead of dictated: starting now would put back the text from
    // before the tap.
    testWidgets('typing gives up and keeps what was typed', (tester) async {
      final unanswered = await tapAndWait(tester);
      await tester.enterText(find.byType(TextField), 'two eggs');
      await tester.pump();
      expect(find.byIcon(Icons.mic_rounded), findsOneWidget);

      unanswered.complete();
      await tester.pump(const Duration(seconds: 10));
      expect(service.segments, 0);
      expect(controller.text, 'two eggs');
    });

    testWidgets('typing before the button offers to give up counts too', (
      tester,
    ) async {
      final unanswered = service.ready = Completer<void>();
      await pump(tester, locale: const Locale('en'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.mic_rounded));
      await tester.pump(DictationSession.waitingAfter ~/ 2);
      await tester.enterText(find.byType(TextField), 'two eggs');

      unanswered.complete();
      await tester.pump(const Duration(seconds: 10));
      expect(service.segments, 0);
      expect(controller.text, 'two eggs');
    });

    testWidgets('moving the cursor does not give up', (tester) async {
      controller.text = 'two eggs';
      final unanswered = await tapAndWait(tester);
      controller.selection = const TextSelection.collapsed(offset: 3);
      await tester.pump();
      expect(find.byIcon(Icons.close_rounded), findsOneWidget);

      unanswered.complete();
      await tester.pump();
      expect(service.segments, 1);
      service.endSegment();
      await tester.pump(const Duration(seconds: 1));
    });
  });
}
