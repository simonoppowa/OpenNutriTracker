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

class _FakeRecipeRepository implements RecipeRepository {
  @override
  Future<void> saveRecipe(RecipeEntity recipe) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

RecipeEntity _soup({required double totalWeightG}) {
  return RecipeEntity(
    id: 'soup-1',
    name: 'Soup',
    description: null,
    ingredients: [
      RecipeIngredientEntity(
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
          source: MealSourceEntity.off,
        ),
        amount: 800,
        unit: 'g',
        convertedAmountG: 800,
      ),
    ],
    totalWeightG: totalWeightG,
    aggregatedNutrimentsPer100: MealNutrimentsEntity.empty(),
    createdAt: DateTime.utc(2026, 9, 1),
    updatedAt: DateTime.utc(2026, 9, 1),
    servingsCount: null,
  );
}

Widget _app(RecipeEntity? existing) {
  return ChangeNotifierProvider<EnergyUnitProvider>(
    create: (_) => EnergyUnitProvider(),
    child: MaterialApp(
      localizationsDelegates: const [S.delegate],
      supportedLocales: S.supportedLocales,
      onGenerateRoute: (_) => MaterialPageRoute(
        settings: RouteSettings(
          arguments: RecipeBuilderArguments(existing: existing),
        ),
        builder: (_) => const RecipeBuilderScreen(),
      ),
    ),
  );
}

