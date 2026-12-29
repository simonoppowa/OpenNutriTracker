import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_gender_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_pal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_weight_goal_dbo.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/usecase/send_intake_to_profiles_usecase.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';

import '../helpers/hive_test_setup.dart';

/// Returns pre-opened, unencrypted boxes so the usecase can run against a
/// "target profile" without the full Hive/encryption bootstrap.
class _TestHiveDBProvider extends HiveDBProvider {
  final Map<String, Box<dynamic>> _scoped;
  final List<(String, String)> openedBoxes = [];
  final List<(String, String)> closedBoxes = [];

  /// The active profile's config, which a copy must not read goals from.
  Box<ConfigDBO>? activeConfig;

  /// Moving this is a profile switch, as far as the usecase can tell.
  @override
  String activeProfileId = 'source';

  /// The box that cannot be opened, as a corrupt file would be.
  String? unreadableBox;

  _TestHiveDBProvider(this._scoped);

  @override
  Box<ConfigDBO> get configBox => activeConfig ?? super.configBox;

  @override
  Future<Box<E>> openScopedBox<E>(String baseName, String boxSuffix) async {
    if (baseName == unreadableBox) throw HiveError('Cannot open $baseName');
    openedBoxes.add((baseName, boxSuffix));
    return _scoped[baseName] as Box<E>;
  }

  // The fake hands back long-lived boxes it doesn't own (the test keeps
  // asserting on them after copyToProfiles returns), unlike production's
  // openScopedBox which opens a dedicated box per suffix that the usecase
  // is responsible for closing. Closing here would invalidate the test's
  // box references, so this records the call instead of actually closing,
  // letting tests assert the usecase asks every scoped box to be closed.
  @override
  Future<void> closeScopedBox<E>(String baseName, String boxSuffix) async {
    closedBoxes.add((baseName, boxSuffix));
  }

  // App config is global; the goal calc reads it via ConfigDataSource. Reuse
  // the test's config box so the merge has a valid shared box to read from.
  @override
  Box<ConfigDBO> get appConfigBox =>
      _scoped[HiveDBProvider.configBoxName] as Box<ConfigDBO>;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Box<IntakeDBO> intakeBox;
  late Box<TrackedDayDBO> trackedDayBox;
  late Box<UserDBO> userBox;
  late Box<ConfigDBO> configBox;
  late Box<UserActivityDBO> activityBox;
  late SendIntakeToProfilesUsecase sut;
  late _TestHiveDBProvider provider;

  setUp(() async {
    Hive.init('.');
    registerHiveAdaptersOnce();
    final tag = DateTime.now().microsecondsSinceEpoch;
    intakeBox = await Hive.openBox<IntakeDBO>('send_intake_$tag');
    trackedDayBox = await Hive.openBox<TrackedDayDBO>('send_tracked_$tag');
    userBox = await Hive.openBox<UserDBO>('send_user_$tag');
    configBox = await Hive.openBox<ConfigDBO>('send_config_$tag');
    activityBox = await Hive.openBox<UserActivityDBO>('send_activity_$tag');

    // The target profile must be set up (have user data) for a copy to land.
    await userBox.put(
      'UserKey',
      UserDBO(
        birthday: DateTime(1990, 6, 15),
        heightCM: 170,
        weightKG: 70,
        gender: UserGenderDBO.female,
        goal: UserWeightGoalDBO.maintainWeight,
        pal: UserPALDBO.sedentary,
      ),
    );
    await configBox.put('ConfigKey', ConfigDBO.empty());

    provider = _TestHiveDBProvider({
      HiveDBProvider.intakeBoxName: intakeBox,
      HiveDBProvider.trackedDayBoxName: trackedDayBox,
      HiveDBProvider.userBoxName: userBox,
      HiveDBProvider.configBoxName: configBox,
      HiveDBProvider.userActivityBoxName: activityBox,
    });
    sut = SendIntakeToProfilesUsecase(provider);
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
  });

