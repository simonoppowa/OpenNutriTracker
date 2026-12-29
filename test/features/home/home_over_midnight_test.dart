import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/hidden_recent_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/recipe_data_source.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/data_source/user_data_source.dart';
import 'package:opennutritracker/core/data/data_source/water_intake_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_dbo.dart';
import 'package:opennutritracker/core/data/dbo/water_intake_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/data/repository/water_intake_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_user_activity_usecase.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/calc/macro_calc.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/home/presentation/widgets/intake_vertical_list.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/quick_snack/domain/usecase/undo_intake_usecase.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../fixture/physical_activity_entity_fixtures.dart';
import '../../fixture/user_entity_fixtures.dart';
import '../../helpers/fake_hive_db_provider.dart';
import '../../helpers/hive_test_setup.dart';

/// Home left open while the day changes still shows the entries of the day
/// before. Changing one has to change the row of its own day: it used to
/// change the row of the new one.
void main() {
  // The real date: a new entry is stamped with the real clock.
  final now = DateTime.now();
  DateTime at(int daysAgo, [int hour = 0, int minute = 0]) =>
      DateTime(now.year, now.month, now.day - daysAgo, hour, minute);
  final today = at(0);
  final yesterday = at(1);

  /// When each entry was logged, the day start (minutes) and the time it is
  /// changed at. All of them count for yesterday.
  final cases = <String, (DateTime, int, DateTime)>{
    'just after midnight': (at(1, 20), 0, at(0, 0, 10)),
    'after the day start, for an entry of the evening before': (
      at(1, 20),
      4 * 60 + 30,
      at(0, 5),
    ),
    'after the day start, for an entry logged between midnight and it': (
      at(0, 2),
      4 * 60 + 30,
      at(0, 5),
    ),
    'before the day start, when the day has not changed yet': (
      at(1, 20),
      4 * 60 + 30,
      at(0, 2),
    ),
    'just after midnight, for an entry with a date and no time': (
      at(1),
      0,
      at(0, 0, 10),
    ),
  };

  var boxTag = 0;
  late FakeHiveDBProvider db;
  late HomeBloc home;
  late MealDetailBloc mealDetail;
  late UndoIntakeUsecase undo;

  setUpAll(registerHiveAdaptersOnce);

  tearDown(() async {
    DayBoundaryCalc.clock = DateTime.now;
    await home.close();
    await locator.reset();
  });

  /// Yesterday has a toast of 200 kcal and an activity of 320 kcal logged at
  /// [loggedAt], today 100 kcal of something else.
  Future<void> open(
    DateTime loggedAt, {
    int dayStart = 0,
    String? externalId,
  }) async {
    final tag = boxTag++;
    Future<Box<T>> box<T>(String name) =>
        Hive.openBox<T>('over_midnight_${name}_$tag', bytes: Uint8List(0));
    db = FakeHiveDBProvider(
      configBox: await box<ConfigDBO>('config'),
      intakeBox: await box<IntakeDBO>('intake'),
      userActivityBox: await box<UserActivityDBO>('activity'),
      userBox: await box<UserDBO>('user'),
      trackedDayBox: await box<TrackedDayDBO>('day'),
      waterIntakeBox: await box<WaterIntakeDBO>('water'),
    );
    final configSource = ConfigDataSource(db);
    await configSource.initializeConfig();
    final configs = ConfigRepository(configSource);
    await configSource.setConfigDayStartOffset(dayStart ~/ 60, dayStart % 60);
    await UserDataSource(db).saveUserData(
      UserDBO.fromUserEntity(
        UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight,
      ),
    );
    final users = UserRepository(UserDataSource(db));
    final intakes = IntakeRepository(IntakeDataSource(db));
    final activities = UserActivityRepository(UserActivityDataSource(db));
    final days = TrackedDayRepository(TrackedDayDataSource(db));
    final water = WaterIntakeRepository(WaterIntakeDataSource(db));

    await intakes.addIntake(_toast(loggedAt));
    await activities.addUserActivity(_ride(loggedAt, externalId));
    for (final (day, kcal, burned) in [
      (yesterday, 200.0, 320.0),
      (today, 100.0, 0.0),
    ]) {
      await db.trackedDayBox.put(
        day.toParsedDay(),
        TrackedDayDBO(
          day: day,
          calorieGoal: 2000 + burned,
          caloriesTracked: kcal,
          carbsGoal: 250 + MacroCalc.getTotalCarbsGoal(burned),
          carbsTracked: kcal / 10,
          fatGoal: 70 + MacroCalc.getTotalFatsGoal(burned),
          fatTracked: kcal / 10,
          proteinGoal: 100 + MacroCalc.getTotalProteinsGoal(burned),
          proteinTracked: kcal / 10,
        ),
      );
    }

    final getConfig = GetConfigUsecase(configs);
    final getUser = GetUserUsecase(users);
    final getIntake = GetIntakeUsecase(
      intakes,
      RecipeRepository(RecipeDataSource(db)),
      HiddenRecentDataSource(db),
    );
    final deleteIntake = DeleteIntakeUsecase(intakes);
    final addDay = AddTrackedDayUsecase(days);
    final kcalGoal = GetKcalGoalUsecase(users, configs, activities);
    final macroGoal = GetMacroGoalUsecase(configs);
    home = HomeBloc(
      getConfig,
      AddConfigUsecase(configs),
      getIntake,
      deleteIntake,
      UpdateIntakeUsecase(intakes),
      GetUserActivityUsecase(activities),
      DeleteUserActivityUsecase(activities, configs),
      addDay,
      kcalGoal,
      macroGoal,
      UpdateUserActivityUsecase(activities, getUser),
      getUser,
      GetWaterIntakeUsecase(water),
      AddWaterIntakeUsecase(water),
      DeleteWaterIntakeUsecase(water),
    );
    mealDetail = MealDetailBloc(
      AddIntakeUsecase(intakes),
      addDay,
      kcalGoal,
      macroGoal,
      GetTrackedDayUsecase(days),
      _NoProducts(),
      _NoCache(),
      deleteIntake: deleteIntake,
    );
    undo = UndoIntakeUsecase(getIntake, deleteIntake, addDay);
    locator
      ..registerSingleton<HomeBloc>(home)
      ..registerSingleton<MealDetailBloc>(mealDetail)
      ..registerSingleton<DiaryBloc>(_NoDiary())
      ..registerSingleton<CalendarDayBloc>(_NoDiaryDay())
      ..registerSingleton<TrendsBloc>(_NoTrends())
      ..registerSingleton<GetProfilesUsecase>(_OneProfile());
  }

  /// The eaten kcal, carbs, fat and protein on [day]'s row, then its goals.
  List<double> rowOf(DateTime day) {
    final row = db.trackedDayBox.get(day.toParsedDay())!;
    return [
      row.caloriesTracked,
      row.carbsTracked!,
      row.fatTracked!,
      row.proteinTracked!,
      row.calorieGoal,
      row.carbsGoal!,
      row.fatGoal!,
      row.proteinGoal!,
    ];
  }

  void expectRow(DateTime day, {required double kcal, required double burned}) {
    final expected = [
      kcal,
      kcal / 10,
      kcal / 10,
      kcal / 10,
      2000 + burned,
      250 + MacroCalc.getTotalCarbsGoal(burned),
      70 + MacroCalc.getTotalFatsGoal(burned),
      100 + MacroCalc.getTotalProteinsGoal(burned),
    ];
    final row = rowOf(day);
    for (var i = 0; i < expected.length; i++) {
      expect(row[i], closeTo(expected[i], 1e-9), reason: 'field $i of $day');
    }
  }

  for (final MapEntry(key: name, value: (loggedAt, dayStart, changedAt))
      in cases.entries) {
    group(name, () {
      setUp(() async {
        await open(loggedAt, dayStart: dayStart);
        DayBoundaryCalc.clock = () => changedAt;
      });

      tearDown(() => expectRow(today, kcal: 100, burned: 0));

      test('deleting a food changes its own day', () async {
        await home.deleteIntakeItem(_toast(loggedAt));

        expectRow(yesterday, kcal: 0, burned: 320);
        expect(db.intakeBox.isEmpty, isTrue);
      });

      test('eating less or more of a food changes its own day', () async {
        await home.updateIntakeItem('toast', {'amount': 50.0});
        expectRow(yesterday, kcal: 100, burned: 320);

        await home.updateIntakeItem('toast', {'amount': 150.0});
        expectRow(yesterday, kcal: 300, burned: 320);
      });

      test("deleting an activity changes its own day's goals", () async {
        await home.deleteUserActivityItem(_ride(loggedAt));

        expectRow(yesterday, kcal: 200, burned: 0);
      });

      test(
        "a shorter or longer activity changes its own day's goals",
        () async {
          await home.updateUserActivityItem(_ride(loggedAt), 15);
          expectRow(yesterday, kcal: 200, burned: 160);

          await home.updateUserActivityItem(_ride(loggedAt), 60);
          expectRow(yesterday, kcal: 200, burned: 640);
        },
      );

      testWidgets('dragging a food to another meal changes no total', (
        tester,
      ) async {
        await tester.pumpWidget(_lunch());
        tester
            .widget<DragTarget<IntakeEntity>>(
              find.byType(DragTarget<IntakeEntity>),
            )
            .onAcceptWithDetails!(
          DragTargetDetails(data: _toast(loggedAt), offset: Offset.zero),
        );
        await tester.pump(const Duration(seconds: 1));

        final moved = IntakeEntity.fromIntakeDBO(db.intakeBox.values.single);
        expect(moved.type, IntakeTypeEntity.lunch);
        expect(moved.dateTime, loggedAt);
        expectRow(yesterday, kcal: 200, burned: 320);
      });

      test('undoing a food changes the day it was logged on', () async {
        await undo.undoIntake('toast', loggedAt, loggedOn: ProfileStamp.now());

        expectRow(yesterday, kcal: 0, burned: 320);
      });
    });
  }

  test('a workout imported from exactly midnight counts for the day before '
      'when the day starts later', () async {
    await open(at(0), dayStart: 4 * 60, externalId: 'health-1');
    DayBoundaryCalc.clock = () => at(0, 5);

    await home.deleteUserActivityItem(_ride(at(0), 'health-1'));

    expectRow(yesterday, kcal: 200, burned: 0);
    expectRow(today, kcal: 100, burned: 0);
  });

  test('a new food goes to the new day', () async {
    await open(at(1, 20));

    await mealDetail.addIntake(
      _NoContext(),
      'g',
      '100',
      IntakeTypeEntity.snack,
      _toast(today).meal,
      DateTime.now(),
    );

    expectRow(yesterday, kcal: 200, burned: 320);
    expectRow(today, kcal: 300, burned: 0);
  });

  test('water of the day before is not taken back, and new water goes to the '
      'new day', () async {
    await open(at(1, 20));
    await db.waterIntakeBox.put(
      'glass',
      WaterIntakeDBO(id: 'glass', dateTime: at(1, 20), amountMl: 250),
    );

    expect(await home.undoLastWaterIntake(), isFalse);
    await home.addWaterIntake(300);
    expect(db.waterIntakeBox.values.map((w) => w.amountMl), [250, 300]);

    expect(await home.undoLastWaterIntake(), isTrue);
    expect(db.waterIntakeBox.values.single.id, 'glass');
  });
}

