import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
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
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/add_activity/domain/usecase/log_described_activities_usecase.dart';

import '../fixture/physical_activity_entity_fixtures.dart';
import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

/// Asked for before the entry is stored, when the day has no row yet.
class _KcalGoal extends Fake implements GetKcalGoalUsecase {
  var failing = false;

  @override
  Future<double> getKcalGoal({
    dynamic userEntity,
    double? totalKcalActivitiesParam,
    double? kcalUserAdjustment,
    DateTime? day,
    bool applySchedule = true,
  }) async => failing ? throw StateError('no goal') : 2000;
}

class _MacroGoal extends Fake implements GetMacroGoalUsecase {
  @override
  Future<double> getCarbsGoal(double totalCalorieGoal) async => 250;

  @override
  Future<double> getFatsGoal(double totalCalorieGoal) async => 70;

  @override
  Future<double> getProteinsGoal(double totalCalorieGoal) async => 100;
}

class _Activities extends UserActivityDataSource {
  final failing = <String>{};

  _Activities(super.db);

  @override
  Future<void> addUserActivity(UserActivityDBO dbo) async {
    if (failing.contains(dbo.id)) throw StateError('box closed');
    await super.addUserActivity(dbo);
  }
}

void main() {
  final day = DateTime(2026, 12, 20);

  late Box<ConfigDBO> configBox;
  late Box<TrackedDayDBO> dayBox;
  late Box<UserActivityDBO> activityBox;
  late _KcalGoal kcalGoal;
  late _Activities activities;
  late TrackedDayDataSource days;
  late LogDescribedActivitiesUsecase usecase;

  setUpAll(() {
    Hive.init('.');
    registerHiveAdaptersOnce();
  });

  setUp(() async {
    final tag = DateTime.now().microsecondsSinceEpoch;
    configBox = await Hive.openBox('log_described_config_$tag');
    dayBox = await Hive.openBox('log_described_day_$tag');
    activityBox = await Hive.openBox('log_described_act_$tag');
    final db = FakeHiveDBProvider(
      configBox: configBox,
      trackedDayBox: dayBox,
      userActivityBox: activityBox,
    );
    await ConfigDataSource(db).initializeConfig();
    kcalGoal = _KcalGoal();
    activities = _Activities(db);
    days = TrackedDayDataSource(db);
    final repository = UserActivityRepository(activities);
    usecase = LogDescribedActivitiesUsecase(
      LogUserActivityUsecase(
        AddUserActivityUsecase(repository),
        AddTrackedDayUsecase(TrackedDayRepository(days)),
        kcalGoal,
        _MacroGoal(),
        getTrackedDay: GetTrackedDayUsecase(TrackedDayRepository(days)),
      ),
      repository,
    );
  });

  tearDown(() async {
    await configBox.deleteFromDisk();
    await dayBox.deleteFromDisk();
    await activityBox.deleteFromDisk();
  });

  UserActivityEntity entry(String id, double kcal) => UserActivityEntity(
    id,
    30,
    kcal,
    day,
    PhysicalActivityFixtures.moderateBicycling,
  );
  List<String> stored() => [for (final dbo in activityBox.values) dbo.id];
  Future<double?> goal() async => (await days.getTrackedDay(day))?.calorieGoal;

  test('a retry after a partial save raises the goal once per entry', () async {
    final entries = [entry('a', 100), entry('b', 200), entry('c', 300)];
    activities.failing.add('b');
    expect(await usecase.logActivities(entries, day: day), {
      'a': ActivityLogOutcome.saved,
      'b': ActivityLogOutcome.failed,
      'c': ActivityLogOutcome.saved,
    });
    expect(stored(), ['a', 'c']);
    expect(await goal(), 2400);

    // Even a caller that sends all of them again doubles nothing.
    activities.failing.clear();
    await usecase.logActivities(entries, day: day);
    expect(stored(), ['a', 'c', 'b']);
    expect(await goal(), 2600);
  });

  test('an entry whose goal credit failed is not stored, so a retry logs it '
      'once', () async {
    kcalGoal.failing = true;
    expect(await usecase.logActivities([entry('a', 100)], day: day), {
      'a': ActivityLogOutcome.failed,
    });
    expect(stored(), isEmpty);

    kcalGoal.failing = false;
    expect(await usecase.logActivities([entry('a', 100)], day: day), {
      'a': ActivityLogOutcome.saved,
    });
    expect(stored(), ['a']);
    expect(await goal(), 2100);
  });

  test('a profile switch that overtakes the save stops all of it', () async {
    final switching = withProfileSwitchLock(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    final outcomes = await usecase.logActivities([entry('a', 100)], day: day);
    await switching;
    expect(outcomes, {'a': ActivityLogOutcome.failed});
    expect(stored(), isEmpty);
  });

  test('nothing to log', () async {
    expect(await usecase.logActivities(const [], day: day), isEmpty);
  });
}
