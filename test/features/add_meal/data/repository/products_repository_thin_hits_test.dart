import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/add_meal/data/data_sources/off_data_source.dart';
import 'package:opennutritracker/features/add_meal/data/data_sources/sp_food_data_source.dart';
import 'package:opennutritracker/features/add_meal/data/dto/off/off_word_response_dto.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';

/// The shape Search-a-licious answered with on 2026-11-29 for `mehl`: the
/// `nutriments` the request names is absent from every hit (and so is
/// `countries_tags`). Codes and names are illustrative; the keys are the
/// ones the service returned.
const _searchALiciousWithoutNutriments = {
  'hits': [
    {
      'code': '4056489232919',
      'product_name': 'Weizenmehl 405',
      'product_name_de': 'Weizenmehl 405',
      'brands': ['xx:Belbake'],
      'quantity': '1 kg',
      'popularity_key': 20000000000,
      'image_url': null,
      '_score': 13.8,
    },
    {
      'code': '4388840215379',
      'product_name': 'Mehl',
      'brands': ['xx:rewe'],
      'popularity_key': 1000,
      '_score': 13.7,
    },
  ],
  'count': 2,
  'page': 1,
  'page_count': 1,
  'page_size': 100,
};

class _FakeOffDataSource extends OFFDataSource {
  final OFFWordResponseDTO response;
  _FakeOffDataSource(this.response);

  @override
  Future<OFFWordResponseDTO> fetchSearchWordResults(String searchString) async =>
      response;
}

ProductsRepository _repo(Map<String, dynamic> json) => ProductsRepository(
  _FakeOffDataSource(OFFWordResponseDTO.fromJson(json)),
  SpFoodDataSource(),
);

void main() {
  group('Open Food Facts hits without nutriments', () {
    test('are kept instead of emptying the search', () async {
      final result = await _repo(
        _searchALiciousWithoutNutriments,
      ).getOFFProductsByString('mehl');

      expect(result.map((m) => m.code), [
        '4056489232919',
        '4388840215379',
      ]);
    });

    test('stay thin, so detail and the + fetch the full record', () async {
      final result = await _repo(
        _searchALiciousWithoutNutriments,
      ).getOFFProductsByString('mehl');

      for (final meal in result) {
        expect(meal.source, MealSourceEntity.off);
        expect(meal.detailed, isFalse);
        expect(
          meal.nutriments.energyKcal100,
          isNull,
          reason:
              'no value is invented; the + and the detail sheet refuse to '
              'log a record without energy and macros',
        );
      }
    });

    test('hits that do carry nutriments are still checked', () async {
      final result = await _repo({
        'hits': [
          {
            'code': 'plausible',
            'product_name': 'Mehl',
            'nutriments': {
              'energy-kcal_100g': 348,
              'carbohydrates_100g': 72,
              'fat_100g': 1,
              'proteins_100g': 10,
            },
          },
          {
            'code': 'impossible',
            'product_name': 'Mehl kaputt',
            // More fat than the 100 g it is measured in.
            'nutriments': {
              'energy-kcal_100g': 900,
              'carbohydrates_100g': 0,
              'fat_100g': 150,
              'proteins_100g': 0,
            },
          },
          {'code': 'thin', 'product_name': 'Mehl ohne Werte'},
        ],
        'count': 3,
        'page': 1,
        'page_count': 1,
        'page_size': 100,
      }).getOFFProductsByString('mehl');

      final codes = result.map((m) => m.code).toSet();
      expect(codes, containsAll(['plausible', 'thin']));
      expect(codes, isNot(contains('impossible')));
    });
  });
}
