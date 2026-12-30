import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/data_source/meal_photo_usage_data_source.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_ingredient_entity.dart';
import 'package:opennutritracker/core/domain/usecase/compute_recipe_nutrition_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_recipe_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_recipe_by_id_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/save_recipe_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/share_qr_dialog.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipe_builder_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipe_detail_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipe_builder_screen.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipe_detail_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../../helpers/test_l10n.dart';

/// Back while a recipe is being saved or deleted leaves the screen, which
/// stays mounted while it slides out. The end of the save or delete then has
/// to leave the screens below it alone. Without Back it closes the recipe
/// screen, together with anything opened on top of it in the meantime.
void main() {
  late _SlowRecipes recipes;

  setUp(() {
    recipes = _SlowRecipes();
    final compute = ComputeRecipeNutritionUseCase();
    locator.registerFactory<RecipeBuilderBloc>(
      () => RecipeBuilderBloc(compute, SaveRecipeUseCase(recipes, compute)),
    );
    locator.registerFactory<RecipeDetailBloc>(
      () => RecipeDetailBloc(
        GetRecipeByIdUseCase(recipes),
        DeleteRecipeUseCase(recipes, _FakeFavourites(), _FakePhotoUsage()),
      ),
    );
  });

  tearDown(() async => locator.reset());

  final builder = find.byType(RecipeBuilderScreen);
  final detail = find.byType(RecipeDetailScreen);
  // The screen below the recipe screen, over the main screen.
  final below = find.text('below-stub');

  /// Opens [route] over the two stub screens.
  Future<void> open(WidgetTester tester, String route, Object arguments) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Route<void> routeFor(RouteSettings settings) => MaterialPageRoute<void>(
      settings: settings,
      builder: (_) => switch (settings.name) {
        NavigationOptions.recipeBuilderRoute => const RecipeBuilderScreen(),
        NavigationOptions.recipeDetailRoute => const RecipeDetailScreen(),
        _ => Scaffold(body: Text('${settings.name}-stub')),
      },
    );

    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          onGenerateInitialRoutes: (_) => [
            routeFor(const RouteSettings(name: NavigationOptions.mainRoute)),
            routeFor(const RouteSettings(name: 'below')),
            routeFor(RouteSettings(name: route, arguments: arguments)),
          ],
          onGenerateRoute: routeFor,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> goBack(WidgetTester tester, Finder leaving) async {
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    // Still sliding out, so still mounted.
    expect(leaving, findsOneWidget);
  }

  /// Lets a sheet or dialog open. The builder's progress ring keeps
  /// pumpAndSettle from settling.
  Future<void> pumpTransition(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  group('saving in the builder', () {
    Future<void> startSave(WidgetTester tester) async {
      await open(
        tester,
        NavigationOptions.recipeBuilderRoute,
        RecipeBuilderArguments(existing: _soup),
      );
      await tester.tap(find.text(l10nEn.recipeSaveLabel));
      await tester.pump();
      expect(recipes.saved, ['Soup']);
    }

    testWidgets('Back during the save closes only the builder', (tester) async {
      await startSave(tester);
      await goBack(tester, builder);
      recipes.finish();
      await tester.pumpAndSettle();

      expect(below, findsOneWidget);
      expect(builder, findsNothing);
    });

    testWidgets('Back and then a failed save closes only it and says so', (
      tester,
    ) async {
      await startSave(tester);
      await goBack(tester, builder);
      recipes.fail();
      await tester.pumpAndSettle();

      expect(below, findsOneWidget);
      expect(builder, findsNothing);
      expect(find.text(l10nEn.recipeSaveErrorLabel), findsOneWidget);
    });

    testWidgets('without Back the save closes the builder', (tester) async {
      await startSave(tester);
      recipes.finish();
      await tester.pumpAndSettle();

      expect(below, findsOneWidget);
      expect(builder, findsNothing);
    });

    testWidgets('a failed save keeps the builder open', (tester) async {
      await startSave(tester);
      recipes.fail();
      await tester.pumpAndSettle();

      expect(builder, findsOneWidget);
      expect(find.text(l10nEn.recipeSaveErrorLabel), findsOneWidget);
    });

    testWidgets('a sheet opened during the save closes with the builder', (
      tester,
    ) async {
      await startSave(tester);
      await tester.tap(find.text('stock'));
      await pumpTransition(tester);
      expect(find.byType(BottomSheet), findsOneWidget);

      recipes.finish();
      await tester.pumpAndSettle();

      expect(find.byType(BottomSheet), findsNothing);
      expect(builder, findsNothing);
      expect(below, findsOneWidget);
    });
  });

  group('deleting on the detail screen', () {
    Future<void> startDelete(WidgetTester tester) async {
      await open(
        tester,
        NavigationOptions.recipeDetailRoute,
        const RecipeDetailArguments(recipeId: 'soup-1'),
      );
      await tester.tap(find.byIcon(Icons.more_vert_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10nEn.dialogDeleteLabel));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(FilledButton, l10nEn.dialogDeleteLabel),
      );
      await tester.pumpAndSettle();
      expect(recipes.deleted, ['soup-1']);
    }

    testWidgets('Back during the delete closes only the detail screen', (
      tester,
    ) async {
      await startDelete(tester);
      await goBack(tester, detail);
      recipes.finish();
      await tester.pumpAndSettle();

      expect(below, findsOneWidget);
      expect(detail, findsNothing);
    });

    testWidgets('without Back the delete closes the detail screen', (
      tester,
    ) async {
      await startDelete(tester);
      recipes.finish();
      await tester.pumpAndSettle();

      expect(below, findsOneWidget);
      expect(detail, findsNothing);
    });

    testWidgets('a dialog opened during the delete closes with it', (
      tester,
    ) async {
      await startDelete(tester);
      await tester.tap(find.byIcon(Icons.share_outlined));
      await pumpTransition(tester);
      expect(find.byType(ShareQrDialog), findsOneWidget);

      recipes.finish();
      await tester.pumpAndSettle();

      expect(find.byType(ShareQrDialog), findsNothing);
      expect(detail, findsNothing);
      expect(below, findsOneWidget);
    });

    // Closing the builder makes the detail screen load the recipe again,
    // which reports it missing: a second reason to close.
    testWidgets('a builder opened during the delete closes with it', (
      tester,
    ) async {
      await startDelete(tester);
      await tester.tap(find.byIcon(Icons.edit_outlined));
      await pumpTransition(tester);
      expect(builder, findsOneWidget);

      recipes.finish();
      await tester.pumpAndSettle();

      expect(builder, findsNothing);
      expect(detail, findsNothing);
      expect(below, findsOneWidget);
    });
  });

  testWidgets('a recipe that no longer exists closes only its screen', (
    tester,
  ) async {
    await open(
      tester,
      NavigationOptions.recipeDetailRoute,
      const RecipeDetailArguments(recipeId: 'gone'),
    );

    expect(below, findsOneWidget);
    expect(detail, findsNothing);
  });
}

