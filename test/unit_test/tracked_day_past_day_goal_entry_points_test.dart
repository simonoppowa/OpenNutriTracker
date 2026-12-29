import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/data_source/user_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/physical_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_gender_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_pal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_weight_goal_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/send_intake_to_profiles_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/quick_add_bottom_sheet.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_meals_json_usecase.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../fixture/physical_activity_entity_fixtures.dart';
import '../helpers/fake_hive_db_provider.dart';
import '../helpers/fake_reload_blocs.dart';
import '../helpers/hive_test_setup.dart';

// tracked_day_past_day_goal_test.dart covers the food page. These are the
// other places that give a day without a row its goal: each has to leave
// today's workout out of it.

const _baseGoal = 2000.0;
const _burnedToday = 300.0;

final _pastDay = DateTime(2026, 1, 1);

/// Adds today's workout unless the caller says which activities count, as
/// the real use case does.
class _GoalWithWorkoutToday extends Fake implements GetKcalGoalUsecase {
  @override
  Future<double> getKcalGoal({
    UserEntity? userEntity,
    double? totalKcalActivitiesParam,
    double? kcalUserAdjustment,
    DateTime? day,
    bool applySchedule = true,
  }) async => _baseGoal + (totalKcalActivitiesParam ?? _burnedToday);
}

class _MacroGoals extends Fake implements GetMacroGoalUsecase {
  @override
  Future<double> getCarbsGoal(double totalCalorieGoal) async => 200;

  @override
  Future<double> getFatsGoal(double totalCalorieGoal) async => 60;

  @override
  Future<double> getProteinsGoal(double totalCalorieGoal) async => 90;
}

/// No day has a row; records the goal each new one starts from.
class _RecordingTrackedDays extends Fake implements AddTrackedDayUsecase {
  final goals = <DateTime, double>{};

  @override
  Future<bool> hasTrackedDay(DateTime day) async => false;

  @override
  Future<bool> addNewTrackedDayIfAbsent(
    DateTime day,
    double totalKcalGoal,
    double totalCarbsGoal,
    double totalFatGoal,
    double totalProteinGoal,
  ) async {
    goals[day] = totalKcalGoal;
    return true;
  }

  @override
  Future<void> addDayCaloriesTracked(DateTime day, double kcal) async {}

  @override
  Future<void> addDayMacrosTracked(
    DateTime day, {
    double? carbsTracked,
    double? fatTracked,
    double? proteinTracked,
  }) async {}
}

class _NoopAddIntake extends Fake implements AddIntakeUsecase {
  @override
  Future<void> addIntake(IntakeEntity intakeEntity) async {}
}

class _NoTrackedDay extends Fake implements GetTrackedDayUsecase {
  @override
  Future<TrackedDayEntity?> getTrackedDay(DateTime day) async => null;
}

class _DefaultConfig extends Fake implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(false, false, false, AppThemeEntity.system);
}

class _UnusedProducts extends Fake implements ProductsRepository {}

class _UnusedSearchCache extends Fake implements RemoteSearchCacheDataSource {}

/// Hands out the target profile's boxes.
class _TargetProfileBoxes extends HiveDBProvider {
  final Map<String, Box<dynamic>> _boxes;

  _TargetProfileBoxes(this._boxes);

  @override
  String get activeProfileId => 'source';

  @override
  Future<Box<E>> openScopedBox<E>(String baseName, String boxSuffix) async =>
      _boxes[baseName] as Box<E>;

  @override
  Future<void> closeScopedBox<E>(String baseName, String boxSuffix) async {}

  @override
  Box<ConfigDBO> get appConfigBox =>
      _boxes[HiveDBProvider.configBoxName] as Box<ConfigDBO>;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(registerHiveAdaptersOnce);

  Future<Box<T>> open<T>(String name) async {
    final box = await Hive.openBox<T>(
      'past_day_entry_$name',
      bytes: Uint8List(0),
    );
    addTearDown(box.close);
    return box;
  }

  test("a meals import leaves today's workout out", () async {
    final trackedDays = _RecordingTrackedDays();
    final sut = ImportMealsJsonUsecase(
      _NoopAddIntake(),
      trackedDays,
      _GoalWithWorkoutToday(),
      _MacroGoals(),
      CustomMealDataSource(
        FakeHiveDBProvider(customMealBox: await open<MealDBO>('custom')),
      ),
      _DefaultConfig(),
    );

    final result = await sut.importFromJsonString(
      '{"name":"Apple","kcal":95,"protein":0.5,"carbs":25,"fat":0.3,'
      '"date":"2026-01-01"}',
    );

    expect(result.imported, 1);
    expect(trackedDays.goals, {_pastDay: _baseGoal});
  });

