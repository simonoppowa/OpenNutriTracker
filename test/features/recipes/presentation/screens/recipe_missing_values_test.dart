import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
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
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/app_theme.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipe_builder_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipe_detail_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipe_builder_screen.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipe_detail_screen.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/ingredient_list_item.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/recipe_nutrition_summary.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../../helpers/test_l10n.dart';

RecipeIngredientEntity _food(
  String name, {
  double? kcal,
  double? carbs,
  double? fat,
  double? protein,
  MealSourceEntity source = MealSourceEntity.off,
}) => RecipeIngredientEntity(
  snapshotMeal: MealEntity(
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
      carbohydrates100: carbs,
      fat100: fat,
      proteins100: protein,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
    ),
    source: source,
  ),
  amount: 200,
  unit: 'g',
  convertedAmountG: 200,
);

final _pasta = _food('pasta', kcal: 350, carbs: 70, fat: 2, protein: 12);
final _sauce = _food('sauce');
final _water = _food('water', kcal: 0, carbs: 0, fat: 0, protein: 0);

RecipeEntity _recipe(List<RecipeIngredientEntity> ingredients) {
  final result = ComputeRecipeNutritionUseCase().compute(ingredients);
  final recipe = RecipeEntity(
    id: 'r',
    name: 'Dinner',
    description: null,
    ingredients: ingredients,
    totalWeightG: result.totalWeightG,
    aggregatedNutrimentsPer100: result.perHundredG,
    createdAt: DateTime.utc(2026, 9, 1),
    updatedAt: DateTime.utc(2026, 9, 1),
    servingsCount: null,
  );
  // As it comes back from storage.
  return RecipeEntity.fromDBO(recipe.toDBO());
}

