import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/usecase/compute_recipe_nutrition_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/save_recipe_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/settings/domain/usecase/download_sample_csv_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/download_sample_json_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/export_data_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_data_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_meals_csv_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_meals_json_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_recipes_csv_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_recipes_json_usecase.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/export_import_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/import_custom_food_data_dialog.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../../helpers/picked_file.dart';
import '../../../../helpers/test_l10n.dart';

class _Recipes extends Fake implements RecipeRepository {
  final saved = <RecipeEntity>[];

  @override
  Future<void> saveRecipe(RecipeEntity recipe) async => saved.add(recipe);
}

class _Export extends Fake implements ExportDataUsecase {}

class _Import extends Fake implements ImportDataUsecase {}

class _MealsCsv extends Fake implements ImportMealsCsvUsecase {}

class _MealsJson extends Fake implements ImportMealsJsonUsecase {}

class _SampleCsv extends Fake implements DownloadSampleCsvUsecase {}

class _SampleJson extends Fake implements DownloadSampleJsonUsecase {}

class _Settings extends Fake implements SettingsBloc {}

const _header =
    'recipe_name,ingredient_name,ingredient_amount,ingredient_unit,'
    'ingredient_kcal_100';

/// What the import dialog says about a recipe file with units that have no
/// known weight. Such a file used to import as a full success with 0 kcal.
void main() {
  late Directory dir;
  late _Recipes recipes;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('ont_recipe_units_');
    recipes = _Recipes();
  });

  tearDown(() async {
    await locator.reset();
    dir.deleteSync(recursive: true);
  });

  Future<void> import(
    WidgetTester tester,
    String content, {
    required bool json,
  }) async {
    final file = File('${dir.path}/recipes')..writeAsStringSync(content);
    final save = SaveRecipeUseCase(recipes, ComputeRecipeNutritionUseCase());
    Future<PickedFile> pick() async => PickedFile('recipes', file.uri);
    locator.registerSingleton(
      ExportImportBloc(
        _Export(),
        _Import(),
        _MealsCsv(),
        ImportRecipesCsvUsecase(save, pickFile: pick),
        _SampleCsv(),
        _SampleJson(),
        _MealsJson(),
        ImportRecipesJsonUsecase(save, pickFile: pick),
        _Settings(),
      ),
    );
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: [Locale('en')],
        home: Scaffold(body: ImportCustomFoodDataDialog()),
      ),
    );
    if (json) {
      await tester.tap(find.text('JSON'));
      await tester.pumpAndSettle();
    }
    await tester.tap(
      find.text(
        json ? l10nEn.importRecipesJsonAction : l10nEn.importRecipesCsvAction,
      ),
    );
    await tester.pump();
    // The import reads a real file, which only runs outside the fake clock.
    for (var i = 0; i < 100; i++) {
      if (find.byType(LinearProgressIndicator).evaluate().isEmpty) break;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(find.byType(LinearProgressIndicator), findsNothing);
  }

  testWidgets('JSON: names the ingredient and its unit, and still imports the '
      'other recipe', (tester) async {
    await import(tester, json: true, '''[
  {"name": "Cake", "ingredients": [
    {"name": "Flour", "amount": 200, "unit": "g", "kcalPer100": 340},
    {"name": "Egg", "amount": 2, "unit": "piece", "kcalPer100": 155}]},
  {"name": "Bread", "ingredients": [
    {"name": "Flour", "amount": 1, "unit": "lb", "kcalPer100": 340}]}
]''');

    expect(find.text(l10nEn.csvImportPartialLabel(1, 1)), findsOneWidget);
    expect(find.text(l10nEn.csvImportSuccessLabel(1)), findsNothing);
    expect(
      find.text(
        'Recipe 1 (Cake) ingredient 2 (Egg): "unit" "piece" has no known '
        'weight. Use a unit like g, kg, oz, lb, ml or l.',
      ),
      findsOneWidget,
    );
    expect(recipes.saved.single.name, 'Bread');
    expect(recipes.saved.single.totalWeightG, closeTo(453.59, 0.01));
  });

  testWidgets('JSON: says why when no recipe could be imported', (
    tester,
  ) async {
    await import(tester, json: true, '''{"name": "Tea", "ingredients": [
  {"name": "Milk", "amount": 1, "unit": "cup", "kcalPer100": 64}]}''');

    expect(
      find.text(
        'Recipe 1 (Tea) ingredient 1 (Milk): "unit" "cup" has no known '
        'weight. Use a unit like g, kg, oz, lb, ml or l.',
      ),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.check_circle), findsNothing);
    expect(recipes.saved, isEmpty);
  });

  testWidgets('CSV: counts the skipped row, as for a missing amount', (
    tester,
  ) async {
    await import(
      tester,
      json: false,
      '$_header\nCake,Flour,200,G,340\nCake,Egg,2,piece,155\n',
    );

    expect(find.text(l10nEn.csvImportPartialLabel(1, 1)), findsOneWidget);
    expect(recipes.saved.single.ingredients.single.convertedAmountG, 200);
  });

  testWidgets('CSV: counts every row when all units are unknown', (
    tester,
  ) async {
    await import(
      tester,
      json: false,
      '$_header\nCake,Egg,2,piece,155\nCake,Milk,1,cup,64\n',
    );

    expect(find.text(l10nEn.csvImportPartialLabel(0, 2)), findsOneWidget);
    expect(recipes.saved, isEmpty);
  });
}