  test("the food page's preview leaves today's workout out", () async {
    final bloc = MealDetailBloc(
      _NoopAddIntake(),
      _RecordingTrackedDays(),
      _GoalWithWorkoutToday(),
      _MacroGoals(),
      _NoTrackedDay(),
      _UnusedProducts(),
      _UnusedSearchCache(),
    );
    addTearDown(bloc.close);

    bloc.add(LoadDailyTotalsEvent(_pastDay));
    final state = await bloc.stream.first;

    expect(state.dayKcalGoal, _baseGoal);
  });

  test("a copy to another profile leaves that profile's workout of today "
      'out', () async {
    final config = await open<ConfigDBO>('config');
    final intakes = await open<IntakeDBO>('intake');
    final rows = await open<TrackedDayDBO>('day');
    final users = await open<UserDBO>('user');
    final activities = await open<UserActivityDBO>('activity');
    final target = FakeHiveDBProvider(
      configBox: config,
      userBox: users,
      userActivityBox: activities,
    );
    await ConfigDataSource(target).initializeConfig();
    await UserDataSource(target).saveUserData(
      UserDBO(
        birthday: DateTime(1990, 6, 15),
        heightCM: 170,
        weightKG: 70,
        gender: UserGenderDBO.female,
        goal: UserWeightGoalDBO.maintainWeight,
        pal: UserPALDBO.sedentary,
      ),
    );
    await activities.put(
      'ride',
      UserActivityDBO(
        'ride',
        45,
        _burnedToday,
        DateUtils.dateOnly(DateTime.now()),
        PhysicalActivityDBO.fromPhysicalActivityEntity(
          PhysicalActivityFixtures.moderateBicycling,
        ),
      ),
    );

    await SendIntakeToProfilesUsecase(
      _TargetProfileBoxes({
        HiveDBProvider.intakeBoxName: intakes,
        HiveDBProvider.trackedDayBoxName: rows,
        HiveDBProvider.userBoxName: users,
        HiveDBProvider.configBoxName: config,
        HiveDBProvider.userActivityBoxName: activities,
      }),
    ).copyToProfiles(
      [
        IntakeEntity(
          id: 'toast',
          unit: 'g',
          amount: 100,
          type: IntakeTypeEntity.breakfast,
          meal: _toast,
          dateTime: DateTime(2026, 1, 1, 8),
        ),
      ],
      [
        ProfileEntity(
          id: 'target',
          name: 'Target',
          createdAt: DateTime(2026),
          boxSuffix: '_target',
        ),
      ],
    );

    final goal = GetKcalGoalUsecase(
      UserRepository(UserDataSource(target)),
      ConfigRepository(ConfigDataSource(target)),
      UserActivityRepository(UserActivityDataSource(target)),
    );
    final base = await goal.getKcalGoal(totalKcalActivitiesParam: 0);
    expect(await goal.getKcalGoal(), base + _burnedToday);
    expect(rows.get('2026-01-01')!.calorieGoal, base);
  });

  testWidgets("Quick add leaves today's workout out", (tester) async {
    final trackedDays = _RecordingTrackedDays();
    await locator.reset();
    addTearDown(locator.reset);
    locator
      ..registerSingleton<AddIntakeUsecase>(_NoopAddIntake())
      ..registerSingleton<AddTrackedDayUsecase>(trackedDays)
      ..registerSingleton<GetTrackedDayUsecase>(_NoTrackedDay())
      ..registerSingleton<GetKcalGoalUsecase>(_GoalWithWorkoutToday())
      ..registerSingleton<GetMacroGoalUsecase>(_MacroGoals());
    ReloadRecorder()
      ..register()
      ..registerHome();
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          localizationsDelegates: const [S.delegate],
          supportedLocales: S.supportedLocales,
          home: Scaffold(
            body: QuickAddBottomSheet(
              intakeType: IntakeTypeEntity.snack,
              day: _pastDay,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Finder field(String name) => find.descendant(
      of: find.bySemanticsIdentifier('quick-add-$name'),
      matching: find.byType(TextField),
    );
    await tester.enterText(field('title'), 'Toast');
    await tester.enterText(field('energy'), '200');
    await tester.pump();
    final submit = find.bySemanticsIdentifier('quick-add-submit');
    await tester.ensureVisible(submit);

    await tester.tap(submit);
    await tester.pump();

    expect(trackedDays.goals, {_pastDay: _baseGoal});
  });
}

final _toast = MealEntity(
  code: null,
  name: 'Toast',
  url: null,
  mealQuantity: '100',
  mealUnit: 'g',
  servingQuantity: 100,
  servingUnit: 'g',
  servingSize: null,
  nutriments: MealNutrimentsEntity(
    energyKcal100: 200,
    carbohydrates100: 40,
    fat100: 2,
    proteins100: 6,
    sugars100: null,
    saturatedFat100: null,
    fiber100: null,
  ),
  source: MealSourceEntity.custom,
);