final _soup = RecipeEntity(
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
        nutriments: MealNutrimentsEntity.empty(),
        source: MealSourceEntity.off,
      ),
      amount: 800,
      unit: 'g',
      convertedAmountG: 800,
    ),
  ],
  totalWeightG: 800,
  aggregatedNutrimentsPer100: MealNutrimentsEntity.empty(),
  createdAt: DateTime.utc(2026, 9, 1),
  updatedAt: DateTime.utc(2026, 9, 1),
  servingsCount: null,
);

/// Holds the soup. Every save and delete waits until the test ends it.
class _SlowRecipes extends Fake implements RecipeRepository {
  final saved = <String>[];
  final deleted = <String>[];
  late Completer<void> _write;
  var _isDeleted = false;

  @override
  RecipeEntity? getRecipeById(String id) =>
      id == _soup.id && !_isDeleted ? _soup : null;

  @override
  Future<void> saveRecipe(RecipeEntity recipe) {
    saved.add(recipe.name);
    // Made here, not in a field: one made in setUp would belong to the zone
    // outside the test's fake clock and never complete inside it.
    _write = Completer<void>();
    return _write.future;
  }

  @override
  Future<void> deleteRecipe(String id) async {
    deleted.add(id);
    _write = Completer<void>();
    await _write.future;
    _isDeleted = true;
  }

  void finish() => _write.complete();

  void fail() => _write.completeError(StateError('box is closed'));
}

class _FakePhotoUsage extends Fake implements MealPhotoUsageDataSource {}

class _FakeFavourites extends Fake implements FavouriteMealRepository {
  @override
  Future<void> keepLatestRecipeSnapshot(String recipeId) async {}
}