  IntakeEntity buildIntake({
    IntakeTypeEntity type = IntakeTypeEntity.breakfast,
  }) => IntakeEntity(
    id: 'source-intake',
    unit: 'g',
    amount: 100,
    type: type,
    dateTime: DateTime(2026, 1, 1, 8),
    meal: MealEntity(
      code: 'meal-1',
      name: 'Test Meal',
      url: null,
      mealQuantity: '100',
      mealUnit: 'g',
      servingQuantity: null,
      servingUnit: 'g',
      servingSize: '100 g',
      nutriments: MealNutrimentsEntity(
        energyKcal100: 200,
        carbohydrates100: 20,
        fat100: 10,
        proteins100: 5,
        sugars100: null,
        saturatedFat100: null,
        fiber100: null,
      ),
      source: MealSourceEntity.custom,
    ),
  );

  test('copies the intake into the target profile with a fresh id', () async {
    final intake = buildIntake();
    final target = ProfileEntity(
      id: 'target',
      name: 'Target',
      createdAt: DateTime(2026, 1, 1),
      boxSuffix: 'target',
    );

    final skipped = await sut.copyToProfiles([intake], [target]);

    expect(skipped, isEmpty);
    expect(intakeBox.length, 1);
    final copied = intakeBox.values.first;
    expect(copied.meal.name, 'Test Meal');
    expect(copied.amount, 100);
    // The copy must not reuse the source id.
    expect(copied.id, isNot('source-intake'));
  });

  // #1562: the target need not have the meal on its own list.
  test('keeps the entry in its extra meal', () async {
    final target = ProfileEntity(
      id: 'target',
      name: 'Target',
      createdAt: DateTime(2026, 1, 1),
      boxSuffix: 'target',
    );

    await sut.copyToProfiles(
      [buildIntake(type: IntakeTypeEntity.extra('Supper'))],
      [target],
    );

    expect(intakeBox.values.single.extraMeal, 'Supper');
    expect(configBox.get('ConfigKey')!.extraMeals, isNull);
  });

  test('seeds the target tracked day with the copied calories', () async {
    final intake = buildIntake();
    final target = ProfileEntity(
      id: 'target',
      name: 'Target',
      createdAt: DateTime(2026, 1, 1),
      boxSuffix: 'target',
    );

    await sut.copyToProfiles([intake], [target]);

    expect(trackedDayBox.isNotEmpty, isTrue);
    // 100 g * 200 kcal/100g = 200 kcal.
    expect(trackedDayBox.values.first.caloriesTracked, 200);
  });

  // #642: the day created for the copy has the target's goals and mode, not
  // those of the profile the meal is copied from.
  for (final targetInGrams in [true, false]) {
    test('a day created in a profile with '
        '${targetInGrams ? 'gram' : 'percentage'} goals goes by them, not by '
        'the active profile\'s', () async {
      final tag = DateTime.now().microsecondsSinceEpoch;
      final activeConfig = await Hive.openBox<ConfigDBO>('send_active_$tag');
      provider.activeConfig = activeConfig;
      ConfigDBO goals({required bool inGrams}) => ConfigDBO.empty()
        ..userMacroGoalsInGrams = inGrams
        ..userCarbGoalGrams = 20
        ..userProteinGoalGrams = 120
        ..userFatGoalGrams = 140;
      await activeConfig.put('ConfigKey', goals(inGrams: !targetInGrams));
      await configBox.put('ConfigKey', goals(inGrams: targetInGrams));

      await sut.copyToProfiles(
        [buildIntake()],
        [
          ProfileEntity(
            id: 'target',
            name: 'Target',
            createdAt: DateTime(2026, 1, 1),
            boxSuffix: 'target',
          ),
        ],
      );

      final row = trackedDayBox.values.single;
      final kcal = row.calorieGoal;
      expect(row.macroGoalsInGrams, targetInGrams);
      expect(row.carbsGoal, targetInGrams ? 20 : kcal * 0.6 / 4);
      expect(row.proteinGoal, targetInGrams ? 120 : kcal * 0.15 / 4);
      expect(row.fatGoal, targetInGrams ? 140 : kcal * 0.25 / 9);
      expect(row.carbsTracked, 20);
    });
  }

  test('skips a target profile that has no user data', () async {
    await userBox.delete('UserKey');

    final skipped = await sut.copyToProfiles(
      [buildIntake()],
      [
        ProfileEntity(
          id: 'target',
          name: 'Target',
          createdAt: DateTime(2026, 1, 1),
          boxSuffix: 'target',
        ),
      ],
    );

    expect(skipped.map((profile) => profile.id), ['target']);
    expect(intakeBox.isEmpty, isTrue);
    expect(trackedDayBox.isEmpty, isTrue);
  });