Widget _lunch() => ChangeNotifierProvider<EnergyUnitProvider>(
  create: (_) => EnergyUnitProvider(),
  child: MaterialApp(
    localizationsDelegates: const [
      S.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: S.supportedLocales,
    home: Scaffold(
      body: SingleChildScrollView(
        child: IntakeVerticalList(
          day: DateTime.now(),
          title: 'Lunch',
          listIcon: Icons.lunch_dining_outlined,
          addMealType: AddMealType.lunchType,
          intakeList: const [],
          usesImperialUnits: false,
          onDeleteIntakeCallback: (_, _) {},
        ),
      ),
    ),
  ),
);

/// 100 g of 200 kcal, with 20 g of each macro.
IntakeEntity _toast(DateTime loggedAt) => IntakeEntity(
  id: 'toast',
  unit: 'g',
  amount: 100,
  type: IntakeTypeEntity.breakfast,
  meal: MealEntity(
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
      carbohydrates100: 20,
      fat100: 20,
      proteins100: 20,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
    ),
    source: MealSourceEntity.custom,
  ),
  dateTime: loggedAt,
);

/// 30 min at 8 MET for the 80 kg user: 320 kcal.
UserActivityEntity _ride(DateTime loggedAt, [String? externalId]) =>
    UserActivityEntity(
      'ride',
      30,
      320,
      loggedAt,
      PhysicalActivityFixtures.moderateBicycling,
      externalId: externalId,
    );

class _NoContext extends Fake implements BuildContext {}

class _NoProducts extends Fake implements ProductsRepository {}

class _NoCache extends Fake implements RemoteSearchCacheDataSource {}

class _OneProfile extends Fake implements GetProfilesUsecase {
  @override
  List<ProfileEntity> getProfiles() => const [];
}

class _NoDiary extends Fake implements DiaryBloc {
  @override
  void add(DiaryEvent event) {}
}

class _NoDiaryDay extends Fake implements CalendarDayBloc {
  @override
  void add(CalendarDayEvent event) {}
}

/// Water also reloads Trends.
class _NoTrends extends Fake implements TrendsBloc {
  @override
  void add(TrendsEvent event) {}
}
