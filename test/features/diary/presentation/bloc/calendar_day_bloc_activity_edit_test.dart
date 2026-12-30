import 'dart:typed_data';

import 'package:flutter/widgets.dart';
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
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_user_activity_usecase.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/calc/macro_calc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';

import '../../../../fixture/physical_activity_entity_fixtures.dart';
import '../../../../helpers/fake_hive_db_provider.dart';
import '../../../../helpers/hive_test_setup.dart';

/// #1317 review: editing yesterday's activity in the Diary changes
/// yesterday's goal by the energy the edit adds or removes, and nothing on
/// today's row or yesterday's food totals.
class _FakeUpdateIntake extends Fake implements UpdateIntakeUsecase {}

/// Only a MET recompute asks for the user, and the activities below scale
/// their stored kcal with the duration instead.
class _FakeGetUser extends Fake implements GetUserUsecase {}

class _FakeDiaryBloc extends Fake implements DiaryBloc {
  @override
  void add(DiaryEvent event) {}
}

class _FakeCalendarDayBloc extends Fake implements CalendarDayBloc {
  @override
  void add(CalendarDayEvent event) {}
}

class _FakeContext extends Fake implements BuildContext {}

final _yesterday = DateTime(2026, 10, 4);
final _today = DateTime(2026, 10, 5);

/// 30 minutes, 150 kcal, logged yesterday evening by the workout import.
final _ride = UserActivityEntity(
  'ride',
  30,
  150,
  DateTime(2026, 10, 4, 18),
  PhysicalActivityFixtures.moderateBicycling,
  externalId: 'record-1',
);

/// 30 minutes, 360 kcal, logged by hand at the weight the user had then.
final _run = UserActivityEntity(
  'run',
  30,
  360,
  DateTime(2026, 10, 4, 7),
  PhysicalActivityFixtures.vigorousRunning,
);

TrackedDayDBO _row(
  DateTime day, {
  required double goal,
  required double kcal,
}) => TrackedDayDBO(
  day: day,
  calorieGoal: goal,
  caloriesTracked: kcal,
  carbsGoal: 250,
  carbsTracked: kcal / 5,
  fatGoal: 70,
  fatTracked: kcal / 100,
  proteinGoal: 100,
  proteinTracked: kcal * 3 / 100,
);

