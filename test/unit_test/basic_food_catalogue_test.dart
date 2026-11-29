import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/add_meal/data/basic_foods/basic_food_catalogue.dart';
import 'package:opennutritracker/features/add_meal/data/dto/sp/sp_const.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';

Map<String, dynamic> _entry(
  String bls,
  String de, {
  String? en,
  List<String> termsDe = const [],
  String unit = 'g',
  Map<String, dynamic>? portion,
  double kcal = 100,
}) => {
  'bls': bls,
  'names': {'de': de, 'en': ?en},
  'terms': {'de': termsDe},
  'unit': unit,
  'portion': ?portion,
  'nutriments': {
    'kcal': kcal,
    'proteins': 10.5,
    'carbohydrates': 70,
    'fat': 1.1,
    'sodium': 2,
    'vitaminB12': 0.4,
  },
};

String _file(List<Map<String, dynamic>> foods) => jsonEncode({'foods': foods});

final _sample = _file([
  _entry(
    'C112000',
    'Weizenmehl Type 405',
    en: 'Wheat flour type 405',
    termsDe: ['mehl', 'weissmehl'],
    kcal: 343,
  ),
  _entry(
    'E111100',
    'Hühnerei, gesamt, roh',
    en: 'Chicken egg, whole, raw',
    termsDe: ['ei', 'eier'],
    portion: {
      'grams': 60,
      'labels': {'de': '1 Stück', 'en': '1 piece'},
    },
    kcal: 137,
  ),
  _entry('M111300', 'Vollmilch 3,5 % Fett', termsDe: ['milch'], unit: 'ml'),
  _entry('F503100', 'Äpfel, roh', termsDe: ['apfel']),
  _entry('M111400', 'Ziegenmilch', termsDe: ['milch']),
]);

List<String?> _names(List<BasicFood> foods) => [
  for (final f in foods) f.names['de'],
];

