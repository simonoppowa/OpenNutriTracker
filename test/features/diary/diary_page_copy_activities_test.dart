import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/hidden_recent_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/recipe_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_custom_activity_template_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_activities_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_activity_usercase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_custom_activity_templates_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_user_activity_usecase.dart';
import 'package:opennutritracker/core/utils/calc/macro_calc.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/diary/diary_page.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/day_info_widget.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../fixture/physical_activity_entity_fixtures.dart';
import '../../fixture/user_entity_fixtures.dart';
import '../../helpers/fake_hive_db_provider.dart';
import '../../helpers/hive_test_setup.dart';
import '../../helpers/test_l10n.dart';

const _ride = PhysicalActivityFixtures.moderateBicycling;
const _dance = PhysicalActivityFixtures.lightDancing;
final _rowing = PhysicalActivityEntity.customNamed('Rowing');

/// For the 80 kg user: 30 min at 8 MET, 30 min at 4 MET, and typed in.
const _rideKcal = 320.0;
const _danceKcal = 160.0;
const _rowingKcal = 200.0;
const _allKcal = _rideKcal + _danceKcal + _rowingKcal;

/// The boxes of two profiles, so that a switch swaps what a write reaches.
class _TwoProfilesDb extends FakeHiveDBProvider {
  final Box<UserActivityDBO> otherActivityBox;
  final Box<TrackedDayDBO> otherTrackedDayBox;
  bool switched = false;

  _TwoProfilesDb({
    super.configBox,
    super.intakeBox,
    super.trackedDayBox,
    super.userActivityBox,
    required this.otherActivityBox,
    required this.otherTrackedDayBox,
  });

  @override
  Box<UserActivityDBO> get userActivityBox =>
      switched ? otherActivityBox : super.userActivityBox;

  @override
  Box<TrackedDayDBO> get trackedDayBox =>
      switched ? otherTrackedDayBox : super.trackedDayBox;
}

/// Real storage in which an activity can be made impossible to write or
/// delete.
class _FailingActivities extends UserActivityDataSource {
  PhysicalActivityEntity? unwritable;
  PhysicalActivityEntity? undeletable;

  /// Holds a write open, as a slow disk would.
  Completer<void>? gate;

  _FailingActivities(super.db);

  bool _is(UserActivityDBO dbo, PhysicalActivityEntity? activity) =>
      dbo.physicalActivityDBO.specificActivity == activity?.specificActivity;

  Future<void> _write(List<UserActivityDBO> dbos) async {
    await gate?.future;
    if (dbos.any((dbo) => _is(dbo, unwritable))) throw StateError('disk full');
  }

  @override
  Future<void> addUserActivity(UserActivityDBO userActivityDBO) async {
    await _write([userActivityDBO]);
    await super.addUserActivity(userActivityDBO);
  }

  @override
  Future<void> upsertAllUserActivities(
    List<UserActivityDBO> userActivityDBOList,
  ) async {
    await _write(userActivityDBOList);
    await super.upsertAllUserActivities(userActivityDBOList);
  }

  @override
  Future<void> deleteIntakeFromId(String activityId) async {
    final dbo = await getUserActivityById(activityId);
    if (dbo != null && _is(dbo, undeletable)) {
      throw StateError('delete failed');
    }
    await super.deleteIntakeFromId(activityId);
  }
}

/// Real rows whose next creation fails if told to, or whose next macro goal
/// update, after changing the cached record, as a `save()` that throws does.
class _FailingDays extends TrackedDayDataSource {
  bool failCreation = false;
  bool failMacros = false;

  _FailingDays(super.db);

  @override
  Future<bool> saveTrackedDayIfAbsent(TrackedDayDBO trackedDayDBO) async {
    if (failCreation) {
      failCreation = false;
      throw StateError('disk full');
    }
    return super.saveTrackedDayIfAbsent(trackedDayDBO);
  }

  @override
  Future<void> increaseDayMacroGoal(
    DateTime day, {
    double? carbsAmount,
    double? fatAmount,
    double? proteinAmount,
  }) async {
    await super.increaseDayMacroGoal(
      day,
      carbsAmount: carbsAmount,
      fatAmount: fatAmount,
      proteinAmount: proteinAmount,
    );
    if (failMacros) {
      failMacros = false;
      throw StateError('disk full');
    }
  }
}

