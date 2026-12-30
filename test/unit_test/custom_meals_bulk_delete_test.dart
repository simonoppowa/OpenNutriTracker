import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/favourite_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/hidden_recent_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/recipe_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/favourite_meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/profile_dbo.dart';
import 'package:opennutritracker/core/data/dbo/recipe_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_ingredient_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/merge_custom_meals_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/other_profile_diaries_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/custom_meals_bloc.dart';

import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

/// Deleting several saved custom meals at once (#1138), over real boxes.
void main() {
  final day = DateTime.utc(2026, 12, 20);

  late Box<MealDBO> meals;
  late Box<IntakeDBO> intakes;
  late Box<TrackedDayDBO> days;
  late Box<RecipeDBO> recipes;
  late Box<FavouriteMealDBO> favouriteBox;
  late Box<ProfileDBO> profiles;
  late Box<ConfigDBO> config;
  late _FailingLibrary library;
  late FavouriteMealRepository favourites;
  late AddTrackedDayUsecase addTrackedDay;
  late CustomMealsBloc bloc;

  setUpAll(() {
    Hive.init('.');
    registerHiveAdaptersOnce();
  });

  setUp(() async {
    final tag = DateTime.now().microsecondsSinceEpoch;
    meals = await Hive.openBox('bulk_delete_meals_$tag');
    intakes = await Hive.openBox('bulk_delete_intakes_$tag');
    days = await Hive.openBox('bulk_delete_days_$tag');
    recipes = await Hive.openBox('bulk_delete_recipes_$tag');
    favouriteBox = await Hive.openBox('bulk_delete_favourites_$tag');
    profiles = await Hive.openBox('bulk_delete_profiles_$tag');
    // A new tracked day reads the profile's nutrient goals (#1316).
    config = await Hive.openBox('bulk_delete_config_$tag');
    final db = FakeHiveDBProvider(
      customMealBox: meals,
      intakeBox: intakes,
      trackedDayBox: days,
      recipeBox: recipes,
      favouriteMealBox: favouriteBox,
      profileBox: profiles,
      configBox: config,
    );
    library = _FailingLibrary(db);
    favourites = FavouriteMealRepository(
      FavouriteMealDataSource(db),
      library,
      RecipeDataSource(db),
    );
    final intakeRepository = IntakeRepository(IntakeDataSource(db));
    addTrackedDay = AddTrackedDayUsecase(
      TrackedDayRepository(TrackedDayDataSource(db)),
    );
    final otherProfiles = OtherProfileDiariesUsecase(db);
    bloc = CustomMealsBloc(
      library,
      GetIntakeUsecase(
        intakeRepository,
        RecipeRepository(RecipeDataSource(db)),
        HiddenRecentDataSource(db),
      ),
      DeleteIntakeUsecase(intakeRepository),
      addTrackedDay,
      MergeCustomMealsUseCase(
        library,
        intakeRepository,
        addTrackedDay,
        favourites,
        otherProfiles,
      ),
      favourites,
      otherProfiles,
    );
  });

  tearDown(() async {
    await bloc.close();
    for (final box in [
      meals,
      intakes,
      days,
      recipes,
      favouriteBox,
      profiles,
      config,
    ]) {
      await box.deleteFromDisk();
    }
  });

  Future<CustomMealsState> delete(Set<String> keys) {
    final done = bloc.stream.firstWhere((s) => s is! CustomMealsLoadingState);
    bloc.add(RemoveCustomMealsFromLibraryEvent(keys));
    return done;
  }

  List<String?> left() => meals.values.map((m) => m.name).toList();

  test(
    'removes the selected meals, by code or by name, and no other',
    () async {
      await meals.addAll([
        _meal('uuid-1', 'Linsen'),
        _meal(null, 'Obstsalat'),
        _meal('uuid-3', 'Suppe'),
      ]);

      final state = await delete({'uuid-1', 'Obstsalat'});

      expect(left(), ['Suppe']);
      expect(state, isNot(isA<CustomMealsPartlyDeletedState>()));
      expect((state as CustomMealsLoadedState).meals.single.name, 'Suppe');
    },
  );

  test('keeps the diary entries logged with them, photo and all, and their '
      "day's total", () async {
    final meal = _meal('uuid-1', 'Linsen', photo: 'user_images/linsen.jpg');
    await meals.add(meal);
    await intakes.add(
      IntakeDBO(
        id: 'i1',
        unit: 'g',
        amount: 200,
        type: IntakeTypeDBO.lunch,
        meal: MealDBO.fromMealEntity(MealEntity.fromMealDBO(meal)),
        dateTime: day,
      ),
    );
    await addTrackedDay.addNewTrackedDay(day, 2000, 250, 70, 100);
    await addTrackedDay.addDayCaloriesTracked(day, 200);

    await delete({'uuid-1'});

    expect(meals.isEmpty, isTrue);
    expect(intakes.values.single.id, 'i1');
    expect(intakes.values.single.meal.name, 'Linsen');
    expect(intakes.values.single.meal.localImagePath, 'user_images/linsen.jpg');
    expect(days.values.single.caloriesTracked, 200);
  });

  test('a starred meal stays a favourite, as it last was', () async {
    final old = _meal('uuid-1', 'Linsen', kcal: 100);
    await favouriteBox.put(
      FavouriteMealDBO.keyFor(old.source, old.code, old.name),
      FavouriteMealDBO(meal: old, addedAt: day),
    );
    await meals.add(_meal('uuid-1', 'Linsen', kcal: 140));

    await delete({'uuid-1'});

    final starred = (await favourites.getAllFavourites()).single;
    expect(starred.name, 'Linsen');
    expect(starred.nutriments.energyKcal100, 140);
  });

  test('a recipe keeps the meal as its ingredient', () async {
    final meal = _meal('uuid-1', 'Linsen');
    await meals.add(meal);
    await recipes.put(
      'r1',
      RecipeEntity(
        id: 'r1',
        name: 'Eintopf',
        description: null,
        ingredients: [
          RecipeIngredientEntity(
            snapshotMeal: MealEntity.fromMealDBO(meal),
            amount: 300,
            unit: 'g',
            convertedAmountG: 300,
          ),
        ],
        totalWeightG: 300,
        aggregatedNutrimentsPer100: MealNutrimentsEntity.empty(),
        createdAt: day,
        updatedAt: day,
        servingsCount: null,
      ).toDBO(),
    );

    await delete({'uuid-1'});

    final ingredient = RecipeEntity.fromDBO(
      recipes.values.single,
    ).ingredients.single;
    expect(ingredient.snapshotMeal.name, 'Linsen');
    expect(ingredient.snapshotMeal.nutriments.energyKcal100, 100);
  });

  test('one that fails in the middle does not keep the others, and the '
      'result says so', () async {
    await meals.addAll([
      _meal('uuid-1', 'Linsen'),
      _meal('uuid-2', 'Obstsalat'),
      _meal('uuid-3', 'Suppe'),
    ]);
    library.failing = 'uuid-2';

    final state = await delete({'uuid-1', 'uuid-2', 'uuid-3'});

    expect(left(), ['Obstsalat']);
    state as CustomMealsPartlyDeletedState;
    expect(state.meals.single.name, 'Obstsalat');
    expect((state.deletedCount, state.selectedCount), (2, 3));

    // The same again once it works.
    library.failing = null;
    final retried = await delete({'uuid-2'});
    expect(retried, isNot(isA<CustomMealsPartlyDeletedState>()));
    expect(left(), isEmpty);
  });

  test('coming back to the app during a delete does not show the list half '
      'deleted', () async {
    await meals.addAll([
      _meal('uuid-1', 'Linsen'),
      _meal('uuid-2', 'Obstsalat'),
      _meal('uuid-3', 'Suppe'),
    ]);
    final held = library.held = Completer<void>();
    final shown = <List<String?>>[];
    final states = bloc.stream.listen((state) {
      if (state is CustomMealsLoadedState) {
        shown.add(state.meals.map((m) => m.name).toList());
      }
    });
    addTearDown(states.cancel);

    final done = delete({'uuid-1', 'uuid-2'});
    await pumpEventQueue();
    bloc.add(LoadCustomMealsEvent());
    await pumpEventQueue();
    held.complete();
    await done;
    await pumpEventQueue();

    expect(shown, [
      ['Suppe'],
    ]);

    // Later on it loads as ever, also after a delete that failed.
    library.failing = 'uuid-3';
    await delete({'uuid-3'});
    bloc.add(LoadCustomMealsEvent());
    await pumpEventQueue();
    expect(shown, hasLength(3));
  });

  test(
    'a meal that is already gone, and no meal at all, are no failure',
    () async {
      await meals.add(_meal('uuid-1', 'Linsen'));

      for (final keys in [
        {'gone'},
        <String>{},
      ]) {
        final state = await delete(keys);
        expect(state, isA<CustomMealsLoadedState>());
        expect(state, isNot(isA<CustomMealsPartlyDeletedState>()));
        expect(left(), ['Linsen']);
      }
    },
  );
}

class _FailingLibrary extends CustomMealDataSource {
  _FailingLibrary(super.db);

  String? failing;

  /// Every delete waits for this one.
  Completer<void>? held;

  @override
  Future<void> deleteCustomMeal(String mealKey) async {
    if (mealKey == failing) throw const FormatException('disk full');
    await held?.future;
    await super.deleteCustomMeal(mealKey);
  }
}

MealDBO _meal(String? code, String name, {double kcal = 100, String? photo}) =>
    MealDBO.fromMealEntity(
      MealEntity(
        code: code,
        name: name,
        url: null,
        mealQuantity: '100',
        mealUnit: 'g',
        servingQuantity: null,
        servingUnit: 'g',
        servingSize: null,
        localImagePath: photo,
        nutriments: MealNutrimentsEntity(
          energyKcal100: kcal,
          carbohydrates100: null,
          fat100: null,
          proteins100: null,
          sugars100: null,
          saturatedFat100: null,
          fiber100: null,
        ),
        source: MealSourceEntity.custom,
      ),
    );
