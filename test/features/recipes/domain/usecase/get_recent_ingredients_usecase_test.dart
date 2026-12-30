import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/hidden_recent_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/recipe_data_source.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/recipe_dbo.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_ingredient_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_recent_ingredients_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/hide_recent_meal_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/recipes/domain/entity/shared_recipe_payload.dart';

import '../../../../helpers/fake_hive_db_provider.dart';
import '../../../../helpers/hive_test_setup.dart';

/// #516: a food added to one recipe was not offered in the ingredient
/// picker's Recent tab when building the next one, because that tab only
/// listed foods that had been logged as intakes.
void main() {
  late Box<RecipeDBO> recipeBox;
  late Box<MealDBO> customMealBox;
  late IntakeRepository intakeRepo;
  late RecipeRepository recipeRepo;
  late GetRecentIngredientsUsecase usecase;

  GetRecentIngredientsUsecase usecaseFor(Box<IntakeDBO> intakeBox) {
    final provider = FakeHiveDBProvider(
      intakeBox: intakeBox,
      recipeBox: recipeBox,
      customMealBox: customMealBox,
    );
    final intakes = IntakeRepository(IntakeDataSource(provider));
    final recipes = RecipeRepository(RecipeDataSource(provider));
    return GetRecentIngredientsUsecase(
      GetIntakeUsecase(intakes, recipes, HiddenRecentDataSource(provider)),
      recipes,
      CustomMealDataSource(provider),
    );
  }

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    Hive.init('.');
    registerHiveAdaptersOnce();
    recipeBox = await Hive.openBox<RecipeDBO>('recent_ingredients_recipe');
    customMealBox = await Hive.openBox<MealDBO>('recent_ingredients_custom');
    final intakeBox = await Hive.openBox<IntakeDBO>(
      'recent_ingredients_intake',
    );
    final provider = FakeHiveDBProvider(
      intakeBox: intakeBox,
      recipeBox: recipeBox,
    );
    intakeRepo = IntakeRepository(IntakeDataSource(provider));
    recipeRepo = RecipeRepository(RecipeDataSource(provider));
    usecase = usecaseFor(intakeBox);
  });

  tearDown(() async => Hive.deleteFromDisk());

  MealEntity food(
    String name, {
    String? code,
    MealSourceEntity source = MealSourceEntity.off,
    double kcal = 100,
  }) => MealEntity(
    code: code,
    name: name,
    url: null,
    mealQuantity: null,
    mealUnit: 'g',
    servingQuantity: null,
    servingUnit: 'g',
    servingSize: null,
    nutriments: MealNutrimentsEntity(
      energyKcal100: kcal,
      carbohydrates100: null,
      fat100: null,
      proteins100: null,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
    ),
    source: source,
  );

  RecipeEntity recipe(
    String id,
    List<MealEntity> ingredients, {
    required DateTime updatedAt,
    String? name,
    double kcal = 90,
  }) => RecipeEntity(
    id: id,
    name: name ?? id,
    description: null,
    ingredients: [
      for (final meal in ingredients)
        RecipeIngredientEntity(
          snapshotMeal: meal,
          amount: 30,
          unit: 'g',
          convertedAmountG: 30,
        ),
    ],
    totalWeightG: 300,
    aggregatedNutrimentsPer100: MealNutrimentsEntity(
      energyKcal100: kcal,
      carbohydrates100: null,
      fat100: null,
      proteins100: null,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
    ),
    createdAt: updatedAt,
    updatedAt: updatedAt,
    servingsCount: null,
  );

  Future<void> log(
    String id,
    MealEntity meal,
    DateTime at, {
    IntakeRepository? repo,
  }) => (repo ?? intakeRepo).addIntake(
    IntakeEntity(
      id: id,
      unit: 'g',
      amount: 100,
      type: IntakeTypeEntity.lunch,
      meal: meal,
      dateTime: at,
    ),
  );

  List<String?> names(List<MealEntity> meals) =>
      meals.map((meal) => meal.name).toList();

  final protein = food('Protein powder XYZ', code: '4000000000001');
  final oats = food('Oats', code: '4000000000002');
  final milk = food('Milk', code: '4000000000003');

  test('with no recipes and nothing logged, nothing is offered', () async {
    expect(await usecase.getRecentIngredients(), isEmpty);
  });

  test('with no recipes, the logged foods are offered as before', () async {
    await log('a', oats, DateTime(2026, 10, 1));
    await log('b', milk, DateTime(2026, 10, 2));

    expect(names(await usecase.getRecentIngredients()), ['Milk', 'Oats']);
  });

  test(
    'an ingredient of a saved recipe is offered for the next recipe',
    () async {
      await recipeRepo.saveRecipe(
        recipe('shake', [protein], updatedAt: DateTime(2026, 10, 1)),
      );

      expect(names(await usecase.getRecentIngredients()), [
        'Protein powder XYZ',
      ]);
    },
  );

  test(
    'an ingredient the JSON import stored per oz is offered per g',
    () async {
      final steak = MealEntity(
        code: null,
        name: 'Steak',
        url: null,
        mealQuantity: '4.0',
        mealUnit: 'oz',
        servingQuantity: null,
        servingUnit: 'oz',
        servingSize: '4.0 oz',
        nutriments: food('Steak', kcal: 10000).nutriments,
        source: MealSourceEntity.custom,
      );
      await recipeRepo.saveRecipe(
        recipe('stew', [steak], updatedAt: DateTime(2026, 10, 1)),
      );

      final offered = (await usecase.getRecentIngredients()).single;

      expect(offered.mealUnit, 'g');
      expect(offered.nutriments.energyKcal100, closeTo(352.74, 0.01));
    },
  );

  test('an ingredient used in two recipes is offered once', () async {
    await recipeRepo.saveRecipe(
      recipe('shake', [protein, milk], updatedAt: DateTime(2026, 10, 1)),
    );
    await recipeRepo.saveRecipe(
      recipe('pancakes', [protein, oats], updatedAt: DateTime(2026, 10, 2)),
    );

    final offered = names(await usecase.getRecentIngredients());
    expect(offered.where((name) => name == 'Protein powder XYZ'), hasLength(1));
    expect(offered.toSet(), {'Protein powder XYZ', 'Oats', 'Milk'});
  });

  test('a food both logged and used in a recipe is offered once', () async {
    await log('a', protein, DateTime(2026, 10, 1));
    await recipeRepo.saveRecipe(
      recipe('shake', [protein], updatedAt: DateTime(2026, 10, 2)),
    );

    expect(names(await usecase.getRecentIngredients()), ['Protein powder XYZ']);
  });

  test(
    'the most recently used food comes first, logged or in a recipe',
    () async {
      await log('a', milk, DateTime(2026, 10, 1));
      await recipeRepo.saveRecipe(
        recipe('shake', [protein], updatedAt: DateTime(2026, 10, 2)),
      );
      await log('b', oats, DateTime(2026, 10, 3));

      expect(names(await usecase.getRecentIngredients()), [
        'Oats',
        'Protein powder XYZ',
        'Milk',
      ]);
    },
  );

  test('a recipe saved again moves its ingredients up', () async {
    await recipeRepo.saveRecipe(
      recipe('shake', [protein], updatedAt: DateTime(2026, 10, 1)),
    );
    await log('a', milk, DateTime(2026, 10, 2));
    await recipeRepo.saveRecipe(
      recipe('shake', [protein], updatedAt: DateTime(2026, 10, 3)),
    );

    expect(names(await usecase.getRecentIngredients()), [
      'Protein powder XYZ',
      'Milk',
    ]);
  });

  test(
    'ingredients of the same recipe keep the order the recipe lists them',
    () async {
      await recipeRepo.saveRecipe(
        recipe('porridge', [
          oats,
          milk,
          protein,
        ], updatedAt: DateTime(2026, 10)),
      );

      expect(names(await usecase.getRecentIngredients()), [
        'Oats',
        'Milk',
        'Protein powder XYZ',
      ]);
    },
  );

  test('a deleted recipe no longer offers its ingredients', () async {
    await recipeRepo.saveRecipe(
      recipe('shake', [protein], updatedAt: DateTime(2026, 10, 1)),
    );
    await recipeRepo.saveRecipe(
      recipe('porridge', [oats], updatedAt: DateTime(2026, 10, 2)),
    );
    await recipeRepo.deleteRecipe('shake');

    expect(names(await usecase.getRecentIngredients()), ['Oats']);
  });

  test('a deleted recipe still offers a food that was also logged', () async {
    await log('a', protein, DateTime(2026, 9, 1));
    await recipeRepo.saveRecipe(
      recipe('shake', [protein], updatedAt: DateTime(2026, 10, 1)),
    );
    await recipeRepo.deleteRecipe('shake');

    expect(names(await usecase.getRecentIngredients()), ['Protein powder XYZ']);
  });

  test('Quick Add and custom-meal ingredients without a barcode are offered, '
      'once per name', () async {
    final quickAdd = food('Homemade granola', source: MealSourceEntity.custom);
    await recipeRepo.saveRecipe(
      recipe('bowl', [quickAdd], updatedAt: DateTime(2026, 10, 1)),
    );
    await recipeRepo.saveRecipe(
      recipe('parfait', [quickAdd], updatedAt: DateTime(2026, 10, 2)),
    );

    final offered = await usecase.getRecentIngredients();
    expect(names(offered), ['Homemade granola']);
    expect(offered.single.source, MealSourceEntity.custom);
    expect(offered.single.code, isNull);
  });

  test('an ingredient whose source food no longer exists is offered as the '
      'recipe stored it', () async {
    // The custom-meal library entry it came from is gone (never saved in
    // this test's boxes), and the recipe's copy is all that is left.
    final gone = food(
      'Discontinued bar',
      code: 'custom-gone',
      source: MealSourceEntity.custom,
      kcal: 420,
    );
    await recipeRepo.saveRecipe(
      recipe('snack mix', [gone], updatedAt: DateTime(2026, 10, 1)),
    );

    final offered = (await usecase.getRecentIngredients()).single;
    expect(offered.name, 'Discontinued bar');
    expect(offered.nutriments.energyKcal100, 420);
  });

  test('a custom meal corrected in the library is offered corrected', () async {
    MealEntity granola(double kcal) => food(
      'Granola',
      code: 'custom-1',
      source: MealSourceEntity.custom,
      kcal: kcal,
    );
    await customMealBox.add(MealDBO.fromMealEntity(granola(500)));
    // Logged after the correction, but the recipe that still holds the old
    // copy was saved last.
    await log('a', granola(500), DateTime(2026, 10, 3));
    await recipeRepo.saveRecipe(
      recipe('bowl', [granola(100)], updatedAt: DateTime(2026, 10, 5)),
    );

    final offered = (await usecase.getRecentIngredients()).single;
    expect(offered.nutriments.energyKcal100, 500);
  });

  test('a product is not swapped for a custom meal with its barcode', () async {
    await customMealBox.add(
      MealDBO.fromMealEntity(
        food('My oats', code: oats.code, source: MealSourceEntity.custom),
      ),
    );
    await recipeRepo.saveRecipe(
      recipe('porridge', [oats], updatedAt: DateTime(2026, 10, 1)),
    );

    expect(names(await usecase.getRecentIngredients()), ['Oats']);
  });

  test('the same food in several imported recipes is offered once', () async {
    // The recipe importers give every ingredient an id of its own.
    MealEntity imported(String id, {double kcal = 884}) => food(
      'Olive oil',
      code: id,
      source: MealSourceEntity.custom,
      kcal: kcal,
    );
    await recipeRepo.saveRecipe(
      recipe('salad', [imported('id-1')], updatedAt: DateTime(2026, 10, 1)),
    );
    await recipeRepo.saveRecipe(
      recipe('pasta', [
        imported('id-2'),
        imported('id-3', kcal: 820),
      ], updatedAt: DateTime(2026, 10, 2)),
    );

    final offered = await usecase.getRecentIngredients();
    expect(offered.map((meal) => meal.code), ['id-2', 'id-3']);
    expect(offered.map((meal) => meal.nutriments.energyKcal100), [884, 820]);
  });

  test('a food and its copy from a shared recipe are offered once', () async {
    // A shared recipe carries no vitamins and minerals.
    MealEntity broth(String id, {double? sodium}) => MealEntity(
      code: id,
      name: 'Broth',
      url: null,
      mealQuantity: null,
      mealUnit: 'g',
      servingQuantity: null,
      servingUnit: null,
      servingSize: null,
      nutriments: MealNutrimentsEntity(
        energyKcal100: 20,
        carbohydrates100: 1,
        fat100: 1,
        proteins100: 2,
        sugars100: null,
        saturatedFat100: null,
        fiber100: null,
        sodium100: sodium,
      ),
      source: MealSourceEntity.custom,
    );
    await recipeRepo.saveRecipe(
      recipe('soup', [
        broth('own', sodium: 0.4),
      ], updatedAt: DateTime(2026, 10, 1)),
    );
    await recipeRepo.saveRecipe(
      recipe('soup-copy', [broth('copy')], updatedAt: DateTime(2026, 10, 2)),
    );

    expect(names(await usecase.getRecentIngredients()), ['Broth']);
  });

  group('a database food in a recipe imported from a QR code', () {
    MealEntity bls({
      double kcal = 370,
      double? iron,
      double? serving,
      String name = 'Oats BLS',
    }) => MealEntity(
      code: '456',
      name: name,
      url: null,
      mealQuantity: null,
      mealUnit: 'g',
      servingQuantity: serving,
      servingUnit: 'g',
      servingSize: null,
      nutriments: MealNutrimentsEntity(
        energyKcal100: kcal,
        carbohydrates100: 59,
        fat100: 7,
        proteins100: 13,
        sugars100: 1,
        saturatedFat100: 1,
        fiber100: 10,
        iron100: iron,
      ),
      source: MealSourceEntity.fdc,
      backendSource: 'bls',
    );

    Future<void> import(String id, MealEntity meal, DateTime at) {
      final sent = recipe(id, [meal], updatedAt: at);
      final got = SharedRecipePayload.fromJsonString(
        SharedRecipePayload.fromRecipe(sent).toJsonString(),
      ).toRecipeEntity();
      return recipeRepo.saveRecipe(
        recipe(id, [
          for (final item in got.ingredients) item.snapshotMeal,
        ], updatedAt: at),
      );
    }

    test('does not hide the copy the user logged', () async {
      await log('a', bls(iron: 4.5, serving: 40), DateTime(2026, 10, 1));
      // The sender had edited theirs.
      await import('porridge', bls(kcal: 500), DateTime(2026, 10, 2));

      final offered = await usecase.getRecentIngredients();

      expect([for (final m in offered) m.nutriments.energyKcal100], [500, 370]);
      expect(offered.last.nutriments.iron100, 4.5);
      expect(offered.last.servingQuantity, 40);
      expect([for (final m in offered) m.backendSource], ['bls', 'bls']);
    });

    test(
      'does not hide a logged copy that only differs in its serving',
      () async {
        await log('a', bls(serving: 40), DateTime(2026, 10, 1));
        await import('porridge', bls(), DateTime(2026, 10, 2));

        expect(
          [
            for (final m in await usecase.getRecentIngredients())
              m.servingQuantity,
          ],
          [null, 40],
        );
      },
    );

    test('is offered once when several such recipes hold it', () async {
      await import('one', bls(), DateTime(2026, 10, 1));
      await import('two', bls(), DateTime(2026, 10, 2));

      expect(names(await usecase.getRecentIngredients()), ['Oats BLS']);
    });
  });

  test('a recipe used as an ingredient is offered as it is now', () async {
    final base = recipe(
      'base',
      [oats],
      updatedAt: DateTime(2026, 9, 1),
      name: 'Granola base',
    );
    await recipeRepo.saveRecipe(base);
    await recipeRepo.saveRecipe(
      recipe('bowl', [base.toMealEntity()], updatedAt: DateTime(2026, 10, 1)),
    );
    await recipeRepo.saveRecipe(
      recipe(
        'base',
        [oats],
        updatedAt: DateTime(2026, 9, 2),
        name: 'Toasted granola base',
        kcal: 150,
      ),
    );

    final offered = await usecase.getRecentIngredients();
    final nested = offered.firstWhere(
      (meal) => meal.source == MealSourceEntity.recipe,
    );
    expect(nested.name, 'Toasted granola base');
    expect(nested.nutriments.energyKcal100, 150);
  });

  test(
    'a deleted recipe used as an ingredient keeps its stored copy',
    () async {
      final base = recipe(
        'base',
        [oats],
        updatedAt: DateTime(2026, 9, 1),
        name: 'Granola base',
      );
      await recipeRepo.saveRecipe(
        recipe('bowl', [base.toMealEntity()], updatedAt: DateTime(2026, 10, 1)),
      );

      final offered = await usecase.getRecentIngredients();
      expect(names(offered), ['Granola base']);
    },
  );

  test(
    'a food removed from the add-meal Recently list is still offered',
    () async {
      // #1198: removing hides a row from the add-meal Recently list only.
      final intakeBox = await Hive.openBox<IntakeDBO>('recent_ingredients_hid');
      final provider = FakeHiveDBProvider(
        intakeBox: intakeBox,
        recipeBox: recipeBox,
        customMealBox: customMealBox,
        hiddenRecentBox: await Hive.openBox<DateTime>(
          'recent_ingredients_hide',
        ),
      );
      final intakes = IntakeRepository(IntakeDataSource(provider));
      final recipes = RecipeRepository(RecipeDataSource(provider));
      final hidden = HiddenRecentDataSource(provider);
      final getIntake = GetIntakeUsecase(intakes, recipes, hidden);
      final picker = GetRecentIngredientsUsecase(
        getIntake,
        recipes,
        CustomMealDataSource(provider),
      );
      await log('a', oats, DateTime(2026, 10, 1), repo: intakes);

      await HideRecentMealUsecase(intakes, hidden).hide(oats);

      expect(await getIntake.getRecentIntake(), isEmpty);
      expect(names(await picker.getRecentIngredients()), ['Oats']);
    },
  );

  test("another profile's logged foods are not offered", () async {
    final otherProfile = await Hive.openBox<IntakeDBO>(
      'recent_ingredients_intake_other',
    );
    final otherRepo = IntakeRepository(
      IntakeDataSource(FakeHiveDBProvider(intakeBox: otherProfile)),
    );
    await log('other', milk, DateTime(2026, 10, 5), repo: otherRepo);
    await log('mine', oats, DateTime(2026, 10, 1));

    expect(names(await usecase.getRecentIngredients()), ['Oats']);
    expect(names(await usecaseFor(otherProfile).getRecentIngredients()), [
      'Milk',
    ]);
  });

  test(
    'recipe ingredients come from the recipe library every profile shares',
    () async {
      final otherProfile = await Hive.openBox<IntakeDBO>(
        'recent_ingredients_intake_other',
      );
      await recipeRepo.saveRecipe(
        recipe('shake', [protein], updatedAt: DateTime(2026, 10, 1)),
      );

      expect(names(await usecaseFor(otherProfile).getRecentIngredients()), [
        'Protein powder XYZ',
      ]);
    },
  );
}
