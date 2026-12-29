import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/utils/csv_recipe_importer.dart';
import 'package:opennutritracker/core/utils/json_recipe_importer.dart';

typedef _Row = ({String name, Object amount, String unit});
typedef _Parsed = ({List<RecipeEntity> recipes, List<String> errors});

/// One recipe "Mix" from [rows], every ingredient with 200 kcal per 100 g.
_Parsed _json(List<_Row> rows) {
  final ingredients = [
    for (final r in rows)
      '{"name": "${r.name}", "amount": ${r.amount}, "unit": "${r.unit}", '
          '"kcalPer100": 200}',
  ];
  final result = JsonRecipeImporter.parse(
    '{"name": "Mix", "ingredients": [${ingredients.join(',')}]}',
  );
  return (
    recipes: [for (final r in result.recipes) r.recipe],
    errors: result.errors,
  );
}

_Parsed _csv(List<_Row> rows) {
  final result = CsvRecipeImporter.parse(
    [
      'recipe_name,ingredient_name,ingredient_amount,ingredient_unit,'
          'ingredient_kcal_100',
      for (final r in rows) 'Mix,${r.name},${r.amount},${r.unit},200',
    ].join('\n'),
  );
  return (
    recipes: [for (final r in result.recipes) r.recipe],
    errors: result.errors,
  );
}

const _units = 'Use a unit like g, kg, oz, lb, ml or l.';