class _KcalGoal extends Fake implements GetKcalGoalUsecase {
  @override
  Future<double> getKcalGoal({
    dynamic userEntity,
    double? totalKcalActivitiesParam,
    double? kcalUserAdjustment,
  }) async => 2000;
}

class _MacroGoal extends Fake implements GetMacroGoalUsecase {
  @override
  Future<double> getCarbsGoal(double totalCalorieGoal) async => 250;

  @override
  Future<double> getFatsGoal(double totalCalorieGoal) async => 70;

  @override
  Future<double> getProteinsGoal(double totalCalorieGoal) async => 100;
}

class _User extends Fake implements GetUserUsecase {
  bool fail = false;

  @override
  Future<UserEntity> getUserData() async {
    if (fail) throw StateError('unreadable');
    return UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
  }
}

class _AddTemplate extends Fake implements AddCustomActivityTemplateUsecase {}

class _Templates extends Fake implements GetCustomActivityTemplatesUsecase {}

class _FakeMealDetailBloc extends Fake implements MealDetailBloc {}

class _FakeUpdateActivity extends Fake implements UpdateUserActivityUsecase {}

class _FakeHomeBloc extends Fake implements HomeBloc {
  var reloads = 0;

  @override
  void add(HomeEvent event) => reloads++;
}

class _SingleProfile extends Fake implements GetProfilesUsecase {
  @override
  List<ProfileEntity> getProfiles() => const [];
}

