import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/data_source/physical_activity_data_source.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_physical_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/core/utils/energy_macros_visibility.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/add_activity/domain/activity_tool.dart';
import 'package:opennutritracker/features/add_activity/domain/usecase/log_described_activities_usecase.dart';
import 'package:opennutritracker/features/add_activity/domain/usecase/read_activity_text_usecase.dart';
import 'package:opennutritracker/features/add_activity/presentation/activity_ai_consent_screen.dart';
import 'package:opennutritracker/features/add_activity/presentation/bloc/describe_activity_bloc.dart';
import 'package:opennutritracker/features/add_activity/presentation/describe_activity_screen.dart';
import 'package:opennutritracker/features/add_activity/presentation/widgets/described_activity_card.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_interpreter_exception.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../fixture/user_entity_fixtures.dart';
import '../../helpers/fake_reload_blocs.dart';
import '../../helpers/memory_secure_storage.dart';

const _running = '12150';
const _yoga = '02160';

class _FakeGetActivities extends Fake implements GetPhysicalActivityUsecase {
  @override
  Future<List<PhysicalActivityEntity>> getAllPhysicalActivities() async =>
      PhysicalActivityDataSource()
          .getPhysicalActivityList()
          .map(PhysicalActivityEntity.fromPhysicalActivityDBO)
          .toList();
}

class _FakeGetUser extends Fake implements GetUserUsecase {
  // 80 kg.
  @override
  Future<UserEntity> getUserData() async =>
      UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
}

class _Diary extends Fake implements LogDescribedActivitiesUsecase {
  final entries = <UserActivityEntity>[];
  var outcome = ActivityLogOutcome.saved;

  @override
  Future<Map<String, ActivityLogOutcome>> logActivities(
    List<UserActivityEntity> activities, {
    required DateTime day,
  }) async {
    entries.addAll(activities);
    return {for (final activity in activities) activity.id: outcome};
  }
}

class _FakeHomeBloc extends Fake implements HomeBloc {
  @override
  void add(HomeEvent event) {}
}

/// The model: answers what a test puts here, and keeps what it was sent.
class _Model implements ActivityTextInterpreter {
  final sent = <String>[];
  FutureOr<List<InterpretedActivity>> Function() answer = () => const [];

  /// What the client asks before it repeats a rate-limited request.
  late Future<bool> Function() stillWanted;

  @override
  Future<List<InterpretedActivity>> interpret(
    String text,
    List<PhysicalActivityEntity> activities,
  ) async {
    sent.add(text);
    return answer();
  }
}

