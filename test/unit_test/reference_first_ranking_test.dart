import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/add_meal/data/dto/sp/sp_const.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/util/meal_relevance_ranker.dart';

MealEntity _meal(
  String name, {
  String? code,
  String? brands,
  MealSourceEntity source = MealSourceEntity.off,
  String? backendSource,
}) => MealEntity(
  code: code ?? name,
  name: name,
  brands: brands,
  url: null,
  mealQuantity: null,
  mealUnit: 'g',
  servingQuantity: null,
  servingUnit: 'g',
  servingSize: null,
  nutriments: MealNutrimentsEntity.empty(),
  source: source,
  backendSource: backendSource,
);

MealEntity _bls(String name, {String? code}) => _meal(
  name,
  code: code ?? '${name.hashCode}',
  source: MealSourceEntity.fdc,
  backendSource: SPConst.blsSourceCode,
);

MealEntity _usda(String name) => _meal(
  name,
  code: 'usda-${name.hashCode}',
  source: MealSourceEntity.fdc,
  backendSource: 'fdc_sr_legacy',
);

MealEntity _basic(String name, String blsKey) => _meal(
  name,
  code: '${MealEntity.basicFoodCodePrefix}$blsKey',
  source: MealSourceEntity.fdc,
  backendSource: SPConst.blsSourceCode,
);

void main() {
  group('referenceFoodsLead', () {
    test('a reference food carrying the query word leads', () {
      expect(referenceFoodsLead([_bls('Weizenmehl Type 405')], 'mehl'), isTrue);
    });

    test('a word inside a compound counts', () {
      expect(
        referenceFoodsLead([_bls('Vollmilch 3,5 % Fett')], 'Milch'),
        isTrue,
      );
    });

    test('a plural ending is allowed', () {
      expect(referenceFoodsLead([_bls('Tomate roh')], 'Tomaten'), isTrue);
    });

    test('a brand word no reference food carries does not lead', () {
      expect(
        referenceFoodsLead([_bls('Spaghetti gegart')], 'Barilla Spaghetti'),
        isFalse,
      );
    });

    test('Open Food Facts products never count as reference foods', () {
      expect(referenceFoodsLead([_meal('Milch')], 'milch'), isFalse);
    });

    test('an empty query does not lead', () {
      expect(referenceFoodsLead([_bls('Milch')], '  '), isFalse);
    });

    test('a short stem is not used ("eier" does not become "ei")', () {
      expect(referenceFoodsLead([_bls('Weizen')], 'eier'), isFalse);
    });
  });

  group('mergeAndRankMeals referenceFirst', () {
    test('reference foods rank above an equally named OFF product', () {
      final off = _meal('Milch', brands: 'Weihenstephan');
      final bls = _bls('Vollmilch 3,5 % Fett');

      final merged = mergeAndRankMeals(
        [off],
        [bls],
        'milch',
        referenceFirst: true,
      );

      expect(merged, [bls, off]);
    });

    test('without referenceFirst the old relevance merge is kept', () {
      final off = _meal('Milch', brands: 'Weihenstephan');
      final bls = _bls('Vollmilch 3,5 % Fett');

      final merged = mergeAndRankMeals([off], [bls], 'milch');

      expect(merged, [off, bls]);
    });

    test('own meals stay above reference foods', () {
      final own = _meal('Meine Milch', source: MealSourceEntity.custom);
      final bls = _bls('Milch');

      final merged = mergeAndRankMeals(
        [own],
        [bls],
        'milch',
        referenceFirst: true,
      );

      expect(merged.first, own);
    });

    test('BLS edges ahead of a USDA record that scores the same', () {
      final usda = _usda('Milch');
      final bls = _bls('Milch');

      final merged = mergeAndRankMeals(
        [],
        [usda, bls],
        'milch',
        referenceFirst: true,
      );

      expect(merged, [bls, usda]);
    });

    test('a basic food edges ahead of other BLS records', () {
      final backend = _bls('Milch Vollmilch');
      final basic = _basic('Vollmilch 3,5 %', 'M111300');

      final merged = mergeAndRankMeals(
        [],
        [backend, basic],
        'vollmilch',
        referenceFirst: true,
      );

      expect(merged.first, basic);
    });
  });

  group('basic foods keep the catalogue order', () {
    // Seen on the simulator: on "eier" the name-only score put egg pasta
    // above the egg, whose BLS name ("Hühnerei roh") lacks the word.
    test('a basic food whose name lacks the query word stays first', () {
      final egg = _basic('Hühnerei roh', 'E111100');
      final pasta = _basic('Eierteigwaren roh', 'E432000');

      final merged = mergeAndRankMeals(
        [],
        [egg, pasta],
        'eier',
        referenceFirst: true,
      );

      expect(merged, [egg, pasta]);
    });

    test('basic foods lead a backend record that scores higher', () {
      final egg = _basic('Hühnerei roh', 'E111100');
      final backend = _bls('Eier');

      final merged = mergeAndRankMeals(
        [],
        [egg, backend],
        'eier',
        referenceFirst: true,
      );

      expect(merged, [egg, backend]);
    });
  });

  group('basic food vs its backend copy', () {
    test('a backend BLS record named like a basic food is dropped', () {
      final basic = _basic('Hühnerei, gesamt, roh', 'E111100');
      final backend = _bls('Hühnerei, gesamt, roh', code: '4711');

      final merged = mergeAndRankMeals(
        [],
        [basic, backend],
        'ei',
        referenceFirst: true,
      );

      expect(merged, [basic]);
    });

    test('two backend records sharing a name are both kept (#1164)', () {
      final a = _bls('Hühnerei, gesamt, roh', code: '1');
      final b = _bls('Hühnerei, gesamt, roh', code: '2');

      final merged = mergeAndRankMeals([], [a, b], 'ei', referenceFirst: true);

      expect(merged, hasLength(2));
    });

    test('a USDA record named like a basic food is kept', () {
      final basic = _basic('Egg', 'E111100');
      final usda = _usda('Egg');

      final merged = mergeAndRankMeals(
        [],
        [basic, usda],
        'egg',
        referenceFirst: true,
      );

      expect(merged, [basic, usda]);
    });
  });

  test('isBasicFood is true only for the bundled list', () {
    expect(_basic('Milch', 'M1').isBasicFood, isTrue);
    expect(_bls('Milch').isBasicFood, isFalse);
    expect(
      _meal('x', code: '${MealEntity.basicFoodCodePrefix}1').isBasicFood,
      isFalse,
      reason: 'the prefix alone, on an OFF product, is not a basic food',
    );
  });
}