/// Copying the activity section to today is one step, as for a meal section:
/// every activity is copied, or none is and the message says so. It used to
/// copy each one on its own, so after a failure a second try stored the
/// others twice.
void main() {
  final locator = GetIt.instance;
  var boxTag = 0;

  late _TwoProfilesDb db;
  late _FailingActivities activities;
  late _FailingDays days;
  late _User user;
  late _FakeHomeBloc home;
  late DateTime today;
  late DateTime yesterday;

  setUpAll(registerHiveAdaptersOnce);

  tearDown(() async => locator.reset());

  Future<Box<T>> openBox<T>(String name) => Hive.openBox<T>(
    'copy_activities_${name}_${boxTag++}',
    bytes: Uint8List(0),
  );

  /// Yesterday holds a ride, a dance and a custom rowing. Today has a row
  /// with the plain goals unless [todayHasRow] is false.
  Future<void> setUpDiary({
    bool todayHasRow = true,
    double rowingMinutes = 0,
  }) async {
    db = _TwoProfilesDb(
      configBox: await openBox<ConfigDBO>('config'),
      intakeBox: await openBox<IntakeDBO>('intake'),
      trackedDayBox: await openBox<TrackedDayDBO>('day'),
      userActivityBox: await openBox<UserActivityDBO>('activity'),
      otherActivityBox: await openBox<UserActivityDBO>('other_activity'),
      otherTrackedDayBox: await openBox<TrackedDayDBO>('other_day'),
    );
    final configDataSource = ConfigDataSource(db);
    await configDataSource.initializeConfig();
    activities = _FailingActivities(db);
    days = _FailingDays(db);
    user = _User();
    home = _FakeHomeBloc();

    final now = DateTime.now();
    today = DateTime(now.year, now.month, now.day);
    yesterday = DateUtils.addDaysToDate(today, -1);

    final intakeRepository = IntakeRepository(IntakeDataSource(db));
    final activityRepository = UserActivityRepository(activities);
    final configRepository = ConfigRepository(configDataSource);
    final trackedDayRepository = TrackedDayRepository(days);

    for (final activity in [
      UserActivityEntity('ride', 30, _rideKcal, yesterday, _ride),
      UserActivityEntity('dance', 30, _danceKcal, yesterday, _dance),
      UserActivityEntity(
        'rowing',
        rowingMinutes,
        _rowingKcal,
        yesterday,
        _rowing,
        userKcal: _rowingKcal,
      ),
    ]) {
      await activityRepository.addUserActivity(activity);
    }
    for (final day in [yesterday, if (todayHasRow) today]) {
      await db.trackedDayBox.put(
        day.toParsedDay(),
        TrackedDayDBO(
          day: day,
          calorieGoal: 2000,
          caloriesTracked: 0,
          carbsGoal: 250,
          fatGoal: 70,
          proteinGoal: 100,
        ),
      );
    }

    final getConfig = GetConfigUsecase(configRepository);
    final getTrackedDay = GetTrackedDayUsecase(trackedDayRepository);
    final addTrackedDay = AddTrackedDayUsecase(trackedDayRepository);
    final deleteActivity = DeleteUserActivityUsecase(
      activityRepository,
      configRepository,
    );
    final getIntake = GetIntakeUsecase(
      intakeRepository,
      RecipeRepository(RecipeDataSource(db)),
      HiddenRecentDataSource(db),
    );
    locator
      ..registerSingleton<GetUserUsecase>(user)
      ..registerSingleton<DiaryBloc>(
        DiaryBloc(getTrackedDay, getConfig, getIntake),
      )
      ..registerSingleton<CalendarDayBloc>(
        CalendarDayBloc(
          GetUserActivityUsecase(activityRepository),
          getIntake,
          DeleteIntakeUsecase(intakeRepository),
          deleteActivity,
          getTrackedDay,
          addTrackedDay,
          UpdateIntakeUsecase(intakeRepository),
          _FakeUpdateActivity(),
          getConfig,
          AddConfigUsecase(configRepository),
        ),
      )
      ..registerFactory<MealDetailBloc>(_FakeMealDetailBloc.new)
      ..registerFactory<ActivityDetailBloc>(
        () => ActivityDetailBloc(
          user,
          AddUserActivityUsecase(activityRepository),
          addTrackedDay,
          _KcalGoal(),
          _MacroGoal(),
          _AddTemplate(),
          _Templates(),
          addUserActivities: AddUserActivitiesUsecase(activityRepository),
          getTrackedDay: getTrackedDay,
          deleteUserActivity: deleteActivity,
        ),
      )
      ..registerSingleton<HomeBloc>(home)
      ..registerFactory<GetProfilesUsecase>(_SingleProfile.new);
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// Pumps the Diary and swipes back to yesterday.
  Future<void> openYesterday(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(),
        child: const MaterialApp(
          localizationsDelegates: [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: S.supportedLocales,
          home: Scaffold(body: DiaryPage()),
        ),
      ),
    );
    await settle(tester);
    await tester.fling(find.byType(DayInfoWidget), const Offset(400, 0), 1500);
    await settle(tester);
    home.reloads = 0;
  }

  /// The section's menu, then "Copy to today".
  Future<void> copySection(WidgetTester tester) async {
    await tester.tap(
      find.byTooltip(l10nEn.sectionOptionsLabel(l10nEn.activityLabel)),
    );
    await settle(tester);
    await tester.tap(find.text(l10nEn.dialogCopyLabel));
    await settle(tester);
  }

  /// Long press on the rowing, then "COPY".
  Future<void> copyRowing(WidgetTester tester) async {
    await tester.longPress(find.text('Rowing'));
    await settle(tester);
    await tester.tap(find.text(l10nEn.dialogCopyLabel.toUpperCase()));
    await settle(tester);
  }

  List<String> namesOn(Box<UserActivityDBO> box, DateTime day) => [
    for (final dbo in box.values)
      if (DateUtils.isSameDay(dbo.date, day))
        dbo.physicalActivityDBO.specificActivity,
  ];
  final all = [
    for (final activity in [_ride, _dance, _rowing]) activity.specificActivity,
  ];

  /// Today's goals have to be the plain ones plus what [kcal] burned adds.
  void expectGoalsRaisedBy(double kcal) {
    final row = db.trackedDayBox.get(today.toParsedDay())!;
    expect(row.calorieGoal, closeTo(2000 + kcal, 1e-6));
    expect(
      row.carbsGoal,
      closeTo(250 + MacroCalc.getTotalCarbsGoal(kcal), 1e-6),
    );
    expect(row.fatGoal, closeTo(70 + MacroCalc.getTotalFatsGoal(kcal), 1e-6));
    expect(
      row.proteinGoal,
      closeTo(100 + MacroCalc.getTotalProteinsGoal(kcal), 1e-6),
    );
  }

  /// The SnackBars that were shown, counting the ones still queued.
  Future<List<String?>> messages(WidgetTester tester) async {
    final shown = <String?>[];
    while (find.byType(SnackBar).evaluate().isNotEmpty) {
      final bar = tester.widget<SnackBar>(find.byType(SnackBar));
      shown.add((bar.content as Text).data);
      ScaffoldMessenger.of(
        tester.element(find.byType(DiaryPage)),
      ).removeCurrentSnackBar();
      await settle(tester);
    }
    return shown;
  }

  for (final todayHasRow in [true, false]) {
    testWidgets('the section is copied whole, with one reload, '
        '${todayHasRow ? 'to a day with a row' : 'to a day without one'}', (
      tester,
    ) async {
      await setUpDiary(todayHasRow: todayHasRow);
      await openYesterday(tester);

      await copySection(tester);

      final box = db.userActivityBox;
      expect(namesOn(box, today), all);
      expect(namesOn(box, yesterday), all);
      expect(box.values.map((dbo) => dbo.id).toSet(), hasLength(6));
      final copies = box.values.skip(3);
      expect(copies.map((dbo) => dbo.duration), [30, 30, 0]);
      expect(copies.map((dbo) => dbo.burnedKcal), [
        _rideKcal,
        _danceKcal,
        _rowingKcal,
      ]);
      expect(copies.map((dbo) => dbo.userKcal), [null, null, _rowingKcal]);
      expectGoalsRaisedBy(_allKcal);
      expect(home.reloads, 1);
      expect(await messages(tester), isEmpty);
    });

    testWidgets('when the totals fail, the activities and the goals go back, '
        '${todayHasRow ? 'on a day with a row' : 'on a day without one'}', (
      tester,
    ) async {
      await setUpDiary(todayHasRow: todayHasRow);
      await openYesterday(tester);
      days.failMacros = true;

      await copySection(tester);

      expect(namesOn(db.userActivityBox, today), isEmpty);
      expectGoalsRaisedBy(0);
      expect(home.reloads, 0);
      expect(await messages(tester), [l10nEn.infoIntakeNotSavedLabel]);

      await copySection(tester);

      expect(namesOn(db.userActivityBox, today), all);
      expectGoalsRaisedBy(_allKcal);
    });
  }

  // Quick Add can store a duration with a Custom activity.
  for (final minutes in [45.0, 0.0]) {
    testWidgets('a Custom activity of $minutes min keeps them in a copy of '
        'the section', (tester) async {
      await setUpDiary(rowingMinutes: minutes);
      await openYesterday(tester);

      await copySection(tester);

      final copy = db.userActivityBox.values.last;
      expect(copy.physicalActivityDBO.specificActivity, 'Rowing');
      expect(copy.duration, minutes);
      expect(copy.burnedKcal, _rowingKcal);
      expectGoalsRaisedBy(_allKcal);
    });

    testWidgets('a Custom activity of $minutes min keeps them when copied on '
        'its own', (tester) async {
      await setUpDiary(rowingMinutes: minutes);
      await openYesterday(tester);

      await copyRowing(tester);

      expect(namesOn(db.userActivityBox, today), ['Rowing']);
      final copy = db.userActivityBox.values.last;
      expect(copy.duration, minutes);
      expect(copy.burnedKcal, _rowingKcal);
      expect(copy.userKcal, _rowingKcal);
      expectGoalsRaisedBy(_rowingKcal);
      expect(home.reloads, 1);
      expect(await messages(tester), isEmpty);
    });
  }

  testWidgets('a Custom activity copied on its own is not stored when its '
      'goals fail, and the next try keeps its minutes', (tester) async {
    await setUpDiary(rowingMinutes: 45);
    await openYesterday(tester);
    days.failMacros = true;

    await copyRowing(tester);

    expect(namesOn(db.userActivityBox, today), isEmpty);
    expectGoalsRaisedBy(0);
    expect(home.reloads, 0);
    expect(await messages(tester), [l10nEn.infoIntakeNotSavedLabel]);

    await copyRowing(tester);

    expect(namesOn(db.userActivityBox, today), ['Rowing']);
    expect(db.userActivityBox.values.last.duration, 45);
    expectGoalsRaisedBy(_rowingKcal);
  });

  testWidgets('a new Custom activity still has no duration', (tester) async {
    await setUpDiary();

    await locator<ActivityDetailBloc>().persistActivity(
      '$_rowingKcal',
      _rowingKcal,
      _rowing,
      today,
    );

    final added = db.userActivityBox.values.last;
    expect(added.duration, 0);
    expect(added.burnedKcal, _rowingKcal);
    expect(added.userKcal, _rowingKcal);
  });

  testWidgets('when the second activity cannot be written, none is copied, '
      'and copying again stores each one once', (tester) async {
    await setUpDiary();
    await openYesterday(tester);
    activities.unwritable = _dance;

    await copySection(tester);

    expect(namesOn(db.userActivityBox, today), isEmpty);
    expectGoalsRaisedBy(0);
    expect(home.reloads, 0);
    expect(await messages(tester), [l10nEn.infoIntakeNotSavedLabel]);

    activities.unwritable = null;
    await copySection(tester);

    expect(namesOn(db.userActivityBox, today), all);
    expectGoalsRaisedBy(_allKcal);
    expect(home.reloads, 1);
  });

  testWidgets('when the weight cannot be read, not even the custom one is '
      'copied', (tester) async {
    await setUpDiary();
    await openYesterday(tester);
    user.fail = true;

    await copySection(tester);

    expect(namesOn(db.userActivityBox, today), isEmpty);
    expectGoalsRaisedBy(0);
    expect(await messages(tester), [l10nEn.infoIntakeNotSavedLabel]);
  });

  testWidgets('an activity that cannot be taken back keeps its goal credit, '
      'and the message does not say that nothing was copied', (tester) async {
    await setUpDiary();
    await openYesterday(tester);
    days.failMacros = true;
    activities.undeletable = _ride;

    await copySection(tester);

    expect(namesOn(db.userActivityBox, today), [_ride.specificActivity]);
    expectGoalsRaisedBy(_rideKcal);
    expect(home.reloads, 1, reason: 'what is left has to show');
    expect(await messages(tester), [l10nEn.copyToProfileFailedSnackbar]);
  });

  testWidgets('an activity that cannot be taken back is credited even when '
      "creating the day's row is what failed", (tester) async {
    await setUpDiary(todayHasRow: false);
    await openYesterday(tester);
    days.failCreation = true;
    activities.undeletable = _ride;

    await copySection(tester);

    expect(namesOn(db.userActivityBox, today), [_ride.specificActivity]);
    expect(db.trackedDayBox.containsKey(today.toParsedDay()), isTrue);
    expectGoalsRaisedBy(_rideKcal);
    expect(await messages(tester), [l10nEn.copyToProfileFailedSnackbar]);
  });

  testWidgets('a profile switch during the copy waits for all of it', (
    tester,
  ) async {
    await setUpDiary();
    await openYesterday(tester);
    final gate = activities.gate = Completer<void>();
    await copySection(tester);

    final switched = withProfileSwitchLock(() async => db.switched = true);
    await settle(tester);
    expect(db.switched, isFalse);
    gate.complete();
    await settle(tester);
    await switched;

    expect(db.otherActivityBox.values, isEmpty);
    expect(db.otherTrackedDayBox.values, isEmpty);
    db.switched = false;
    expect(namesOn(db.userActivityBox, today), all);
    expectGoalsRaisedBy(_allKcal);
  });

  testWidgets('a copy that waited behind a profile switch copies nothing, '
      'and says so once', (tester) async {
    await setUpDiary();
    await openYesterday(tester);
    final otherWrite = Completer<void>();
    unawaited(withTrackedDayLock(() => otherWrite.future));

    // Queued first, so the copy is behind it. Its stamp is from before the
    // switch began.
    final switched = withProfileSwitchLock(() async => db.switched = true);
    await copySection(tester);
    otherWrite.complete();
    await switched;
    await settle(tester);

    expect(db.otherActivityBox.values, isEmpty);
    expect(db.otherTrackedDayBox.values, isEmpty);
    expect(await messages(tester), [l10nEn.infoIntakeProfileChangedLabel]);
    db.switched = false;
    expect(namesOn(db.userActivityBox, today), isEmpty);
    expectGoalsRaisedBy(0);
  });

  testWidgets('copying again while the first copy is being stored adds '
      'nothing, and after it does', (tester) async {
    await setUpDiary();
    await openYesterday(tester);
    final gate = activities.gate = Completer<void>();

    await copySection(tester);
    await copySection(tester);
    gate.complete();
    await settle(tester);

    expect(namesOn(db.userActivityBox, today), all);
    expectGoalsRaisedBy(_allKcal);
    expect(home.reloads, 1);

    await copySection(tester);
    expect(namesOn(db.userActivityBox, today), [...all, ...all]);
    expectGoalsRaisedBy(2 * _allKcal);
  });
}
