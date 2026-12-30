import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/usecase/delete_recipe_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_all_recipes_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipes_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipes_page.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/custom_meals_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/prepared_food_bloc.dart';
import '../../../../helpers/fake_prepared_food_bloc.dart';

import '../../../../helpers/test_l10n.dart';

/// What the Recipes tab shows when the search and the tag leave no recipe.
void main() {
  late _Recipes recipes;

  setUp(() {
    recipes = _Recipes([
      _recipe('Soup', tags: ['warm']),
      _recipe('Pie', tags: ['sweet']),
    ]);
    locator
      ..registerSingleton<PreparedFoodBloc>(FakePreparedFoodBloc())
      ..registerSingleton<GetConfigUsecase>(_Config())
      ..registerSingleton<DeleteRecipeUseCase>(recipes)
      ..registerLazySingleton(() => RecipesBloc(recipes))
      ..registerSingleton<CustomMealsBloc>(_NoCustomMeals());
  });

  tearDown(() => locator.reset());

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => EnergyUnitProvider(),
        child: const MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: RecipesPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> search(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.pumpAndSettle();
  }

  Future<void> tapTag(WidgetTester tester, String tag) async {
    await tester.tap(find.widgetWithText(ChoiceChip, tag));
    await tester.pumpAndSettle();
  }

  void expectNoMatch() {
    expect(find.text(l10nEn.noResultsFound), findsOneWidget);
    expect(find.text(l10nEn.recipesEmptyLabel), findsNothing);
  }

  testWidgets('a search without a match finds nothing, and clearing it brings '
      'the recipes back', (tester) async {
    await pump(tester);

    await search(tester, 'pizza');
    expectNoMatch();

    await tester.tap(find.byIcon(Icons.clear_rounded));
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.noResultsFound), findsNothing);
    expect(find.text('Soup'), findsOneWidget);
    expect(find.text('Pie'), findsOneWidget);
  });

  testWidgets('a search of spaces only shows every recipe', (tester) async {
    await pump(tester);

    await search(tester, '   ');

    expect(find.text(l10nEn.noResultsFound), findsNothing);
    expect(find.text('Soup'), findsOneWidget);
  });

  testWidgets('a tag and a search that match only apart find nothing', (
    tester,
  ) async {
    await pump(tester);

    await search(tester, 'pie');
    expect(find.text('Pie'), findsOneWidget);
    await tapTag(tester, 'warm');
    expectNoMatch();

    await tapTag(tester, l10nEn.recipesFilterAllLabel);
    expect(find.text('Pie'), findsOneWidget);
  });

  // Only tags in use are offered, so a tag alone always has a match, but its
  // last recipe can be deleted while it is chosen.
  testWidgets('deleting the last recipe of the chosen tag shows the others', (
    tester,
  ) async {
    await pump(tester);
    await tapTag(tester, 'warm');
    await tester.longPress(find.text('Soup'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.delete_outline_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();

    expect(find.text('Pie'), findsOneWidget);
    expect(find.text(l10nEn.noResultsFound), findsNothing);
  });

  testWidgets('without any recipe the page says there are none yet', (
    tester,
  ) async {
    recipes.all.clear();
    await pump(tester);

    expect(find.text(l10nEn.recipesEmptyLabel), findsOneWidget);
    expect(find.text(l10nEn.recipesEmptyHint), findsOneWidget);
    expect(find.text(l10nEn.noResultsFound), findsNothing);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('the selection stays in sight while nothing matches', (
    tester,
  ) async {
    await pump(tester);
    await tester.longPress(find.text('Soup'));
    await tester.pumpAndSettle();

    await search(tester, 'pizza');
    expectNoMatch();
    expect(find.text(l10nEn.selectionCountLabel(1)), findsOneWidget);
    // Nothing is shown, so there is nothing to add.
    await tester.tap(find.bySemanticsIdentifier('recipes-selection-all'));
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.selectionCountLabel(1)), findsOneWidget);

    await search(tester, '');
    expect(find.text(l10nEn.selectionCountLabel(1)), findsOneWidget);
    await search(tester, 'pizza');
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.selectionCountLabel(1)), findsNothing);
    expectNoMatch();
  });

  testWidgets('deleting from there names the count and deletes only what was '
      'selected', (tester) async {
    await pump(tester);
    await tester.longPress(find.text('Soup'));
    await tester.pumpAndSettle();
    await search(tester, 'pizza');

    await tester.tap(find.byIcon(Icons.delete_outline_rounded));
    await tester.pumpAndSettle();
    expect(
      find.text(l10nEn.deleteSelectedRecipesConfirmTitle(1)),
      findsOneWidget,
    );
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();

    expect(recipes.all.map((r) => r.name), ['Pie']);
    expect(find.text(l10nEn.selectionCountLabel(1)), findsNothing);
    expectNoMatch();
  });
}

class _Recipes extends Fake
    implements GetAllRecipesUseCase, DeleteRecipeUseCase {
  _Recipes(this.all);

  final List<RecipeEntity> all;

  @override
  List<RecipeEntity> getAll() => List.of(all);

  @override
  Future<void> delete(String recipeId) async =>
      all.removeWhere((r) => r.id == recipeId);
}

class _NoCustomMeals extends Fake implements CustomMealsBloc {
  @override
  CustomMealsState get state => CustomMealsLoadedState(meals: const []);

  @override
  Stream<CustomMealsState> get stream => const Stream.empty();

  @override
  void add(CustomMealsEvent event) {}
}

class _Config extends Fake implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);
}

RecipeEntity _recipe(String name, {List<String> tags = const []}) =>
    RecipeEntity(
      id: name,
      name: name,
      description: null,
      ingredients: const [],
      totalWeightG: 100,
      aggregatedNutrimentsPer100: MealNutrimentsEntity.empty(),
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
      servingsCount: null,
      tags: tags,
    );
