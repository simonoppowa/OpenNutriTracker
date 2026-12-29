import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_ingredient_entity.dart';
import 'package:opennutritracker/core/domain/usecase/compute_recipe_nutrition_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/save_recipe_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipe_builder_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipe_builder_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../../helpers/test_l10n.dart';

/// Keeps what was saved, and refuses the first [failures] saves.
class _Recipes implements RecipeRepository {
  RecipeEntity? saved;
  int failures = 0;

  @override
  Future<void> saveRecipe(RecipeEntity recipe) async {
    if (failures > 0) {
      failures--;
      throw Exception('disk full');
    }
    saved = recipe;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

RecipeIngredientEntity _stock(double grams) => RecipeIngredientEntity(
  snapshotMeal: MealEntity(
    code: 'stock',
    name: 'stock',
    url: null,
    mealQuantity: null,
    mealUnit: 'g',
    servingQuantity: null,
    servingUnit: null,
    servingSize: null,
    nutriments: MealNutrimentsEntity(
      energyKcal100: 90,
      carbohydrates100: null,
      fat100: null,
      proteins100: null,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
    ),
    source: MealSourceEntity.custom,
  ),
  amount: grams,
  unit: 'g',
  convertedAmountG: grams,
);

RecipeEntity _soup({double totalWeightG = 800, int? servings}) => RecipeEntity(
  id: 'soup-1',
  name: 'Soup',
  description: null,
  ingredients: [_stock(800)],
  totalWeightG: totalWeightG,
  aggregatedNutrimentsPer100: MealNutrimentsEntity.empty(),
  createdAt: DateTime.utc(2026, 9, 1),
  updatedAt: DateTime.utc(2026, 9, 1),
  servingsCount: servings,
);

void main() {
  late _Recipes recipes;
  late RecipeBuilderBloc bloc;

  setUp(() {
    recipes = _Recipes();
    final compute = ComputeRecipeNutritionUseCase();
    GetIt.instance.registerFactory<RecipeBuilderBloc>(
      () => bloc = RecipeBuilderBloc(
        compute,
        SaveRecipeUseCase(recipes, compute),
      ),
    );
  });

  tearDown(() => GetIt.instance.reset());

  Finder field(String label) => find.widgetWithText(TextField, label);
  // The last field on the page, whatever the language.
  Finder weightField() => find.byType(TextField).last;
  String weightText(WidgetTester tester) =>
      tester.widget<TextField>(weightField()).controller!.text;

  Future<void> open(
    WidgetTester tester,
    RecipeBuilderArguments arguments, {
    String language = 'en',
  }) async {
    // The weight is at the end of a lazily built list.
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          navigatorKey: navigator,
          locale: Locale(language),
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: const Scaffold(),
        ),
      ),
    );
    navigator.currentState!.push(
      MaterialPageRoute<void>(
        settings: RouteSettings(arguments: arguments),
        builder: (_) => const RecipeBuilderScreen(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openSoup(
    WidgetTester tester, {
    double totalWeightG = 800,
    int? servings,
  }) => open(
    tester,
    RecipeBuilderArguments(
      existing: _soup(totalWeightG: totalWeightG, servings: servings),
    ),
  );

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(weightField(), text);
    await tester.pumpAndSettle();
  }

  Future<void> backspaceAll(WidgetTester tester) async {
    for (var left = weightText(tester); left.isNotEmpty;) {
      left = left.substring(0, left.length - 1);
      await type(tester, left);
      expect(weightText(tester), left);
    }
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.bySemanticsIdentifier('recipe-builder-save'));
    await tester.pumpAndSettle();
  }

  void expectSaved({required double weight, required double kcalPer100}) {
    expect(recipes.saved?.totalWeightG, weight);
    expect(
      recipes.saved?.aggregatedNutrimentsPer100.energyKcal100,
      closeTo(kcalPer100, 0.001),
    );
  }

  for (final opened in [800.0, 650.0]) {
    for (final servings in [null, 4]) {
      testWidgets('deleted with backspace: the ingredient total is saved '
          '(opened with $opened g, servings: $servings)', (tester) async {
        await openSoup(tester, totalWeightG: opened, servings: servings);
        await backspaceAll(tester);

        // The page says which weight counts now.
        expect(
          tester.widget<TextField>(weightField()).decoration!.hintText,
          '800',
        );
        expect(
          find.text(l10nEn.recipeTotalWeightCalculatedHelper),
          findsOneWidget,
        );
        expect(
          find.bySemanticsIdentifier('recipe-builder-weight-reset'),
          findsNothing,
        );

        await save(tester);
        expectSaved(weight: 800, kcalPer100: 90);
        expect(recipes.saved?.servingsCount, servings);
      });
    }
  }

  testWidgets('selected and deleted at once: the ingredient total is saved', (
    tester,
  ) async {
    await openSoup(tester, totalWeightG: 650);
    await type(tester, '');
    await save(tester);
    expectSaved(weight: 800, kcalPer100: 90);
  });

  testWidgets('a third decimal is not taken and the weight stays', (
    tester,
  ) async {
    await openSoup(tester);
    await type(tester, '650.25');
    await type(tester, '650.255');
    expect(weightText(tester), '650.25');
    await save(tester);
    expectSaved(weight: 650.25, kcalPer100: 90 * 800 / 650.25);
  });

  testWidgets('a new recipe takes the ingredient total too', (tester) async {
    await open(tester, RecipeBuilderArguments.withIngredients([_stock(800)]));
    await tester.enterText(field(l10nEn.recipeNameLabel), 'Soup');
    await backspaceAll(tester);
    await save(tester);
    expectSaved(weight: 800, kcalPer100: 90);
  });

  testWidgets('a weight typed after emptying the field counts', (tester) async {
    await openSoup(tester);
    await backspaceAll(tester);
    for (final text in ['6', '65', '650']) {
      await type(tester, text);
      expect(weightText(tester), text);
    }
    expect(find.text(l10nEn.recipeTotalWeightManualHelper), findsOneWidget);
    await save(tester);
    expectSaved(weight: 650, kcalPer100: 90 * 800 / 650);
  });

  testWidgets('leaving the empty field fills in the ingredient total', (
    tester,
  ) async {
    await openSoup(tester, totalWeightG: 650);
    await backspaceAll(tester);
    await tester.showKeyboard(field(l10nEn.recipeNameLabel));
    await tester.pumpAndSettle();
    expect(weightText(tester), '800');
  });

  testWidgets('leaving the field keeps a typed weight', (tester) async {
    await openSoup(tester);
    await type(tester, '650,5');
    await tester.showKeyboard(field(l10nEn.recipeNameLabel));
    await tester.pumpAndSettle();
    expect(weightText(tester), '650,5');
    await save(tester);
    expectSaved(weight: 650.5, kcalPer100: 90 * 800 / 650.5);
  });

  testWidgets('an ingredient that changes later changes the total', (
    tester,
  ) async {
    await openSoup(tester, totalWeightG: 650);
    await backspaceAll(tester);
    bloc.add(const UpdateIngredientEvent(index: 0, amount: 400, unit: 'g'));
    await tester.pumpAndSettle();
    await save(tester);
    expectSaved(weight: 400, kcalPer100: 90);
  });

  testWidgets('Back does not ask after emptying a calculated weight', (
    tester,
  ) async {
    await openSoup(tester);
    await backspaceAll(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.discardChangesTitle), findsNothing);
    expect(find.byType(RecipeBuilderScreen), findsNothing);
  });

