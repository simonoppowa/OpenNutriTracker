import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_portion_entity.dart';
import 'package:opennutritracker/features/recipes/util/recipe_ingredient_line.dart';

MealEntity _food({
  String unit = 'g',
  double? serving,
  Map<String, double> portions = const {},
}) => MealEntity(
  code: 'x',
  name: 'Food',
  url: null,
  mealQuantity: null,
  mealUnit: unit,
  servingQuantity: serving,
  servingUnit: null,
  servingSize: null,
  nutriments: MealNutrimentsEntity.empty(),
  source: MealSourceEntity.fdc,
  portions: [
    for (final MapEntry(:key, :value) in portions.entries)
      MealPortionEntity(label: key, gramWeight: value, localized: false),
  ],
);

String _describe(RecipeIngredientLine line) {
  final unit = line.isGrams
      ? 'g'
      : line.isMillilitres
      ? 'ml'
      : line.measure?.name ?? 'x';
  final amount = line.quantity?.toStringAsFixed(2);
  final clear = line.isClear ? '' : ' (check)';
  return amount == null
      ? '? | ${line.query}'
      : '$amount $unit$clear | ${line.query}';
}

void main() {
  group('RecipeIngredientLine.parse', () {
    const cases = {
      '100g ripe bananas': '100.00 g | ripe bananas',
      '1,5 kg Kartoffeln': '1500.00 g | Kartoffeln',
      '200 gram flour, sifted': '200.00 g | flour',
      '8 oz pasta': '226.80 g | pasta',
      '1 lb. beef': '453.59 g | beef',
      '2 dl Rahm': '200.00 ml | Rahm',
      '8 fl oz milk': '236.59 ml | milk',
      '200 g/7 oz butter': '200.00 g | butter',
      'Butter 100g': '100.00 g | Butter',
      '100克面粉': '100.00 g | 面粉',
      '2 EL Olivenöl': '2.00 tablespoon | Olivenöl',
      '1 TL Salz (fein)': '1.00 teaspoon | Salz',
      '1 cup of flour': '1.00 cup | flour',
      '½ cup sugar': '0.50 cup | sugar',
      '1½ cups sugar': '1.50 cup | sugar',
      '1 1/2 cups sugar': '1.50 cup | sugar',
      '1 ¹/₂ cups sugar': '1.50 cup | sugar',
      '1¹/₂ cups sugar': '1.50 cup | sugar',
      '- 2 eggs, beaten': '2.00 x | eggs',
      '1 (14 oz) can tomatoes': '1.00 x | can tomatoes',
      '1 Tasse Mehl': '1.00 x | Tasse Mehl',
      // Unclear amounts stay open, the food is still searched for.
      '2-3 EL Zucker': '? | Zucker',
      '2 bis 3 Eier': '? | Eier',
      '1.000 g Mehl': '? | Mehl',
      '1/0 cup milk': '? | milk',
      '15 kg flour': '? | flour',
      '0 g flour': '? | flour',
      'Salt, pepper': '? | Salt',
      // An amount in two parts is never half counted.
      '1 lb 8 oz beef': '? | beef',
      '1 kg 500 g Mehl': '? | Mehl',
      '200 g + 50 g butter': '? | butter',
      '200 g - 250 g flour': '? | flour',
      '1 cup + 2 tbsp flour': '? | flour',
      '1 cup plus 2 tbsp flour': '? | flour',
      'Butter 100 g + 50 g': '? | Butter',
      // Another number, or "about": a proposal, not a settled amount.
      '1 cup (plus 2 tbsp) flour': '1.00 cup (check) | flour',
      'ca. 200 g Mehl': '200.00 g (check) | Mehl',
      'about 200 g flour': '200.00 g (check) | flour',
      '200 g flour, 2 eggs, milk': '200.00 g (check) | flour',
      '500 g Mehl Type 405': '500.00 g (check) | Mehl Type 405',
      '1 cup 2% milk': '1.00 cup (check) | 2% milk',
      // The same amount in another unit.
      '100g/3½oz butter': '100.00 g | butter',
      '200 g / 7 oz butter': '200.00 g | butter',
      '2 x 400 g tomatoes': '800.00 g | tomatoes',
      '2 × 400g tomatoes': '800.00 g | tomatoes',
      // The search gets the food, not the amount.
      '2 cans 400 g tomatoes': '2.00 x (check) | cans tomatoes',
      '2 Steaks je 200 g': '2.00 x (check) | Steaks',
      '200 g boneless, skinless chicken breasts':
          '200.00 g | boneless skinless chicken breasts',
      '5 g gelatine': '5.00 g | gelatine',
      '⅚ cup sugar': '0.83 cup | sugar',
      // Nothing to search for.
      '': '? | null',
      '200 g': '? | null',
      '---': '? | null',
    };
    cases.forEach((text, expected) {
      test('"$text"', () {
        final line = RecipeIngredientLine.parse(text);
        // An amount without a food is no use; only the query matters then.
        if (expected == '? | null') {
          expect(line.query, isNull);
          expect(line.searchItem, isNull);
        } else {
          expect(_describe(line), expected);
        }
        expect(line.text, text);
      });
    });
  });

  group('proposeAmount', () {
    (double, bool)? propose(String text, MealEntity food) {
      final amount = proposeAmount(RecipeIngredientLine.parse(text), food);
      return amount == null ? null : (amount.value, amount.isCertain);
    }

    test('a stated weight is certain', () {
      expect(propose('200 g flour', _food()), (200, true));
    });

    test('a food counted in servings takes pieces, not weights', () {
      final granola = _food().asCountedInServings();
      expect(propose('200 g granola', granola), isNull);
      expect(propose('200 ml granola', granola), isNull);
      expect(propose('1 cup granola', granola), isNull);
      expect(propose('2 granola', granola), (2, false));
    });

    test('a weight with more to it has to be checked', () {
      expect(propose('about 200 g flour', _food()), (200, false));
      expect(propose('about 200 ml milk', _food(unit: 'ml')), (200, false));
      expect(
        propose('1 cup (plus 2 tbsp) oil', _food(portions: {'1 cup': 216})),
        (216, false),
      );
      expect(propose('1 lb 8 oz beef', _food()), isNull);
    });

    test('a volume is only certain for a food measured in ml', () {
      expect(propose('200 ml milk', _food(unit: 'ml')), (200, true));
      expect(propose('200 ml flour', _food()), (200, false));
    });

    test('a spoon takes the weight the food has for it', () {
      final oil = _food(portions: {'1 cup': 216, '1 tablespoon': 13.5});
      expect(propose('2 EL oil', oil), (27, true));
    });

    test('a portion of several spoons is divided', () {
      expect(propose('1 tbsp oil', _food(portions: {'2 tbsp': 28})), (
        14,
        true,
      ));
      expect(propose('1 cup oats', _food(portions: {'1/2 cup': 40})), (
        80,
        true,
      ));
    });

    test('cups that differ in weight have to be checked', () {
      final banana = _food(
        portions: {'1 cup, sliced': 150, '1 cup, mashed': 225},
      );
      expect(propose('1 cup banana', banana), (150, false));
    });

    test('a cup of an unknown solid has no weight, never 240 g', () {
      expect(propose('1 cup flour', _food()), isNull);
      expect(propose('1 cup flour', _food(serving: 30)), isNull);
    });

    test('a cup of a liquid has to be checked', () {
      expect(propose('1 cup milk', _food(unit: 'ml')), (240, false));
    });

    test('pieces are never certain', () {
      expect(propose('2 eggs', _food(serving: 50)), (100, false));
      expect(
        propose(
          '2 slices bread',
          _food(portions: {'1 cup': 45, '1 slice': 28}),
        ),
        (56, false),
      );
      expect(propose('2 eggs', _food()), isNull);
    });

    test('no amount in the text gives none', () {
      expect(propose('salt', _food(serving: 5)), isNull);
    });
  });
}
