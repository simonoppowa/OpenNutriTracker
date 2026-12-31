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
import 'package:opennutritracker/features/recipes/domain/entity/shared_recipe_payload.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipe_builder_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipe_builder_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

class _FakeRecipeRepository implements RecipeRepository {
  @override
  Future<void> saveRecipe(RecipeEntity recipe) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

MealEntity _bread({double? servingQuantity, String? mealUnit}) => MealEntity(
  code: 'bread',
  name: 'Bread',
  url: null,
  mealQuantity: null,
  mealUnit: mealUnit,
  servingQuantity: servingQuantity,
  servingUnit: null,
  servingSize: null,
  nutriments: MealNutrimentsEntity(
    energyKcal100: 250,
    carbohydrates100: null,
    fat100: null,
    proteins100: null,
    sugars100: null,
    saturatedFat100: null,
    fiber100: null,
  ),
  source: MealSourceEntity.custom,
);

RecipeEntity _recipe(RecipeIngredientEntity ingredient) => RecipeEntity(
  id: 'recipe-1',
  name: 'Toast',
  description: null,
  ingredients: [ingredient],
  totalWeightG: ingredient.convertedAmountG,
  aggregatedNutrimentsPer100: MealNutrimentsEntity.empty(),
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
  servingsCount: null,
);

/// What the receiver gets from the sender's QR code.
RecipeEntity _shared(RecipeEntity recipe) => SharedRecipePayload.fromJsonString(
  SharedRecipePayload.fromRecipe(recipe).toJsonString(),
).toRecipeEntity();

/// What the receiver gets for one ingredient as it stands in a payload.
RecipeIngredientEntity _fromWire(num amount, String unit, num weightG) =>
    SharedRecipeIngredient.fromArray(<dynamic>[
      'Bread', null, amount, unit, weightG, //
      250, null, null, null, null, null, null, null,
    ]).toIngredient();

/// An ingredient as imports stored it before the fix: a unit, no serving.
RecipeIngredientEntity _stored(double amount, String unit, double weightG) =>
    RecipeIngredientEntity(
      snapshotMeal: _bread(),
      amount: amount,
      unit: unit,
      convertedAmountG: weightG,
    );

void main() {
  late RecipeBuilderBloc bloc;

  /// Opens [recipe] in the builder and taps its only ingredient.
  Future<void> openAmount(WidgetTester tester, RecipeEntity recipe) async {
    final compute = ComputeRecipeNutritionUseCase();
    bloc = RecipeBuilderBloc(
      compute,
      SaveRecipeUseCase(_FakeRecipeRepository(), compute),
    );
    GetIt.instance.registerSingleton<RecipeBuilderBloc>(bloc);
    addTearDown(GetIt.instance.reset);
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          localizationsDelegates: const [S.delegate],
          supportedLocales: S.supportedLocales,
          onGenerateRoute: (_) => MaterialPageRoute<void>(
            settings: RouteSettings(
              arguments: RecipeBuilderArguments(existing: recipe),
            ),
            builder: (_) => const RecipeBuilderScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bread'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  Finder sheet() => find.byType(BottomSheet);

  Future<void> confirm(WidgetTester tester, {String? amount}) async {
    if (amount != null) {
      await tester.enterText(
        find.descendant(of: sheet(), matching: find.byType(TextFormField)),
        amount,
      );
    }
    await tester.tap(find.descendant(of: sheet(), matching: find.text('Add')));
    await tester.pumpAndSettle();
    expect(sheet(), findsNothing);
  }

  Iterable<String?> offeredUnits(WidgetTester tester) => tester
      .widget<DropdownButton<String>>(find.byType(DropdownButton<String>))
      .items!
      .map((i) => i.value);

  double weight() => bloc.state.ingredients.single.convertedAmountG;

  group('an ingredient shared in servings', () {
    final sent = _recipe(
      RecipeIngredientEntity(
        snapshotMeal: _bread(servingQuantity: 30, mealUnit: 'g'),
        amount: 2,
        unit: 'serving',
        convertedAmountG: 60,
      ),
    );

    testWidgets('keeps its weight when its amount is confirmed', (
      tester,
    ) async {
      await openAmount(tester, _shared(sent));
      expect(offeredUnits(tester).where((u) => u == 'serving'), hasLength(1));
      await confirm(tester);
      expect(weight(), 60);
    });

    testWidgets('is weighed by its serving when its amount is edited', (
      tester,
    ) async {
      await openAmount(tester, _shared(sent));
      await confirm(tester, amount: '3');
      expect(weight(), 90);
      expect(bloc.state.totalWeightG, 90);
    });

    test('keeps the weight of a serving for a part of one', () {
      // The amount field takes two decimals.
      final received = _shared(
        _recipe(
          RecipeIngredientEntity(
            snapshotMeal: _bread(servingQuantity: 40),
            amount: 0.25,
            unit: 'serving',
            convertedAmountG: 10,
          ),
        ),
      ).ingredients.single;
      expect(received.amount, 0.25);
      expect(received.snapshotMeal.servingQuantity, 40);
      // Not "40.0 null" where the unit is shown.
      expect(received.snapshotMeal.servingUnit, 'g/ml');
    });

    test('of 100 g is not taken for a food without a weight', () {
      final food = _fromWire(1, 'serving', 100).snapshotMeal;
      expect(food.servingQuantity, 100);
      expect(food.isCountedInServings, isFalse);
    });

    test('without a weight keeps its mark (#1751)', () {
      final received = _shared(
        _recipe(
          RecipeIngredientEntity(
            snapshotMeal: _bread().asCountedInServings(),
            amount: 2,
            unit: 'serving',
            convertedAmountG: 200,
          ),
        ),
      ).ingredients.single;
      expect(received.snapshotMeal.isCountedInServings, isTrue);
      expect(received.convertedAmountG, 200);
    });

    test('has no serving size when the numbers do not give one', () {
      for (final (amount, weightG) in <(num, num)>[
        (0, 0),
        (0, 60),
        (2, 0),
        (-2, -60),
        (2, double.infinity),
        (double.infinity, 60),
        (double.infinity, double.infinity),
        (double.nan, 60),
        (1e-10, 1e308),
      ]) {
        final received = _fromWire(amount, 'serving', weightG);
        expect(
          received.snapshotMeal.hasServingValues,
          isFalse,
          reason: '$amount servings, $weightG g',
        );
        expect(received.unit, 'serving');
      }
    });

    test('is still 13 fields of version 1 for older apps', () {
      final wire = SharedRecipePayload.fromRecipe(sent).toJsonArray();
      expect(wire.first, 1);
      expect((wire[6] as List).single, [
        'Bread', null, 2, 'serving', 60, //
        250, null, null, null, null, null, null, null,
      ]);
    });
  });

  // Every unit the amount sheet offers besides servings.
  for (final (unit, weightG) in [
    ('g', 0.25),
    ('kg', 250.0),
    ('oz', 7.1),
    ('ml', 0.25),
    ('l', 250.0),
    ('fl.oz', 7.4),
  ]) {
    testWidgets('an ingredient shared in $unit keeps amount and weight', (
      tester,
    ) async {
      final received = _shared(_recipe(_stored(0.25, unit, weightG)));
      expect(received.ingredients.single.amount, 0.25);
      expect(received.ingredients.single.unit, unit);
      expect(received.ingredients.single.snapshotMeal.hasServingValues, false);
      final before = received.ingredients.single.convertedAmountG;
      expect(before, closeTo(weightG, 0.06));
      await openAmount(tester, received);
      await confirm(tester);
      expect(weight(), before);
    });
  }

  group('an ingredient imported before the fix', () {
    testWidgets('keeps its weight when its amount is confirmed', (
      tester,
    ) async {
      await openAmount(tester, _recipe(_stored(2, 'serving', 60)));
      expect(offeredUnits(tester).where((u) => u == 'serving'), hasLength(1));
      await confirm(tester);
      expect(weight(), 60);
    });

    testWidgets('is weighed by its serving when its amount is edited', (
      tester,
    ) async {
      await openAmount(tester, _recipe(_stored(2, 'serving', 60)));
      await confirm(tester, amount: '3');
      expect(weight(), 90);
    });

    testWidgets('can be changed to grams', (tester) async {
      await openAmount(tester, _recipe(_stored(2, 'serving', 60)));
      await tester.tap(find.byType(DropdownButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('g').last);
      await tester.pumpAndSettle();
      await confirm(tester, amount: '45');
      expect(weight(), 45);
      expect(bloc.state.ingredients.single.unit, 'g');
    });

    testWidgets('with amount 0 opens and is left as it is', (tester) async {
      final ingredient = _stored(0, 'serving', 60);
      await openAmount(tester, _recipe(ingredient));
      await confirm(tester);
      expect(bloc.state.ingredients.single, ingredient);
    });

    // An amount the old code rounded: 0.25 kg came in as 0.3 kg of 250 g.
    testWidgets('keeps a weight its rounded amount does not give', (
      tester,
    ) async {
      await openAmount(tester, _recipe(_stored(0.3, 'kg', 250)));
      await confirm(tester);
      expect(weight(), 250);
    });
  });

  // The recipe importers take any unit and call every food a solid.
  testWidgets('a unit the food does not offer is listed and kept', (
    tester,
  ) async {
    await openAmount(
      tester,
      _recipe(
        RecipeIngredientEntity(
          snapshotMeal: _bread(mealUnit: 'g'),
          amount: 15,
          unit: 'ml',
          convertedAmountG: 15,
        ),
      ),
    );
    expect(offeredUnits(tester), ['g', 'kg', 'oz', 'ml']);
    await confirm(tester);
    expect(weight(), 15);
    expect(bloc.state.ingredients.single.unit, 'ml');
  });
}