  testWidgets('a failed save leaves the ingredient total for the next try', (
    tester,
  ) async {
    await openSoup(tester, totalWeightG: 650);
    await backspaceAll(tester);
    recipes.failures = 1;
    await save(tester);
    expect(find.text(l10nEn.recipeSaveErrorLabel), findsOneWidget);
    expect(recipes.saved, isNull);
    await save(tester);
    expectSaved(weight: 800, kcalPer100: 90);
  });

  // The field used to keep the number from before in these cases.
  for (final zero in ['0', '0,', '0.00']) {
    testWidgets('a weight of "$zero" is refused, not saved as the last one', (
      tester,
    ) async {
      await openSoup(tester);
      await type(tester, zero);
      expect(weightText(tester), zero);
      await save(tester);
      expect(recipes.saved, isNull);
      expect(find.text(l10nEn.recipeInvalidTotalWeightLabel), findsOneWidget);

      await type(tester, '0.5');
      await save(tester);
      expectSaved(weight: 0.5, kcalPer100: 90 * 800 / 0.5);
    });
  }

  // Not a number for sure. The input filter may clear the field or keep the
  // text from before, so this checks what the field shows then.
  for (final odd in ['-', ',', '.', 'abc', '1.2.3']) {
    testWidgets('"$odd" never saves a weight the field does not show', (
      tester,
    ) async {
      await openSoup(tester, totalWeightG: 650);
      await type(tester, '700');
      await type(tester, odd);
      final shown = weightText(tester);
      await save(tester);
      final weight = shown.isEmpty ? 800.0 : double.parse(shown);
      expectSaved(weight: weight, kcalPer100: 90 * 800 / weight);
    });
  }

