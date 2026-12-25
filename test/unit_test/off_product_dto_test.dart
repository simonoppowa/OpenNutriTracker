// ignore_for_file: non_constant_identifier_names

import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/supported_language.dart';
import 'package:opennutritracker/features/add_meal/data/dto/off/off_product_dto.dart';
import 'package:opennutritracker/features/add_meal/data/dto/off/off_product_nutriments_dto.dart';
import 'package:opennutritracker/features/add_meal/data/dto/off/off_word_response_dto.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';

void main() {
  group('OFFProductDTO getLocaleName', () {
    test('Case 1: English Language - Valid Name', () {
      final product = OFFProductDTO(
        code: '123 - testValue',
        product_name: 'Name - testValue',
        product_name_en: 'English Name - testValue',
        product_name_fr: 'Nom Français - testValue',
        product_name_de: 'Deutscher Name - testValue',
        brands: 'Brand - testValue',
        image_front_thumb_url: 'thumb - testValue',
        image_front_url: 'front - testValue',
        image_ingredients_url: 'ingredients - testValue',
        image_nutrition_url: 'nutrition - testValue',
        image_url: 'image - testValue',
        url: 'url - testValue',
        quantity: '100g - testValue',
        product_quantity: '100 - testValue',
        serving_quantity: '50 - testValue',
        serving_size: '50g - testValue',
        nutriments: OFFProductNutrimentsDTO(
          energy_kcal_100g: 1,
          carbohydrates_100g: 1,
          fat_100g: 1,
          proteins_100g: 1,
          sugars_100g: 1,
          saturated_fat_100g: 1,
          fiber_100g: 1,
        ),
      );

      final result = product.getLocaleName(SupportedLanguage.en);

      expect(result, equals('English Name - testValue'));
    });

    test('Case 2: Deutscher Language - Valid Name', () {
      final product = OFFProductDTO(
        code: '123 - testValue',
        product_name: 'Default Name - testValue',
        product_name_en: 'English Name - testValue',
        product_name_fr: 'Nom Français - testValue',
        product_name_de: 'Deutscher Name - testValue',
        brands: 'Brand - testValue',
        image_front_thumb_url: 'thumb - testValue',
        image_front_url: 'front - testValue',
        image_ingredients_url: 'ingredients - testValue',
        image_nutrition_url: 'nutrition - testValue',
        image_url: 'image - testValue',
        url: 'url - testValue',
        quantity: '100g - testValue',
        product_quantity: '100 - testValue',
        serving_quantity: '50 - testValue',
        serving_size: '50g - testValue',
        nutriments: OFFProductNutrimentsDTO(
          energy_kcal_100g: 1,
          carbohydrates_100g: 1,
          fat_100g: 1,
          proteins_100g: 1,
          sugars_100g: 1,
          saturated_fat_100g: 1,
          fiber_100g: 1
        ),
      );

      final result = product.getLocaleName(SupportedLanguage.de);

      expect(result, equals('Deutscher Name - testValue'));
    });

    // #1475: with no English name, a name in another language the app
    // ships comes before product_name, which can be in any language.
    test('Case 3: English Language - Null Name falls back to German', () {
      final product = _buildProduct(
        product_name: 'Default Name - testValue',
        product_name_en: null,
        product_name_fr: 'Nom Français - testValue',
        product_name_de: 'Deutscher Name - testValue',
      );

      final result = product.getLocaleName(SupportedLanguage.en);

      expect(result, equals('Deutscher Name - testValue'));
    });

    test('Case 4: English Language - Empty Name falls back to German', () {
      final product = _buildProduct(
        product_name: 'Default Name - testValue',
        product_name_en: '',
        product_name_fr: 'Nom Français - testValue',
        product_name_de: 'Deutscher Name - testValue',
      );

      final result = product.getLocaleName(SupportedLanguage.en);

      expect(result, equals('Deutscher Name - testValue'));
    });

    test('Case 5: Polish Language - returns product_name', () {
      final product = _buildProduct(
        product_name: 'Default Name - testValue',
        product_name_en: 'English Name - testValue',
        product_name_de: 'Deutscher Name - testValue',
      );

      final result = product.getLocaleName(SupportedLanguage.pl);

      expect(result, equals('Default Name - testValue'));
    });

    test('Case 6: Chinese Language - returns product_name', () {
      final product = _buildProduct(
        product_name: 'Default Name - testValue',
        product_name_en: 'English Name - testValue',
        product_name_de: 'Deutscher Name - testValue',
      );

      final result = product.getLocaleName(SupportedLanguage.zh);

      expect(result, equals('Default Name - testValue'));
    });

    test('Case 7: All names null - returns null', () {
      final product = _buildProduct();

      final result = product.getLocaleName(SupportedLanguage.en);

      expect(result, isNull);
    });

    test('Case 8: English fallback takes German before French', () {
      // French is not an app language, so it comes after every name in
      // one that is (#1475).
      final product = _buildProduct(
        product_name_fr: 'Nom Français - testValue',
        product_name_de: 'Deutscher Name - testValue',
      );

      final result = product.getLocaleName(SupportedLanguage.en);

      expect(result, equals('Deutscher Name - testValue'));
    });

    test('Case 8b: French is the last resort', () {
      final product = _buildProduct(product_name_fr: 'Nom Français');

      expect(product.getLocaleName(SupportedLanguage.en), 'Nom Français');
    });

    test('Case 9: Czech locale returns product_name_cs when present', () {
      final product = _buildProduct(product_name_cs: 'Český název');
      expect(product.getLocaleName(SupportedLanguage.cs),
          equals('Český název'));
    });

    test('Case 10: Italian locale returns product_name_it when present', () {
      final product = _buildProduct(product_name_it: 'Nome italiano');
      expect(product.getLocaleName(SupportedLanguage.it),
          equals('Nome italiano'));
    });

    test('Case 11: Turkish locale returns product_name_tr when present', () {
      final product = _buildProduct(product_name_tr: 'Türkçe isim');
      expect(product.getLocaleName(SupportedLanguage.tr),
          equals('Türkçe isim'));
    });

    test('Case 12: Ukrainian locale returns product_name_uk when present', () {
      final product = _buildProduct(product_name_uk: 'Українська назва');
      expect(product.getLocaleName(SupportedLanguage.uk),
          equals('Українська назва'));
    });

    test(
        'Case 13: Czech locale falls back through product_name when '
        'product_name_cs is null', () {
      final product = _buildProduct(product_name: 'Default name');
      expect(product.getLocaleName(SupportedLanguage.cs),
          equals('Default name'));
    });
    test('Case 13: Hungarian locale returns product_name_hu when present', () {
      final product = _buildProduct(
        product_name: 'Default Name - testValue',
        product_name_en: 'English Name - testValue',
        product_name_hu: 'Magyar név - testValue',
      );

      expect(
        product.getLocaleName(SupportedLanguage.hu),
        equals('Magyar név - testValue'),
      );
    });

    test('Case 14: Hungarian locale falls through to English when the name '
        'is absent', () {
      final product = _buildProduct(
        product_name: 'Default Name - testValue',
        product_name_en: 'English Name - testValue',
        product_name_hu: null,
      );

      expect(
        product.getLocaleName(SupportedLanguage.hu),
        equals('English Name - testValue'),
      );
    });

    test('Case 15: Spanish locale returns product_name_es when present', () {
      final product = _buildProduct(
        product_name: 'Default Name - testValue',
        product_name_en: 'English Name - testValue',
        product_name_es: 'Nombre español - testValue',
      );

      expect(
        product.getLocaleName(SupportedLanguage.es),
        equals('Nombre español - testValue'),
      );
    });

    test('Case 16: Spanish locale falls through to English when the name '
        'is absent', () {
      final product = _buildProduct(
        product_name: 'Default Name - testValue',
        product_name_en: 'English Name - testValue',
        product_name_es: null,
      );

      expect(
        product.getLocaleName(SupportedLanguage.es),
        equals('English Name - testValue'),
      );
    });
  });

  group('SupportedLanguage.fromCode', () {
    test('maps a Hungarian device locale, with or without a region', () {
      expect(SupportedLanguage.fromCode('hu_HU'), SupportedLanguage.hu);
      expect(SupportedLanguage.fromCode('hu'), SupportedLanguage.hu);
    });

    test('maps a Spanish device locale, with or without a region', () {
      expect(SupportedLanguage.fromCode('es_ES'), SupportedLanguage.es);
      expect(SupportedLanguage.fromCode('es_MX'), SupportedLanguage.es);
      expect(SupportedLanguage.fromCode('es'), SupportedLanguage.es);
    });

    test('a language without a SupportedLanguage value falls back to English',
        () {
      // Swedish has an ARB but no food-name language yet; the default arm
      // is what off_data_source and SPConst rely on for every such locale.
      expect(SupportedLanguage.fromCode('sv_SE'), SupportedLanguage.en);
    });
  });

  group('OFFProductDTO.fromJson brands coercion', () {
    test('Search-a-licious returns brands as a list; joined to a string', () {
      final product = OFFProductDTO.fromJson({
        'code': '1',
        'brands': ['Gerber', 'Yogurt Melts'],
      });
      expect(product.brands, 'Gerber, Yogurt Melts');
    });

    test('v2 returns brands as a comma-separated string; kept as-is', () {
      final product = OFFProductDTO.fromJson({
        'code': '1',
        'brands': 'Nutella',
      });
      expect(product.brands, 'Nutella');
    });

    test('null / empty brands normalise to null', () {
      expect(OFFProductDTO.fromJson({'code': '1'}).brands, isNull);
      expect(OFFProductDTO.fromJson({'code': '1', 'brands': ''}).brands, isNull);
      expect(
        OFFProductDTO.fromJson({'code': '1', 'brands': <dynamic>[]}).brands,
        isNull,
      );
    });

    test('Search-a-licious "xx:" brand prefix is stripped', () {
      final product = OFFProductDTO.fromJson({
        'code': '1',
        'brands': ['xx:德青源', 'xx:Seven Eleven', 'xx:', 'Gerber'],
      });
      expect(product.brands, '德青源, Seven Eleven, Gerber');
    });

    test('a colon that belongs to the brand is kept', () {
      final product = OFFProductDTO.fromJson({
        'code': '1',
        'brands': ['xx:Dr. Oetker: Vitalis', 'Foxx:Bar'],
      });
      expect(product.brands, 'Dr. Oetker: Vitalis, Foxx:Bar');
    });

    test('blank entries in a brands list are dropped', () {
      final product = OFFProductDTO.fromJson({
        'code': '1',
        'brands': ['', '  ', 'Real'],
      });
      expect(product.brands, 'Real');
    });
  });

  group('OFFWordResponseDTO.fromJson Search-a-licious envelope', () {
    test('maps the hits array onto products and reads page metadata', () {
      final response = OFFWordResponseDTO.fromJson({
        'count': 631,
        'page': 1,
        'page_size': 2,
        'page_count': 316,
        'hits': [
          {'code': '111', 'product_name': 'A', 'brands': ['X']},
          {'code': '222', 'product_name': 'B'},
        ],
      });

      expect(response.products, hasLength(2));
      expect(response.products.first.code, '111');
      expect(response.products.first.brands, 'X');
      expect(response.count, 631);
      expect(response.page_count, 316);
    });
  });

  // #1153: OFF's nutrient id for niacin is `vitamin-pp`, so the API emits
  // `vitamin-pp_100g` and never `niacin_100g`. A missing `@JsonKey` here made
  // every OFF product read niacin as null, silently dropping the value from
  // the daily figure. Locking the mapping in so a future rename doesn't
  // regress it back to nothing.
  group('OFFProductNutrimentsDTO.fromJson niacin mapping', () {
    test('reads niacin from vitamin-pp_100g', () {
      final nutriments = OFFProductNutrimentsDTO.fromJson({
        'vitamin-pp_100g': 12.5,
      });

      expect(nutriments.niacin_100g, 12.5);
    });

    test('leaves niacin null when vitamin-pp_100g is absent', () {
      final nutriments = OFFProductNutrimentsDTO.fromJson(<String, dynamic>{});

      expect(nutriments.niacin_100g, isNull);
    });

    test('does NOT read the historical, absent niacin_100g key', () {
      final nutriments = OFFProductNutrimentsDTO.fromJson({
        'niacin_100g': 99.9,
      });

      expect(nutriments.niacin_100g, isNull);
    });

    // Boundary crossing test #1153 asks for: parse a real vitamin-pp_100g
    // value the way OFF's v2 API emits it and check that the domain entity
    // reads niacin mg-scaled. `0.069` g / 100 g is Marmite (50184453) as
    // the live API returns it today (`_unit: g`); the entity applies the
    // OFF `_gToMg` (x1000) so the field lands at 69 mg / 100 g, which is
    // what the Marmite label prints.
    test(
      'MealNutrimentsEntity.fromOffNutriments scales vitamin-pp_100g '
      'to mg per 100 g',
      () {
        final nutriments = OFFProductNutrimentsDTO.fromJson({
          'vitamin-pp_100g': 0.069,
        });

        final entity = MealNutrimentsEntity.fromOffNutriments(nutriments);

        expect(entity.niacin100, closeTo(69.0, 1e-9));
      },
    );
  });
}

OFFProductDTO _buildProduct({
  String? product_name,
  String? product_name_en,
  String? product_name_fr,
  String? product_name_de,
  String? product_name_cs,
  String? product_name_it,
  String? product_name_tr,
  String? product_name_uk,
  String? product_name_hu,
  String? product_name_es,
}) {
  return OFFProductDTO(
    code: '123',
    product_name: product_name,
    product_name_en: product_name_en,
    product_name_fr: product_name_fr,
    product_name_de: product_name_de,
    product_name_cs: product_name_cs,
    product_name_it: product_name_it,
    product_name_tr: product_name_tr,
    product_name_uk: product_name_uk,
    product_name_hu: product_name_hu,
    product_name_es: product_name_es,
    brands: null,
    image_front_thumb_url: null,
    image_front_url: null,
    image_ingredients_url: null,
    image_nutrition_url: null,
    image_url: null,
    url: null,
    quantity: null,
    product_quantity: null,
    serving_quantity: null,
    serving_size: null,
    nutriments: null,
  );
}
