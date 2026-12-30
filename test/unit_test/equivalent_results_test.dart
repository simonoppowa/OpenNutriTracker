// #576: the All list may leave out a result only when nothing is lost by it.
// Open Food Facts files different recipes under one name and brand, and they
// used to be listed as one: on 2026-12-30 it answered `skyr` with Arla's at
// 61 kcal and at 99.
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/util/meal_relevance_ranker.dart';

MealNutrimentsEntity _values(
  double? kcal, {
  double? sugars = 4,
  double? sodium,
}) => MealNutrimentsEntity(
  energyKcal100: kcal,
  carbohydrates100: 4,
  fat100: 0.2,
  proteins100: 10,
  sugars100: sugars,
  saturatedFat100: 0.1,
  fiber100: null,
  sodium100: sodium,
);

final _plain = _values(61);
final _fullFat = _values(99);

MealEntity _food(
  String code, {
  String name = 'Skyr',
  String? brands = 'Arla',
  MealNutrimentsEntity? nutriments,
  MealSourceEntity source = MealSourceEntity.off,
  String? mealQuantity,
  String? mealUnit = 'g',
  double? servingQuantity,
  String? servingSize,
  String? localImagePath,
  bool detailed = false,
}) => MealEntity(
  code: code,
  name: name,
  brands: brands,
  url: null,
  mealQuantity: mealQuantity,
  mealUnit: mealUnit,
  servingQuantity: servingQuantity,
  servingUnit: mealUnit,
  servingSize: servingSize,
  nutriments: nutriments ?? _plain,
  source: source,
  localImagePath: localImagePath,
  detailed: detailed,
);

/// The codes of the All list, top to bottom.
List<String?> _all(
  List<MealEntity> products, {
  List<MealEntity> foods = const [],
  Set<String> logged = const {},
}) => [
  for (final meal in mergeAndRankMeals(
    products,
    foods,
    'skyr',
    recentlyLogged: logged,
    dedupeByValues: true,
  ))
    meal.code,
];

