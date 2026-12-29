import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/data_source/physical_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_physical_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/log_user_activity_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/add_activity/domain/usecase/log_described_activities_usecase.dart';
import 'package:opennutritracker/features/add_activity/presentation/add_activity_screen.dart';
import 'package:opennutritracker/features/add_activity/presentation/bloc/activities_bloc.dart';
import 'package:opennutritracker/features/add_activity/presentation/bloc/describe_activity_bloc.dart';
import 'package:opennutritracker/features/add_activity/presentation/bloc/recent_activities_bloc.dart';
import 'package:opennutritracker/features/add_activity/presentation/describe_activity_screen.dart';
import 'package:opennutritracker/features/add_activity/presentation/widgets/describe_activity_field.dart';
import 'package:opennutritracker/features/add_activity/presentation/widgets/described_activity_card.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../fixture/user_entity_fixtures.dart';
import '../../helpers/fake_reload_blocs.dart';
import '../../helpers/test_l10n.dart';

class _FakeGetActivities extends Fake implements GetPhysicalActivityUsecase {
  var failing = false;

  @override
  Future<List<PhysicalActivityEntity>> getAllPhysicalActivities() async {
    if (failing) throw StateError('no list');
    return PhysicalActivityDataSource()
        .getPhysicalActivityList()
        .map(PhysicalActivityEntity.fromPhysicalActivityDBO)
        .toList();
  }
}

class _FakeGetUser extends Fake implements GetUserUsecase {
  // 80 kg.
  UserEntity user =
      UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;

  @override
  Future<UserEntity> getUserData() async => user;
}

var recentLoads = 0;

class _FakeGetUserActivity extends Fake implements GetUserActivityUsecase {
  @override
  Future<List<UserActivityEntity>> getRecentUserActivity() async {
    recentLoads++;
    return [];
  }
}

/// The diary: keeps what is logged, and fails where a test says so.
class _Diary extends Fake
    implements LogUserActivityUsecase, UserActivityRepository {
  final entries = <UserActivityEntity>[];
  final failBeforeStoring = <String>{};
  final failAfterStoring = <String>{};
  Completer<void>? gate;

  @override
  Future<void> logActivity(
    UserActivityEntity activity, {
    required DateTime day,
  }) async {
    await gate?.future;
    final code = activity.physicalActivityEntity.code;
    if (failBeforeStoring.contains(code)) throw StateError('box closed');
    entries.add(activity);
    if (failAfterStoring.contains(code)) throw StateError('goal failed');
  }

  @override
  Future<List<UserActivityDBO>> getAllUserActivityDBO() async =>
      entries.map(UserActivityDBO.fromUserActivityEntity).toList();
}

class _FakeHomeBloc extends Fake implements HomeBloc {
  final List<String> _log;

  _FakeHomeBloc(this._log);

  @override
  void add(HomeEvent event) => _log.add(event.runtimeType.toString());
}

