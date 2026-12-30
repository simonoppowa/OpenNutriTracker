import 'dart:async';
import 'dart:typed_data';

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
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_user_activity_usecase.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/calc/macro_calc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';

import '../../../../fixture/physical_activity_entity_fixtures.dart';
import '../../../../helpers/fake_hive_db_provider.dart';
import '../../../../helpers/hive_test_setup.dart';

/// The workout import can correct a row's calories, and its day's goals with
/// them, while a dialog on Home still holds the row as it was drawn (#948).
/// Deleting or editing it then has to work from the row on file.
class _FakeGetUserActivity extends Fake implements GetUserActivityUsecase {
  /// Never answers: the reload that follows a delete is not under test.
  @override
  Future<List<UserActivityEntity>> getTodayUserActivity({
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) => Completer<List<UserActivityEntity>>().future;
}

class _FakeGetKcalGoal extends Fake implements GetKcalGoalUsecase {}

class _FakeGetMacroGoal extends Fake implements GetMacroGoalUsecase {}

class _FakeGetUser extends Fake implements GetUserUsecase {}

class _FakeGetWaterIntake extends Fake implements GetWaterIntakeUsecase {}

class _FakeAddWaterIntake extends Fake implements AddWaterIntakeUsecase {}

class _FakeDeleteWaterIntake extends Fake implements DeleteWaterIntakeUsecase {}

class _FakeDiaryBloc extends Fake implements DiaryBloc {
  @override
  void add(DiaryEvent event) {}
}

class _FakeCalendarDayBloc extends Fake implements CalendarDayBloc {
  @override
  void add(CalendarDayEvent event) {}
}

/// Fails edits before they reach the box while [failing] is set.
class _Activities extends UserActivityDataSource {
  _Activities(super.db);

  var failing = false;