void main() {
  group('Open Food Facts products of one name and brand', () {
    test('are one result when their values are the same', () {
      expect(_all([_food('a'), _food('b')]), ['a']);
    });

    test('are matched whatever the case and the spaces', () {
      expect(_all([_food('a'), _food('b', name: '  SKYR ', brands: 'arla ')]), [
        'a',
      ]);
    });

    test('are all listed, in their order, when their nutrients differ', () {
      expect(
        _all([_food('a'), _food('fat', nutriments: _fullFat), _food('b')]),
        ['a', 'fat'],
      );
    });

    test('differ by a single nutrient, a mineral too', () {
      expect(
        _all([
          _food('a', nutriments: _values(61, sodium: 40)),
          _food('b', nutriments: _values(61, sodium: 60)),
        ]),
        ['a', 'b'],
      );
    });

    test('are the same where only the arithmetic differs', () {
      final recalculated = _plain.scaledBy(1 / 3).scaledBy(3.0000001);
      expect(recalculated.energyKcal100, isNot(_plain.energyKcal100));

      expect(_all([_food('a'), _food('b', nutriments: recalculated)]), ['a']);
    });

    test('are all listed when the serving, package or unit differs', () {
      for (final (a, b) in [
        (_food('a', servingQuantity: 150), _food('b', servingQuantity: 30)),
        (
          _food('a', servingSize: '1 cup (150 g)'),
          _food('b', servingSize: '1 spoon (30 g)'),
        ),
        (_food('a', mealQuantity: '450'), _food('b', mealQuantity: '1000')),
        (_food('a'), _food('b', mealUnit: 'ml')),
      ]) {
        expect(_all([a, b]), ['a', 'b']);
      }
    });

    test('leave the one that knows more, wherever it stands', () {
      final thin = _food('thin');
      final full = _food('full', servingQuantity: 150);

      expect(_all([thin, full]), ['full']);
      expect(_all([full, thin]), ['full']);
    });

    test('a search hit, which has no serving, gives way to the full record '
        'with the same nutrients', () {
      final full = _food('full', servingQuantity: 150, detailed: true);

      expect(_all([_food('hit'), full]), ['full']);
      expect(_all([_food('hit'), full], logged: {mealSearchKey(full)}), [
        'full',
      ]);
      expect(_all([_food('hit', nutriments: _fullFat), full]), ['hit', 'full']);
    });

    test('a variant keeps the place its source gave it', () {
      expect(
        _all([
          _food('a'),
          _food('milbona', brands: 'Milbona'),
          _food('a-again'),
          _food('ehrmann', brands: 'Ehrmann'),
          _food('fat', nutriments: _fullFat),
        ]),
        ['a', 'milbona', 'ehrmann', 'fat'],
      );
    });

    test('one that knows more stands in for several that differ', () {
      expect(
        _all([
          _food('serving', servingQuantity: 150),
          _food('package', mealQuantity: '450'),
          _food('both', servingQuantity: 150, mealQuantity: '450'),
        ]),
        ['both'],
      );
    });

    test('one without values gives way to a namesake that has them', () {
      final empty = _food('empty', nutriments: MealNutrimentsEntity.empty());

      expect(_all([empty, _food('a')]), ['a']);
      expect(_all([_food('a'), empty]), ['a']);
    });
  });

  group('logged products', () {
    test('stand in for one with the same values', () {
      final logged = _food('logged');

      expect(
        _all(
          [_food('a', detailed: true), logged],
          logged: {mealSearchKey(logged)},
        ),
        ['logged'],
      );
    });

    test('do not hide one with other values, and stay above it', () {
      final logged = _food('logged');

      expect(
        _all(
          [_food('fat', nutriments: _fullFat, detailed: true), logged],
          logged: {mealSearchKey(logged)},
        ),
        ['logged', 'fat'],
      );
    });

    test('are both listed when two of one name differ', () {
      final first = _food('first');
      final second = _food('second', nutriments: _fullFat);

      expect(
        _all(
          [first, second],
          logged: {mealSearchKey(first), mealSearchKey(second)},
        ),
        ['first', 'second'],
      );
    });
  });

  group('custom foods', () {
    MealEntity custom(
      String code, {
      String name = 'Skyr',
      MealNutrimentsEntity? nutriments,
      double? servingQuantity,
      String? localImagePath,
    }) => _food(
      code,
      name: name,
      source: MealSourceEntity.custom,
      nutriments: nutriments,
      servingQuantity: servingQuantity,
      localImagePath: localImagePath,
    );

    test('copies of one food are one result, the first of them', () {
      // Each received copy of a shared food gets an id of its own.
      expect(
        _all(
          [custom('saved'), custom('copy-1')],
          foods: [custom('saved'), custom('copy-1'), custom('copy-2')],
        ),
        ['saved'],
      );
    });

    test('are all listed when anything differs, an unknown value too', () {
      final different = [
        custom('a'),
        custom('nutrients', nutriments: _fullFat),
        custom('unknown', nutriments: _values(61, sugars: null)),
        custom('serving', servingQuantity: 150),
        custom('photo', localImagePath: 'meal_images/photo.webp'),
      ];

      expect(_all(different), different.map((meal) => meal.code));
    });

    test('without a name are never taken for each other', () {
      expect(_all([custom('a', name: ''), custom('b', name: '')]), ['a', 'b']);
    });
  });

  test('the same food from another source stays, with its source', () {
    expect(
      _all(
        [
          _food('custom', source: MealSourceEntity.custom),
          _food('recipe', source: MealSourceEntity.recipe),
          _food('off'),
        ],
        foods: [
          _food('fdc-1', source: MealSourceEntity.fdc),
          _food('fdc-2', source: MealSourceEntity.fdc),
        ],
      ),
      unorderedEquals(['custom', 'recipe', 'off', 'fdc-1', 'fdc-2']),
    );
  });

  test('without the option only name and brand count, for products only', () {
    // What the logger of typed and spoken meals gets: it picks by itself.
    final merged = mergeAndRankMeals(
      [
        _food('a'),
        _food('fat', nutriments: _fullFat),
        _food('custom-1', source: MealSourceEntity.custom),
        _food('custom-2', source: MealSourceEntity.custom),
      ],
      [],
      'skyr',
    );

    expect(merged.map((meal) => meal.code), ['custom-1', 'custom-2', 'a']);
  });
}
