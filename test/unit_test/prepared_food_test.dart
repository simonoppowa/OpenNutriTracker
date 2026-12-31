import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/hidden_recent_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/prepared_food_data_source.dart';
import 'package:opennutritracker/core/data/data_source/recipe_data_source.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/prepared_food_dbo.dart';
import 'package:opennutritracker/core/data/dbo/profile_dbo.dart';
import 'package:opennutritracker/core/data/dbo/recipe_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/prepared_food_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/prepared_food_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/merge_custom_meals_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/other_profile_diaries_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/split_recipe_intake_usecase.dart';
import 'package:opennutritracker/features/quick_snack/domain/usecase/undo_intake_usecase.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/recipes/domain/usecase/eat_prepared_food_usecase.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/custom_meals_bloc.dart';

import '../helpers/fake_hive_db_provider.dart';
import '../helpers/fake_reload_blocs.dart';
import '../helpers/hive_test_setup.dart';

const _nutriments = MealNutrimentsEntity(
  energyKcal100: 100,
  carbohydrates100: 10,
  fat100: 5,
  proteins100: 8,
  sugars100: null,
  saturatedFat100: null,
  fiber100: null,
);

MealEntity _customMeal({String code = 'chili'}) => MealEntity(
  code: code,
  name: 'Chili',
  url: null,
  mealQuantity: '1200',
  mealUnit: 'g',
  servingQuantity: 300,
  servingUnit: 'g',
  servingSize: null,
  nutriments: _nutriments,
  source: MealSourceEntity.custom,
);

RecipeEntity _recipe({String name = 'Stew', double total = 1200}) =>
    RecipeEntity(
      id: 'stew',
      name: name,
      description: null,
      ingredients: const [],
      totalWeightG: total,
      aggregatedNutrimentsPer100: _nutriments,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
      servingsCount: 4,
    );

