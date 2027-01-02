import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/json_recipe_importer.dart';
import 'package:opennutritracker/core/utils/schema_org_recipe_parser.dart';

// #503. Hand-written samples in the shapes the tools were checked to write:
// Nextcloud Cookbook (one Recipe object), RecipeSage ({"recipes": [...]}),
// a web page's @graph, and Mealie's own JSON.

const _nextcloud = '''
{
  "@context": "http://schema.org",
  "@type": "Recipe",
  "name": "Baked bananas",
  "description": "Quick dessert",
  "image": "http://example.com/image.jpg",
  "recipeYield": 4,
  "recipeIngredient": ["100g ripe bananas", "2 EL Olivenöl"],
  "recipeInstructions": ["Peel the bananas"],
  "nutrition": {
    "@type": "NutritionInformation",
    "calories": "650 kcal",
    "carbohydrateContent": "300 g",
    "fatContent": "45 g",
    "proteinContent": "80 g",
    "fiberContent": "500 mg",
    "servingSize": "One plate (350 g)"
  }
}
''';

const _recipeSage = '''
{"recipes": [
  {"@context": "http://schema.org", "@type": "Recipe", "name": "Soup",
   "recipeYield": ["6", "6 bowls"], "recipeIngredient": ["1 cup lentils", null]},
  {"@context": "http://schema.org", "@type": "Recipe", "name": "Bread",
   "recipeYield": "1 loaf", "recipeIngredient": ["500 g flour"], "nutrition": []}
]}
''';

const _graph = '''
{"@context": "https://schema.org", "@graph": [
  {"@type": "WebSite", "name": "My blog"},
  {"@type": ["Recipe", "NewsArticle"], "name": "Salad",
   "recipeYield": "4-6 servings", "recipeIngredient": "1 lettuce\\n2 tomatoes"}
]}
''';

const _mealie = '''
{
  "id": "x", "slug": "pancakes", "name": "Pancakes",
  "recipeServings": 3.0, "recipeYield": "12 pancakes",
  "recipeIngredient": [
    {"title": "Batter", "quantity": 0, "unit": null, "food": null, "note": ""},
    {"quantity": 1.5, "unit": {"name": "cup"}, "food": {"name": "flour"},
     "note": "sifted", "display": "1 ¹/₂ cups flour sifted"},
    {"quantity": 1.0, "unit": null, "food": null, "note": "200 ml milk"},
    {"quantity": 2.0, "unit": null, "food": null, "note": "eggs"},
    {"quantity": 0.3333333, "unit": "teaspoon", "food": {"name": "salt"}}
  ],
  "nutrition": {"calories": "240", "fatContent": "", "proteinContent": null}
}
''';

RecipeFileContent _parse(String json) => SchemaOrgRecipeParser.parse(json)!;

SchemaOrgRecipe _withFields(Map<String, Object?> fields) => _parse(
  jsonEncode({
    '@type': 'Recipe',
    'name': 'X',
    'recipeIngredient': ['1 egg'],
    ...fields,
  }),
).recipes.single;

SourceNutrition? _nutrition(Map<String, Object?> fields) =>
    _withFields({'nutrition': fields}).nutrition;