void main() {
  final read = find.text('Read with AI');
  final submit = find.byType(FilledButton);

  late _Model model;
  late _Diary diary;
  late MemorySecureStorage keystore;
  late AiCredentialStorage credentials;

  setUp(() async {
    model = _Model();
    diary = _Diary();
    keystore = MemorySecureStorage();
    credentials = AiCredentialStorage(keystore);
    await credentials.writeApiKey('test-key', provider: AiProvider.anthropic);
    await credentials.setTermsAccepted(true);
    ReloadRecorder().register();
    locator.registerSingleton<HomeBloc>(_FakeHomeBloc());
    locator.registerFactory(
      () => DescribeActivityBloc(
        _FakeGetActivities(),
        _FakeGetUser(),
        diary,
        readActivityText: ReadActivityTextUseCase(credentials, (
          _,
          stillWanted,
        ) {
          model.stillWanted = stillWanted;
          return model;
        }),
      ),
    );
  });

  tearDown(() => locator.reset());

  Future<void> agree() => credentials.acceptActivityTerms(AiProvider.anthropic);

  Future<void> review(
    WidgetTester tester,
    String text, {
    Brightness brightness = Brightness.light,
    EnergyUnit energyUnit = EnergyUnit.kcal,
    bool showsEnergy = true,
  }) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(
            create: (_) => EnergyUnitProvider(energyUnit: energyUnit),
          ),
          ChangeNotifierProvider(
            create: (_) => EnergyMacrosVisibilityProvider(shown: showsEnergy),
          ),
        ],
        child: MaterialApp(
          theme: ThemeData(brightness: brightness),
          supportedLocales: S.supportedLocales,
          localizationsDelegates: const [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          initialRoute: NavigationOptions.mainRoute,
          routes: {
            NavigationOptions.mainRoute: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).pushNamed(
                  NavigationOptions.describeActivityRoute,
                  arguments: DescribeActivityScreenArguments(
                    text: text,
                    day: DateTime(2026, 12, 20),
                  ),
                ),
                child: const Text('main'),
              ),
            ),
            NavigationOptions.describeActivityRoute: (_) =>
                const DescribeActivityScreen(),
          },
        ),
      ),
    );
    await tester.tap(find.text('main'));
    await tester.pumpAndSettle();
  }

  Finder card(int index) => find.byType(DescribedActivityCard).at(index);
  Finder inCard(int index, String text) =>
      find.descendant(of: card(index), matching: find.text(text));
  bool canSubmit(WidgetTester tester) =>
      tester.widget<FilledButton>(submit).onPressed != null;

  Future<void> tapRead(WidgetTester tester) async {
    await tester.tap(read);
    await tester.pumpAndSettle();
  }

  const sentence = 'went for a run for half an hour and then did yoga 20 min';
  const twoFound = [
    InterpretedActivity(
      text: 'a run for half an hour',
      code: _running,
      minutes: 30,
      durationText: 'half an hour',
    ),
    InterpretedActivity(text: 'yoga 20 min', code: _yoga, minutes: 20),
  ];

  testWidgets('a sentence the parser cannot split becomes two rows, with the '
      "app's own calories", (tester) async {
    await agree();
    model.answer = () => twoFound;
    await review(tester, sentence);
    expect(find.byType(DescribedActivityCard), findsOneWidget);
    expect(canSubmit(tester), isFalse);
    // Opening the review sends nothing, and it says what would be sent.
    expect(model.sent, isEmpty);
    expect(find.text('Sends to Anthropic: “$sentence”'), findsOneWidget);

    await tapRead(tester);
    expect(model.sent, [sentence]);
    expect(find.byType(DescribedActivityCard), findsNWidgets(2));
    expect(inCard(0, 'running'), findsOneWidget);
    expect(inCard(0, '30'), findsOneWidget);
    expect(inCard(0, 'Check this match'), findsOneWidget);
    expect(inCard(0, 'AI worked out this time. Check it.'), findsOneWidget);
    expect(inCard(1, 'yoga'), findsOneWidget);
    expect(find.text('Read by AI — check each row'), findsOneWidget);
    expect(find.text('“$sentence”'), findsOneWidget);
    expect(diary.entries, isEmpty);

    await tester.tap(find.text('Log 2 items'));
    await tester.pumpAndSettle();
    expect(diary.entries.map((e) => e.duration), [30, 20]);
    expect(diary.entries.first.burnedKcal, closeTo(8.0 * 80 * 0.5, 1e-9));
  });

  testWidgets('rows read by AI show their energy in the chosen unit', (
    tester,
  ) async {
    await agree();
    model.answer = () => twoFound;
    await review(tester, sentence, energyUnit: EnergyUnit.wh);
    await tapRead(tester);
    // 320 kcal of running.
    expect(inCard(0, '372 Wh'), findsOneWidget);
    expect(find.textContaining('kcal'), findsNothing);
  });

  testWidgets('rows read by AI show no energy while calories are hidden', (
    tester,
  ) async {
    await agree();
    model.answer = () => twoFound;
    await review(tester, sentence, showsEnergy: false);
    await tapRead(tester);
    expect(find.byType(DescribedActivityCard), findsNWidgets(2));
    expect(find.textContaining('kcal'), findsNothing);
    expect(find.textContaining('320'), findsNothing);
  });

  group('the agreement', () {
    testWidgets('is asked for once, names the destination, and comes before '
        'anything is sent', (tester) async {
      model.answer = () => twoFound;
      await review(tester, sentence);
      await tapRead(tester);

      expect(find.byType(ActivityAiConsentScreen), findsOneWidget);
      expect(model.sent, isEmpty);
      expect(find.textContaining('is sent to Anthropic, with'), findsOneWidget);

      await tester.scrollUntilVisible(find.text('I UNDERSTAND'), 200);
      await tester.tap(find.text('I UNDERSTAND'));
      await tester.pumpAndSettle();
      expect(model.sent, [sentence]);
      expect(find.byType(DescribedActivityCard), findsNWidgets(2));

      // Not a second time.
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      await tapRead(tester);
      expect(find.byType(ActivityAiConsentScreen), findsNothing);
      expect(model.sent, [sentence, sentence]);
    });

    for (final (name, decline) in [
      (
        'cancelling',
        (WidgetTester tester) async {
          await tester.scrollUntilVisible(find.text('CANCEL'), 200);
          await tester.tap(find.text('CANCEL'));
        },
      ),
      (
        'going back',
        (WidgetTester tester) async {
          await tester.binding.handlePopRoute();
        },
      ),
    ]) {
      testWidgets('$name sends nothing, keeps the rows and asks again', (
        tester,
      ) async {
        await review(tester, sentence);
        await tapRead(tester);
        await decline(tester);
        await tester.pumpAndSettle();
        expect(model.sent, isEmpty);
        expect(find.byType(DescribedActivityCard), findsOneWidget);
        await tapRead(tester);
        expect(find.byType(ActivityAiConsentScreen), findsOneWidget);
      });
    }

    testWidgets('that could not be stored sends nothing', (tester) async {
      await review(tester, sentence);
      await tapRead(tester);
      keystore.failsToWrite = true;
      await tester.scrollUntilVisible(find.text('I UNDERSTAND'), 200);
      await tester.tap(find.text('I UNDERSTAND'));
      await tester.pumpAndSettle();
      expect(model.sent, isEmpty);
      expect(find.textContaining('Nothing was sent'), findsOneWidget);
      expect(find.byType(DescribedActivityCard), findsOneWidget);
    });
  });

  testWidgets(
    'without AI the parser works as before, and nothing hints at AI',
    (tester) async {
      await agree();
      for (final change in [
        () => credentials.setHidden(true),
        () async {
          await credentials.setHidden(false);
          await credentials.setEnabled(false);
        },
        () => credentials.clearAll(),
      ]) {
        await change();
        await review(tester, 'yoga 20 min, quidditch 20 min');
        expect(find.byType(DescribedActivityCard), findsNWidgets(2));
        expect(find.textContaining('AI'), findsNothing);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
      expect(model.sent, isEmpty);
    },
  );

  testWidgets('only the words of open rows are sent, and the other rows stay', (
    tester,
  ) async {
    await agree();
    model.answer = () => const [
      InterpretedActivity(
        text: 'ran half an hour',
        code: _running,
        minutes: 30,
        durationText: 'half an hour',
      ),
    ];
    await review(
      tester,
      'yoga 20 min, ran half an hour, pilates 10 min, quidditch',
    );
    await tapRead(tester);

    expect(model.sent, ['ran half an hour\nquidditch']);
    expect(find.text('Log 4 items'), findsOneWidget);
    expect(inCard(0, 'yoga'), findsOneWidget);
    expect(inCard(1, 'running'), findsOneWidget);
    // The model said nothing about quidditch, so it is still there.
    await tester.drag(find.byType(ListView), const Offset(0, -1000));
    await tester.pumpAndSettle();
    expect(find.text('“quidditch”'), findsOneWidget);
    expect(canSubmit(tester), isFalse);
  });

  testWidgets('rows the model joins become one row that quotes all of them', (
    tester,
  ) async {
    await agree();
    model.answer = () => const [
      InterpretedActivity(
        text: 'went for a run, 5 km, for half an hour',
        code: _running,
        minutes: 30,
        durationText: 'half an hour',
        distance: '5 km',
      ),
    ];
    await review(tester, 'went for a run, 5 km, for half an hour');
    await tapRead(tester);
    expect(find.byType(DescribedActivityCard), findsOneWidget);
    expect(
      inCard(0, '“went for a run, 5 km, for half an hour”'),
      findsOneWidget,
    );
    expect(inCard(0, '30'), findsOneWidget);
  });

  testWidgets('what the user settled in a row is not changed', (tester) async {
    await agree();
    model.answer = () => const [
      InterpretedActivity(
        text: 'jogged for half an hour',
        code: _running,
        minutes: 30,
        durationText: 'half an hour',
      ),
    ];
    await review(tester, 'jogged for half an hour');
    await tester.enterText(find.byType(TextField), '25');
    await tester.pump();
    await tapRead(tester);
    expect(inCard(0, 'running'), findsOneWidget);
    expect(inCard(0, '25'), findsOneWidget);
    expect(find.text('AI worked out this time. Check it.'), findsNothing);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(inCard(0, 'Choose an activity'), findsOneWidget);
    expect(inCard(0, '25'), findsOneWidget);
    expect(read, findsOneWidget);
  });

  testWidgets('Undo keeps what was done to rows AI did not touch', (
    tester,
  ) async {
    await agree();
    model.answer = () => const [
      InterpretedActivity(
        text: 'running for half an hour',
        code: _running,
        minutes: 30,
        durationText: 'half an hour',
      ),
    ];
    await review(
      tester,
      'yoga 20 min, running for half an hour, pilates 10 min',
    );
    await tapRead(tester);
    await tester.enterText(find.byType(TextField).first, '60');
    await tester.pump();
    // Pilates goes.
    await tester.drag(find.byType(ListView), const Offset(0, -1000));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.close_rounded).last);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, 1000));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('Log 2 items'), findsOneWidget);
    expect(inCard(0, '60'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '15');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Log 2 items'));
    await tester.pumpAndSettle();
    expect(diary.entries.map((e) => e.duration), [60, 15]);
  });

  testWidgets('a row with minutes the user typed is not split', (tester) async {
    await agree();
    model.answer = () => const [
      InterpretedActivity(text: 'quidditch'),
      InterpretedActivity(text: 'curling', code: _yoga),
    ];
    await review(tester, 'quidditch and curling');
    await tester.enterText(find.byType(TextField), '40');
    await tester.pump();
    await tapRead(tester);
    expect(find.byType(DescribedActivityCard), findsOneWidget);
    expect(inCard(0, '40'), findsOneWidget);
    expect(
      find.text("AI's answer couldn't be used. Try again."),
      findsOneWidget,
    );

    // Emptied again, the field holds nothing to keep.
    await tester.enterText(find.byType(TextField), '');
    await tester.pump();
    await tapRead(tester);
    expect(find.byType(DescribedActivityCard), findsNWidgets(2));
  });

  testWidgets('all of a long text is shown before it is sent and after', (
    tester,
  ) async {
    await agree();
    final long = 'ran ${'and on ' * 100}for half an hour';
    model.answer = () => const [
      InterpretedActivity(text: 'ran', code: _running),
    ];
    await review(tester, long);
    final offer = find.text('Sends to Anthropic: “$long”');
    expect(
      tester
          .renderObject<RenderParagraph>(
            find.descendant(of: offer, matching: find.byType(RichText)),
          )
          .didExceedMaxLines,
      isFalse,
    );
    await tapRead(tester);
    expect(tester.widget<Text>(find.text('“$long”').first).maxLines, isNull);
  });

  testWidgets('on request, complete rows are read too', (tester) async {
    await agree();
    model.answer = () => const [
      InterpretedActivity(text: 'easy run 45 min', code: '12020'),
    ];
    await review(tester, 'easy run 45 min');
    expect(canSubmit(tester), isTrue);
    await tapRead(tester);
    expect(inCard(0, 'jogging'), findsOneWidget);
    expect(inCard(0, '45'), findsOneWidget);
    expect(canSubmit(tester), isTrue);
  });

  testWidgets('an unknown activity and an impossible time stay open', (
    tester,
  ) async {
    await agree();
    model.answer = () => const [
      InterpretedActivity(
        text: 'played quidditch for two days',
        code: '00000',
        minutes: 2880,
        durationText: 'two days',
      ),
      InterpretedActivity(
        text: 'ran 5 km',
        code: _running,
        minutes: 25,
        distance: '5 km',
      ),
    ];
    await review(tester, 'played quidditch for two days and ran 5 km');
    await tapRead(tester);
    expect(inCard(0, 'Choose an activity'), findsOneWidget);
    expect(inCard(0, 'Quantity must be 1440 or less'), findsOneWidget);
    expect(
      inCard(1, 'A distance is not a time. Enter the minutes.'),
      findsOneWidget,
    );
    expect(
      inCard(
        1,
        'Also in your text: 5 km. The calories use only the activity and the '
        'time.',
      ),
      findsOneWidget,
    );
    expect(canSubmit(tester), isFalse);
  });

  testWidgets('every failure says what happened, keeps the rows and can be '
      'tried again', (tester) async {
    await agree();
    await review(tester, sentence);
    for (final (answer, message) in [
      (
        () => throw const MealInterpreterException('', hasAnswer: false),
        "AI didn't answer. Check your connection and try again.",
      ),
      (
        () => throw const MealInterpreterException('', statusCode: 429),
        "AI didn't run: too many requests. Wait a moment and try again.",
      ),
      (
        () => throw const MealInterpreterException('malformed'),
        "AI's answer couldn't be used. Try again.",
      ),
      (
        () => throw StateError('bug'),
        "AI's answer couldn't be used. Try again.",
      ),
      (
        () => throw const MealInterpreterException(
          '',
          failure: MealInterpreterFailure.auth,
        ),
        "AI didn't run: your API key was rejected.",
      ),
      (
        () => throw const MealInterpreterException(
          '',
          failure: MealInterpreterFailure.cutOff,
        ),
        "AI didn't run: the model's reply was cut off at the length limit.",
      ),
      (
        () => const <InterpretedActivity>[],
        'AI found no activity in this text.',
      ),
      // Nothing of it stands in the text.
      (
        () => const [InterpretedActivity(text: 'swam 9 h', code: '18350')],
        "AI's answer couldn't be used. Try again.",
      ),
    ]) {
      model.answer = answer;
      await tapRead(tester);
      expect(find.text(message), findsOneWidget);
      expect(find.text('“$sentence”'), findsOneWidget);
      expect(read, findsOneWidget);
    }

    model.answer = () => twoFound;
    await tapRead(tester);
    expect(find.byType(DescribedActivityCard), findsNWidgets(2));
  });

  testWidgets('a text that is too long is refused before the agreement', (
    tester,
  ) async {
    await review(tester, 'ran ${'x' * maxAiActivityTextLength}');
    await tapRead(tester);
    expect(find.byType(ActivityAiConsentScreen), findsNothing);
    expect(
      find.text(
        'Nothing was sent: AI reads up to 1000 characters at once. Describe '
        'fewer activities.',
      ),
      findsOneWidget,
    );
    expect(model.sent, isEmpty);
    expect(find.byType(DescribedActivityCard), findsOneWidget);
  });

  testWidgets('the wait can be cancelled, and a late answer changes nothing', (
    tester,
  ) async {
    await agree();
    final gate = Completer<List<InterpretedActivity>>();
    model.answer = () => gate.future;
    await review(tester, 'yoga 20 min and ran');
    await tester.tap(read);
    await tester.pump();
    await tester.pump();
    expect(find.text('Waiting for Anthropic'), findsOneWidget);
    expect(read, findsNothing);
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);

    expect(await model.stillWanted(), isTrue);

    await tester.tap(find.text('Cancel'));
    await tester.pump();
    expect(await model.stillWanted(), isFalse);
    expect(read, findsOneWidget);
    await tester.enterText(find.byType(TextField), '12');
    gate.complete(twoFound);
    await tester.pumpAndSettle();
    expect(find.byType(DescribedActivityCard), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
  });

  testWidgets('leaving while it waits is safe', (tester) async {
    await agree();
    final gate = Completer<List<InterpretedActivity>>();
    model.answer = () => gate.future;
    await review(tester, sentence);
    await tester.tap(read);
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(await model.stillWanted(), isFalse);
    gate.complete(twoFound);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('main'), findsOneWidget);
  });

  testWidgets('after an attempt to save, rows are neither read again nor put '
      'back, so a retry logs the same entries', (tester) async {
    await agree();
    model.answer = () => twoFound;
    diary.outcome = ActivityLogOutcome.failed;
    await review(tester, sentence);
    await tapRead(tester);
    await tester.tap(find.text('Log 2 items'));
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsNothing);
    expect(read, findsNothing);

    diary.outcome = ActivityLogOutcome.saved;
    await tester.tap(find.text('Log 2 items'));
    await tester.pumpAndSettle();
    expect(diary.entries.map((e) => e.id).toSet(), hasLength(2));
    expect(diary.entries, hasLength(4));
  });

  for (final scale in [1.0, 2.0]) {
    for (final brightness in Brightness.values) {
      testWidgets('everything fits a small phone, text x$scale, '
          '${brightness.name}', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 568);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearAllTestValues);
        final gate = Completer<List<InterpretedActivity>>();
        model.answer = () => gate.future;

        await review(tester, sentence, brightness: brightness);
        await tapRead(tester);
        expect(tester.takeException(), isNull, reason: 'agreement');
        await tester.scrollUntilVisible(find.text('I UNDERSTAND'), 200);
        await tester.pumpAndSettle();
        await tester.tap(find.text('I UNDERSTAND'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('Waiting for Anthropic'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'waiting');
        gate.completeError(
          const MealInterpreterException(
            '',
            failure: MealInterpreterFailure.billing,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('out of credit'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'failed');
        model.answer = () => twoFound;
        await tester.ensureVisible(read);
        await tester.pumpAndSettle();
        await tapRead(tester);
        expect(find.text('Undo'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'read');
      });
    }
  }
}