void main() {
  var boxTag = 0;

  late Box<TrackedDayDBO> trackedDayBox;
  late CalendarDayBloc bloc;
  late UserActivityRepository activityRepository;

  setUpAll(registerHiveAdaptersOnce);

  setUp(() async {
    DayBoundaryCalc.clock = () => DateTime(2026, 10, 5, 12);
    GetIt.instance
      ..registerFactory<DiaryBloc>(_FakeDiaryBloc.new)
      ..registerFactory<CalendarDayBloc>(_FakeCalendarDayBloc.new);
    final tag = boxTag++;
    Future<Box<T>> open<T>(String name) => Hive.openBox<T>(
      'calendar_activity_edit_${name}_$tag',
      bytes: Uint8List(0),
    );
    trackedDayBox = await open<TrackedDayDBO>('day');
    final db = FakeHiveDBProvider(
      configBox: await open<ConfigDBO>('config'),
      intakeBox: await open<IntakeDBO>('intake'),
      trackedDayBox: trackedDayBox,
      userActivityBox: await open<UserActivityDBO>('activity'),
    );
    final configDataSource = ConfigDataSource(db);
    await configDataSource.initializeConfig();

    final intakeRepository = IntakeRepository(IntakeDataSource(db));
    activityRepository = UserActivityRepository(UserActivityDataSource(db));
    final configRepository = ConfigRepository(configDataSource);
    final trackedDayRepository = TrackedDayRepository(TrackedDayDataSource(db));

    await activityRepository.addUserActivity(_ride);
    // Yesterday: 200 kcal of food on a 2000 goal raised by the ride.
    await trackedDayBox.put(
      '2026-10-04',
      _row(_yesterday, goal: 2150, kcal: 200),
    );
    await trackedDayBox.put('2026-10-05', _row(_today, goal: 2000, kcal: 300));

    bloc = CalendarDayBloc(
      GetUserActivityUsecase(activityRepository),
      GetIntakeUsecase(
        intakeRepository,
        RecipeRepository(RecipeDataSource(db)),
        HiddenRecentDataSource(db),
      ),
      DeleteIntakeUsecase(intakeRepository),
      DeleteUserActivityUsecase(activityRepository, configRepository),
      GetTrackedDayUsecase(trackedDayRepository),
      AddTrackedDayUsecase(trackedDayRepository),
      _FakeUpdateIntake(),
      UpdateUserActivityUsecase(activityRepository, _FakeGetUser()),
      GetConfigUsecase(configRepository),
      AddConfigUsecase(configRepository),
    );
  });

  tearDown(() async {
    DayBoundaryCalc.clock = DateTime.now;
    await bloc.close();
    await GetIt.instance.reset();
  });

  void expectOnlyYesterdaysGoalsMoved(double kcalMoved) {
    final yesterday = trackedDayBox.get('2026-10-04')!;
    expect(yesterday.calorieGoal, 2150 + kcalMoved);
    expect(
      yesterday.carbsGoal,
      closeTo(250 + MacroCalc.getTotalCarbsGoal(kcalMoved), 1e-9),
    );
    expect(
      yesterday.fatGoal,
      closeTo(70 + MacroCalc.getTotalFatsGoal(kcalMoved), 1e-9),
    );
    expect(
      yesterday.proteinGoal,
      closeTo(100 + MacroCalc.getTotalProteinsGoal(kcalMoved), 1e-9),
    );
    expect(yesterday.caloriesTracked, 200);
    expect(yesterday.carbsTracked, 40);
    expect(yesterday.fatTracked, 2);
    expect(yesterday.proteinTracked, 6);

    final today = trackedDayBox.get('2026-10-05')!;
    expect(today.calorieGoal, 2000);
    expect(today.carbsGoal, 250);
    expect(today.fatGoal, 70);
    expect(today.proteinGoal, 100);
    expect(today.caloriesTracked, 300);
  }

  for (final (minutes, kcalMoved) in [(32.0, 24.0), (20.0, -120.0)]) {
    test('a run logged by hand and changed to $minutes min moves only '
        'yesterday\'s goals by $kcalMoved kcal', () async {
      await activityRepository.addUserActivity(_run);

      await bloc.updateUserActivityItem(_run, minutes, _yesterday);

      final row = await activityRepository.getUserActivityById('run');
      expect(row!.duration, minutes);
      expect(row.burnedKcal, closeTo(360 + kcalMoved, 1e-9));
      expectOnlyYesterdaysGoalsMoved(kcalMoved);
    });
  }

  test('a longer ride raises only yesterday\'s goals', () async {
    // 60 minutes credits 300 kcal: 150 more.
    await bloc.updateUserActivityItem(_ride, 60, _yesterday);

    expectOnlyYesterdaysGoalsMoved(150);
  });

  test('a shorter ride lowers only yesterday\'s goals', () async {
    // 15 minutes credits 75 kcal: 75 less.
    await bloc.updateUserActivityItem(_ride, 15, _yesterday);

    expectOnlyYesterdaysGoalsMoved(-75);
  });

  test('new energy for a Custom activity moves the goals by the difference and '
      'keeps its duration', () async {
    final gardening = UserActivityEntity(
      'gardening',
      45,
      150,
      DateTime(2026, 10, 4, 17),
      PhysicalActivityEntity.customNamed('Gardening'),
      userKcal: 150,
    );
    await activityRepository.addUserActivity(gardening);

    await bloc.updateUserActivityItem(gardening, 250, _yesterday);
    // As drawn before the first edit, which a second tap can still hold.
    await bloc.updateUserActivityItem(gardening, 200, _yesterday);

    final row = await activityRepository.getUserActivityById('gardening');
    expect(row!.duration, 45);
    expect(row.burnedKcal, 200);
    expectOnlyYesterdaysGoalsMoved(50);
  });

  // The workout import can correct a row's calories, and its day's goals with
  // them, while a dialog still holds the row as it was drawn (#948).
  group('a ride the import raised to 400 kcal behind an open dialog', () {
    setUp(() async {
      await activityRepository.updateUserActivity(
        'ride',
        30,
        400,
        userKcal: 400,
        sourceReportedKcal: 400,
      );
      await trackedDayBox.put(
        '2026-10-04',
        _row(_yesterday, goal: 2400, kcal: 200)
          ..carbsGoal = 250 + MacroCalc.getTotalCarbsGoal(250)
          ..fatGoal = 70 + MacroCalc.getTotalFatsGoal(250)
          ..proteinGoal = 100 + MacroCalc.getTotalProteinsGoal(250),
      );
    });

    test('takes all of it back when deleted', () async {
      await bloc.deleteUserActivityItem(_FakeContext(), _ride, _yesterday);

      expect(await activityRepository.getAllUserActivityDBO(), isEmpty);
      expectOnlyYesterdaysGoalsMoved(-150);
    });

    test('is halved from 400 when the time is halved', () async {
      await bloc.updateUserActivityItem(_ride, 15, _yesterday);

      final row = (await activityRepository.getAllUserActivityDBO()).single;
      expect(row.burnedKcal, 200);
      expectOnlyYesterdaysGoalsMoved(50);
    });
  });

  test('a ride that is already gone takes nothing back twice', () async {
    await bloc.deleteUserActivityItem(_FakeContext(), _ride, _yesterday);
    await bloc.deleteUserActivityItem(_FakeContext(), _ride, _yesterday);

    expectOnlyYesterdaysGoalsMoved(-150);
  });

  test('deleting the ride leaves yesterday\'s gram goals alone', () async {
    final yesterday = trackedDayBox.get('2026-10-04')!
      ..macroGoalsInGrams = true;
    await yesterday.save();

    await bloc.deleteUserActivityItem(_FakeContext(), _ride, _yesterday);

    expect(yesterday.calorieGoal, 2000);
    expect(yesterday.carbsGoal, 250);
    expect(yesterday.fatGoal, 70);
    expect(yesterday.proteinGoal, 100);
  });

  // #642: yesterday was set in grams; the setting is on percentages again.
  test('editing the ride leaves yesterday\'s gram goals alone', () async {
    final yesterday = trackedDayBox.get('2026-10-04')!
      ..macroGoalsInGrams = true;
    await yesterday.save();

    for (final minutes in [60.0, 15.0]) {
      await bloc.updateUserActivityItem(_ride, minutes, _yesterday);

      expect(yesterday.carbsGoal, 250);
      expect(yesterday.fatGoal, 70);
      expect(yesterday.proteinGoal, 100);
    }
    // The ride now credits 75 kcal instead of its 150 (#948: moved by the
    // row on file).
    expect(yesterday.calorieGoal, 2150 - 150 + 75);
  });
}