void main() {
  for (final (format, parse) in [('JSON', _json), ('CSV', _csv)]) {
    group('$format recipe import', () {
      // pasted amount and unit, stored amount and unit, weight in g
      for (final (amount, unit, storedAmount, storedUnit, weightG) in [
        // What the app writes and offers itself, unchanged.
        (150, 'g', 150, 'g', 150),
        (2, 'kg', 2, 'kg', 2000),
        (500, 'mg', 500, 'mg', 0.5),
        (4, 'oz', 4, 'oz', 113.39809),
        (15, 'ml', 15, 'ml', 15),
        (3, 'cl', 3, 'cl', 30),
        (2, 'dl', 2, 'dl', 200),
        (2, 'l', 2, 'l', 2000),
        (2, 'fl.oz', 2, 'fl.oz', 59.1470),
        (2, 'fl oz', 2, 'fl oz', 59.1470),
        (80, 'g/ml', 80, 'g/ml', 80),
        (80, 'gml', 80, 'gml', 80),
        // The same in another case.
        (150, 'G', 150, 'g', 150),
        (2, 'KG', 2, 'kg', 2000),
        (5, 'MG', 5, 'mg', 0.005),
        (250, 'mL', 250, 'ml', 250),
        (2, 'L', 2, 'l', 2000),
        (4, 'Oz', 4, 'oz', 113.39809),
        // A known weight under a name the app does not use.
        (2, 'lb', 907.18, 'g', 907.18474),
        (2, 'LB', 907.18, 'g', 907.18474),
        (1, 'pounds', 453.59, 'g', 453.59237),
        (200, 'grams', 200, 'g', 200),
        (2, 'liters', 2000, 'ml', 2000),
        (2, 'fl. oz.', 59.15, 'ml', 59.1470),
        // Two decimals would double this one.
        (5, 'milligrams', 0.005, 'g', 0.005),
      ]) {
        test('takes $amount $unit as $weightG g', () {
          final result = parse([(name: 'Food', amount: amount, unit: unit)]);

          expect(result.errors, isEmpty);
          final recipe = result.recipes.single;
          final ingredient = recipe.ingredients.single;
          expect(ingredient.unit, storedUnit);
          expect(ingredient.amount, closeTo(storedAmount, 1e-9));
          expect(ingredient.convertedAmountG, closeTo(weightG, 1e-3));
          expect(ingredient.convertedAmountG, greaterThan(0));
          expect(recipe.totalWeightG, ingredient.convertedAmountG);
          expect(
            recipe.aggregatedNutrimentsPer100.energyKcal100,
            closeTo(200, 1e-6),
          );
        });
      }

      for (final unit in [
        'cup',
        'tbsp',
        'piece',
        'serving',
        'Serving',
        'CUP',
        'handful',
        '?',
      ]) {
        test('reports "$unit" instead of storing 0 g', () {
          final result = parse([(name: 'Food', amount: 2, unit: unit)]);

          expect(result.recipes, isEmpty);
          expect(result.errors, [
            format == 'JSON'
                ? 'Recipe 1 (Mix) ingredient 1 (Food): '
                      '"unit" "$unit" has no known weight. $_units'
                : 'Row 2: ingredient_unit "$unit" has no known weight. $_units',
          ]);
        });
      }

      test('treats a recipe with one unknown unit like one with a missing '
          'amount', () {
        const flour = (name: 'Flour', amount: 200, unit: 'g');
        const egg = (name: 'Egg', amount: 2, unit: 'piece');
        const noAmount = (name: 'Egg', amount: 0, unit: 'g');

        final unknownUnit = parse([flour, egg]);
        final missingAmount = parse([flour, noAmount]);

        List<List<String?>> names(_Parsed p) => [
          for (final r in p.recipes)
            [for (final i in r.ingredients) i.snapshotMeal.name],
        ];
        expect(unknownUnit.errors, hasLength(1));
        expect(missingAmount.errors, hasLength(1));
        expect(names(unknownUnit), names(missingAmount));
        expect(
          names(unknownUnit),
          format == 'JSON'
              ? isEmpty
              : [
                  ['Flour'],
                ],
        );
      });

      test('imports nothing when every unit is unknown', () {
        final result = parse([
          (name: 'Egg', amount: 2, unit: 'piece'),
          (name: 'Milk', amount: 1, unit: 'cup'),
          (name: 'Oil', amount: 1, unit: 'tbsp'),
        ]);

        expect(result.recipes, isEmpty);
        // The JSON import stops at a recipe's first mistake.
        expect(result.errors, hasLength(format == 'JSON' ? 1 : 3));
      });
    });
  }

  test('JSON: a recipe with an unknown unit does not stop the others', () {
    final result = JsonRecipeImporter.parse('''[
  {"name": "Bad", "totalWeight": 500, "ingredients": [
    {"name": "Egg", "amount": 2, "unit": "piece", "kcalPer100": 155}]},
  {"name": "Good", "ingredients": [
    {"name": "Flour", "amount": 1, "unit": "lb", "kcalPer100": 340}]}
]''');

    expect(result.recipes.single.recipe.name, 'Good');
    expect(result.errors.single, startsWith('Recipe 1 (Bad) ingredient 1'));
  });

  test('CSV: a given total weight does not hide an unknown unit', () {
    final result = CsvRecipeImporter.parse(
      'recipe_name,recipe_total_weight_g,ingredient_name,ingredient_amount,'
      'ingredient_unit,ingredient_kcal_100\n'
      'Mix,500,Egg,2,piece,155\n',
    );

    expect(result.recipes, isEmpty);
    expect(result.errors, hasLength(1));
  });

  test('CSV: a first row that cannot be weighed still sets up the recipe', () {
    final result = CsvRecipeImporter.parse(
      'recipe_name,recipe_description,recipe_servings,recipe_total_weight_g,'
      'recipe_tags,ingredient_name,ingredient_amount,ingredient_unit,'
      'ingredient_kcal_100\n'
      'Cake,Classic,8,1500,dessert,Egg,2,piece,155\n'
      'Cake,,,,,Flour,200,g,340',
    );

    expect(result.errors, hasLength(1));
    final recipe = result.recipes.single.recipe;
    expect(recipe.ingredients.single.snapshotMeal.name, 'Flour');
    expect(recipe.description, 'Classic');
    expect(recipe.servingsCount, 8);
    expect(recipe.tags, ['dessert']);
    expect(recipe.totalWeightG, 1500);
  });

  test('the sample files import without an error', () {
    expect(
      JsonRecipeImporter.parse(JsonRecipeImporter.sampleJson()).errors,
      [],
    );
    expect(CsvRecipeImporter.parse(CsvRecipeImporter.sampleCsv()).errors, []);
  });
}