/// The total-weight field's two states (#1277, PR #1280 review): a weight
/// typed in by hand has to say so, and has to have a way back to the sum.
void main() {
  setUpAll(() {
    final compute = ComputeRecipeNutritionUseCase();
    GetIt.instance.registerFactory<RecipeBuilderBloc>(
      () => RecipeBuilderBloc(
        compute,
        SaveRecipeUseCase(_FakeRecipeRepository(), compute),
      ),
    );
  });

  tearDownAll(() => GetIt.instance.reset());

  Finder reset() => find.bySemanticsIdentifier('recipe-builder-weight-reset');

  /// The weight field sits below the fold of a lazily built list, so on the
  /// default test screen it is never built at all. A tall view builds the
  /// whole form.
  Future<void> pumpBuilder(WidgetTester tester, RecipeEntity existing) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(existing));
    await tester.pumpAndSettle();
  }

  Finder weightField() => find.widgetWithText(
        TextField,
        l10nEn.recipeTotalWeightLabel,
      );

  testWidgets('a typed weight says so, and Use ingredient total undoes it', (
    tester,
  ) async {
    await pumpBuilder(tester, _soup(totalWeightG: 720));

    expect(find.text(l10nEn.recipeTotalWeightManualHelper), findsOneWidget);
    expect(
      tester.widget<TextField>(weightField()).controller!.text,
      '720',
    );

    await tester.ensureVisible(reset());
    await tester.tap(reset());
    await tester.pumpAndSettle();

    expect(
      find.text(l10nEn.recipeTotalWeightCalculatedHelper),
      findsOneWidget,
    );
    expect(
      tester.widget<TextField>(weightField()).controller!.text,
      '800',
    );
    expect(reset(), findsNothing, reason: 'nothing left to undo');
  });

  testWidgets('a calculated weight says so, with nothing to undo', (
    tester,
  ) async {
    await pumpBuilder(tester, _soup(totalWeightG: 800));

    expect(
      find.text(l10nEn.recipeTotalWeightCalculatedHelper),
      findsOneWidget,
    );
    expect(reset(), findsNothing);
  });

  testWidgets('typing a weight switches the field to entered manually', (
    tester,
  ) async {
    await pumpBuilder(tester, _soup(totalWeightG: 800));

    await tester.ensureVisible(weightField());
    await tester.enterText(weightField(), '650');
    await tester.pumpAndSettle();

    expect(find.text(l10nEn.recipeTotalWeightManualHelper), findsOneWidget);
    expect(reset(), findsOneWidget);
  });

  /// Pushed over a blank page, as the recipe detail screen opens it, so
  /// that Back has somewhere to go.
  Future<void> pumpPushedBuilder(
    WidgetTester tester,
    RecipeEntity existing,
  ) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          navigatorKey: navigator,
          localizationsDelegates: const [S.delegate],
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

  // #1443: an opened recipe is never empty, so Back asked to discard
  // changes even when nothing had been touched.
  for (final totalWeightG in [800.0, 720.0]) {
    testWidgets(
        'Back leaves an unedited recipe without asking '
        '(total ${totalWeightG.toStringAsFixed(0)} g)', (tester) async {
      await pumpPushedBuilder(tester, _soup(totalWeightG: totalWeightG));
      expect(find.byType(RecipeBuilderScreen), findsOneWidget);

      // What Android's back gesture delivers.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.text(l10nEn.discardChangesTitle), findsNothing);
      expect(find.byType(RecipeBuilderScreen), findsNothing);
    });
  }

  testWidgets('Back still asks once the recipe was edited', (tester) async {
    await pumpPushedBuilder(tester, _soup(totalWeightG: 800));

    await tester.enterText(
      find.widgetWithText(TextField, l10nEn.recipeNameLabel),
      'Soup with leeks',
    );
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text(l10nEn.discardChangesTitle), findsOneWidget);
    expect(find.byType(RecipeBuilderScreen), findsOneWidget);
  });

  // Back compares what Save would write, not the whole state: a failed save
  // leaves `saveError` behind, and the content is back to what was loaded.
  testWidgets('Back leaves without asking once a failed save is undone',
      (tester) async {
    await pumpPushedBuilder(tester, _soup(totalWeightG: 800));
    final name = find.widgetWithText(TextField, l10nEn.recipeNameLabel);

    await tester.enterText(name, '');
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nEn.recipeSaveLabel));
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.recipeNameRequiredLabel), findsOneWidget);

    await tester.enterText(name, 'Soup');
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text(l10nEn.discardChangesTitle), findsNothing);
    expect(find.byType(RecipeBuilderScreen), findsNothing);
  });

  // Save writes a blank description as null, so a description typed into
  // and cleared again is no change.
  testWidgets('Back leaves without asking once a typed description is cleared',
      (tester) async {
    await pumpPushedBuilder(tester, _soup(totalWeightG: 800));
    final description =
        find.widgetWithText(TextField, l10nEn.recipeDescriptionLabel);

    await tester.enterText(description, 'Hearty');
    await tester.pumpAndSettle();
    await tester.enterText(description, '');
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text(l10nEn.discardChangesTitle), findsNothing);
    expect(find.byType(RecipeBuilderScreen), findsNothing);
  });

  testWidgets('opened by Cook: Save reads Save & log, asks for the cooked '
      'weight, and hands the saved recipe back', (tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Object? popped;
    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          localizationsDelegates: const [S.delegate],
          supportedLocales: S.supportedLocales,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                popped = await Navigator.of(context).push(
                  MaterialPageRoute<Object>(
                    settings: RouteSettings(
                      arguments: RecipeBuilderArguments(
                        existing: _soup(totalWeightG: 720),
                        saveAndLog: true,
                      ),
                    ),
                    builder: (_) => const RecipeBuilderScreen(),
                  ),
                );
              },
              child: const Text('cook'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('cook'));
    await tester.pumpAndSettle();

    expect(find.bySemanticsIdentifier('recipe-builder-save'), findsNothing);
    expect(find.text(l10nEn.recipeTotalWeightCookedHint), findsOneWidget);

    await tester.tap(find.bySemanticsIdentifier('recipe-builder-save-and-log'));
    await tester.pumpAndSettle();

    expect(find.byType(RecipeBuilderScreen), findsNothing);
    expect(popped, isA<RecipeEntity>());
    expect((popped! as RecipeEntity).name, 'Soup');
    expect((popped! as RecipeEntity).totalWeightG, 720);
  });

  testWidgets('opened anywhere else, it keeps Save and no weighing hint', (
    tester,
  ) async {
    await pumpBuilder(tester, _soup(totalWeightG: 720));

    expect(find.bySemanticsIdentifier('recipe-builder-save'), findsOneWidget);
    expect(
      find.bySemanticsIdentifier('recipe-builder-save-and-log'),
      findsNothing,
    );
    expect(find.text(l10nEn.recipeTotalWeightCookedHint), findsNothing);
  });

  group('prefilled from a photo', () {
    MealEntity food(String name, double kcal) => MealEntity(
      code: name,
      name: name,
      url: null,
      mealQuantity: null,
      mealUnit: 'g',
      servingQuantity: null,
      servingUnit: null,
      servingSize: null,
      nutriments: MealNutrimentsEntity(
        energyKcal100: kcal,
        carbohydrates100: 1,
        fat100: 10,
        proteins100: 12,
        sugars100: null,
        saturatedFat100: null,
        fiber100: null,
      ),
      source: MealSourceEntity.fdc,
    );

    Future<void> pumpPrefilled(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ChangeNotifierProvider<EnergyUnitProvider>(
          create: (_) => EnergyUnitProvider(),
          child: MaterialApp(
            localizationsDelegates: const [S.delegate],
            supportedLocales: S.supportedLocales,
            onGenerateRoute: (_) => MaterialPageRoute(
              settings: RouteSettings(
                arguments: RecipeBuilderArguments(
                  saveAndLog: true,
                  prefillName: 'Rührei',
                  prefillIngredients: [
                    RecipePrefillIngredient(meal: food('Ei', 140), grams: 120),
                    RecipePrefillIngredient(
                      meal: food('Butter', 740),
                      grams: 10,
                    ),
                  ],
                  prefillUnmatched: const ['Schnittlauch'],
                ),
              ),
              builder: (_) => const RecipeBuilderScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Finder estimatedChips() =>
        find.bySemanticsIdentifier('recipe-ingredient-estimated');

    testWidgets('starts with the name, the ingredients marked as estimated, '
        'and what was not found', (tester) async {
      await pumpPrefilled(tester);

      expect(find.widgetWithText(TextField, 'Rührei'), findsOneWidget);
      expect(find.text('Ei'), findsOneWidget);
      expect(find.text('Butter'), findsOneWidget);
      expect(estimatedChips(), findsNWidgets(2));
      expect(
        find.textContaining(l10nEn.recipePhotoUnmatchedHint('Schnittlauch')),
        findsOneWidget,
      );
      // 120 g of egg and 10 g of butter: the weight is the ingredient sum.
      expect(find.widgetWithText(TextField, '130'), findsOneWidget);
    });

    testWidgets('editing an ingredient takes its estimated mark away', (
      tester,
    ) async {
      await pumpPrefilled(tester);

      await tester.tap(find.text('Ei'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, l10nEn.recipeIngredientAmountLabel),
        '110',
      );
      await tester.tap(find.text(l10nEn.addLabel));
      await tester.pumpAndSettle();

      expect(estimatedChips(), findsOneWidget);
      expect(find.text('110 g · 154 kcal'), findsOneWidget);
    });
  });
}