void main() {
  const running = '12150';
  const yoga = '02160';
  final day = DateTime(2026, 12, 20);
  final submit = find.byType(FilledButton);

  late _Diary diary;
  late _FakeGetActivities getActivities;
  late _FakeGetUser getUser;
  late DescribeActivityBloc describeBloc;
  late ReloadRecorder reloads;

  setUp(() {
    diary = _Diary();
    getActivities = _FakeGetActivities();
    getUser = _FakeGetUser();
    reloads = ReloadRecorder()..register();
    locator.registerSingleton<HomeBloc>(_FakeHomeBloc(reloads.log));
    locator.registerFactory(() => ActivitiesBloc(getActivities));
    locator.registerFactory(() => RecentActivitiesBloc(_FakeGetUserActivity()));
    locator.registerFactory(
      () => describeBloc = DescribeActivityBloc(
        getActivities,
        getUser,
        LogDescribedActivitiesUsecase(diary, diary),
      ),
    );
  });

  tearDown(() => locator.reset());

  Future<void> open(WidgetTester tester, {String language = 'en'}) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          locale: Locale(language),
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
                  NavigationOptions.addActivityRoute,
                  arguments: AddActivityScreenArguments(day: day),
                ),
                child: const Text('main'),
              ),
            ),
            NavigationOptions.addActivityRoute: (_) =>
                const AddActivityScreen(),
            NavigationOptions.describeActivityRoute: (_) =>
                const DescribeActivityScreen(),
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('main'));
    await tester.pumpAndSettle();
  }

  Future<void> describe(
    WidgetTester tester,
    String text, {
    String language = 'en',
  }) async {
    await open(tester, language: language);
    await tester.enterText(find.byType(DescribeActivityField), text);
    await tester.pump();
    await tester.tap(find.byIcon(Icons.arrow_forward_rounded));
    await tester.pumpAndSettle();
  }

  Finder card(int index) => find.byType(DescribedActivityCard).at(index);
  Finder inCard(int index, Finder finder) =>
      find.descendant(of: card(index), matching: finder);
  bool canSubmit(WidgetTester tester) =>
      tester.widget<FilledButton>(submit).onPressed != null;

  testWidgets('two activities become two rows and two entries', (tester) async {
    await describe(tester, '45 min easy run, then 20 min yoga');

    expect(find.byType(DescribedActivityCard), findsNWidgets(2));
    expect(inCard(0, find.text('running')), findsOneWidget);
    expect(inCard(0, find.text('45')), findsOneWidget);
    expect(inCard(0, find.text('Check this match')), findsOneWidget);
    expect(inCard(1, find.text('yoga')), findsOneWidget);
    expect(inCard(1, find.text('20')), findsOneWidget);
    // Reviewing writes nothing.
    expect(diary.entries, isEmpty);

    await tester.tap(find.text('Log 2 items'));
    await tester.pumpAndSettle();

    expect(diary.entries.map((e) => e.physicalActivityEntity.code), [
      running,
      yoga,
    ]);
    expect(diary.entries.map((e) => e.duration), [45, 20]);
    // MET x kg x h, the app's own calculation.
    expect(diary.entries.first.burnedKcal, closeTo(8.0 * 80 * 0.75, 1e-9));
    expect(diary.entries.every((e) => e.date == day), isTrue);
    expect(find.text('main'), findsOneWidget);
    expect(find.text('Activity added'), findsOneWidget);
    expect(
      reloads.log,
      containsAll([
        'LoadItemsEvent',
        'LoadDiaryYearEvent',
        'RefreshCalendarDayEvent',
        'RefreshTrendsEvent',
      ]),
    );
  });

  testWidgets('one activity by its exact name asks for no check', (
    tester,
  ) async {
    await describe(tester, 'running 1,5 h');

    expect(find.text('90'), findsOneWidget);
    expect(find.text('Check this match'), findsNothing);
    expect(find.text('Log 1 item'), findsOneWidget);
    expect(canSubmit(tester), isTrue);
  });

  testWidgets('German names, units and decimal comma', (tester) async {
    await describe(
      tester,
      '1,5 Stunden Laufen; Schwimmen 30 Minuten',
      language: 'de',
    );

    expect(inCard(0, find.text('Laufen')), findsOneWidget);
    expect(inCard(0, find.text('90')), findsOneWidget);
    expect(inCard(1, find.text('Schwimmen')), findsOneWidget);
    expect(inCard(1, find.text('30')), findsOneWidget);
    expect(canSubmit(tester), isTrue);
  });

  testWidgets('an open row blocks saving until it is completed', (
    tester,
  ) async {
    await describe(tester, 'run 5 km, quidditch 20 min');

    expect(
      inCard(0, find.text('A distance is not a time. Enter the minutes.')),
      findsOneWidget,
    );
    expect(inCard(1, find.text('Choose an activity')), findsOneWidget);
    expect(inCard(1, find.text("Couldn't match this item")), findsOneWidget);
    expect(canSubmit(tester), isFalse);
    expect(
      find.text('Complete or remove the open rows first.'),
      findsOneWidget,
    );

    await tester.enterText(inCard(0, find.byType(TextField)), '30');
    await tester.pump();
    expect(
      find.text('A distance is not a time. Enter the minutes.'),
      findsNothing,
    );
    expect(canSubmit(tester), isFalse);

    await tester.tap(inCard(1, find.text('Choose an activity')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'pilates');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'pilates'));
    await tester.pumpAndSettle();

    expect(inCard(1, find.text('pilates')), findsOneWidget);
    expect(find.text("Couldn't match this item"), findsNothing);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(diary.entries.map((e) => e.duration), [30, 20]);
  });

  testWidgets('an open row can be removed instead', (tester) async {
    await describe(tester, 'yoga 20 min, quidditch 20 min');
    await tester.tap(inCard(1, find.byIcon(Icons.close_rounded)));
    await tester.pumpAndSettle();
    expect(find.byType(DescribedActivityCard), findsOneWidget);
    expect(canSubmit(tester), isTrue);

    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Nothing to log yet'), findsOneWidget);
    expect(canSubmit(tester), isFalse);
  });

  testWidgets('equal matches are offered first and none is chosen', (
    tester,
  ) async {
    await describe(tester, 'skating 30 min');
    expect(find.text('Several activities match. Choose one.'), findsOneWidget);
    expect(canSubmit(tester), isFalse);

    await tester.tap(find.text('Choose an activity'));
    await tester.pumpAndSettle();
    final top = tester
        .widgetList<ListTile>(find.byType(ListTile))
        .take(3)
        .map((tile) => (tile.title! as Text).data);
    expect(
      top,
      unorderedEquals(['roller skating', 'rollerblading', 'ice skating']),
    );
  });

  testWidgets('times out of range and unreadable edits are refused', (
    tester,
  ) async {
    await describe(tester, 'running 30 h');
    expect(find.text('1800'), findsOneWidget);
    expect(find.text('Quantity must be 1440 or less'), findsOneWidget);
    expect(canSubmit(tester), isFalse);

    final field = inCard(0, find.byType(TextField));
    for (final (text, error) in [
      ('0', 'Quantity must be greater than 0'),
      ('1.2.3', 'Enter a number with at most two decimals'),
      ('', null),
    ]) {
      await tester.enterText(field, text);
      await tester.pump();
      if (error != null) expect(find.text(error), findsOneWidget);
      expect(canSubmit(tester), isFalse, reason: text);
    }

    await tester.enterText(field, '22,5');
    await tester.pump();
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(diary.entries.single.duration, 22.5);
  });

  testWidgets('a partial save names the rows, and a retry logs only the rest', (
    tester,
  ) async {
    await describe(tester, 'running 45 min, yoga 20 min');
    diary.failBeforeStoring.add(running);
    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(find.text('1 of 2 activities saved'), findsOneWidget);
    expect(inCard(0, find.text('Not saved. Try again.')), findsOneWidget);
    expect(inCard(1, find.text('Saved')), findsOneWidget);
    // A saved row is in the diary and no longer editable here.
    expect(inCard(1, find.byType(TextField)), findsNothing);
    expect(inCard(1, find.byIcon(Icons.close_rounded)), findsNothing);
    expect(diary.entries.map((e) => e.physicalActivityEntity.code), [yoga]);
    expect(reloads.diaryReloaded, isTrue);
    expect(find.text('Log 1 item'), findsOneWidget);

    diary.failBeforeStoring.clear();
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(diary.entries.map((e) => e.physicalActivityEntity.code), [
      yoga,
      running,
    ]);
    expect(find.text('main'), findsOneWidget);
  });

  testWidgets('going back after a partial save drops the text', (tester) async {
    await describe(tester, 'running 45 min, yoga 20 min');
    diary.failBeforeStoring.add(running);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    final loads = recentLoads;
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(recentLoads, loads + 1);

    // Sent again, it would log yoga twice.
    expect(find.byType(AddActivityScreen), findsOneWidget);
    expect(find.text('running 45 min, yoga 20 min'), findsNothing);
  });

  testWidgets('removing the last failed row finishes the review', (
    tester,
  ) async {
    await describe(tester, 'running 45 min, yoga 20 min');
    diary.failBeforeStoring.add(running);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    expect(find.text('main'), findsOneWidget);
    expect(diary.entries, hasLength(1));
  });

  testWidgets('going back before saving keeps the text', (tester) async {
    await describe(tester, 'running 45 min');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('running 45 min'), findsOneWidget);
    expect(diary.entries, isEmpty);
  });

  testWidgets('an entry stored before the failure is not logged twice', (
    tester,
  ) async {
    await describe(tester, 'running 45 min, yoga 20 min');
    diary.failAfterStoring.add(running);
    diary.failBeforeStoring.add(yoga);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(
      inCard(
        0,
        find.text("Saved, but the day's calorie goal may not include it"),
      ),
      findsOneWidget,
    );

    diary.failAfterStoring.clear();
    diary.failBeforeStoring.clear();
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(diary.entries.map((e) => e.physicalActivityEntity.code), [
      running,
      yoga,
    ]);
    // Leaving must not hide that the goal is off.
    expect(
      find.text("Saved, but the day's calorie goal may not include it"),
      findsOneWidget,
    );
  });

  testWidgets('a second tap while saving logs nothing twice', (tester) async {
    await describe(tester, 'yoga 20 min');
    diary.gate = Completer();
    await tester.tap(submit);
    await tester.tap(submit, warnIfMissed: false);
    await tester.pump();
    expect(canSubmit(tester), isFalse);

    // Leaving is held back until the outcome is known.
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byType(DescribeActivityScreen), findsOneWidget);

    diary.gate!.complete();
    await tester.pumpAndSettle();
    expect(diary.entries, hasLength(1));
  });

  testWidgets('a list that does not load can be retried', (tester) async {
    await open(tester);
    getActivities.failing = true;
    await tester.enterText(find.byType(DescribeActivityField), 'yoga 20 min');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Error while loading activities'), findsOneWidget);

    getActivities.failing = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.byType(DescribedActivityCard), findsOneWidget);
  });

  testWidgets('empty text opens nothing; separators alone give no row', (
    tester,
  ) async {
    await open(tester);
    await tester.enterText(find.byType(DescribeActivityField), '   ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.byType(DescribeActivityScreen), findsNothing);

    await tester.enterText(find.byType(DescribeActivityField), ',,;');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Nothing to log yet'), findsOneWidget);
    expect(canSubmit(tester), isFalse);
  });

  testWidgets('a long list and a long word stay usable on a small phone', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);

    await describe(
      tester,
      '${'x' * 3000} 30 h, ${List.filled(300, 'stretching 10 min').join('\n')}',
    );
    // An overflow would have failed the test by now.
    expect(tester.takeException(), isNull);
    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  for (final scale in [1.0, 1.5, 2.0]) {
    testWidgets('the add-activity screen fits with a keyboard, text x$scale', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 640);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await open(tester);
      expect(tester.takeException(), isNull);

      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      await tester.tap(find.byType(TextField).first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'searching');

      await tester.enterText(
        find.byType(DescribeActivityField),
        'running 45 min\nyoga 20 min\nswimming 10 min',
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'describing');
    });
  }

  testWidgets('without a weight (#1754) it is asked for, and the rows stay', (
    tester,
  ) async {
    getUser.user = UserEntity.withoutBodyData();
    await describe(tester, '45 min easy run, then 20 min yoga');

    expect(find.text(l10nEn.activityNeedsWeightLabel), findsOneWidget);
    expect(find.byType(DescribedActivityCard), findsNWidgets(2));
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Log 2 items'),
          )
          .onPressed,
      isNull,
    );

    // As after the weight dialog.
    getUser.user = UserEntity.withoutBodyData()..weightKG = 80;
    describeBloc.add(const ReloadUserEvent());
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.activityNeedsWeightLabel), findsNothing);
    expect(find.byType(DescribedActivityCard), findsNWidgets(2));

    await tester.tap(find.text('Log 2 items'));
    await tester.pumpAndSettle();
    expect(diary.entries.first.burnedKcal, closeTo(8.0 * 80 * 0.75, 1e-9));
  });
}
