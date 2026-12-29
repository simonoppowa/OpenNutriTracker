import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/add_meal/data/dto/off/off_product_dto.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/quick_snack/util/package_share.dart';

MealEntity _meal({
  String? weight = '42',
  String? unit = 'g',
  double? serving,
  double? kcal = 500,
  double? fat = 20,
  MealSourceEntity source = MealSourceEntity.off,
}) => MealEntity(
  code: '123',
  name: 'Bar',
  url: null,
  mealQuantity: weight,
  mealUnit: unit,
  servingQuantity: serving,
  servingUnit: unit,
  servingSize: null,
  nutriments: MealNutrimentsEntity(
    energyKcal100: kcal,
    carbohydrates100: 60,
    fat100: fat,
    proteins100: 5,
    sugars100: null,
    saturatedFat100: null,
    fiber100: null,
  ),
  source: source,
);

MealEntity _offProduct({
  required Object? productQuantity,
  String? quantity,
  String? servingSize,
}) => MealEntity.fromOFFProduct(
  OFFProductDTO(
    code: '123',
    product_name: 'Test product',
    product_name_en: 'Test product',
    product_name_fr: null,
    product_name_de: null,
    brands: null,
    image_front_thumb_url: null,
    image_front_url: null,
    image_ingredients_url: null,
    image_nutrition_url: null,
    image_url: null,
    url: null,
    quantity: quantity,
    product_quantity: productQuantity,
    serving_quantity: null,
    serving_size: servingSize,
    serving_quantity_unit: null,
    nutriments: null,
  ),
);

void main() {
  test('every share is that many eighths of the package', () {
    expect(
      [
        for (final eighths in packageShareLabels.keys)
          snackAmountOf(_meal(weight: '40'), eighths),
      ],
      [5, 10, 15, 20, 25, 30, 35, 40],
    );
  });

  test('the amount has the two decimals the confirmation shows', () {
    expect(snackAmountOf(_meal(weight: '45'), 3), 16.88);
    expect(snackAmountOf(_meal(weight: '33.3'), 3), 12.49);
    expect(snackAmountOf(_meal(weight: '137,0'), 8), 137);
  });

  test('a weight that says nothing is not guessed at', () {
    for (final weight in [
      null,
      '',
      ' ',
      '0',
      '0.0',
      '-42',
      'abc',
      '42 g',
      'NaN',
      'Infinity',
    ]) {
      expect(snackAmountOf(_meal(weight: weight), 8), isNull, reason: weight);
    }
  });

  test('only g and ml count as units', () {
    expect(snackAmountOf(_meal(unit: 'ml'), 8), 42);
    for (final unit in [null, '', 'oz', 'kg', 'g/ml', 'gml', 'serving']) {
      expect(snackAmountOf(_meal(unit: unit), 8), isNull, reason: unit);
    }
  });

  test('only Open Food Facts says what a package weighs', () {
    for (final source in MealSourceEntity.values) {
      expect(
        snackAmountOf(_meal(source: source), 8),
        source == MealSourceEntity.off ? 42 : isNull,
        reason: source.name,
      );
    }
  });

  test('a package that is one serving still has a weight', () {
    expect(snackAmountOf(_meal(serving: 42), 4), 21);
  });

  test('a food the food screen would refuse is not logged', () {
    expect(snackAmountOf(_meal(kcal: null), 4), isNull);
    expect(snackAmountOf(_meal(fat: null), 4), isNull);
    // The same limit as the amount field (#210).
    expect(snackAmountOf(_meal(weight: '10000'), 8), 10000);
    expect(snackAmountOf(_meal(weight: '25000'), 8), isNull);
    // Rounds to nothing.
    expect(snackAmountOf(_meal(weight: '0.01'), 1), isNull);
  });

  test('a can with a serving in words is read in ml', () {
    final can = _offProduct(
      productQuantity: 330,
      quantity: '330 ml',
      servingSize: '1 can',
    );
    expect(can.mealUnit, 'ml');
    expect(packageWeightOf(can), 330);
  });

  test('a litre with a serving in grams is not a kilogram', () {
    final oil = _offProduct(
      productQuantity: 1000,
      quantity: '1 L',
      servingSize: '15 g',
    );
    expect(packageWeightOf(oil), isNull);
  });
}
