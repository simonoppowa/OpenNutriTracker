import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/utils/tracked_day_reconciler.dart';

import '../fixture/physical_activity_entity_fixtures.dart';
import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

/// #1641: a past day imported from another app has no goal. Burned energy
/// must not become one, and the pass that repairs the rows must not hand it
/// or its neighbours one.
void main() {
  late Box<ConfigDBO> configBox;
  late Box<IntakeDBO> intakeBox;
  late Box<TrackedDayDBO> dayBox;
  late Box<UserActivityDBO> activityBox;
  late FakeHiveDBProvider db;
  late TrackedDayDataSource days;
  late UserActivityRepository activities;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    Hive.init('.');
    registerHiveAdaptersOnce();
  });

  setUp(() async {
    final tag = DateTime.now().microsecondsSinceEpoch;
    configBox = await Hive.openBox('without_goal_config_$tag');
    intakeBox = await Hive.openBox('without_goal_intake_$tag');
    dayBox = await Hive.openBox('without_goal_day_$tag');
    activityBox = await Hive.openBox('without_goal_activity_$tag');
    db = FakeHiveDBProvider(
      configBox: configBox,
      intakeBox: intakeBox,
      trackedDayBox: dayBox,
      userActivityBox: activityBox,
    );
    await ConfigDataSource(db).initializeConfig();
    days = TrackedDayDataSource(db);
    activities = UserActivityRepository(UserActivityDataSource(db));
  });

  tearDown(() async {
    for (final box in [configBox, intakeBox, dayBox, activityBox]) {
      await box.deleteFromDisk();
    }
  });

  final day = DateTime.utc(2024, 3, 4);

  TrackedDayDBO rowWithoutGoal() =>
      TrackedDayDBO(day: day, calorieGoal: 0, caloriesTracked: 1000);

  Future<void> rideAt(DateTime at) => activities.addUserActivity(
    UserActivityEntity(
      'ride',
      30,
      150,
      at,
      PhysicalActivityFixtures.moderateBicycling,
    ),
  );

  void expectNoGoal(String key) {
    final row = dayBox.get(key)!;
    expect(row.hasNoGoal, isTrue);
    expect(row.carbsGoal, isNull);
    expect(row.fatGoal, isNull);
    expect(row.proteinGoal, isNull);
  }

  test('burned energy does not become a goal', () async {
    await days.saveTrackedDay(rowWithoutGoal());
    await days.increaseDayCalorieGoal(day, 150);
    await days.increaseDayMacroGoal(
      day,
      carbsAmount: 20,
      fatAmount: 5,
      proteinAmount: 5,
    );
    expectNoGoal('2024-03-04');
    await days.reduceDayCalorieGoal(day, 150);
    await days.reduceDayMacroGoal(
      day,
      carbsAmount: 20,
      fatAmount: 5,
      proteinAmount: 5,
    );
    expectNoGoal('2024-03-04');
  });

  test('a goal set on purpose is kept', () async {
    await days.saveTrackedDay(rowWithoutGoal());
    await days.updateDayCalorieGoal(day, 2000);
    await days.increaseDayCalorieGoal(day, 150);
    expect(dayBox.get('2024-03-04')!.calorieGoal, 2150);
  });

  test('a ride that moves to the day with a new boundary does not give it '
      'a goal', () async {
    await days.saveTrackedDay(rowWithoutGoal());
    await rideAt(DateTime(2024, 3, 5, 2));
    await reconcileTrackedDays(
      db,
      offsetMinutes: 4 * 60,
      previousOffsetMinutes: 0,
    );
    expectNoGoal('2024-03-04');
  });

  test('a day beside it that gets a row gets no goal either', () async {
    await days.saveTrackedDay(rowWithoutGoal());
    await rideAt(DateTime(2024, 3, 6, 12));
    await reconcileTrackedDays(
      db,
      offsetMinutes: 0,
      currentGoals: (
        kcal: 2000,
        carbs: 250,
        fat: 70,
        protein: 100,
        weightGoal: null,
      ),
    );
    expectNoGoal('2024-03-06');
  });
}