  /// Adds [grams] of stock, as the ingredient sheet does.
  Future<void> addStock(WidgetTester tester, double grams) async {
    bloc.add(
      AddIngredientEvent(
        meal: _stock(grams).snapshotMeal,
        amount: grams,
        unit: 'g',
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a weight typed before the first ingredient counts', (
    tester,
  ) async {
    await open(tester, const RecipeBuilderArguments());
    await tester.enterText(field(l10nEn.recipeNameLabel), 'Soup');
    await type(tester, '650');
    await addStock(tester, 500);
    await addStock(tester, 300);
    expect(weightText(tester), '650');
    await save(tester);
    expectSaved(weight: 650, kcalPer100: 90 * 800 / 650);
  });

  testWidgets('a typed weight outlives the removal of every ingredient', (
    tester,
  ) async {
    await openSoup(tester, totalWeightG: 650);
    bloc.add(const RemoveIngredientEvent(0));
    await tester.pumpAndSettle();
    await save(tester);
    expect(recipes.saved, isNull);
    expect(find.text(l10nEn.recipeNeedsIngredientsLabel), findsOneWidget);

    await addStock(tester, 400);
    expect(weightText(tester), '650');
    await save(tester);
    expectSaved(weight: 650, kcalPer100: 90 * 400 / 650);
  });

  testWidgets('a weight typed first and emptied again is the total', (
    tester,
  ) async {
    await open(tester, const RecipeBuilderArguments());
    await tester.enterText(field(l10nEn.recipeNameLabel), 'Soup');
    await type(tester, '650');
    await backspaceAll(tester);
    await addStock(tester, 800);
    await save(tester);
    expectSaved(weight: 800, kcalPer100: 90);
  });

  // Weight stored, language, text in the field.
  for (final (stored, language, shown) in [
    (650.5, 'en', '650.5'),
    (650.5, 'de', '650,5'),
    (650.25, 'ru', '650,25'),
    (1650.5, 'de', '1650,5'),
    (650.0, 'de', '650'),
    // An import can carry more decimals than the field takes.
    (650.123, 'en', '650.12'),
  ]) {
    testWidgets('$stored g opens as "$shown" ($language) and stays as it is', (
      tester,
    ) async {
      await open(
        tester,
        RecipeBuilderArguments(existing: _soup(totalWeightG: stored)),
        language: language,
      );
      expect(weightText(tester), shown);

      // Going through the field without a change is no edit either.
      await tester.showKeyboard(weightField());
      await tester.pumpAndSettle();
      await tester.showKeyboard(find.byType(TextField).first);
      await tester.pumpAndSettle();
      expect(weightText(tester), shown);

      await save(tester);
      expectSaved(weight: stored, kcalPer100: 90 * 800 / stored);
    });
  }

  testWidgets('a shown decimal can be edited in German', (tester) async {
    await open(
      tester,
      RecipeBuilderArguments(existing: _soup(totalWeightG: 650.5)),
      language: 'de',
    );
    await type(tester, '650,');
    await type(tester, '650,7');
    await save(tester);
    expectSaved(weight: 650.7, kcalPer100: 90 * 800 / 650.7);
  });

  testWidgets('an ingredient total with decimals shows them', (tester) async {
    await open(
      tester,
      RecipeBuilderArguments.withIngredients([_stock(28.3495), _stock(0.1)]),
    );
    expect(weightText(tester), '28.45');
    await tester.enterText(field(l10nEn.recipeNameLabel), 'Soup');
    await save(tester);
    expectSaved(weight: 28.3495 + 0.1, kcalPer100: 90);
  });

  testWidgets('emptied servings are saved as none', (tester) async {
    await openSoup(tester, servings: 12);
    for (final text in ['1', '']) {
      await tester.enterText(field(l10nEn.recipeServingsCountLabel), text);
      await tester.pumpAndSettle();
    }
    await save(tester);
    expect(recipes.saved, isNotNull);
    expect(recipes.saved?.servingsCount, isNull);
  });
}
