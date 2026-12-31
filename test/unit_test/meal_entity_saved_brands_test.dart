import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_nutriments_dbo.dart';
import 'package:opennutritracker/features/add_meal/data/dto/off/off_product_dto.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/util/meal_relevance_ranker.dart';

MealDBO _saved(String? brands, {String code = '1'}) => MealDBO(
  code: code,
  name: 'Hazelnut spread',
  brands: brands,
  thumbnailImageUrl: null,
  mainImageUrl: null,
  url: null,
  mealQuantity: null,
  mealUnit: 'g',
  servingQuantity: null,
  servingUnit: 'g',
  servingSize: null,
  nutriments: MealNutrimentsDBO.fromProductNutrimentsEntity(
    MealNutrimentsEntity.empty(),
  ),
  source: MealSourceDBO.off,
);

String? _brandsOf(String? saved) =>
    MealEntity.fromMealDBO(_saved(saved)).brands;

void main() {
  // Foods logged, starred or cached before the search stripped `xx:` keep it
  // in the database.
  group('brands of a food saved with the "xx:" prefix', () {
    test('lose the prefix, on every brand', () {
      expect(_brandsOf('xx:Nutella'), 'Nutella');
      expect(_brandsOf('xx:Nutella, xx:Ferrero'), 'Nutella, Ferrero');
    });

    test('are absent when nothing else was saved', () {
      expect(_brandsOf('xx:'), isNull);
      expect(_brandsOf('xx:, xx:Ferrero'), 'Ferrero');
    });

    test('are otherwise left as they were saved', () {
      expect(_brandsOf('Ferrero,Nutella'), 'Ferrero,Nutella');
      expect(_brandsOf('Dr. Oetker: Vitalis'), 'Dr. Oetker: Vitalis');
      expect(_brandsOf('Foxx:Bar'), 'Foxx:Bar');
      expect(_brandsOf(null), isNull);
    });

    test('still match the same product from a new search', () {
      final cached = MealEntity.fromMealDBO(_saved('xx:Ferrero'));
      final fresh = MealEntity.fromOFFProduct(
        OFFProductDTO.fromJson({
          'code': '2',
          'product_name_en': 'Hazelnut spread',
          'brands': ['xx:Ferrero'],
        }),
      );

      final merged = mergeAndRankMeals([fresh, cached], const [], 'hazelnut');

      expect(merged, hasLength(1));
    });
  });
}