  // Regression coverage: the scoped box-set opened for a copy used to never
  // be closed, leaking it for the rest of the app's lifetime. The usecase
  // now closes every box it opened via openScopedBox, for both the normal
  // completion path and the early-return "no user data" path.
  test('closes every scoped box it opened once the copy completes', () async {
    final target = ProfileEntity(
      id: 'target',
      name: 'Target',
      createdAt: DateTime(2026, 1, 1),
      boxSuffix: 'target',
    );

    await sut.copyToProfiles([buildIntake()], [target]);

    expect(provider.closedBoxes.toSet(), {
      (HiveDBProvider.intakeBoxName, 'target'),
      (HiveDBProvider.trackedDayBoxName, 'target'),
      (HiveDBProvider.userBoxName, 'target'),
      (HiveDBProvider.configBoxName, 'target'),
      (HiveDBProvider.userActivityBoxName, 'target'),
    });
  });

  test(
    'closes every scoped box even when the target profile is skipped',
    () async {
      await userBox.delete('UserKey');
      final target = ProfileEntity(
        id: 'target',
        name: 'Target',
        createdAt: DateTime(2026, 1, 1),
        boxSuffix: 'target',
      );

      await sut.copyToProfiles([buildIntake()], [target]);

      expect(provider.closedBoxes.toSet(), {
        (HiveDBProvider.intakeBoxName, 'target'),
        (HiveDBProvider.trackedDayBoxName, 'target'),
        (HiveDBProvider.userBoxName, 'target'),
        (HiveDBProvider.configBoxName, 'target'),
        (HiveDBProvider.userActivityBoxName, 'target'),
      });
    },
  );

  // A custom-meal delete or merge opens and closes the same scoped boxes
  // while holding the tracked-day lock. openScopedBox hands back the box
  // that is already open, so a copy that opened the boxes before taking
  // the lock, or closed them after releasing it, could have them closed
  // under it, or close them under the delete.
  test('opens and closes the target boxes only while holding the tracked-day '
      'lock', () async {
    final target = ProfileEntity(
      id: 'target',
      name: 'Target',
      createdAt: DateTime(2026, 1, 1),
      boxSuffix: 'target',
    );
    final holding = Completer<void>();
    final release = Completer<void>();
    final otherWriter = withTrackedDayLock(() async {
      holding.complete();
      await release.future;
    });
    await holding.future;

    final copy = sut.copyToProfiles([buildIntake()], [target]);
    final closedBeforeNextWriter = withTrackedDayLock(
      () async => provider.closedBoxes.length,
    );
    await pumpEventQueue();
    expect(provider.openedBoxes, isEmpty);

    release.complete();
    await otherWriter;
    await copy;
    expect(provider.openedBoxes, hasLength(5));
    expect(await closedBeforeNextWriter, 5);
  });

  // Opening the active profile's boxes hands back the live ones, and closing
  // them afterwards leaves the app without a diary.
  test('leaves the boxes of a target alone that became the active profile '
      'while the copy waited for the lock', () async {
    final target = ProfileEntity(
      id: 'target',
      name: 'Target',
      createdAt: DateTime(2026, 1, 1),
      boxSuffix: 'target',
    );
    final holding = Completer<void>();
    final release = Completer<void>();
    final profileSwitch = withTrackedDayLock(() async {
      holding.complete();
      await release.future;
      provider.activeProfileId = 'target';
    });
    await holding.future;

    final copy = sut.copyToProfiles([buildIntake()], [target]);
    await pumpEventQueue();
    release.complete();
    await profileSwitch;

    expect(await copy, [target], reason: 'the caller has to know');
    expect(provider.openedBoxes, isEmpty);
    expect(provider.closedBoxes, isEmpty);
  });

  test(
    'closes the boxes it opened when a later one cannot be opened',
    () async {
      final target = ProfileEntity(
        id: 'target',
        name: 'Target',
        createdAt: DateTime(2026, 1, 1),
        boxSuffix: 'target',
      );
      provider.unreadableBox = HiveDBProvider.configBoxName;

      await expectLater(
        sut.copyToProfiles([buildIntake()], [target]),
        throwsA(isA<HiveError>()),
      );

      expect(provider.openedBoxes, hasLength(3));
      expect(provider.closedBoxes.toSet(), containsAll(provider.openedBoxes));
      expect(intakeBox.isEmpty, isTrue);
    },
  );
}
