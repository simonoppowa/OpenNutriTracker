import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/usecase/compute_recipe_nutrition_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/save_recipe_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/split_recipe_intake_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/vertical_list_popup_menu_selections.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/home/presentation/widgets/intake_vertical_list.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipe_builder_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipe_builder_screen.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/ingredient_list_item.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../../helpers/test_l10n.dart';

/// #843: "Create Recipe" in a meal's menu opens the recipe editor with the
/// meal's foods filled in.

class _RecordingRecipeRepository extends Fake implements RecipeRepository {
  final saved = <RecipeEntity>[];

  @override
  Future<void> saveRecipe(RecipeEntity recipe) async => saved.add(recipe);
}

class _NoSplit extends Fake implements SplitRecipeIntakeUsecase {
  @override
  bool canSplit(IntakeEntity intake) => false;
}

class _FakeMealDetailBloc extends Fake implements MealDetailBloc {}

class _FakeHomeBloc extends Fake implements HomeBloc {}

IntakeEntity _logged(
  String name,
  double amount, {
  String id = '',
  double? kcal100 = 200,
  double? iron,
  String unit = 'g',
  String mealUnit = 'g',
  double? servingQuantity,
  String? servingSize,
  MealSourceEntity source = MealSourceEntity.custom,
}) => IntakeEntity(
  id: '$name$id',
  unit: unit,
  amount: amount,
  type: IntakeTypeEntity.lunch,
  dateTime: DateTime(2026, 5, 4, 12),
  meal: MealEntity(
    code: name,
    name: name,
    url: null,
    mealQuantity: null,
    mealUnit: mealUnit,
    servingQuantity: servingQuantity,
    servingUnit: null,
    servingSize: servingSize,
    nutriments: MealNutrimentsEntity(
      energyKcal100: kcal100,
      carbohydrates100: kcal100 == null ? null : 10,
      fat100: null,
      proteins100: null,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
      iron100: iron,
    ),
    source: source,
  ),
);