class _KcalGoal extends Fake implements GetKcalGoalUsecase {
  @override
  Future<double> getKcalGoal({
    dynamic userEntity,
    double? totalKcalActivitiesParam,
    double? kcalUserAdjustment,
    DateTime? day,
    bool applySchedule = true,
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

class _Products extends Fake implements ProductsRepository {}

class _Cache extends Fake implements RemoteSearchCacheDataSource {
  @override
  Future<void> touch(String code) async {}
}

class _Favourites extends Fake implements FavouriteMealRepository {
  @override
  Future<void> keepLatestCustomMealSnapshot(String libraryKey) async {}
}

/// Fails the macro half of a day's update, after the calories went in.
class _FailingTrackedDay extends AddTrackedDayUsecase {
  bool fail = false;

  _FailingTrackedDay(super.repository);

  @override
  Future<void> addDayMacrosTracked(
    DateTime day, {
    double? carbsTracked,
    double? fatTracked,
    double? proteinTracked,
  }) async {
    if (fail) throw StateError('macros failed');
    await super.addDayMacrosTracked(
      day,
      carbsTracked: carbsTracked,
      fatTracked: fatTracked,
      proteinTracked: proteinTracked,
    );
  }
}

void main() {
  late Directory dir;
  late FakeHiveDBProvider db;
  late Box<IntakeDBO> intakeBox;
  late Box<TrackedDayDBO> dayBox;
  late Box<PreparedFoodDBO> preparedBox;
  late IntakeRepository intakes;
  late PreparedFoodRepository prepared;
  late _FailingTrackedDay trackedDay;
  late MealDetailBloc mealDetailBloc;
  late EatPreparedFoodUsecase eat;
  late UndoIntakeUsecase undo;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    dir = await Directory.systemTemp.createTemp('prepared_food_');
    Hive.init(dir.path);
    registerHiveAdaptersOnce();
    final configBox = await Hive.openBox<ConfigDBO>('config');
    db = FakeHiveDBProvider(
      configBox: configBox,
      intakeBox: intakeBox = await Hive.openBox<IntakeDBO>('intake'),
      trackedDayBox: dayBox = await Hive.openBox<TrackedDayDBO>('days'),
      preparedFoodBox: preparedBox = await Hive.openBox<PreparedFoodDBO>(
        'prepared',
      ),
      customMealBox: await Hive.openBox<MealDBO>('custom'),
      recipeBox: await Hive.openBox<RecipeDBO>('recipes'),
      userActivityBox: await Hive.openBox<UserActivityDBO>('activities'),
      profileBox: await Hive.openBox<ProfileDBO>('profiles'),
    );
    intakes = IntakeRepository(IntakeDataSource(db));
    prepared = PreparedFoodRepository(
      PreparedFoodDataSource(db),
      IntakeDataSource(db),
    );
    final days = TrackedDayRepository(TrackedDayDataSource(db));
    trackedDay = _FailingTrackedDay(days);
    mealDetailBloc = MealDetailBloc(
      AddIntakeUsecase(intakes),
      trackedDay,
      _KcalGoal(),
      _MacroGoal(),
      GetTrackedDayUsecase(days),
      _Products(),
      _Cache(),
      deleteIntake: DeleteIntakeUsecase(intakes),
    );
    eat = EatPreparedFoodUsecase(prepared, mealDetailBloc.storeIntake);
    undo = UndoIntakeUsecase(
      GetIntakeUsecase(
        intakes,
        RecipeRepository(RecipeDataSource(db)),
        HiddenRecentDataSource(db),
      ),
      DeleteIntakeUsecase(intakes),
      trackedDay,
    );
  });

  tearDown(() async {
    await locator.reset();
    await mealDetailBloc.close();
    await Hive.deleteFromDisk();
    await dir.delete(recursive: true);
  });

  Future<PreparedFoodEntity> cook({
    MealEntity? meal,
    double portions = 4,
    double portionSize = 300,
  }) async {
    await prepared.addPreparedFood(
      meal ?? _customMeal(),
      portions: portions,
      portionSize: portionSize,
    );
    return (await prepared.getPreparedFood()).last;
  }

  Future<String?> eatPortions(PreparedFoodEntity food, double portions) =>
      eat.eat(
        food,
        portions: portions,
        type: IntakeTypeEntity.lunch,
        startedOn: ProfileStamp.now(),
      );

  Future<double?> left() async =>
      (await prepared.getPreparedFood()).firstOrNull?.portionsLeft;

  double kcalToday() => dayBox.values.firstOrNull?.caloriesTracked ?? 0;

  test('prepared food counts towards no day', () async {
    await cook();

    expect(await left(), 4);
    expect(intakeBox.isEmpty, isTrue);
    expect(dayBox.isEmpty, isTrue);
  });

  test('eating logs an ordinary entry and lowers what is left', () async {
    final food = await cook();

    await eatPortions(food, 1);

    final entry = intakeBox.values.single;
    expect(entry.amount, 300);
    expect(entry.unit, 'g');
    expect(entry.type.name, 'lunch');
    expect(entry.meal.name, 'Chili');
    expect(kcalToday(), 300);
    expect(await left(), 3);
  });

  test('parts of a portion add up, and thirds leave no crumb', () async {
    final food = await cook(portions: 1, portionSize: 250);

    await eatPortions(food, 1 / 3);
    expect(await left(), closeTo(2 / 3, 1e-9));
    await eatPortions(food, 1 / 3);
    // What the dialog shows and logs with two decimals.
    await eatPortions(food, 0.33);

    expect(await left(), isNull);
  });

  test('the last portion takes the food off the list; undo brings it '
      'back and takes its calories off the day', () async {
    final food = await cook(portions: 1);
    final startedOn = ProfileStamp.now();
    final id = await eatPortions(food, 1);
    expect(await left(), isNull);
    expect(kcalToday(), 300);

    expect(await undo.undoIntake(id!, loggedOn: startedOn), isTrue);

    expect(await left(), 1);
    expect(intakeBox.isEmpty, isTrue);
    expect(kcalToday(), 0);

    // A second tap finds nothing and changes nothing.
    expect(await undo.undoIntake(id, loggedOn: startedOn), isFalse);
    expect(await left(), 1);
    expect(kcalToday(), 0);
  });

  test('deleting or changing the entry later changes what is left', () async {
    final food = await cook();
    final id = await eatPortions(food, 2);

    await intakes.updateIntake(id!, {'amount': 150.0});
    expect(await left(), 3.5);
    // More than was cooked: nothing left, not a negative rest.
    await intakes.updateIntake(id, {'amount': 9000.0});
    expect(await left(), isNull);

    await intakes.deleteIntake((await intakes.getIntakeById(id))!);
    expect(await left(), 4);
  });

  test('moving the entry to another meal keeps the portion eaten', () async {
    final food = await cook();
    final id = await eatPortions(food, 1);

    // What a drag on Home does: it changes the meal of the same entry.
    await intakes.moveIntake(id!, IntakeTypeEntity.dinner);
    expect(intakeBox.values.single.type.name, 'dinner');
    expect(await left(), 3);

    await intakes.deleteIntake((await intakes.getIntakeById(id))!);
    expect(await left(), 4);
  });

  // Its ingredients take the entry's place, so the portion stays eaten.
  test('splitting the entry of a recipe keeps the portion eaten', () async {
    final food = await cook(meal: _recipe().toMealEntity());
    final id = await eatPortions(food, 1);
    final entry = (await intakes.getIntakeById(id!))!;
    expect(await left(), 3);

    final split = SplitRecipeIntakeUsecase(
      intakes,
      RecipeRepository(RecipeDataSource(db)),
      trackedDay,
      GetTrackedDayUsecase(TrackedDayRepository(TrackedDayDataSource(db))),
      preparedFood: prepared,
    );
    RecipeSplit into({required bool keepsNutrition}) => RecipeSplit(
      original: entry,
      entries: [
        IntakeEntity(
          id: 'beans',
          unit: 'g',
          amount: 250,
          type: entry.type,
          meal: _customMeal(code: 'beans'),
          dateTime: entry.dateTime,
        ),
      ],
      keepsNutrition: keepsNutrition,
    );

    // One that fails puts the entry back, and counts the portion once.
    trackedDay.fail = true;
    await expectLater(
      split.split(into(keepsNutrition: false)),
      throwsStateError,
    );
    trackedDay.fail = false;
    expect(intakeBox.values.single.id, id);
    expect(await left(), 3);

    expect(await split.split(into(keepsNutrition: true)), isTrue);
    expect(intakeBox.values.single.id, 'beans');
    expect(await left(), 3);
  });

  group('a failure in between', () {
    test('the day update fails: nothing logged, no portion lost', () async {
      final food = await cook();
      trackedDay.fail = true;

      await expectLater(eatPortions(food, 1), throwsStateError);
      expect(intakeBox.isEmpty, isTrue);
      expect(kcalToday(), 0);
      expect(await left(), 4);

      // The retry logs once.
      trackedDay.fail = false;
      await eatPortions(food, 1);
      expect(intakeBox.length, 1);
      expect(kcalToday(), 300);
      expect(await left(), 3);
    });

    test('the app stops after the link and before the entry', () async {
      final food = await cook();
      await prepared.linkIntake(food.id, 'never-stored', portions: 1);

      expect(await left(), 4);
    });

    test('the app stops once the entry is stored', () async {
      final food = await cook();
      final stopped = EatPreparedFoodUsecase(prepared, (intake) async {
        await intakes.addIntake(intake);
        throw StateError('stopped');
      });

      await expectLater(
        stopped.eat(
          food,
          portions: 1,
          type: IntakeTypeEntity.lunch,
          startedOn: ProfileStamp.now(),
        ),
        throwsStateError,
      );

      expect(intakeBox.length, 1);
      expect(await left(), 3);
    });

    test('the food is gone, or the list on screen was old', () async {
      final food = await cook(portions: 1);
      await eatPortions(food, 1);
      await expectLater(eatPortions(food, 1), throwsStateError);
      expect(intakeBox.length, 1);

      await prepared.removePreparedFood(food.id);
      await expectLater(eatPortions(food, 1), throwsStateError);
      expect(intakeBox.length, 1);
      expect(kcalToday(), 300);
    });
  });

  test('amounts that are no amounts are refused', () async {
    for (final bad in [0.0, -1.0, double.nan, double.infinity]) {
      await expectLater(cook(portions: bad), throwsArgumentError);
      await expectLater(cook(portionSize: bad), throwsArgumentError);
    }
    expect(preparedBox.isEmpty, isTrue);
  });

  test('editing or deleting the recipe leaves what was cooked', () async {
    final recipes = RecipeRepository(RecipeDataSource(db));
    await recipes.saveRecipe(_recipe());
    final food = await cook(meal: _recipe().toMealEntity());

    await recipes.saveRecipe(_recipe(name: 'Soup', total: 2400));
    await recipes.deleteRecipe('stew');

    final kept = (await prepared.getPreparedFood()).single;
    expect(kept.meal.name, 'Stew');
    expect(kept.portionSize, 300);
    expect(kept.meal.nutriments.energyKcal100, 100);
    await eatPortions(food, 1);
    expect(intakeBox.values.single.meal.name, 'Stew');
    expect(await left(), 3);
  });

  test('deleting a custom meal with its entries puts no eaten portion '
      'back', () async {
    final customMeals = CustomMealDataSource(db);
    await customMeals.saveCustomMeal(MealDBO.fromMealEntity(_customMeal()));
    final food = await cook();
    await eatPortions(food, 1.5);

    // A delete has the open screens reload.
    ReloadRecorder()
      ..register()
      ..registerHome();
    final favourites = _Favourites();
    final others = OtherProfileDiariesUsecase(db);
    final bloc = CustomMealsBloc(
      customMeals,
      GetIntakeUsecase(
        intakes,
        RecipeRepository(RecipeDataSource(db)),
        HiddenRecentDataSource(db),
      ),
      DeleteIntakeUsecase(intakes),
      trackedDay,
      MergeCustomMealsUseCase(
        customMeals,
        intakes,
        trackedDay,
        favourites,
        others,
      ),
      favourites,
      others,
      preparedFood: prepared,
    );
    addTearDown(bloc.close);
    bloc.add(DeleteCustomMealEvent('chili'));
    await bloc.stream.firstWhere((state) => state is CustomMealsLoadedState);

    expect(intakeBox.isEmpty, isTrue);
    expect(await left(), 2.5);
    // And the rest can still be eaten.
    await eatPortions(food, 2.5);
    expect(await left(), isNull);
  });

  test('removing keeps the entries, and restoring keeps the count', () async {
    final food = await cook();
    await eatPortions(food, 1);

    final removed = await prepared.removePreparedFood(food.id);
    expect(await prepared.getPreparedFood(), isEmpty);
    expect(intakeBox.length, 1);
    expect(await prepared.removePreparedFood(food.id), isNull);

    await removed!();
    expect(await left(), 3);
  });

  test('food used up long ago is dropped, the rest stays', () async {
    final recent = await cook(portions: 1);
    await eatPortions(recent, 1);
    final old = await cook(portions: 1);
    await prepared.linkIntake(old.id, 'old', portions: 1);
    await intakes.addIntake(
      IntakeEntity(
        id: 'old',
        unit: 'g',
        amount: 300,
        type: IntakeTypeEntity.lunch,
        meal: _customMeal(),
        dateTime: DateTime.now().subtract(const Duration(days: 31)),
      ),
    );
    final frozen = await cook();

    await prepared.deleteLongUsedUp();

    expect(preparedBox.keys, unorderedEquals([recent.id, frozen.id]));
  });

  group('several profiles', () {
    test('each profile has its own list, deleted with it', () {
      expect(
        HiveDBProvider.perProfileBoxNames,
        contains(HiveDBProvider.preparedFoodBoxName),
      );
    });

    test('a switch while the dialog is open logs nothing', () async {
      final food = await cook();
      final startedOn = ProfileStamp.now();
      await withProfileSwitchLock(() async {});

      final id = await eat.eat(
        food,
        portions: 1,
        type: IntakeTypeEntity.lunch,
        startedOn: startedOn,
      );

      expect(id, isNull);
      expect(intakeBox.isEmpty, isTrue);
      expect(preparedBox.get(food.id)!.intakeIds, isEmpty);
    });

    test('undo after a switch leaves the other profile alone', () async {
      final food = await cook();
      final startedOn = ProfileStamp.now();
      final id = await eatPortions(food, 1);
      await withProfileSwitchLock(() async {});

      expect(await undo.undoIntake(id!, loggedOn: startedOn), isFalse);
      expect(intakeBox.length, 1);
      expect(kcalToday(), 300);
    });
  });

  test('survives a restart of the app', () async {
    final food = await cook(portions: 2.5);
    await eatPortions(food, 1);
    await prepared.keepPortionsEaten({intakeBox.values.single.id});
    await prepared.linkIntake(food.id, 'next', portions: 1);

    await preparedBox.close();
    final reopened = await Hive.openBox<PreparedFoodDBO>('prepared');

    final stored = reopened.get(food.id)!;
    expect(stored.meal.name, 'Chili');
    expect(stored.portions, 2.5);
    expect(stored.portionSize, 300);
    expect(stored.portionsWithoutEntry, 1);
    expect(stored.intakeIds, ['next']);
  });
}
