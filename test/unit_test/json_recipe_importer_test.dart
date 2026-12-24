import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/json_recipe_importer.dart';

// #1139: a JSON recipe carrying an explicit `totalWeight` lost that override
// on save, because the JSON import use case called SaveRecipeUseCase without
// passing `totalWeightOverridden`. The importer now hands each recipe back
// wrapped in `ImportedRecipe`, so the use case can tell save whether the
// original JSON supplied a total weight or not.

void main() {
  group('JsonRecipeImporter.parse totalWeight override flag', () {
    test('sets totalWeightOverridden when the JSON supplies totalWeight', () {
      const json = '''{
  "name": "Vanilla Cake",
  "totalWeight": 1500,
  "ingredients": [
    {"name": "Flour", "amount": 200, "unit": "g", "kcalPer100": 340}
  ]
}''';

      final result = JsonRecipeImporter.parse(json);

      expect(result.errors, isEmpty);
      expect(result.recipes, hasLength(1));
      expect(result.recipes.single.totalWeightOverridden, isTrue);
      expect(result.recipes.single.recipe.name, 'Vanilla Cake');
    });

    test('leaves totalWeightOverridden false when totalWeight is absent', () {
      const json = '''{
  "name": "Smoothie",
  "ingredients": [
    {"name": "Banana", "amount": 300, "unit": "g", "kcalPer100": 89}
  ]
}''';

      final result = JsonRecipeImporter.parse(json);

      expect(result.errors, isEmpty);
      expect(result.recipes.single.totalWeightOverridden, isFalse);
    });

    test('rejects a non-positive totalWeight instead of persisting it', () {
      const json = '''[
  {
    "name": "Zero",
    "totalWeight": 0,
    "ingredients": [
      {"name": "Flour", "amount": 200, "unit": "g", "kcalPer100": 340}
    ]
  },
  {
    "name": "Negative",
    "totalWeight": -100,
    "ingredients": [
      {"name": "Flour", "amount": 200, "unit": "g", "kcalPer100": 340}
    ]
  },
  {
    "name": "NaN",
    "totalWeight": "NaN",
    "ingredients": [
      {"name": "Flour", "amount": 200, "unit": "g", "kcalPer100": 340}
    ]
  }
]''';

      final result = JsonRecipeImporter.parse(json);

      expect(result.recipes, isEmpty);
      expect(result.errors, hasLength(3));
      for (final message in result.errors) {
        expect(message, contains('"totalWeight" must be a positive finite number'));
      }
    });

    test('sets the flag per recipe when a batch mixes both shapes', () {
      const json = '''[
  {
    "name": "Cake",
    "totalWeight": 1500,
    "ingredients": [
      {"name": "Flour", "amount": 200, "unit": "g", "kcalPer100": 340}
    ]
  },
  {
    "name": "Smoothie",
    "ingredients": [
      {"name": "Banana", "amount": 300, "unit": "g", "kcalPer100": 89}
    ]
  }
]''';

      final result = JsonRecipeImporter.parse(json);

      expect(result.recipes, hasLength(2));
      final byName = {for (final r in result.recipes) r.recipe.name: r};
      expect(byName['Cake']!.totalWeightOverridden, isTrue);
      expect(byName['Smoothie']!.totalWeightOverridden, isFalse);
    });
  });

  group('JsonRecipeImporter.parse imageUrl (#1140)', () {
    ImportedRecipe parseWith(String field) {
      final result = JsonRecipeImporter.parse('''{
  "name": "Cake",$field
  "ingredients": [
    {"name": "Flour", "amount": 200, "unit": "g", "kcalPer100": 340}
  ]
}''');
      // Whatever the link looks like, the recipe itself is never rejected.
      expect(result.errors, isEmpty);
      return result.recipes.single;
    }

    test('hands an https link on without touching the recipe', () {
      final it = parseWith('"imageUrl": "https://example.com/cake.jpg",');
      expect(it.photoUrl, Uri.parse('https://example.com/cake.jpg'));
      expect(it.photoUrlInvalid, isFalse);
      expect(it.recipe.imagePath, isNull);
    });

    for (final field in [
      '',
      '"imageUrl": null,',
      '"imageUrl": "",',
      '"imageUrl": "  ",',
    ]) {
      test('no link, and no complaint: [$field]', () {
        final it = parseWith(field);
        expect(it.photoUrl, isNull);
        expect(it.photoUrlInvalid, isFalse);
      });
    }

    for (final field in [
      '"imageUrl": "http://example.com/cake.jpg",',
      '"imageUrl": "cake.jpg",',
      '"imageUrl": "https://",',
      '"imageUrl": 12,',
      '"imageUrl": ["https://example.com/cake.jpg"],',
      '"imageUrl": {"url": "https://example.com/cake.jpg"},',
    ]) {
      test('flags an unusable link: [$field]', () {
        final it = parseWith(field);
        expect(it.photoUrl, isNull);
        expect(it.photoUrlInvalid, isTrue);
      });
    }

    test('the sample shows the field and contacts nobody', () {
      final result = JsonRecipeImporter.parse(JsonRecipeImporter.sampleJson());
      expect(JsonRecipeImporter.sampleJson(), contains('"imageUrl"'));
      expect(result.errors, isEmpty);
      expect(result.recipes, hasLength(2));
      for (final it in result.recipes) {
        expect(it.photoUrl, isNull);
        expect(it.photoUrlInvalid, isFalse);
      }
    });
  });
}