void main() {
  final foods = parseBasicFoods(_sample);

  group('searchBasicFoods', () {
    List<BasicFood> search(String q, [String lang = 'de']) =>
        searchBasicFoods(foods, q, languageCode: lang);

    test('finds flour by a term the name does not start with', () {
      expect(_names(search('Mehl')), ['Weizenmehl Type 405']);
    });

    test('finds eggs by the plural the user types', () {
      expect(_names(search('Eier')), ['Hühnerei, gesamt, roh']);
    });

    test('folds umlauts both ways', () {
      expect(_names(search('apfel')), ['Äpfel, roh']);
      expect(_names(search('Äpf')), ['Äpfel, roh']);
    });

    test('prefixes match while typing', () {
      expect(_names(search('wei')), contains('Weizenmehl Type 405'));
    });

    test('every query word must match', () {
      expect(search('mehl milch'), isEmpty);
    });

    test('an exact term ranks first, ties keep the file order', () {
      expect(_names(search('milch')), ['Vollmilch 3,5 % Fett', 'Ziegenmilch']);
    });

    test('the start of the name ranks before a word further in', () {
      expect(_names(search('ziegen')).first, 'Ziegenmilch');
    });

    test('a language without names finds nothing', () {
      expect(search('mehl', 'fr'), isEmpty);
    });

    test('an empty query finds nothing', () {
      expect(search('  '), isEmpty);
    });
  });

  group('parseBasicFoods', () {
    test('skips entries without a name, a valid unit or energy', () {
      final parsed = parseBasicFoods(
        _file([
          {
            'bls': 'X1',
            'names': <String, String>{},
            'unit': 'g',
            'nutriments': {'kcal': 1},
          },
          {
            'bls': 'X2',
            'names': {'de': 'A'},
            'unit': 'cup',
            'nutriments': {'kcal': 1},
          },
          {
            'bls': 'X3',
            'names': {'de': 'B'},
            'unit': 'g',
            'nutriments': <String, dynamic>{},
          },
          _entry('X4', 'C'),
        ]),
      );
      expect([for (final f in parsed) f.blsCode], ['X4']);
    });

    test('drops a portion without a positive weight', () {
      final parsed = parseBasicFoods(
        _file([
          _entry(
            'X5',
            'D',
            portion: {
              'grams': 0,
              'labels': {'de': '1 Stück'},
            },
          ),
        ]),
      );
      expect(parsed.single.portion, isNull);
    });
  });

  group('BasicFood.toMealEntity', () {
    final egg = foods.firstWhere((f) => f.blsCode == 'E111100');

    test('is a BLS reference food marked as basic', () {
      final meal = egg.toMealEntity('de');
      expect(meal.code, '${MealEntity.basicFoodCodePrefix}E111100');
      expect(meal.isBasicFood, isTrue);
      expect(meal.source, MealSourceEntity.fdc);
      expect(meal.backendSource, SPConst.blsSourceCode);
      expect(meal.detailed, isTrue);
      expect(meal.url, isNull);
    });

    test('carries the BLS values per 100 g', () {
      final n = egg.toMealEntity('de').nutriments;
      expect(n.energyKcal100, 137);
      expect(n.proteins100, 10.5);
      expect(n.sodium100, 2);
      expect(n.vitaminB12100, 0.4);
    });

    test('offers its portion in the reader\'s language', () {
      final de = egg.toMealEntity('de');
      expect(de.name, 'Hühnerei, gesamt, roh');
      expect(de.servingQuantity, 60);
      expect(de.servingSize, '1 Stück (60 g)');
      expect(de.portions.single.label, '1 Stück');
      expect(de.portions.single.englishLabel, '1 piece');

      final en = egg.toMealEntity('en');
      expect(en.name, 'Chicken egg, whole, raw');
      expect(en.servingSize, '1 piece (60 g)');
    });

    test('a drink keeps millilitres', () {
      final milk = foods.firstWhere((f) => f.blsCode == 'M111300');
      expect(milk.toMealEntity('de').mealUnit, 'ml');
    });
  });

  group('BasicFoodCatalogue', () {
    test('loads the bundle once and searches it', () async {
      final bundle = _FakeBundle(_sample);
      final catalogue = BasicFoodCatalogue(bundle: bundle);
      expect(catalogue.search('mehl', languageCode: 'de'), isEmpty);

      await Future.wait([catalogue.load(), catalogue.load()]);

      expect(bundle.reads, 1);
      expect(
        catalogue.search('mehl', languageCode: 'de').single.name,
        'Weizenmehl Type 405',
      );
    });

    test('a broken file leaves it empty instead of throwing', () async {
      final catalogue = BasicFoodCatalogue(bundle: _FakeBundle('not json'));
      await catalogue.load();
      expect(catalogue.isLoaded, isFalse);
      expect(catalogue.search('mehl', languageCode: 'de'), isEmpty);
    });

    test('returns at most maxResults', () async {
      final many = _file([
        for (var i = 0; i < 20; i++)
          _entry('K$i', 'Käse $i', termsDe: ['kase']),
      ]);
      final catalogue = BasicFoodCatalogue(bundle: _FakeBundle(many));
      await catalogue.load();
      expect(
        catalogue.search('käse', languageCode: 'de'),
        hasLength(BasicFoodCatalogue.maxResults),
      );
    });
  });
  group('the bundled list', () {
    final bundled = parseBasicFoods(
      File(BasicFoodCatalogue.assetPath).readAsStringSync(),
    );
    String? first(String q, [String lang = 'de']) {
      final hits = searchBasicFoods(bundled, q, languageCode: lang);
      return hits.isEmpty ? null : hits.first.names[lang];
    }

    test('is not empty and every entry has both names', () {
      expect(bundled.length, greaterThan(150));
      for (final f in bundled) {
        expect(f.names['de'], isNotNull, reason: f.blsCode);
        expect(f.names['en'], isNotNull, reason: f.blsCode);
      }
    });

    test('answers the everyday German queries with the plain food', () {
      expect(first('Mehl'), 'Weizen Mehl, Type 405');
      expect(first('Eier'), 'Hühnerei roh');
      expect(first('Ei'), 'Hühnerei roh');
      expect(first('Milch'), 'Vollmilch frisch, 3,5 % Fett, pasteurisiert');
      expect(first('Tomate'), 'Tomate roh');
      expect(first('Tomaten'), 'Tomate roh');
      expect(first('Äpfel'), 'Apfel roh');
      expect(first('Butter'), 'Butter mild gesäuert');
      expect(first('Zucker'), 'Zucker weiß (Raffinadezucker/Weißzucker)');
      expect(first('Reis'), 'Reis poliert, roh');
      expect(first('Nudeln'), 'Teigwaren eifrei, roh');
      expect(first('Kartoffeln'), 'Kartoffel geschält, roh');
      expect(first('Hähnchenbrust'), 'Hähnchen Brust, ohne Haut, roh');
    });

    test('answers English queries too', () {
      expect(first('flour', 'en'), 'Wheat flour, Type 405');
      expect(first('eggs', 'en'), 'Chicken egg raw');
      expect(first('milk', 'en'), 'Whole milk, fresh, 3.5 % fat, pasteurised');
    });

    test('drinks from BLS groups N and P are in millilitres', () {
      final water = bundled.firstWhere((f) => f.blsCode == 'N110000');
      expect(water.unit, 'ml');
      final milk = bundled.firstWhere((f) => f.blsCode == 'M111300');
      expect(
        milk.unit,
        'g',
        reason: 'same rule as BLS records from the backend',
      );
    });
  });
}

class _FakeBundle extends CachingAssetBundle {
  final String content;
  int reads = 0;

  _FakeBundle(this.content);

  @override
  Future<ByteData> load(String key) async {
    reads++;
    final bytes = utf8.encode(content);
    return ByteData.sublistView(bytes);
  }

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    reads++;
    return content;
  }
}