  @override
  Future<UserActivityDBO?> updateUserActivity(
    String id,
    double newDuration,
    double newBurnedKcal, {
    double? userKcal,
    double? sourceReportedKcal,
  }) {
    if (failing) throw HiveError('disk full');
    return super.updateUserActivity(
      id,
      newDuration,
      newBurnedKcal,
      userKcal: userKcal,
      sourceReportedKcal: sourceReportedKcal,
    );
  }
}

/// 30 minutes, 360 kcal, logged by hand at the weight the user had then.
final _jog = UserActivityEntity(
  'jog',
  30,
  360,
  DateTime(2026, 10, 5, 8),
  PhysicalActivityFixtures.vigorousRunning,
);

/// 60 minutes, 100 kcal, as Home drew it.
final _run = UserActivityEntity(
  'run',
  60,
  100,
  DateTime(2026, 10, 5, 7),
  PhysicalActivityFixtures.moderateBicycling,
  userKcal: 100,
  externalId: 'record-1',
  sourceReportedKcal: 100,
);

void main() {
  var boxTag = 0;

  late Box<TrackedDayDBO> trackedDayBox;
  late _Activities activityDataSource;
  late UserActivityRepository activityRepository;
  late HomeBloc bloc;

  setUpAll(registerHiveAdaptersOnce);

  setUp(() async {
    DayBoundaryCalc.clock = () => DateTime(2026, 10, 5, 13);
    GetIt.instance
      ..registerFactory<DiaryBloc>(_FakeDiaryBloc.new)
      ..registerFactory<CalendarDayBloc>(_FakeCalendarDayBloc.new);

    final tag = boxTag++;
    Future<Box<T>> open<T>(String name) => Hive.openBox<T>(
      'home_activity_stale_${name}_$tag',
      bytes: Uint8List(0),
    );
    trackedDayBox = await open<TrackedDayDBO>('day');
    final db = FakeHiveDBProvider(
      configBox: await open<ConfigDBO>('config'),
      intakeBox: await open<IntakeDBO>('intake'),
      userActivityBox: await open<UserActivityDBO>('activity'),
      trackedDayBox: trackedDayBox,
    );
    final configDataSource = ConfigDataSource(db);
    await configDataSource.initializeConfig();
    final configRepository = ConfigRepository(configDataSource);
    final intakeRepository = IntakeRepository(IntakeDataSource(db));

    activityDataSource = _Activities(db);
    activityRepository = UserActivityRepository(activityDataSource);
    await activityRepository.addUserActivity(_run);
    // The import's correction: 400 kcal on the row and on the day.
    await activityRepository.updateUserActivity(
      'run',
      60,
      400,
      userKcal: 400,
      sourceReportedKcal: 400,
    );
    await trackedDayBox.put(
      '2026-10-05',
      TrackedDayDBO(
        day: DateTime(2026, 10, 5),
        calorieGoal: 2400,
        caloriesTracked: 200,
        carbsGoal: 250,
        carbsTracked: 40,
        fatGoal: 70,
        fatTracked: 2,
        proteinGoal: 100,
        proteinTracked: 6,
      ),
    );

    bloc = HomeBloc(
      GetConfigUsecase(configRepository),
      AddConfigUsecase(configRepository),
      GetIntakeUsecase(
        intakeRepository,
        RecipeRepository(RecipeDataSource(db)),
        HiddenRecentDataSource(db),
      ),
      DeleteIntakeUsecase(intakeRepository),
      UpdateIntakeUsecase(intakeRepository),
      _FakeGetUserActivity(),
      DeleteUserActivityUsecase(activityRepository, configRepository),
      AddTrackedDayUsecase(TrackedDayRepository(TrackedDayDataSource(db))),
      _FakeGetKcalGoal(),
      _FakeGetMacroGoal(),
      UpdateUserActivityUsecase(activityRepository, _FakeGetUser()),
      _FakeGetUser(),
      _FakeGetWaterIntake(),
      _FakeAddWaterIntake(),
      _FakeDeleteWaterIntake(),
    );
  });

  tearDown(() async {
    DayBoundaryCalc.clock = DateTime.now;
    await bloc.close();
    await GetIt.instance.reset();
  });

  void expectGoals(double kcalMoved) {
    final day = trackedDayBox.get('2026-10-05')!;
    expect(day.calorieGoal, 2400 + kcalMoved);
    expect(
      day.carbsGoal,
      closeTo(250 + MacroCalc.getTotalCarbsGoal(kcalMoved), 1e-9),
    );
    expect(
      day.fatGoal,
      closeTo(70 + MacroCalc.getTotalFatsGoal(kcalMoved), 1e-9),
    );
    expect(
      day.proteinGoal,
      closeTo(100 + MacroCalc.getTotalProteinsGoal(kcalMoved), 1e-9),
    );
  }

  test('deleting it takes back what the day was credited', () async {
    await bloc.deleteUserActivityItem(_run);

    expect(await activityRepository.getAllUserActivityDBO(), isEmpty);
    expectGoals(-400);
  });

  test('halving its time halves the corrected figure', () async {
    await bloc.updateUserActivityItem(_run, 30);

    final row = (await activityRepository.getAllUserActivityDBO()).single;
    expect(row.burnedKcal, 200);
    expect(row.duration, 30);
    expectGoals(-200);
  });

  group('an activity logged by hand', () {
    setUp(() => activityRepository.addUserActivity(_jog));

    Future<void> expectJog(double minutes, double kcal) async {
      final row = await activityRepository.getUserActivityById('jog');
      expect(row!.duration, minutes);
      expect(row.burnedKcal, closeTo(kcal, 1e-9));
    }

    test('scales with its time, and the goals of its day with it', () async {
      await bloc.updateUserActivityItem(_jog, 32);
      await expectJog(32, 384);
      expectGoals(24);

      await bloc.updateUserActivityItem(_jog, 20);
      await expectJog(20, 240);
      expectGoals(-120);

      await bloc.updateUserActivityItem(_jog, 30);
      await expectJog(30, 360);
      expectGoals(0);
    });

    test('a failed edit changes nothing, and the next one counts '
        'once', () async {
      activityDataSource.failing = true;
      await expectLater(
        bloc.updateUserActivityItem(_jog, 32),
        throwsA(isA<HiveError>()),
      );
      await expectJog(30, 360);
      expectGoals(0);

      activityDataSource.failing = false;
      await bloc.updateUserActivityItem(_jog, 32);
      await expectJog(32, 384);
      expectGoals(24);
    });
  });
}