void main() {
  group('supported shapes', () {
    test('one schema.org Recipe', () {
      final recipe = _parse(_nextcloud).recipes.single;

      expect(recipe.name, 'Baked bananas');
      expect(recipe.description, 'Quick dessert');
      expect(recipe.servings, 4);
      expect(recipe.ingredients, ['100g ripe bananas', '2 EL Olivenöl']);
      expect(recipe.nutrition!.kcal, 650);
      expect(recipe.nutrition!.carbs, 300);
      expect(recipe.nutrition!.fiber, 0.5);
      expect(recipe.nutrition!.sugars, isNull);
      expect(recipe.nutrition!.servingWeight, 350);
    });

    test('RecipeSage export with several recipes', () {
      final content = _parse(_recipeSage);

      expect(content.recipes.map((r) => r.name), ['Soup', 'Bread']);
      expect(content.recipes.first.servings, 6);
      expect(content.recipes.first.ingredients, ['1 cup lentils']);
      expect(content.recipes.last.servings, 1);
      expect(content.recipes.last.yieldText, '1 loaf');
      expect(content.recipes.last.nutrition, isNull);
      expect(content.problems, isEmpty);
    });

    test('@graph beside other page data', () {
      final content = _parse(_graph);

      expect(content.problems, isEmpty);
      expect(content.recipes.single.ingredients, ['1 lettuce', '2 tomatoes']);
      // Not one number, so nothing is prefilled.
      expect(content.recipes.single.servings, isNull);
      expect(content.recipes.single.yieldText, '4-6 servings');
    });

    test('Mealie JSON with ingredient objects', () {
      final recipe = _parse(_mealie).recipes.single;

      expect(recipe.servings, 3);
      expect(recipe.yieldText, '12 pancakes');
      expect(recipe.ingredients, [
        '1.5 cup flour, sifted',
        '200 ml milk',
        '2 eggs',
        '0.3333 teaspoon salt',
      ]);
      expect(recipe.nutrition!.kcal, 240);
      expect(recipe.nutrition!.fat, isNull);
    });

    test('a plain list and full type URLs', () {
      final content = _parse(
        '[{"@type": "https://schema.org/Recipe", "name": "A",'
        ' "recipeIngredient": ["1 egg"]}]',
      );
      expect(content.recipes.single.name, 'A');
    });
  });

  group('ingredient text', () {
    List<String> read(Object raw) =>
        _withFields({'recipeIngredient': raw}).ingredients;

    test('one text for all of them loses none', () {
      expect(read('200 g flour, 1,5 dl milk; 2 eggs (large, brown)'), [
        '200 g flour',
        '1,5 dl milk',
        '2 eggs (large, brown)',
      ]);
      expect(read('200 g flour, sifted\n\n2 eggs'), [
        '200 g flour, sifted',
        '2 eggs',
      ]);
    });

    test('a huge text without line breaks is refused quickly', () {
      final watch = Stopwatch()..start();
      final content = _parse(
        jsonEncode({
          '@type': 'Recipe',
          'name': 'X',
          'recipeIngredient': '(,a,' * 500000,
        }),
      );
      expect(
        content.problems.single.kind,
        RecipeFileProblemKind.tooManyIngredients,
      );
      expect(watch.elapsed, lessThan(const Duration(seconds: 20)));
    });

    test('headings are no ingredients', () {
      expect(read(['Für den Teig:', '2 eggs', 'Salt: 1 pinch', 'For 2:']), [
        '2 eggs',
        'Salt: 1 pinch',
        'For 2:',
      ]);
    });

    test('Mealie quantities keep their decimals', () {
      String mealie(num quantity) => read([
        {
          'quantity': quantity,
          'unit': {'name': 'kg'},
          'food': {'name': 'butter'},
        },
      ]).single;
      expect(mealie(0.125), '0.125 kg butter');
      expect(mealie(0.005), '0.005 kg butter');
      expect(mealie(10), '10 kg butter');
    });

    test('a Mealie recipe used as an ingredient keeps its name', () {
      // Mealie's own `display` leaves the name out.
      const sauce = {'name': 'Berry sauce', 'recipeIngredient': <Object>[]};
      expect(
        read([
          {'quantity': 2.0, 'referencedRecipe': sauce, 'display': '2'},
        ]).single,
        '2 Berry sauce',
      );
      expect(
        read([
          {
            'quantity': 1.0,
            'unit': {'name': 'cup'},
            'food': null,
            'referencedRecipe': sauce,
            'note': 'warm',
          },
        ]).single,
        '1 cup Berry sauce, warm',
      );
    });

    group('Mealie before 3.1', () {
      String line(Map<String, Object?> ingredient, {Object? settings}) =>
          _parse(
            jsonEncode({
              'name': 'X',
              'settings': settings,
              'recipeIngredient': [ingredient],
            }),
          ).recipes.single.ingredients.single;

      Map<String, Object?> split(
        num? quantity,
        String? unit,
        String? food, [
        String note = '',
      ]) => {
        'quantity': quantity,
        'unit': unit == null ? null : {'name': unit},
        'food': food == null ? null : {'name': food},
        'note': note,
      };

      final amountsOff = [
        // Stored with every ingredient that has no amount.
        (split(1, null, null, 'Salt and pepper'), 'Salt and pepper'),
        (split(1, 'g', 'salt'), 'salt'),
        (split(1, 'g', null, '200 g butter'), '200 g butter'),
        (split(1, null, 'onion', 'chopped'), 'onion, chopped'),
        (split(1, 'ml', 'oil', 'boiled'), 'oil, boiled'),
        // The whole line, typed after the food was set.
        (split(1, 'g', 'salt', '5 g sea Salt'), '5 g sea Salt'),
        // Somebody entered these.
        (split(2, null, null, 'eggs'), '2 eggs'),
        (split(0.5, null, null, 'lemon'), '0.5 lemon'),
        (split(200, 'g', 'flour', 'sifted'), '200 g flour, sifted'),
        (split(2, null, null, '3 eggs'), '3 eggs'),
        (split(null, null, 'salt'), 'salt'),
        (split(0, null, null, 'Salt'), 'Salt'),
      ];

      test('with amounts off drops the 1 that means nothing', () {
        for (final (ingredient, text) in amountsOff) {
          expect(
            line(ingredient, settings: {'disableAmount': true}),
            text,
            reason: '$ingredient',
          );
        }
      });

      test('without settings says so beside each ingredient', () {
        for (final (ingredient, text) in amountsOff) {
          for (final settings in [null, <String, Object?>{}]) {
            expect(
              line({...ingredient, 'disableAmount': true}, settings: settings),
              text,
              reason: '$ingredient',
            );
          }
        }
      });

      test('with amounts on keeps the 1', () {
        for (final (ingredient, text) in [
          (split(1, 'g', 'salt'), '1 g salt'),
          (split(1, null, null, 'egg'), '1 egg'),
          (split(1, null, 'onion', 'chopped'), '1 onion, chopped'),
        ]) {
          for (final flag in [null, false, 'yes']) {
            expect(line({...ingredient, 'disableAmount': flag}), text);
          }
          // Mealie itself goes by the recipe's setting, not the ingredient's.
          expect(
            line(
              {...ingredient, 'disableAmount': true},
              settings: {'disableAmount': false},
            ),
            text,
          );
        }
      });
    });

    test('a fraction in a Mealie note is the amount', () {
      expect(
        read([
          {'quantity': 1, 'note': '⅜ cup sugar'},
        ]),
        ['⅜ cup sugar'],
      );
    });

    test('HTML entities are decoded once, broken ones do no harm', () {
      expect(
        read([
          '1&frac12; cups K&auml;se',
          '1&#189; cups',
          '1 M&amp;M',
          '&amp;frac12; x',
          '1 egg&#xD800;&#x110000;&nope;',
        ]),
        ['1½ cups Käse', '1½ cups', '1 M&M', '&frac12; x', '1 egg&nope;'],
      );
    });
  });

  test('servings are only filled in when there is one number', () {
    int? servings(Object raw) => _withFields({'recipeYield': raw}).servings;
    expect(servings(['24 cookies', '4 servings']), isNull);
    expect(servings(['6', '24 cookies']), 6);
    expect(servings('4 servings'), 4);
  });

  test('a yield is no serving count when Mealie says there is none', () {
    for (final unset in [0, 0.0, 2.5, -1, 5000, 'x']) {
      final recipe = _withFields({
        'recipeServings': unset,
        'recipeYield': '12 cookies',
      });
      expect(recipe.servings, isNull, reason: '$unset');
      expect(recipe.yieldText, '12 cookies');
    }
    final bare = _withFields({'recipeServings': 0, 'recipeYield': null});
    expect((bare.servings, bare.yieldText), (null, null));

    // Mealie before 2.3 has only the text.
    for (final old in [
      <String, Object?>{},
      {'recipeServings': null},
    ]) {
      final recipe = _withFields({...old, 'recipeYield': '4 servings'});
      expect(recipe.servings, 4);
    }
  });

  group('not for this parser', () {
    test("the app's own recipe JSON is left to its own importer", () {
      expect(
        SchemaOrgRecipeParser.parse(JsonRecipeImporter.sampleJson()),
        isNull,
      );
    });

    for (final content in ['', '{', 'null', '[]', '3', '{"recipes": 1}']) {
      test('"$content" holds no recipe', () {
        expect(SchemaOrgRecipeParser.parse(content), isNull);
      });
    }
  });

  group('damaged entries', () {
    test('each is reported and the good one survives', () {
      final content = _parse('''
[
  {"@type": "Recipe", "recipeIngredient": ["1 egg"]},
  "text",
  {"@type": "Recipe", "name": "Empty", "recipeIngredient": []},
  {"@type": "Recipe", "name": "Odd", "recipeIngredient": 5},
  {"@type": "Recipe", "name": "Good", "recipeIngredient": ["1 egg"]}
]''');

      expect(content.recipes.single.name, 'Good');
      expect(content.problems.map((p) => (p.kind, p.entry, p.name)), [
        (RecipeFileProblemKind.missingName, 1, null),
        (RecipeFileProblemKind.notARecipe, 2, null),
        (RecipeFileProblemKind.noIngredients, 3, 'Empty'),
        (RecipeFileProblemKind.noIngredients, 4, 'Odd'),
      ]);
    });

    test('an unreadable ingredient stays visible as an empty line', () {
      final recipe = _withFields({
        'recipeIngredient': [
          7,
          ['1 egg'],
          {'x': 1},
          '1 egg',
        ],
      });
      expect(recipe.ingredients, ['', '', '', '1 egg']);
    });

    test('odd field types never throw', () {
      final recipe = _withFields({
        'description': {'a': 1},
        'recipeYield': {'b': true},
        'nutrition': 'lots',
      });
      expect(recipe.description, isNull);
      expect(recipe.servings, isNull);
      expect(recipe.nutrition, isNull);
    });

    test('lone surrogates and control characters are dropped', () {
      final content = _parse(
        r'{"@type":"Recipe","name":"A\ud800\u0007B",'
        r'"recipeIngredient":["1\negg"]}',
      );
      expect(content.recipes.single.name, 'AB');
      expect(content.recipes.single.ingredients, ['1 egg']);
    });

    test('deep nesting is not followed', () {
      final deep = '${'[' * 5000}1${']' * 5000}';
      expect(SchemaOrgRecipeParser.parse(deep), isNull);
      expect(
        _parse(
          '{"@type":"Recipe","name":"A","recipeIngredient":[$deep]}',
        ).recipes.single.ingredients,
        [''],
      );
    });
  });

  group('limits', () {
    test('long text is cut and marked', () {
      final recipe = _withFields({'name': 'a' * 5000});
      expect(recipe.name.length, 200);
      expect(recipe.name, endsWith('…'));
    });

    test('too many ingredients', () {
      final content = _parse(
        jsonEncode({
          '@type': 'Recipe',
          'name': 'X',
          'recipeIngredient': List.filled(101, '1 egg'),
        }),
      );
      expect(content.recipes, isEmpty);
      expect(
        content.problems.single.kind,
        RecipeFileProblemKind.tooManyIngredients,
      );
    });

    test('too many recipes', () {
      final content = _parse(
        jsonEncode(
          List.filled(2001, {
            '@type': 'Recipe',
            'name': 'X',
            'recipeIngredient': ['1 egg'],
          }),
        ),
      );
      expect(content.recipes, isEmpty);
      expect(
        content.problems.single.kind,
        RecipeFileProblemKind.tooManyRecipes,
      );
    });

    test('damaged entries do not make an endless list of problems', () {
      final content = _parse(
        jsonEncode([
          {
            '@type': 'Recipe',
            'name': 'X',
            'recipeIngredient': ['1 egg'],
          },
          ...List.filled(5000, 0),
        ]),
      );
      expect(content.problems, hasLength(1));
    });
  });

  group('nutrition', () {
    final energy = <Object?, double?>{
      '240 calories': 240,
      240: 240,
      '1,240 kcal': 1240,
      '1 240 kcal': 1240,
      '1\u00a0240 kcal': 1240,
      // 1240 in German, 1.24 in English.
      '1.240 kcal': null,
      1.24: 1.24,
      '119.533 kcal': 119.533,
      '250 kcal per 100 g': null,
      '250 kcal/100g': null,
      '180,5 kcal': 180.5,
      '240 kcal (1004 kJ)': 240,
      '0 kcal': null,
      '-5 kcal': null,
      'about 200': null,
      '200 per slice': null,
      '99999999 kcal': null,
      '': null,
      null: null,
    };
    energy.forEach((raw, expected) {
      test('calories "$raw"', () {
        expect(_nutrition({'calories': raw})?.kcal, expected);
      });
    });

    test('kilojoules are converted', () {
      expect(_nutrition({'calories': '1004 kJ'})!.kcal, closeTo(240, 0.1));
    });

    test('a serving weight that could mean two things is left out', () {
      double? weight(String size) =>
          _nutrition({'calories': '240', 'servingSize': size})!.servingWeight;
      expect(weight('1 bowl (350 g)'), 350);
      expect(weight('1 350 g'), isNull);
      expect(weight('1,200 g'), isNull);
      expect(weight('1.200 g'), isNull);
      expect(weight('87.5 g'), 87.5);
    });

    test('a gram figure that could mean two things is left out', () {
      final nutrition = _nutrition({
        'calories': '240',
        'fatContent': '1,234 g',
        'proteinContent': '12 %',
        'carbohydrateContent': '9 grams',
      })!;
      expect(nutrition.fat, isNull);
      expect(nutrition.protein, isNull);
      expect(nutrition.carbs, 9);
    });
  });

  test('the id follows name and ingredients only', () {
    final id = _withFields({}).contentId;
    expect(_withFields({'description': 'new'}).contentId, id);
    expect(_withFields({'name': 'Y'}).contentId, isNot(id));
    expect(
      _withFields({
        'recipeIngredient': ['2 eggs'],
      }).contentId,
      isNot(id),
    );
  });
}