void main() {
  final locator = GetIt.instance;
  late _RecordingRecipeRepository recipes;
  late int deletes;

  setUp(() {
    recipes = _RecordingRecipeRepository();
    deletes = 0;
    final compute = ComputeRecipeNutritionUseCase();
    locator.registerFactory<MealDetailBloc>(_FakeMealDetailBloc.new);
    locator.registerFactory<HomeBloc>(_FakeHomeBloc.new);
    locator.registerSingleton<SplitRecipeIntakeUsecase>(_NoSplit());
    locator.registerFactory<RecipeBuilderBloc>(
      () => RecipeBuilderBloc(compute, SaveRecipeUseCase(recipes, compute)),
    );
  });

  tearDown(locator.reset);

  Future<void> openMenu(WidgetTester tester, List<IntakeEntity> intakes) async {
    // Tall enough to build the whole lazily built form.
    tester.view
      ..physicalSize = const Size(1080, 4000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          localizationsDelegates: const [S.delegate],
          supportedLocales: S.supportedLocales,
          routes: {
            NavigationOptions.recipeBuilderRoute: (_) =>
                const RecipeBuilderScreen(),
          },
          home: Scaffold(
            body: SingleChildScrollView(
              child: IntakeVerticalList(
                day: DateTime(2026, 5, 4),
                title: 'Lunch',
                listIcon: Icons.lunch_dining_outlined,
                addMealType: AddMealType.lunchType,
                intakeList: intakes,
                usesImperialUnits: false,
                onDeleteIntakeCallback: (_, _) => deletes++,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byType(PopupMenuButton<VerticalListPopupMenuSelections>),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openEditor(
    WidgetTester tester,
    List<IntakeEntity> intakes,
  ) async {
    await openMenu(tester, intakes);
    await tester.tap(find.text(l10nEn.createRecipeTitle));
    await tester.pumpAndSettle();
    expect(find.byType(RecipeBuilderScreen), findsOneWidget);
  }

  List<String?> shownFoods(WidgetTester tester) => tester
      .widgetList<IngredientListItem>(find.byType(IngredientListItem))
      .map((item) => item.ingredient.snapshotMeal.name)
      .toList();

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.bySemanticsIdentifier('recipe-builder-save'));
    await tester.pumpAndSettle();
  }

  Future<void> back(WidgetTester tester) async {
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
  }

  testWidgets('is offered for a meal with foods, not an empty one', (
    tester,
  ) async {
    await openMenu(tester, const []);
    expect(find.text(l10nEn.importMealLabel), findsOneWidget);
    expect(find.text(l10nEn.createRecipeTitle), findsNothing);
    await tester.tapAt(Offset.zero);
    await tester.pumpAndSettle();

    // A meal without calories is not an empty one.
    await openMenu(tester, [_logged('Water', 250, kcal100: 0)]);
    expect(find.text(l10nEn.createRecipeTitle), findsOneWidget);
    expect(find.bySemanticsIdentifier('intake-create-recipe'), findsOneWidget);
  });

  testWidgets('is not offered for a meal with an AI estimate, which a recipe '
      'could not mark', (tester) async {
    await openMenu(tester, [
      _logged('Oats', 50),
      _logged('Stew', 300, source: MealSourceEntity.aiEstimate),
    ]);

    expect(find.text(l10nEn.shareMealLabel), findsOneWidget);
    expect(find.text(l10nEn.createRecipeTitle), findsNothing);
  });

  testWidgets('fills in the foods and saves only on Save', (tester) async {
    await openEditor(tester, [
      _logged('Oats', 50),
      _logged(
        'Bread',
        60,
        unit: 'serving',
        servingQuantity: 30,
        servingSize: '1 slice',
      ),
      _logged('Oats', 20, id: '-again'),
      _logged('Quick', 100, mealUnit: 'gml', servingSize: ''),
      _logged('Soup recipe', 300, source: MealSourceEntity.recipe),
      _logged('Mystery', 10, kcal100: null),
    ]);

    expect(shownFoods(tester), [
      'Oats',
      'Bread',
      'Oats',
      'Quick',
      'Soup recipe',
      'Mystery',
    ]);
    expect(find.textContaining('2 serving'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(
            find.widgetWithText(TextField, l10nEn.recipeTotalWeightLabel),
          )
          .controller!
          .text,
      '540',
    );
    expect(recipes.saved, isEmpty);

    // It still needs a name of its own.
    await save(tester);
    expect(find.text(l10nEn.recipeNameRequiredLabel), findsOneWidget);
    expect(recipes.saved, isEmpty);

    await tester.enterText(
      find.widgetWithText(TextField, l10nEn.recipeNameLabel),
      'My lunch',
    );
    await save(tester);

    expect(find.byType(RecipeBuilderScreen), findsNothing);
    final recipe = recipes.saved.single;
    expect(recipe.name, 'My lunch');
    expect(recipe.id, isNotEmpty);
    expect(recipe.ingredients, hasLength(6));
    expect(recipe.totalWeightG, 540);
    // 530 g at 200 kcal, and 10 g nobody knows the energy of.
    expect(
      recipe.aggregatedNutrimentsPer100.energyKcal100! * 5.4,
      closeTo(1060, 1e-9),
    );
    // Known for no food, so not known for the recipe.
    expect(recipe.aggregatedNutrimentsPer100.proteins100, isNull);
    expect(recipe.aggregatedNutrimentsPer100.iron100, isNull);
    // The Diary keeps its entries.
    expect(deletes, 0);
  });

  testWidgets('leaving it untouched does not ask and saves nothing', (
    tester,
  ) async {
    await openEditor(tester, [_logged('Oats', 50)]);
    await back(tester);

    expect(find.text(l10nEn.discardChangesTitle), findsNothing);
    expect(find.byType(RecipeBuilderScreen), findsNothing);
    expect(recipes.saved, isEmpty);
    expect(deletes, 0);
  });

  testWidgets('leaving it with changes asks first', (tester) async {
    await openEditor(tester, [_logged('Oats', 50), _logged('Milk', 200)]);
    await tester.tap(find.byTooltip(l10nEn.removeIngredientLabel).first);
    await tester.pumpAndSettle();
    await back(tester);
    expect(find.text(l10nEn.discardChangesTitle), findsOneWidget);

    await tester.tap(find.text(l10nEn.dialogCancelLabel));
    await tester.pumpAndSettle();
    expect(shownFoods(tester), ['Milk']);

    await back(tester);
    await tester.tap(find.text(l10nEn.discardChangesConfirmLabel));
    await tester.pumpAndSettle();
    expect(find.byType(RecipeBuilderScreen), findsNothing);
    expect(recipes.saved, isEmpty);
  });

  testWidgets('every filled-in amount can be opened and changed', (
    tester,
  ) async {
    final foods = [
      _logged('Oats', 33.333333),
      _logged('Quick', 100, mealUnit: 'gml', servingSize: ''),
      _logged('Milk', 200, unit: 'g/ml', mealUnit: 'ml'),
      _logged('Text', 30, unit: 'serving', servingSize: '1 slice (30 g)'),
      _logged('Steak', 113.398, unit: 'oz'),
    ];
    await openEditor(tester, foods);

    for (final food in foods) {
      await tester.tap(find.text(food.meal.name!));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: food.meal.name);
      expect(
        find.text(l10nEn.recipeIngredientAmountLabel),
        findsOneWidget,
        reason: food.meal.name,
      );
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
    }
  });
}