/// A value an ingredient does not have counts as 0 in the recipe. The builder
/// and the recipe page have to say so, instead of showing a total that looks
/// complete.
void main() {
  late _Recipes recipes;
  late RecipeBuilderBloc bloc;

  setUpAll(() async {
    // The app's own font: the test font is wider and would wrap sooner.
    final nunito = File('fonts/Nunito.ttf').readAsBytesSync();
    await (FontLoader(
      'Nunito',
    )..addFont(Future.value(ByteData.sublistView(nunito)))).load();
  });

  setUp(() {
    recipes = _Recipes();
    final compute = ComputeRecipeNutritionUseCase();
    locator.registerFactory<RecipeBuilderBloc>(
      () => bloc = RecipeBuilderBloc(
        compute,
        SaveRecipeUseCase(recipes, compute),
      ),
    );
    locator.registerFactory<RecipeDetailBloc>(
      () => RecipeDetailBloc(
        GetRecipeByIdUseCase(recipes),
        DeleteRecipeUseCase(recipes, _Favourites(), _PhotoUsage()),
      ),
    );
  });

  tearDown(() async => locator.reset());

  Future<void> pump(
    WidgetTester tester,
    Widget screen,
    Object? arguments, {
    EnergyUnit energyUnit = EnergyUnit.kcal,
    Locale locale = const Locale('en'),
    double width = 1080,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = Size(width, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(energyUnit: energyUnit),
        child: MaterialApp(
          theme: buildAppTheme(AppPalette.light),
          locale: locale,
          localizationsDelegates: const [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: S.supportedLocales,
          onGenerateRoute: (_) => MaterialPageRoute(
            settings: RouteSettings(arguments: arguments),
            builder: (_) => screen,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openBuilder(
    WidgetTester tester,
    List<RecipeIngredientEntity> ingredients, {
    EnergyUnit energyUnit = EnergyUnit.kcal,
  }) => pump(
    tester,
    const RecipeBuilderScreen(),
    RecipeBuilderArguments(existing: _recipe(ingredients)),
    energyUnit: energyUnit,
  );

  Future<void> openDetail(WidgetTester tester, RecipeEntity recipe) {
    recipes.stored = recipe;
    return pump(
      tester,
      const RecipeDetailScreen(),
      const RecipeDetailArguments(recipeId: 'r'),
    );
  }

  Finder inRow(String food, String text) => find.descendant(
    of: find.ancestor(
      of: find.text(food),
      matching: find.byType(IngredientListItem),
    ),
    matching: find.textContaining(text),
  );
  Finder inSummary(String text) => find.descendant(
    of: find.byType(RecipeNutritionSummary),
    matching: find.textContaining(text),
  );
  final incomplete = l10nEn.sharedMealPartialTotalLabel;
  String missing(List<String> fields) =>
      l10nEn.missingProductInfoFields(fields.join(', '));
  final all = missing([
    l10nEn.energyInUnitLabel('kcal'),
    l10nEn.carbohydrateLabel,
    l10nEn.fatLabel,
    l10nEn.proteinLabel,
  ]);
  // "Missing: ", without the names.
  final anyMissing = l10nEn.missingProductInfoFields('').trim();

  group('in the builder', () {
    testWidgets('one food without values marks its row and the total', (
      tester,
    ) async {
      await openBuilder(tester, [_pasta, _sauce]);

      expect(inRow('sauce', '0 kcal'), findsNothing);
      expect(inRow('sauce', '200 g · —'), findsOneWidget);
      expect(inRow('sauce', all), findsOneWidget);
      expect(inRow('pasta', '200 g · 700 kcal'), findsOneWidget);
      expect(inRow('pasta', anyMissing), findsNothing);

      // The known part stays, as the number that is logged.
      expect(inSummary('700'), findsOneWidget);
      expect(inSummary('175 kcal'), findsOneWidget);
      expect(inSummary(incomplete), findsOneWidget);
      expect(inSummary(all), findsOneWidget);
    });

    testWidgets('only foods without values show no numbers', (tester) async {
      await openBuilder(tester, [_sauce]);

      expect(inRow('sauce', all), findsOneWidget);
      expect(inSummary('0 kcal'), findsNothing);
      expect(inSummary('0.0g'), findsNothing);
      expect(
        find.descendant(
          of: find.byType(RecipeNutritionSummary),
          matching: find.text('—'),
        ),
        findsNWidgets(4),
      );
      expect(inSummary(incomplete), findsOneWidget);
    });

    testWidgets('only the values that are missing are named', (tester) async {
      await openBuilder(tester, [
        _pasta,
        _food('bread', kcal: 250, carbs: 50, protein: 8),
      ]);

      final onlyFat = missing([l10nEn.fatLabel]);
      expect(inRow('bread', '200 g · 500 kcal'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(IngredientListItem),
          matching: find.text(onlyFat),
        ),
        findsOneWidget,
      );
      expect(inSummary(incomplete), findsOneWidget);
      expect(inSummary(onlyFat), findsOneWidget);
    });

    testWidgets("a gap in the user's own food is marked too", (tester) async {
      await openBuilder(tester, [
        _pasta,
        _food('quick add', kcal: 100, source: MealSourceEntity.custom),
      ]);

      final macros = missing([
        l10nEn.carbohydrateLabel,
        l10nEn.fatLabel,
        l10nEn.proteinLabel,
      ]);
      expect(inRow('quick add', macros), findsOneWidget);
      expect(inSummary(macros), findsOneWidget);
    });

    testWidgets('a real 0 is no missing value', (tester) async {
      await openBuilder(tester, [_pasta, _water]);

      expect(inRow('water', '200 g · 0 kcal'), findsOneWidget);
      expect(find.textContaining(anyMissing), findsNothing);
      expect(find.textContaining('—'), findsNothing);
      expect(find.text(incomplete), findsNothing);
    });

    testWidgets('an empty recipe is not marked', (tester) async {
      await pump(tester, const RecipeBuilderScreen(), null);

      expect(inSummary('0 kcal'), findsOneWidget);
      expect(inSummary('—'), findsNothing);
      expect(inSummary(incomplete), findsNothing);
    });

    testWidgets('a food is marked as it is added, and at any amount', (
      tester,
    ) async {
      await openBuilder(tester, [_pasta]);
      expect(inSummary(incomplete), findsNothing);

      bloc.add(
        AddIngredientEvent(meal: _sauce.snapshotMeal, amount: 200, unit: 'g'),
      );
      await tester.pumpAndSettle();
      expect(inRow('sauce', all), findsOneWidget);
      expect(inSummary(incomplete), findsOneWidget);

      bloc.add(const UpdateIngredientEvent(index: 1, amount: 50, unit: 'g'));
      await tester.pumpAndSettle();
      expect(inRow('sauce', '50 g · —'), findsOneWidget);
      expect(inRow('sauce', all), findsOneWidget);
      expect(inSummary(incomplete), findsOneWidget);
    });

    testWidgets('the mark goes with the food', (tester) async {
      await openBuilder(tester, [_pasta, _sauce]);
      await tester.tap(find.byIcon(Icons.delete_outline_rounded).last);
      await tester.pumpAndSettle();

      expect(find.text('sauce'), findsNothing);
      expect(find.textContaining(anyMissing), findsNothing);
      expect(inSummary(incomplete), findsNothing);
      expect(inSummary('350 kcal'), findsOneWidget);
    });

    testWidgets('energy is named in kJ for a kJ user', (tester) async {
      await openBuilder(tester, [_pasta, _sauce], energyUnit: EnergyUnit.kJ);

      expect(inRow('sauce', l10nEn.energyInUnitLabel('kJ')), findsOneWidget);
      expect(inSummary(l10nEn.energyInUnitLabel('kJ')), findsOneWidget);
      expect(find.textContaining('kcal'), findsNothing);
    });

    testWidgets('energy is shown in Wh for a Wh user', (tester) async {
      await openBuilder(tester, [_pasta], energyUnit: EnergyUnit.wh);

      // 350 kcal is 406.8 Wh.
      expect(inSummary('407 Wh'), findsOneWidget);
      expect(find.textContaining('kcal'), findsNothing);
    });

    testWidgets('a screen reader hears it with the food', (tester) async {
      final semantics = tester.ensureSemantics();
      await openBuilder(tester, [_pasta, _sauce]);

      expect(tester.getSemantics(find.text('sauce')).label, contains(all));
      expect(
        tester.getSemantics(find.text('pasta')).label,
        isNot(contains(anyMissing)),
      );
      expect(
        find.bySemanticsLabel(RegExp(RegExp.escape(incomplete))),
        findsWidgets,
      );
      semantics.dispose();
    });

    testWidgets('is saved with the numbers it had', (tester) async {
      final before = _recipe([_pasta, _sauce]);
      await openBuilder(tester, [_pasta, _sauce]);
      await tester.tap(find.text(l10nEn.recipeSaveLabel));
      await tester.pumpAndSettle();

      final saved = recipes.stored!;
      expect(saved.totalWeightG, 400);
      expect(
        saved.aggregatedNutrimentsPer100,
        before.aggregatedNutrimentsPer100,
      );
      expect(saved.aggregatedNutrimentsPer100.energyKcal100, 175);
      expect(saved.toMealEntity().missingRequiredNutrients, isEmpty);
    });
  });

  group('on the recipe page', () {
    testWidgets('a stored recipe keeps its numbers and is marked', (
      tester,
    ) async {
      await openDetail(tester, _recipe([_pasta, _sauce]));

      expect(inRow('sauce', '200 g · —'), findsOneWidget);
      expect(inRow('sauce', all), findsOneWidget);
      expect(inSummary('175 kcal'), findsOneWidget);
      expect(inSummary(incomplete), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, l10nEn.recipeLogCtaLabel),
            )
            .onPressed,
        isNotNull,
      );
    });

    testWidgets('a stored number is shown even if no food has it now', (
      tester,
    ) async {
      final recipe = _recipe([
        _sauce,
      ]).copyWith(aggregatedNutrimentsPer100: _pasta.snapshotMeal.nutriments);
      await openDetail(tester, recipe);

      expect(inSummary('350 kcal'), findsOneWidget);
      expect(inSummary('—'), findsNothing);
      expect(inSummary(incomplete), findsOneWidget);
    });

    testWidgets('a complete recipe is not marked', (tester) async {
      await openDetail(tester, _recipe([_pasta, _water]));

      expect(find.textContaining(anyMissing), findsNothing);
      expect(find.textContaining('—'), findsNothing);
      expect(find.text(incomplete), findsNothing);
    });
  });

  for (final builder in [true, false]) {
    testWidgets('fits 320 px in German at twice the text size '
        '(${builder ? 'builder' : 'recipe page'})', (tester) async {
      final recipe = _recipe([_pasta, _sauce]);
      recipes.stored = recipe;
      await pump(
        tester,
        builder ? const RecipeBuilderScreen() : const RecipeDetailScreen(),
        builder
            ? RecipeBuilderArguments(existing: recipe)
            : const RecipeDetailArguments(recipeId: 'r'),
        locale: const Locale('de'),
        width: 320,
        textScale: 2,
      );

      expect(tester.takeException(), isNull);
      final marks = find.textContaining('Kohlenhydrate, Fett, Protein');
      expect(marks, findsNWidgets(2));
      for (final mark in marks.evaluate()) {
        final box = mark.renderObject! as RenderBox;
        expect(box.localToGlobal(Offset.zero).dx, greaterThanOrEqualTo(0));
        expect(
          box.localToGlobal(Offset(box.size.width, 0)).dx,
          lessThanOrEqualTo(320),
        );
      }
    });
  }
}

class _Recipes implements RecipeRepository {
  RecipeEntity? stored;

  @override
  RecipeEntity? getRecipeById(String id) => stored;

  @override
  Future<void> saveRecipe(RecipeEntity recipe) async =>
      stored = RecipeEntity.fromDBO(recipe.toDBO());

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _Favourites implements FavouriteMealRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _PhotoUsage extends Fake implements MealPhotoUsageDataSource {}
