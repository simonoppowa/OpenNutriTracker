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
import 'package:opennutritracker/features/recipes/presentation/widgets/ingredient_quantity_dialog.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../helpers/test_l10n.dart';

class _FakeRecipeRepository implements RecipeRepository {
  @override
  Future<void> saveRecipe(RecipeEntity recipe) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

MealEntity _bread({
  double? servingQuantity,
  String? servingSize,
  String mealUnit = 'g',
}) => MealEntity(
  code: 'bread',
  name: 'Bread',
  url: null,
  mealQuantity: null,
  mealUnit: mealUnit,
  servingQuantity: servingQuantity,
  servingUnit: null,
  servingSize: servingSize,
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

/// An ingredient as it was stored with "serving" and no weight.
RecipeIngredientEntity _weightless(MealEntity meal) => RecipeIngredientEntity(
  snapshotMeal: meal,
  amount: 2,
  unit: 'serving',
  convertedAmountG: 0,
);

/// A recipe ingredient used to default to "serving" for any food with a
/// serving text, even an empty one, and was then added with 0 g and 0 kcal.
void main() {
  late RecipeBuilderBloc bloc;

  /// Called inside a test, so that its events run on the test's clock.
  void createBloc() {
    final compute = ComputeRecipeNutritionUseCase();
    bloc = RecipeBuilderBloc(
      compute,
      SaveRecipeUseCase(_FakeRecipeRepository(), compute),
    );
  }

  RecipeIngredientEntity ingredient() => bloc.state.ingredients.first;

  List<String?> offeredUnits(WidgetTester tester) => tester
      .widget<DropdownButton<String>>(find.byType(DropdownButton<String>))
      .items!
      .map((i) => i.value)
      .toList();

  String? unit(WidgetTester tester) => tester
      .widget<DropdownButton<String>>(find.byType(DropdownButton<String>))
      .value;

  Finder amountField() => find.descendant(
    of: find.byType(BottomSheet),
    matching: find.byType(TextFormField),
  );

  Future<void> confirm(WidgetTester tester, {String? amount}) async {
    if (amount != null) await tester.enterText(amountField(), amount);
    await tester.tap(
      find.descendant(of: find.byType(BottomSheet), matching: find.text('Add')),
    );
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
  }

  Widget app(WidgetBuilder home, {Object? arguments}) =>
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          localizationsDelegates: const [S.delegate],
          supportedLocales: S.supportedLocales,
          onGenerateRoute: (_) => MaterialPageRoute<void>(
            settings: RouteSettings(arguments: arguments),
            builder: home,
          ),
        ),
      );

