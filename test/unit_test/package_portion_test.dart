import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/utils/csv_data_exporter.dart';
import 'package:opennutritracker/features/add_meal/data/dto/off/off_product_dto.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/util/portion_unit.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_detail_bottom_sheet.dart';
import 'package:opennutritracker/features/meal_detail/util/default_amount.dart';
import 'package:opennutritracker/features/meal_detail/util/meal_quantity_converter.dart';
import 'package:opennutritracker/features/meal_detail/util/package_portion.dart';
import 'package:opennutritracker/features/meal_detail/util/quick_serving_option.dart';
import 'package:opennutritracker/features/meal_detail/util/unit_change.dart';

import '../helpers/test_l10n.dart';

/// The whole package as an amount (#1755): which foods offer it, which open
/// on it, and what it is logged as.
void main() {
  MealEntity food({
    String? package = '42',
    String? unit = 'g',
    double? serving,
    String? servingSize,
    MealSourceEntity source = MealSourceEntity.off,
  }) => MealEntity(
    code: '4000000000001',
    name: 'Granola bar',
    url: null,
    mealQuantity: package,
    mealUnit: unit,
    servingQuantity: serving,
    servingUnit: unit,
    servingSize: servingSize,
    nutriments: MealNutrimentsEntity.empty(),
    source: source,
  );

  group('a food offers its package', () {
    for (final (text, amount) in [
      ('42', 42.0),
      ('42.0', 42.0),
      ('42,5', 42.5),
      (' 500 ', 500.0),
    ]) {
      test('of "$text"', () {
        expect(packageAmountOf(food(package: text)), amount);
        expect(packageAmountOf(food(package: text, unit: 'ml')), amount);
      });
    }

    for (final text in [
      null,
      '',
      '0',
      '0.0',
      '0.001',
      '-42',
      'abc',
      '42 g',
      '6 x 25',
      'NaN',
      'Infinity',
    ]) {
      test('but not one of "$text"', () {
        final meal = food(package: text);
        expect(packageAmountOf(meal), isNull);
        expect(opensOnPackage(meal), isFalse);
        expect(offersUnit(meal, packageUnitFor(meal)), isFalse);
        expect(packageLabelFor(l10nEn, meal, usesImperialUnits: false), isNull);
      });
    }

    test('only in g or ml', () {
      for (final unit in [null, '', 'g/ml', 'gml', 'kg', 'l', 'oz', 'pcs']) {
        expect(packageAmountOf(food(unit: unit)), isNull, reason: '$unit');
      }
    });

    test('only from Open Food Facts', () {
      for (final source in MealSourceEntity.values) {
        expect(
          packageAmountOf(food(source: source)),
          source == MealSourceEntity.off ? 42 : isNull,
          reason: '$source',
        );
      }
    });

    test('unless it is the serving', () {
      expect(packageAmountOf(food(serving: 42)), isNull);
      expect(packageAmountOf(food(servingSize: '1 bar (42 g)')), isNull);
      expect(packageAmountOf(food(serving: 41.5)), 42);
      expect(packageAmountOf(food(serving: 21)), 42);
    });
  });

  test('changing to or from the package keeps the amount of food', () {
    final meal = food(serving: 21);
    final package = packageUnitFor(meal);
    expect(amountInUnit('100', 'g', package, meal), '2.38');
    expect(amountInUnit('1', package, 'g', meal), '42');
    expect(amountInUnit('1', package, 'serving', meal), '2');
  });

  group('a food opens on its package', () {
    test('up to 100 g or 330 ml', () {
      expect(opensOnPackage(food(package: '100')), isTrue);
      expect(opensOnPackage(food(package: '100.1')), isFalse);
      expect(opensOnPackage(food(package: '330', unit: 'ml')), isTrue);
      expect(opensOnPackage(food(package: '330.1', unit: 'ml')), isFalse);
      // Six bars, or six cans: one package as well, but not one portion.
      expect(opensOnPackage(food(package: '252')), isFalse);
      expect(opensOnPackage(food(package: '1980', unit: 'ml')), isFalse);
    });

    test('not when it says how much a serving is', () {
      expect(opensOnPackage(food(serving: 21)), isFalse);
      expect(opensOnPackage(food(servingSize: '2 pieces (21 g)')), isFalse);
    });

    test('when its serving size says nothing', () {
      expect(opensOnPackage(food(servingSize: '1 bar')), isTrue);
      expect(opensOnPackage(food(serving: 0)), isTrue);
    });
  });

  test('a food without a weight has no package and opens on a serving', () {
    // Counted in servings (#1751), whatever the package says or the raw-units
    // preference asks for.
    final meal = food().asCountedInServings();
    expect(packageAmountOf(meal), isNull);
    expect(offersUnit(meal, packageUnitFor(food())), isFalse);
    for (final raw in [false, true]) {
      for (final imperial in [false, true]) {
        expect(
          defaultAmountOf(
            meal,
            usesImperialUnits: imperial,
            defaultToRawFoodUnits: raw,
          ),
          (unit: 'serving', quantity: 1.0),
        );
      }
    }
  });

  test('the label carries the weight, in imperial units too', () {
    String? label(MealEntity meal, {bool imperial = false}) =>
        packageLabelFor(l10nEn, meal, usesImperialUnits: imperial);

    expect(label(food()), '1 package (42 g)');
    expect(label(food(package: '42.5')), '1 package (42.5 g)');
    expect(label(food(package: '33.333')), '1 package (33.33 g)');
    expect(label(food(package: '330', unit: 'ml')), '1 package (330 ml)');
    expect(label(food(), imperial: true), '1 package (1.48 oz)');
    expect(
      label(food(package: '330', unit: 'ml'), imperial: true),
      '1 package (11.16 fl.oz)',
    );
  });

  test('packages convert to g or ml and are stored as that unit', () {
    for (final unit in ['g', 'ml']) {
      final meal = food(unit: unit);
      final package = packageUnitFor(meal);
      expect(offersUnit(meal, package), isTrue);
      expect(convertQuantityToBaseUnit(1.5, package, meal), 63);
      expect(storedUnit(package), unit);
      expect(isPortionUnit(package), isFalse);
    }
    // A choice kept from a food that turned out to be a drink.
    expect(offersUnit(food(unit: 'ml'), packageUnitFor(food())), isFalse);
  });

  test('a logged package comes back from the CSV export as its weight', () {
    final entry = IntakeEntity(
      id: 'intake',
      unit: storedUnit(packageUnitFor(food())),
      amount: convertQuantityToBaseUnit(2, packageUnitFor(food()), food()),
      type: IntakeTypeEntity.lunch,
      meal: food(),
      dateTime: DateTime(2026, 12, 1, 12),
    );
    final restored = IntakeEntity.fromIntakeDBO(
      CsvDataExporter.parseIntakesFromCsv(
        CsvDataExporter.intakesToCsv([IntakeDBO.fromIntakeEntity(entry)]),
      ).single,
    );
    expect(restored.unit, 'g');
    expect(restored.amount, 84);
    expect(packageAmountOf(restored.meal), 42);
  });

  test('the chip row offers it between the servings and 100 g', () {
    List<String> ids(MealEntity meal) => [
      for (final option in quickServingOptionsFor(
        meal,
        'g',
        packageLabel: packageLabelFor(l10nEn, meal, usesImperialUnits: false),
      ))
        option.id,
    ];
    expect(ids(food()), ['one-package', '100g']);
    expect(ids(food(serving: 21)), [
      'half-serving',
      'one-serving',
      'double-serving',
      'one-package',
      '100g',
    ]);
    expect(ids(food(package: '330', unit: 'ml')), ['one-package']);
    expect(ids(food(serving: 42)), isNot(contains('one-package')));
    expect(ids(food(package: null)), ['100g']);
  });

  test('a can whose serving is only "1 can" is read as a drink', () {
    final can = MealEntity.fromOFFProduct(
      OFFProductDTO.fromJson({
        'code': '4000000000002',
        'product_name': 'Lemonade',
        'quantity': '330 ml',
        'product_quantity': 330,
        'serving_size': '1 can',
      }),
    );
    expect(opensOnPackage(can), isTrue);
    expect(
      packageLabelFor(l10nEn, can, usesImperialUnits: false),
      '1 package (330 ml)',
    );
  });

  test('a litre with a serving in grams is not offered as 1000 g', () {
    MealEntity read(String quantity, String servingSize) =>
        MealEntity.fromOFFProduct(
          OFFProductDTO.fromJson({
            'code': '4000000000003',
            'product_name': 'Olive oil',
            'quantity': quantity,
            'product_quantity': 1000,
            'serving_size': servingSize,
          }),
        );
    for (final (quantity, servingSize, amount) in [
      ('1 L', '15 g', null),
      ('1 kg', '15 ml', null),
      ('1 L', '15 ml', 1000.0),
      ('1 kg', '15 g', 1000.0),
      // Names both, so the weight is one of them.
      ('1000 g (950 ml)', '15 g', 1000.0),
      ('1000', '15 g', 1000.0),
    ]) {
      final meal = read(quantity, servingSize);
      expect(packageAmountOf(meal), amount, reason: '$quantity, $servingSize');
      expect(meal.scalableServingQuantity, 15);
    }
  });

  test('an Open Food Facts product is read with its package', () {
    MealEntity product(Object? productQuantity) => MealEntity.fromOFFProduct(
      OFFProductDTO.fromJson({
        'code': '4000000000001',
        'product_name': 'Granola bar',
        'quantity': '42 g',
        'product_quantity': productQuantity,
      }),
    );
    for (final value in ['42', 42, 42.0, '42.0']) {
      expect(opensOnPackage(product(value)), isTrue, reason: '$value');
      expect(packageAmountOf(product(value)), 42, reason: '$value');
    }
    expect(packageAmountOf(product(null)), isNull);
    expect(packageAmountOf(product(0)), isNull);
  });
}
