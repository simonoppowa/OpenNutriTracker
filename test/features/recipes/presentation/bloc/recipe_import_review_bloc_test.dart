import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/usecase/compute_recipe_nutrition_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_all_recipes_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/save_recipe_usecase.dart';
import 'package:opennutritracker/core/utils/schema_org_recipe_parser.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipe_import_review_bloc.dart';

import '../../../../helpers/recipe_import_fakes.dart';

const _labels = RecipeImportLabels(
  notCounted: 'Not counted:',
  ingredientsInFile: 'Ingredients:',
  fileNutritionFood: 'Soup (file)',
  unreadable: 'Unreadable',
);

void main() {
  late FakeRecipeRepository repository;
  late FakeResolver resolver;

  setUp(() {
    repository = FakeRecipeRepository();
    resolver = FakeResolver(
      {
        'flour': importFood('Flour', kcal: 350),
        'milk': importFood('Milk', kcal: 60, unit: 'ml'),
        'eggs': importFood('Egg', kcal: 150, serving: 50),
        'butter': importFood('Peanut spread', kcal: 600),
        'water': importFood('Water', kcal: null),
      },
      unsure: {'butter'},
    );
  });

  RecipeImportReviewBloc build(
    List<String> ingredients, {
    SourceNutrition? nutrition,
    int? servings = 2,
    String name = 'Soup',
  }) {
    final compute = ComputeRecipeNutritionUseCase();
    final bloc = RecipeImportReviewBloc(
      resolver,
      compute,
      GetAllRecipesUseCase(repository),
      SaveRecipeUseCase(repository, compute),
      SchemaOrgRecipe(
        name: name,
        description: 'Nice',
        ingredients: ingredients,
        servings: servings,
        yieldText: null,
        nutrition: nutrition,
      ),
    );
    addTearDown(bloc.close);
    return bloc;
  }

  Future<void> search(RecipeImportReviewBloc bloc) async {
    bloc.add(const SearchImportIngredientsEvent());
    await pumpEventQueue();
  }

  Future<void> send(
    RecipeImportReviewBloc bloc,
    RecipeImportReviewEvent event,
  ) async {
    bloc.add(event);
    await pumpEventQueue();
  }

  group('matching', () {
    test('a sure food with a stated weight needs nothing', () async {
      final bloc = build(['200 g flour', '100 ml milk']);
      await search(bloc);

      expect(bloc.state.openRows, 0);
      expect(bloc.state.rows.first.kcal, 700);
      expect(bloc.state.rows.last.unit, 'ml');
      expect(bloc.state.canSave, isTrue);
      expect(repository.recipes, isEmpty);
    });

    test('only the ingredient name is searched for', () async {
      await search(build(['200 g flour, sifted', '2 eggs (large)']));
      expect(resolver.queries, ['flour', 'eggs']);
    });

    test('unsure, countable, unknown and unreadable rows stay open', () async {
      final bloc = build([
        '100 g butter',
        '2 eggs',
        '1 cup flour',
        '1 pinch saffron',
        '',
        'flour',
        '100 g water',
      ]);
      await search(bloc);

      final rows = bloc.state.rows;
      expect(rows[0].checks, {RecipeImportCheck.food});
      expect(rows[1].checks, {RecipeImportCheck.amount});
      expect(rows[1].grams, 100);
      expect(rows[2].needsAmount, isTrue);
      expect(rows[3].hasNoFood, isTrue);
      expect(rows[4].hasNoFood, isTrue);
      expect(rows[5].needsAmount, isTrue);
      expect(rows[6].checks, {RecipeImportCheck.energy});
      expect(bloc.state.openRows, 7);
      expect(bloc.state.canSave, isFalse);

      await send(bloc, const SaveImportedRecipeEvent(_labels));
      expect(repository.recipes, isEmpty);
    });

    test('a food that covers half of the name has to be checked', () async {
      resolver.foods['coconut milk'] = importFood('Milk', kcal: 60);
      resolver.foods['tomatoes'] = importFood('Tomato, raw', kcal: 18);
      final bloc = build(['400 g coconut milk', '400 g tomatoes']);
      await search(bloc);
      expect(bloc.state.rows.first.checks, {RecipeImportCheck.food});
      expect(bloc.state.rows.last.isCounted, isTrue);
    });

    test('an amount in two parts is not half counted', () async {
      final bloc = build(['1 lb 8 oz flour', '200 g flour, 2 eggs']);
      await search(bloc);
      expect(bloc.state.rows.first.needsAmount, isTrue);
      expect(bloc.state.rows.last.checks, {RecipeImportCheck.amount});
      expect(resolver.queries, ['flour', 'flour']);
      expect(bloc.state.canSave, isFalse);
    });

    test('a food without a serving weight is counted in servings', () async {
      resolver.foods['granola'] = importFood(
        'Granola',
        kcal: 300,
      ).asCountedInServings();
      final bloc = build(['200 g granola', '2 granola']);
      await search(bloc);

      final [weighed, counted] = bloc.state.rows;
      expect(weighed.needsAmount, isTrue);
      expect((counted.amount, counted.unit), (2, 'serving'));
      expect(counted.kcal, 600);
      expect(counted.checks, {RecipeImportCheck.amount});
      expect(bloc.state.canSave, isFalse);
    });

    test('a failing search leaves the rows to the user', () async {
      resolver.error = Exception('offline');
      final bloc = build(['200 g flour', '100 g butter', '1', '2', '3 eggs']);
      await search(bloc);
      expect(bloc.state.rows.every((r) => r.hasNoFood), isTrue);
    });

    test('a choice made during the search is kept', () async {
      final bloc = build(['200 g flour']);
      bloc.add(const SearchImportIngredientsEvent());
      bloc.add(ChooseImportFoodEvent(0, importFood('Rye', kcal: 300)));
      await pumpEventQueue();
      expect(bloc.state.rows.single.meal!.name, 'Rye');
      expect(bloc.state.rows.single.grams, 200);
    });
  });

  group('settling a row', () {
    test('confirming takes the row as it is', () async {
      final bloc = build(['2 eggs']);
      await search(bloc);
      await send(bloc, const ConfirmImportRowEvent(0));
      expect(bloc.state.canSave, isTrue);
    });

    test('confirming cannot settle an unknown weight', () async {
      final bloc = build(['1 cup flour']);
      await search(bloc);
      await send(bloc, const ConfirmImportRowEvent(0));
      expect(bloc.state.canSave, isFalse);

      await send(bloc, const SetImportAmountEvent(0, 125, 'g'));
      expect(bloc.state.rows.single.grams, 125);
      expect(bloc.state.canSave, isTrue);
    });

    test('a serving without a weight does not count as zero', () async {
      final bloc = build(['1 cup flour']);
      await search(bloc);
      await send(bloc, const SetImportAmountEvent(0, 1, 'serving'));
      expect(bloc.state.rows.single.needsAmount, isTrue);
      expect(bloc.state.canSave, isFalse);
    });

    test('a typed weight does not carry over to counted servings', () async {
      final bloc = build(['1 cup flour']);
      await search(bloc);
      await send(bloc, const SetImportAmountEvent(0, 200, 'g'));
      final granola = importFood('Granola', kcal: 300).asCountedInServings();
      await send(bloc, ChooseImportFoodEvent(0, granola));
      expect(bloc.state.rows.single.needsAmount, isTrue);
      expect(bloc.state.canSave, isFalse);
    });

    test('a typed weight survives another food in its unit', () async {
      final bloc = build(['1 cup flour']);
      await search(bloc);
      await send(bloc, const SetImportAmountEvent(0, 0.2, 'kg'));
      final milk = importFood('Milk', kcal: 60, unit: 'ml');
      await send(bloc, ChooseImportFoodEvent(0, milk));
      final row = bloc.state.rows.single;
      expect((row.amount, row.unit, row.grams), (200, 'ml', 200));
      expect(row.isCounted, isTrue);
    });

    test('typed servings do not carry over to another food', () async {
      final bloc = build(['2 eggs']);
      await search(bloc);
      await send(bloc, const SetImportAmountEvent(0, 3, 'serving'));
      expect(bloc.state.rows.single.grams, 150);
      final other = importFood('Quail egg', kcal: 150, serving: 10);
      await send(bloc, ChooseImportFoodEvent(0, other));
      expect(bloc.state.rows.single.grams, 20);
      expect(bloc.state.rows.single.checks, {RecipeImportCheck.amount});
    });

    test('leaving everything out leaves nothing to save', () async {
      final bloc = build(['200 g flour']);
      await search(bloc);
      await send(bloc, const ToggleImportRowLeftOutEvent(0));
      expect(bloc.state.openRows, 0);
      expect(bloc.state.canSave, isFalse);
    });
  });

  group('saving', () {
    test('servings out of range stop it instead of getting lost', () async {
      final bloc = build(['200 g flour']);
      await search(bloc);
      for (final (servings, canSave) in [
        (0, false),
        (1001, false),
        (1000, true),
        (null, true),
      ]) {
        await send(bloc, SetImportServingsEvent(servings));
        expect(bloc.state.canSave, canSave, reason: '$servings');
      }
    });

    test('stores the matched foods and names what is left out', () async {
      final bloc = build(['200 g flour', '1 pinch saffron', '']);
      await search(bloc);
      await send(bloc, const ToggleImportRowLeftOutEvent(1));
      await send(bloc, const ToggleImportRowLeftOutEvent(2));
      await send(bloc, const SaveImportedRecipeEvent(_labels));

      expect(bloc.state.saveStatus, RecipeImportSaveStatus.saved);
      final saved = repository.recipes.single;
      expect(saved.ingredients.single.convertedAmountG, 200);
      expect(saved.totalWeightG, 200);
      expect(saved.aggregatedNutrimentsPer100.energyKcal100, 350);
      expect(saved.servingsCount, 2);
      expect(
        saved.description,
        'Nice\n\nNot counted:\n- 1 pinch saffron\n- Unreadable',
      );
    });

    test('a second import asks, and saves a copy only on request', () async {
      final first = build(['200 g flour']);
      await search(first);
      await send(first, const SaveImportedRecipeEvent(_labels));

      final second = build(['200 g flour']);
      await search(second);
      await send(second, const SaveImportedRecipeEvent(_labels));
      expect(second.state.saveStatus, RecipeImportSaveStatus.askDuplicate);
      expect(repository.recipes, hasLength(1));

      await send(second, const SaveImportedRecipeEvent(_labels, asCopy: true));
      expect(second.state.saveStatus, RecipeImportSaveStatus.saved);
      expect(repository.recipes, hasLength(2));
      expect(repository.recipes.map((r) => r.id).toSet(), hasLength(2));
    });

    test('asks again after the first question was declined', () async {
      final first = build(['200 g flour']);
      await search(first);
      await send(first, const SaveImportedRecipeEvent(_labels));

      final bloc = build(['200 g flour']);
      await search(bloc);
      final asked = <RecipeImportSaveStatus>[];
      final sub = bloc.stream.listen((s) => asked.add(s.saveStatus));
      await send(bloc, const SaveImportedRecipeEvent(_labels));
      await send(bloc, const SaveImportedRecipeEvent(_labels));
      await sub.cancel();
      expect(
        asked.where((s) => s == RecipeImportSaveStatus.askDuplicate),
        hasLength(2),
      );
    });

    test('is recognised after a rename, and by name alone', () async {
      final first = build(['200 g flour']);
      await search(first);
      await send(first, const SaveImportedRecipeEvent(_labels));
      repository.recipes[0] = repository.recipes[0].copyWith(name: 'Mine');

      final again = build(['200 g flour']);
      await search(again);
      await send(again, const SaveImportedRecipeEvent(_labels));
      expect(again.state.saveStatus, RecipeImportSaveStatus.askDuplicate);

      final sameName = build(['100 ml milk'], name: 'mine');
      await search(sameName);
      await send(sameName, const SaveImportedRecipeEvent(_labels));
      expect(sameName.state.saveStatus, RecipeImportSaveStatus.askDuplicate);
    });

    test('a failed write is reported and can be tried again', () async {
      final bloc = build(['200 g flour']);
      await search(bloc);
      repository.failWrites = true;
      await send(bloc, const SaveImportedRecipeEvent(_labels));
      expect(bloc.state.saveStatus, RecipeImportSaveStatus.failed);

      repository.failWrites = false;
      await send(bloc, const SaveImportedRecipeEvent(_labels));
      expect(bloc.state.saveStatus, RecipeImportSaveStatus.saved);
    });
  });

  group("the file's own figures", () {
    const nutrition = SourceNutrition(kcal: 300, carbs: 40, fat: 5);

    test('need servings and a serving weight', () async {
      final bloc = build(['x'], nutrition: nutrition, servings: null);
      await send(bloc, const SetImportNutritionSourceEvent(true));
      expect(bloc.state.canSave, isFalse);
      await send(bloc, const SetImportServingsEvent(4));
      expect(bloc.state.canSave, isFalse);
      for (final weight in [null, 0.0, -1.0, 20000.0]) {
        await send(bloc, SetImportServingWeightEvent(weight));
        expect(bloc.state.canSave, isFalse);
      }
      await send(bloc, const SetImportServingWeightEvent(250));
      expect(bloc.state.canSave, isTrue);
    });

    test('are saved per serving, labelled, with the ingredient text', () async {
      final bloc = build(['1 cup flour'], nutrition: nutrition, servings: 4);
      await send(bloc, const SetImportNutritionSourceEvent(true));
      await send(bloc, const SetImportServingWeightEvent(250));
      await send(bloc, const SaveImportedRecipeEvent(_labels));

      final RecipeEntity saved = repository.recipes.single;
      expect(saved.ingredients.single.snapshotMeal.name, 'Soup (file)');
      expect(saved.totalWeightG, 1000);
      expect(saved.description, 'Nice\n\nIngredients:\n- 1 cup flour');
      final MealEntity serving = saved.toMealEntity();
      expect(serving.servingQuantity, 250);
      expect(serving.nutriments.energyKcal100! * 2.5, closeTo(300, 1e-9));
      expect(serving.nutriments.carbohydrates100! * 2.5, closeTo(40, 1e-9));
      // Not stated, so not zero.
      expect(serving.nutriments.proteins100, isNull);
    });
  });
}