  group('adding', () {
    /// Asks for the amount of [meal] and adds it, as the builder does.
    Future<void> open(WidgetTester tester, MealEntity meal) async {
      createBloc();
      addTearDown(bloc.close);
      await tester.pumpWidget(
        app(
          (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () async {
                final selection = await showIngredientQuantityDialog(
                  context,
                  meal: meal,
                );
                bloc.add(
                  AddIngredientEvent(
                    meal: meal,
                    amount: selection!.amount,
                    unit: selection.unit,
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
    }

    for (final (what, meal) in [
      ('an empty serving text', _bread(servingSize: '')),
      ('a serving text without a weight', _bread(servingSize: '1 egg')),
      ('a serving text of 0 g', _bread(servingSize: '0 g')),
      ('a serving of 0', _bread(servingQuantity: 0)),
      ('no serving', _bread()),
    ]) {
      testWidgets('$what: grams, and no servings', (tester) async {
        await open(tester, meal);
        expect(unit(tester), 'g');
        expect(offeredUnits(tester), ['g', 'kg', 'oz']);
        await confirm(tester, amount: '40');
        expect(ingredient().convertedAmountG, 40);
        expect(bloc.state.totalWeightG, 40);
      });
    }

    testWidgets('a liquid without a usable serving opens on ml', (
      tester,
    ) async {
      await open(tester, _bread(servingSize: '1 glass', mealUnit: 'ml'));
      expect(unit(tester), 'ml');
      expect(offeredUnits(tester), ['ml', 'l', 'fl.oz']);
    });

    testWidgets('the empty food of the editor opens on grams', (tester) async {
      await open(tester, MealEntity.empty());
      expect(unit(tester), 'g');
      expect(offeredUnits(tester), isNot(contains('serving')));
    });

    for (final (what, meal, weightG) in [
      ('"30 g" as text', _bread(servingSize: '30 g'), 60.0),
      ('a text with cups', _bread(servingSize: '1 cup (32,5 g)'), 65.0),
      ('a serving weight', _bread(servingQuantity: 25), 50.0),
      (
        'a serving weight beside a text',
        _bread(servingQuantity: 25, servingSize: '1 slice'),
        50.0,
      ),
      ('a food counted in servings', _bread().asCountedInServings(), 200.0),
    ]) {
      testWidgets('$what: servings, with their weight', (tester) async {
        await open(tester, meal);
        expect(unit(tester), 'serving');
        await confirm(tester, amount: '2');
        expect(ingredient().convertedAmountG, weightG);
        expect(
          bloc.state.aggregatedNutrimentsPer100.energyKcal100,
          closeTo(250, 0.01),
        );
      });
    }
  });

  group('editing an ingredient stored with 0 g', () {
    /// Opens a recipe of [stored] and 100 g of something else, and taps the
    /// first.
    Future<void> open(
      WidgetTester tester,
      RecipeIngredientEntity stored,
    ) async {
      createBloc();
      GetIt.instance.registerSingleton<RecipeBuilderBloc>(bloc);
      addTearDown(GetIt.instance.reset);
      tester.view.physicalSize = const Size(1080, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final recipe = RecipeEntity(
        id: 'recipe-1',
        name: 'Toast',
        description: null,
        ingredients: [
          stored,
          RecipeIngredientEntity(
            snapshotMeal: _bread().withName('Butter'),
            amount: 100,
            unit: 'g',
            convertedAmountG: 100,
          ),
        ],
        totalWeightG: 100,
        aggregatedNutrimentsPer100: MealNutrimentsEntity.empty(),
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
        servingsCount: null,
      );
      await tester.pumpWidget(
        app(
          (_) => const RecipeBuilderScreen(),
          arguments: RecipeBuilderArguments(existing: recipe),
        ),
      );
      await tester.pumpAndSettle();
      expect(ingredient(), stored, reason: 'opening rewrites nothing');
      await tester.tap(find.text('Bread'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    for (final size in ['', '1 egg', null]) {
      testWidgets('asks for a weight when the serving is "$size"', (
        tester,
      ) async {
        await open(tester, _weightless(_bread(servingSize: size)));
        expect(unit(tester), 'g');
        expect(offeredUnits(tester), ['g', 'kg', 'oz']);
        // Not 2, which would turn 2 servings into 2 g.
        expect(
          tester.widget<TextFormField>(amountField()).controller!.text,
          isEmpty,
        );
        await confirm(tester, amount: '45');
        expect(ingredient().unit, 'g');
        expect(ingredient().convertedAmountG, 45);
        expect(bloc.state.totalWeightG, 145);
      });
    }

    testWidgets('leaves it as it is when no weight is typed', (tester) async {
      final stored = _weightless(_bread(servingSize: ''));
      await open(tester, stored);
      await tester.tap(find.text(l10nEn.addLabel));
      await tester.pumpAndSettle();
      expect(find.text(l10nEn.bulkAddRowQuantityTooSmall), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(ingredient(), stored);
      expect(bloc.state.savedContent, bloc.loadedState!.savedContent);
    });

    testWidgets('weighs it by "30 g" once its amount is confirmed', (
      tester,
    ) async {
      await open(tester, _weightless(_bread(servingSize: '30 g')));
      expect(unit(tester), 'serving');
      await confirm(tester);
      expect(ingredient().convertedAmountG, 60);
      expect(bloc.state.totalWeightG, 160);
    });

    testWidgets('weighs it by "30 g" when its amount is changed', (
      tester,
    ) async {
      await open(tester, _weightless(_bread(servingSize: '30 g')));
      await confirm(tester, amount: '3');
      expect(ingredient().convertedAmountG, 90);
    });

    testWidgets('keeps a unit only an import knows', (tester) async {
      final stored = RecipeIngredientEntity(
        snapshotMeal: _bread(),
        amount: 1,
        unit: 'pinch',
        convertedAmountG: 0,
      );
      await open(tester, stored);
      expect(offeredUnits(tester), ['g', 'kg', 'oz', 'pinch']);
      expect(unit(tester), 'pinch');
      await confirm(tester);
      expect(ingredient(), stored);
    });
  });
}
