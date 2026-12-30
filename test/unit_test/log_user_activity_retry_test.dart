import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_activity_usercase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/log_user_activity_usecase.dart';
import 'package:opennutritracker/core/utils/calc/macro_calc.dart';

import '../fixture/physical_activity_entity_fixtures.dart';
import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

/// `logActivity` writes the activity and its day's goals. When one of the
/// writes fails, trying again must neither log the activity twice nor raise
/// the goals twice.
void main() {
  final day = DateTime.utc(2026, 10, 14);
  late Directory folder;
  late Box<UserActivityDBO> activities;
  late Box<TrackedDayDBO> days;
  late _FailingAddActivity addActivity;
  late _FailingAddTrackedDay addTrackedDay;
  late LogUserActivityUsecase usecase;

  setUpAll(registerHiveAdaptersOnce);

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('log_activity_retry');
    Hive.init(folder.path);
    activities = await Hive.openBox('activities');
    days = await Hive.openBox('days');
    final db = FakeHiveDBProvider(
      userActivityBox: activities,
      trackedDayBox: days,
      configBox: await Hive.openBox<ConfigDBO>('config'),
    );
    final dayRepository = TrackedDayRepository(TrackedDayDataSource(db));
    addActivity = _FailingAddActivity(
      UserActivityRepository(UserActivityDataSource(db)),
    );
    addTrackedDay = _FailingAddTrackedDay(dayRepository);
    usecase = LogUserActivityUsecase(
      addActivity,
      addTrackedDay,
      _FakeKcalGoal(),
      _FakeMacroGoal(),
      getTrackedDay: GetTrackedDayUsecase(dayRepository),
    );
  });

  tearDown(() async {
    await Hive.close();
    await folder.delete(recursive: true);
  });

  Future<void> addRow() => days.put(
    '2026-10-14',
    TrackedDayDBO(
      day: day,
      calorieGoal: 1800,
      caloriesTracked: 500,
      carbsGoal: 200,
      fatGoal: 60,
      proteinGoal: 90,
    ),
  );

  // A new entry each time, as the quick add makes one per tap.
  var id = 0;
  Future<void> log() => usecase.logActivity(
    UserActivityEntity(
      'activity-${id++}',
      30,
      300,
      day,
      PhysicalActivityFixtures.moderateBicycling,
    ),
    day: day,
  );

  Matcher failsWith(String message) =>
      throwsA(isA<StateError>().having((e) => e.message, 'message', message));

  void expectGoals({required double burned}) {
    final row = days.values.single;
    expect(row.calorieGoal, 1800 + burned);
    expect(row.carbsGoal, 200 + MacroCalc.getTotalCarbsGoal(burned));
    expect(row.fatGoal, 60 + MacroCalc.getTotalFatsGoal(burned));
    expect(row.proteinGoal, 90 + MacroCalc.getTotalProteinsGoal(burned));
  }

  for (final (step, message, fail) in [
    ('activity write', 'activity', () => addActivity.fail = true),
    (
      'calorie goal update',
      'calories',
      () => addTrackedDay.failCalories = true,
    ),
    ('macro goal update', 'macros', () => addTrackedDay.failMacros = true),
  ]) {
    for (final hasRow in [true, false]) {
      test('a failed $step leaves nothing for a retry to double '
          '(${hasRow ? 'tracked' : 'new'} day)', () async {
        if (hasRow) await addRow();
        fail();

        await expectLater(log(), failsWith(message));
        expect(activities.values, isEmpty);
        expectGoals(burned: 0);

        await log();
        expect(activities.values, hasLength(1));
        expectGoals(burned: 300);
        expect(days.values.single.caloriesTracked, hasRow ? 500 : 0);
      });
    }
  }

  test('reports the first failure, and restores the macro goals, when the '
      'calorie goal cannot be restored', () async {
    await addRow();
    addTrackedDay
      ..failMacros = true
      ..failRestore = true;

    await expectLater(log(), failsWith('macros'));
    expect(activities.values, isEmpty);
    expect(days.values.single.carbsGoal, 200);
    expect(days.values.single.fatGoal, 60);
    expect(days.values.single.proteinGoal, 90);

    await log();
    expect(activities.values, hasLength(1));
  });

  // #642: putting the goals back keeps the mode the day had, whatever the
  // setting is now.
  for (final inGrams in [true, false]) {
    test('a failed save leaves a ${inGrams ? 'gram' : 'percentage'} day '
        'as it was', () async {
      await addRow();
      final row = days.values.single..macroGoalsInGrams = inGrams;
      await row.save();
      addTrackedDay.failCalories = true;

      await expectLater(log(), failsWith('calories'));
      expect(days.values.single.macroGoalsInGrams, inGrams);
      expectGoals(burned: 0);
    });
  }
}

class _FailingAddActivity extends AddUserActivityUsecase {
  bool fail = false;

  _FailingAddActivity(super.repository);

  @override
  Future<void> addUserActivity(UserActivityEntity userActivityEntity) async {
    if (fail) {
      fail = false;
      throw StateError('activity');
    }
    await super.addUserActivity(userActivityEntity);
  }
}

/// Fails once where told to, after the row has already been changed: Hive
/// keeps the changed object in memory when the write to disk fails.
class _FailingAddTrackedDay extends AddTrackedDayUsecase {
  bool failCalories = false;
  bool failMacros = false;
  bool failRestore = false;

  _FailingAddTrackedDay(super.repository);

  @override
  Future<void> updateDayCalorieGoal(DateTime day, double calorieGoal) async {
    if (failRestore) throw StateError('restore');
    await super.updateDayCalorieGoal(day, calorieGoal);
  }

  @override
  Future<void> increaseDayCalorieGoal(DateTime day, double amount) async {
    await super.increaseDayCalorieGoal(day, amount);
    if (failCalories) {
      failCalories = false;
      throw StateError('calories');
    }
  }

  @override
  Future<void> addDayActivityMacroGoals(DateTime day, double burnedKcal) async {
    await super.addDayActivityMacroGoals(day, burnedKcal);
    if (failMacros) {
      failMacros = false;
      throw StateError('macros');
    }
  }
}

class _FakeKcalGoal extends Fake implements GetKcalGoalUsecase {
  @override
  Future<double> getKcalGoal({
    dynamic userEntity,
    double? totalKcalActivitiesParam,
    double? kcalUserAdjustment,
    DateTime? day,
    bool applySchedule = true,
  }) async => 1800;
}

class _FakeMacroGoal extends Fake implements GetMacroGoalUsecase {
  @override
  Future<double> getCarbsGoal(double totalCalorieGoal) async => 200;

  @override
  Future<double> getFatsGoal(double totalCalorieGoal) async => 60;

  @override
  Future<double> getProteinsGoal(double totalCalorieGoal) async => 90;
}
