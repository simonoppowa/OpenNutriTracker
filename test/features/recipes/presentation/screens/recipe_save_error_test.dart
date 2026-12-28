import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_ingredient_entity.dart';
import 'package:opennutritracker/core/domain/usecase/compute_recipe_nutrition_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/save_recipe_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipe_builder_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipe_builder_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../../helpers/test_l10n.dart';

/// A failed Save says why once. Typing afterwards says nothing, and a Save
/// that fails again, for whatever reason, says so again.
void main() {
  late _FakeRecipes recipes;
  late RecipeBuilderBloc bloc;

  setUp(() {
    recipes = _FakeRecipes();
    final compute = ComputeRecipeNutritionUseCase();
    locator.registerFactory<RecipeBuilderBloc>(
      () => bloc = RecipeBuilderBloc(
        compute,
        SaveRecipeUseCase(recipes, compute),
      ),
    );
  });

  tearDown(() async => locator.reset());

  final builder = find.byType(RecipeBuilderScreen);
  final snackBar = find.byType(SnackBar);
  Finder field(String label) => find.widgetWithText(TextField, label);
  final name = field(l10nEn.recipeNameLabel);

  String weightText(WidgetTester tester) => tester
      .widget<TextField>(field(l10nEn.recipeTotalWeightLabel))
      .controller!
      .text;

  /// Pushed over a blank page, so that a finished save has somewhere to go.
  Future<void> open(WidgetTester tester, [RecipeEntity? existing]) async {
    // Tall enough to build the whole lazy list.
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          navigatorKey: navigator,
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: const Scaffold(),
        ),
      ),
    );
    navigator.currentState!.push(
      MaterialPageRoute<void>(
        settings: RouteSettings(
          arguments: RecipeBuilderArguments(existing: existing),
        ),
        builder: (_) => const RecipeBuilderScreen(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapSave(WidgetTester tester) async {
    await tester.tap(find.text(l10nEn.recipeSaveLabel));
    await tester.pumpAndSettle();
  }

  /// Longer than one message stays, shorter than two in a row.
  Future<void> waitOutOneMessage(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  }

  void addIngredient() =>
      bloc.add(AddIngredientEvent(meal: _meal('leek'), amount: 150, unit: 'g'));

  final failures =
      <String, ({RecipeEntity? recipe, bool storeFails, String message})>{
        'an empty name': (
          recipe: null,
          storeFails: false,
          message: l10nEn.recipeNameRequiredLabel,
        ),
        'no ingredients': (
          recipe: _recipe(ingredients: const []),
          storeFails: false,
          message: l10nEn.recipeNeedsIngredientsLabel,
        ),
        'no weight': (
          recipe: _recipe(ingredients: [_ingredient(0)]),
          storeFails: false,
          message: l10nEn.recipeInvalidTotalWeightLabel,
        ),
        'a failed write': (
          recipe: _recipe(ingredients: [_ingredient(800)]),
          storeFails: true,
          message: l10nEn.recipeSaveErrorLabel,
        ),
      };

  failures.forEach((reason, failure) {
    group('a save stopped by $reason', () {
      final message = find.text(failure.message);

      Future<void> openFailing(WidgetTester tester) async {
        recipes.fails = failure.storeFails;
        await open(tester, failure.recipe);
      }

      testWidgets('says so once, and typing adds nothing', (tester) async {
        await openFailing(tester);
        await tapSave(tester);
        expect(message, findsOneWidget);
        expect(builder, findsOneWidget);

        final description = field(l10nEn.recipeDescriptionLabel);
        for (final text in ['H', 'He', 'Hea', 'Hear']) {
          await tester.enterText(description, text);
          await tester.pumpAndSettle();
        }
        expect(message, findsOneWidget);

        await waitOutOneMessage(tester);
        expect(snackBar, findsNothing);

        await tester.enterText(description, 'Heart');
        await tester.pumpAndSettle();
        expect(snackBar, findsNothing);
      });

      testWidgets('says so again on the next try', (tester) async {
        await openFailing(tester);
        await tapSave(tester);
        await waitOutOneMessage(tester);
        expect(snackBar, findsNothing);

        await tapSave(tester);
        expect(message, findsOneWidget);

        await waitOutOneMessage(tester);
        expect(snackBar, findsNothing);
      });
    });
  });

  testWidgets('typing the missing name shows no further message', (
    tester,
  ) async {
    await open(tester);
    await tapSave(tester);
    expect(find.text(l10nEn.recipeNameRequiredLabel), findsOneWidget);

    for (final text in ['S', 'So', 'Sou', 'Soup']) {
      await tester.enterText(name, text);
      await tester.pumpAndSettle();
    }
    await waitOutOneMessage(tester);
    expect(snackBar, findsNothing);
  });

  testWidgets('quick taps on Save do not line messages up', (tester) async {
    await open(tester);
    await tapSave(tester);
    await tester.pump(const Duration(seconds: 2));
    await tapSave(tester);
    await tapSave(tester);
    // Past the end of the first message: the last one has its full time.
    await tester.pump(const Duration(seconds: 3));
    expect(find.text(l10nEn.recipeNameRequiredLabel), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(snackBar, findsNothing);
  });

  testWidgets('the next reason replaces the first one', (tester) async {
    await open(tester);
    await tapSave(tester);
    await tester.enterText(name, 'Soup');
    await tapSave(tester);

    expect(find.text(l10nEn.recipeNameRequiredLabel), findsNothing);
    expect(find.text(l10nEn.recipeNeedsIngredientsLabel), findsOneWidget);
  });

  testWidgets('the weight field follows the ingredients after an error', (
    tester,
  ) async {
    await open(tester);
    await tapSave(tester);

    addIngredient();
    await tester.pumpAndSettle();
    expect(weightText(tester), '150');

    addIngredient();
    await tester.pumpAndSettle();
    expect(weightText(tester), '300');

    await waitOutOneMessage(tester);
    expect(snackBar, findsNothing);
  });

  testWidgets('a corrected recipe saves once and closes the builder', (
    tester,
  ) async {
    await open(tester);
    await tapSave(tester);
    await tester.enterText(name, 'Soup');
    addIngredient();
    await tester.pumpAndSettle();
    await waitOutOneMessage(tester);

    await tapSave(tester);
    expect(recipes.saved, ['Soup']);
    expect(builder, findsNothing);
    expect(snackBar, findsNothing);
  });

  testWidgets('a failed write can be tried again', (tester) async {
    recipes.fails = true;
    await open(tester, _recipe(ingredients: [_ingredient(800)]));
    await tapSave(tester);
    expect(find.text(l10nEn.recipeSaveErrorLabel), findsOneWidget);
    expect(recipes.saved, isEmpty);

    recipes.fails = false;
    await tapSave(tester);
    expect(recipes.saved, ['Soup']);
    expect(builder, findsNothing);
  });
}

MealEntity _meal(String name) => MealEntity(
  code: name,
  name: name,
  url: null,
  mealQuantity: null,
  mealUnit: 'g',
  servingQuantity: null,
  servingUnit: null,
  servingSize: null,
  nutriments: MealNutrimentsEntity.empty(),
  source: MealSourceEntity.off,
);

RecipeIngredientEntity _ingredient(double grams) => RecipeIngredientEntity(
  snapshotMeal: _meal('stock'),
  amount: grams,
  unit: 'g',
  convertedAmountG: grams,
);

RecipeEntity _recipe({required List<RecipeIngredientEntity> ingredients}) =>
    RecipeEntity(
      id: 'soup-1',
      name: 'Soup',
      description: null,
      ingredients: ingredients,
      totalWeightG: ingredients.fold(0, (sum, i) => sum + i.convertedAmountG),
      aggregatedNutrimentsPer100: MealNutrimentsEntity.empty(),
      createdAt: DateTime.utc(2026, 9, 1),
      updatedAt: DateTime.utc(2026, 9, 1),
      servingsCount: null,
    );

class _FakeRecipes implements RecipeRepository {
  final saved = <String>[];
  bool fails = false;

  @override
  Future<void> saveRecipe(RecipeEntity recipe) async {
    if (fails) throw StateError('box is closed');
    saved.add(recipe.name);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}
