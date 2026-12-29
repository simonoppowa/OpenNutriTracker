import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_ingredient_entity.dart';
import 'package:opennutritracker/core/domain/usecase/compute_recipe_nutrition_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_recent_ingredients_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/save_recipe_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/search_products_usecase.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/food_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/products_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipe_builder_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipe_ingredient_recent_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipe_builder_screen.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/ingredient_list_item.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_toggle_bloc.dart';

import '../../../../helpers/test_l10n.dart';
import '../../../../helpers/fake_favourites.dart';

/// An amount the recipe cannot take used to close the sheet without a word:
/// the picked food was gone and had to be searched again.
void main() {
  setUp(() {
    final compute = ComputeRecipeNutritionUseCase();
    final config = _FakeConfig();
    final search = _FakeSearch();
    final favourites = FakeFavourites();
    addTearDown(favourites.dispose);
    locator
      ..registerFactory<RecipeBuilderBloc>(
        () => RecipeBuilderBloc(
          compute,
          SaveRecipeUseCase(_NoRecipes(), compute),
        ),
      )
      ..registerFactory<ProductsBloc>(() => ProductsBloc(search, config))
      ..registerFactory<FoodBloc>(() => FoodBloc(search, config))
      ..registerFactory<RecipeIngredientRecentBloc>(
        () => RecipeIngredientRecentBloc(_RecentOats(), config),
      )
      ..registerFactory<FavouriteMealBloc>(
        () => FavouriteMealBloc(favourites.get, config),
      )
      ..registerFactory<FavouriteToggleBloc>(
        () => FavouriteToggleBloc(favourites.get, favourites.toggle),
      );
  });

  tearDown(() => locator.reset());

  final builder = find.byType(RecipeBuilderScreen);
  final sheet = find.byType(BottomSheet);
  final amountField = find.descendant(
    of: sheet,
    matching: find.byType(TextFormField),
  );
  final add = find.descendant(of: sheet, matching: find.byType(FilledButton));
  final tooSmall = find.text(l10nEn.bulkAddRowQuantityTooSmall);

  /// The ingredients the recipe shows, as "name amount unit".
  List<String> ingredients(WidgetTester tester) => [
    for (final item in tester.widgetList<IngredientListItem>(
      find.byType(IngredientListItem, skipOffstage: false),
    ))
      '${item.ingredient.snapshotMeal.name} '
          '${item.ingredient.amount} ${item.ingredient.unit}',
  ];

  /// Opens the builder over a blank page, so a pop too many shows.
  Future<void> openBuilder(WidgetTester tester, {double amount = 150}) async {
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
          arguments: RecipeBuilderArguments(existing: _porridge(amount)),
        ),
        builder: (_) => const RecipeBuilderScreen(),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Picks Oats for a new ingredient, up to the sheet asking for the amount.
  Future<void> pickOats(WidgetTester tester) async {
    await openBuilder(tester);
    await tester.tap(find.text(l10nEn.recipeAddIngredientLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nEn.recentlyAddedLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Oats', findRichText: true));
    await tester.pumpAndSettle();
    expect(sheet, findsOneWidget);
  }

  /// Opens the sheet for the 150 g of milk already in the recipe.
  Future<void> editMilk(WidgetTester tester, {double amount = 150}) async {
    await openBuilder(tester, amount: amount);
    await tester.tap(find.text('Milk'));
    await tester.pumpAndSettle();
    expect(sheet, findsOneWidget);
  }

  /// Clears the field and types [text], then taps Add.
  Future<void> confirm(WidgetTester tester, String text) async {
    await tester.enterText(amountField, '');
    await tester.enterText(amountField, text);
    await tester.tap(add);
    await tester.pumpAndSettle();
  }

  final flows = [
    (
      name: 'adding',
      open: pickOats,
      saved: (String a) => ['Milk 150.0 g', 'Oats $a g'],
    ),
    (name: 'editing', open: editMilk, saved: (String a) => ['Milk $a g']),
  ];

  for (final flow in flows) {
    group(flow.name, () {
      final refused = [
        '', '0', '0,00', '-5', 'abc', '.', ',',
        // More than a double holds: parses as infinity.
        '9' * 400,
      ];
      for (final text in refused) {
        final label = text.length > 9 ? '${text.length} digits' : '"$text"';
        testWidgets('$label keeps the sheet open and says why', (tester) async {
          await flow.open(tester);
          await confirm(tester, text);

          expect(sheet, findsOneWidget);
          expect(tooSmall, findsOneWidget);
          expect(ingredients(tester), ['Milk 150.0 g']);
        });
      }

      testWidgets('the amount can be corrected after the error', (
        tester,
      ) async {
        await flow.open(tester);
        await confirm(tester, '0');
        expect(tooSmall, findsOneWidget);

        await tester.enterText(amountField, '80');
        await tester.pump();
        expect(tooSmall, findsNothing);
        await tester.tap(add);
        await tester.pumpAndSettle();

        expect(sheet, findsNothing);
        expect(ingredients(tester), flow.saved('80.0'));
      });

      for (final (text, amount) in [
        ('12.5', '12.5'),
        ('12,5', '12.5'),
        ('5,', '5.0'),
        // A big batch: there is no upper limit.
        ('12000', '12000.0'),
      ]) {
        testWidgets('takes "$text"', (tester) async {
          await flow.open(tester);
          await confirm(tester, text);

          expect(sheet, findsNothing);
          expect(ingredients(tester), flow.saved(amount));
        });
      }

      testWidgets('Back after the error changes nothing', (tester) async {
        await flow.open(tester);
        await confirm(tester, '');
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        expect(sheet, findsNothing);
        expect(builder, findsOneWidget);
        expect(ingredients(tester), ['Milk 150.0 g']);
      });

      testWidgets('a tap beside the sheet drops a typed amount', (
        tester,
      ) async {
        await flow.open(tester);
        await tester.enterText(amountField, '80');
        await tester.tapAt(const Offset(500, 20));
        await tester.pumpAndSettle();

        expect(sheet, findsNothing);
        expect(builder, findsOneWidget);
        expect(ingredients(tester), ['Milk 150.0 g']);
      });

      // Both taps land before the frame that takes the sheet away. A second
      // pop would close the recipe below it.
      testWidgets('a double tap on Add confirms once', (tester) async {
        await flow.open(tester);
        await tester.enterText(amountField, '80');
        await tester.tap(add);
        await tester.tap(add);
        await tester.pumpAndSettle();

        expect(sheet, findsNothing);
        expect(builder, findsOneWidget);
        expect(ingredients(tester), flow.saved('80.0'));
      });

      testWidgets('a double tap on Add with no amount shows one error', (
        tester,
      ) async {
        await flow.open(tester);
        await tester.enterText(amountField, '');
        await tester.tap(add);
        await tester.tap(add);
        await tester.pumpAndSettle();

        expect(sheet, findsOneWidget);
        expect(tooSmall, findsOneWidget);
        expect(ingredients(tester), ['Milk 150.0 g']);
      });
    });
  }

  // Old shares stored 0 for a small amount. Looking at such an ingredient and
  // confirming it must not be an error.
  testWidgets('a stored amount of 0 can be confirmed as it is', (tester) async {
    await editMilk(tester, amount: 0);
    await tester.tap(add);
    await tester.pumpAndSettle();

    expect(sheet, findsNothing);
    expect(ingredients(tester), ['Milk 0.0 g']);
  });

  testWidgets('a stored amount of 0 is not taken in another unit', (
    tester,
  ) async {
    await editMilk(tester, amount: 0);
    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('kg').last);
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pumpAndSettle();

    expect(tooSmall, findsOneWidget);
    expect(ingredients(tester), ['Milk 0.0 g']);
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
  source: MealSourceEntity.custom,
);

RecipeEntity _porridge(double milk) => RecipeEntity(
  id: 'porridge',
  name: 'Porridge',
  description: null,
  ingredients: [
    RecipeIngredientEntity(
      snapshotMeal: _meal('Milk'),
      amount: milk,
      unit: 'g',
      convertedAmountG: milk,
    ),
  ],
  totalWeightG: milk,
  aggregatedNutrimentsPer100: MealNutrimentsEntity.empty(),
  createdAt: DateTime.utc(2026, 9, 1),
  updatedAt: DateTime.utc(2026, 9, 1),
  servingsCount: null,
);

class _RecentOats implements GetRecentIngredientsUsecase {
  @override
  Future<List<MealEntity>> getRecentIngredients() async => [_meal('Oats')];
}

class _FakeConfig implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeSearch implements SearchProductsUseCase {
  @override
  Future<SearchProductsResult> searchOFFProductsByString(
    String searchString, {
    bool skipRemote = false,
  }) async => const SearchProductsResult(meals: [], remoteSourceEmpty: true);

  @override
  Future<SearchProductsResult> searchFDCFoodByString(
    String searchString, {
    bool skipRemote = false,
    bool forResolution = false,
  }) async => const SearchProductsResult(meals: [], remoteSourceEmpty: true);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _NoRecipes implements RecipeRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}
