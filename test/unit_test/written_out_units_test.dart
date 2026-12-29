import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/features/add_meal/data/anthropic_meal_items_api.dart';
import 'package:opennutritracker/features/add_meal/data/model_meal_text_interpreter.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/read_meal_photo_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/read_meal_text_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/resolve_parsed_meals_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/search_products_usecase.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/bulk_add_bloc.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';
import 'package:opennutritracker/features/meal_detail/util/meal_quantity_converter.dart';

/// Finds any food, and one serving of it is 50 g: a number that lost its unit
/// is logged as that many servings.
class _FindsAnything implements SearchProductsUseCase {
  @override
  Future<SearchProductsResult> searchOFFProductsByString(
    String searchString, {
    bool skipRemote = false,
  }) async => SearchProductsResult(
    meals: [
      MealEntity(
        code: searchString,
        name: searchString,
        url: null,
        mealQuantity: null,
        mealUnit: null,
        servingQuantity: 50,
        servingUnit: 'g',
        servingSize: '1 (50 g)',
        source: MealSourceEntity.off,
        // A food without these is held back, not logged as 0.
        nutriments: const MealNutrimentsEntity(
          energyKcal100: 100,
          carbohydrates100: 10,
          fat100: 5,
          proteins100: 5,
          sugars100: null,
          saturatedFat100: null,
          fiber100: null,
        ),
      ),
    ],
    remoteSourceEmpty: false,
  );

  @override
  Future<SearchProductsResult> searchFDCFoodByString(
    String searchString, {
    bool skipRemote = false,
    bool forResolution = false,
  }) async => const SearchProductsResult(meals: [], remoteSourceEmpty: false);

  @override
  Future<MealEntity?> fetchFullOffRecord(MealEntity meal) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Storage implements FlutterSecureStorage {
  final Map<String, String> values;

  _Storage(this.values);

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => values[key];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The rows for a typed [line], read by the parser, or by a model that
/// answers with [reply].
Future<List<BulkAddRow>> rowsFor(
  String line, {
  List<Map<String, dynamic>>? reply,
}) async {
  final client = MockClient(
    (_) async => http.Response.bytes(
      utf8.encode(
        jsonEncode({
          'content': [
            {
              'type': 'tool_use',
              'name': 'log_meal_items',
              'input': {'items': reply},
            },
          ],
        }),
      ),
      200,
      headers: {'content-type': 'application/json'},
    ),
  );
  final bloc = BulkAddBloc(
    ResolveParsedMealsUseCase(_FindsAnything()),
    ReadMealTextUseCase(
      AiCredentialStorage(
        _Storage(
          reply == null
              ? {}
              : {
                  'AiTermsAcceptedTag': 'true',
                  'AiAssistEnabledTag': 'true',
                  'AiApiKeyTag.anthropic': 'test-key',
                },
        ),
      ),
      (_) => ModelMealTextInterpreter(
        AnthropicMealItemsApi(client, () => 'test-key'),
      ),
    ),
    ReadMealPhotoUseCase(
      AiCredentialStorage(_Storage({})),
      (_) => throw StateError('no photo here'),
    ),
  );
  addTearDown(bloc.close);
  bloc.add(ParseBulkTextEvent(text: line, usesImperialUnits: false));
  final state =
      await bloc.stream.firstWhere((s) => s is BulkAddLoadedState)
          as BulkAddLoadedState;
  expect(state.source == BulkAddReadSource.model, reply != null);
  return state.rows;
}

/// What the diary gets for [row], in g or ml, or null when it is held back.
double? loggedAmount(BulkAddRow row) => row.willBeLogged
    ? convertQuantityToBaseUnit(
        double.parse(row.amountText),
        row.effectiveUnit,
        row.meal!,
      )
    : null;

void main() {
  group('from the typed line to the diary, without AI', () {
    for (final (line, food, amount) in [
      ('200 grams rice', 'rice', 200),
      ('200 Gramm Reis', 'Reis', 200),
      ('300 г гречки', 'гречки', 300),
      ('200 мл молока', 'молока', 200),
      ('200 gr pilav', 'pilav', 200),
      ('2 dl Milch', 'Milch', 200),
      ('rice 200 grams', 'rice', 200),
      ('Milch 2 dl', 'Milch', 200),
      ('гречка 300 г', 'гречка', 300),
      ('1,000 g flour', 'flour', 1000),
      ('1.500 ml water', 'water', 1500),
      ('½ l Milch', 'Milch', 500),
      ('3 x 330 ml beer', 'beer', 990),
      // Servings of 50 g.
      ('1/2 avocado', 'avocado', 25),
      ('2x eggs', 'eggs', 100),
    ]) {
      test('$line is $amount', () async {
        final row = (await rowsFor(line)).single;

        expect(loggedAmount(row), amount);
        expect(row.resolved.parsed.query, food);
      });
    }

    test('while a count is still servings', () async {
      expect(loggedAmount((await rowsFor('2 large eggs')).single), 100);
    });
  });

  group('from the typed line to the diary, read by a model', () {
    for (final (line, quantity, unit, amount) in [
      // The unit as typed, which the schema's list does not hold.
      ('200 grams rice', 200, 'grams', 200),
      ('200 Gramm Reis', 200, 'Gramm', 200),
      ('300 г гречки', 300, 'г', 300),
      ('200 gr pilav', 200, 'gr', 200),
      ('2 dl Milch', 2, 'dl', 200),
      ('Milch 2 dl', 2, 'dl', 200),
      ('33 cl birra', 33, 'cl', 330),
      ('2 Pfund Mehl', 2, 'Pfund', 1000),
      // The unit from the list.
      ('200 grams rice', 200, 'g', 200),
      ('200 мл молока', 200, 'ml', 200),
      ('rice 200 grams', 200, 'g', 200),
      ('2 Pfund Mehl', 1, 'kg', 1000),
      // In the middle of a phrase.
      ('стакан 200 мл молока с мёдом', 200, 'ml', 200),
      ('a bowl of 200 grams rice with herbs', 200, 'g', 200),
    ]) {
      test('$line, answered with $quantity $unit, is $amount', () async {
        final rows = await rowsFor(
          line,
          reply: [
            {'query': 'food', 'quantity': quantity, 'unit': unit},
          ],
        );

        expect(loggedAmount(rows.single), amount);
      });
    }

    for (final (line, quantity, unit) in [
      ('ein Glas Milch', 1, 'l'),
      ('2 dl Milch', 2, 'ml'),
      ('2 dl Milch', 2, null),
      ('two grams salt', 2, 'grams'),
      ('2 libras de arroz', 2, 'lb'),
    ]) {
      test('$line, answered with $quantity $unit, is held back', () async {
        final rows = await rowsFor(
          line,
          reply: [
            {'query': 'food', 'quantity': quantity, 'unit': unit},
          ],
        );

        expect(loggedAmount(rows.single), isNull);
      });
    }
  });

  /// [line] is [quantity] in [unit] of [food].
  void reads(String line, String food, double quantity, String unit) =>
      test('"$line" is $quantity $unit of $food', () {
        final result = parseMealText(line);
        expect(result.errors, isEmpty);
        final item = result.items.single;

        expect(item.query, food);
        expect(item.quantity, closeTo(quantity, 0.001));
        expect(item.unit, unit);
      });

  group('a unit in the languages the app ships', () {
    group('English', () {
      reads('1 gram salt', 'salt', 1, 'g');
      reads('2 kilos potatoes', 'potatoes', 2000, 'g');
      reads('1.5 kilograms flour', 'flour', 1500, 'g');
      reads('250 millilitres milk', 'milk', 250, 'ml');
      reads('250 milliliters milk', 'milk', 250, 'ml');
      reads('33 centilitres beer', 'beer', 330, 'ml');
      reads('2 decilitres cream', 'cream', 200, 'ml');
      reads('1 litre water', 'water', 1000, 'ml');
      reads('2 liters water', 'water', 2000, 'ml');
      reads('4 ounces steak', 'steak', 4, 'oz');
      reads('1 pound mince', 'mince', 453.59237, 'g');
      reads('2 lbs mince', 'mince', 907.18474, 'g');
      reads('12 fl oz cola', 'cola', 12, 'fl.oz');
      reads('cola 12 fl. oz.', 'cola', 12, 'fl.oz');
    });

    group('German', () {
      reads('1 Kilo Äpfel', 'Äpfel', 1000, 'g');
      reads('1 Kilogramm Mehl', 'Mehl', 1000, 'g');
      reads('250 Milliliter Milch', 'Milch', 250, 'ml');
      reads('4 Zentiliter Rum', 'Rum', 40, 'ml');
      reads('2 Deziliter Rahm', 'Rahm', 200, 'ml');
      reads('1 Liter Milch', 'Milch', 1000, 'ml');
      reads('2 Unzen Käse', 'Käse', 2, 'oz');
      // Bottles of a litre.
      reads('2 Literflaschen Cola', 'Cola', 2000, 'ml');
      // Half a kilo, and not the 453.59 g of an English pound.
      reads('2 Pfund Kartoffeln', 'Kartoffeln', 1000, 'g');
    });

    group('Turkish', () {
      reads('200 gram pilav', 'pilav', 200, 'g');
      reads('1 kilogram un', 'un', 1000, 'g');
      reads('200 mililitre süt', 'süt', 200, 'ml');
      reads('33 santilitre bira', 'bira', 330, 'ml');
      reads('2 desilitre süt', 'süt', 200, 'ml');
      reads('1 litre su', 'su', 1000, 'ml');
      reads('1 lt su', 'su', 1000, 'ml');
      // A Turkish capital i.
      reads('2 LİTRE SÜT', 'SÜT', 2000, 'ml');
      reads('AYRAN 200 MİLİLİTRE', 'AYRAN', 200, 'ml');
      reads('1 KİLO UN', 'UN', 1000, 'g');
      reads('İNCİR 200 GRAM', 'İNCİR', 200, 'g');
    });

    group('Czech and Slovak', () {
      reads('2 gramy soli', 'soli', 2, 'g');
      reads('200 gramů rýže', 'rýže', 200, 'g');
      reads('200 gramov ryže', 'ryže', 200, 'g');
      reads('2 kila brambor', 'brambor', 2000, 'g');
      reads('5 kil brambor', 'brambor', 5000, 'g');
      reads('5 kíl zemiakov', 'zemiakov', 5000, 'g');
      reads('2 kilá zemiakov', 'zemiakov', 2000, 'g');
      reads('20 dek salámu', 'salámu', 200, 'g');
      reads('5 kilogramů mouky', 'mouky', 5000, 'g');
      reads('250 mililitrů mléka', 'mléka', 250, 'ml');
      reads('250 mililitrov mlieka', 'mlieka', 250, 'ml');
      reads('4 centilitry rumu', 'rumu', 40, 'ml');
      reads('2 deci vína', 'vína', 200, 'ml');
      reads('2 decilitry mléka', 'mléka', 200, 'ml');
      reads('2 litry vody', 'vody', 2000, 'ml');
      reads('5 litrov vody', 'vody', 5000, 'ml');
      reads('2 unce sýra', 'sýra', 2, 'oz');
    });

    group('Polish', () {
      reads('200 gramów ryżu', 'ryżu', 200, 'g');
      reads('20 dag szynki', 'szynki', 200, 'g');
      reads('20 deko szynki', 'szynki', 200, 'g');
      reads('2 kilogramy mąki', 'mąki', 2000, 'g');
      reads('250 mililitrów mleka', 'mleka', 250, 'ml');
      reads('4 centylitry rumu', 'rumu', 40, 'ml');
      reads('2 decylitry mleka', 'mleka', 200, 'ml');
      reads('5 litrów wody', 'wody', 5000, 'ml');
      reads('2 uncje sera', 'sera', 2, 'oz');
    });

    group('Hungarian', () {
      reads('200 gramm rizs', 'rizs', 200, 'g');
      reads('20 deka sonka', 'sonka', 200, 'g');
      reads('2 kiló krumpli', 'krumpli', 2000, 'g');
      reads('2 deciliter tej', 'tej', 200, 'ml');
      reads('4 centiliter rum', 'rum', 40, 'ml');
      reads('1 liter víz', 'víz', 1000, 'ml');
      reads('2 uncia sajt', 'sajt', 2, 'oz');
    });

    group('Italian and Spanish', () {
      reads('200 grammi riso', 'riso', 200, 'g');
      reads('2 etti prosciutto', 'prosciutto', 200, 'g');
      reads('1 chilo patate', 'patate', 1000, 'g');
      reads('250 millilitri latte', 'latte', 250, 'ml');
      reads('33 centilitri birra', 'birra', 330, 'ml');
      reads('2 decilitri latte', 'latte', 200, 'ml');
      reads('2 litri acqua', 'acqua', 2000, 'ml');
      reads('200 gramos arroz', 'arroz', 200, 'g');
      reads('2 kilogramos patatas', 'patatas', 2000, 'g');
      reads('250 mililitros leche', 'leche', 250, 'ml');
      reads('33 centilitros cerveza', 'cerveza', 330, 'ml');
      reads('2 decilitros leche', 'leche', 200, 'ml');
      reads('2 litros agua', 'agua', 2000, 'ml');
    });

    group('Russian and Ukrainian', () {
      reads('200 грамм риса', 'риса', 200, 'g');
      reads('200 граммов риса', 'риса', 200, 'g');
      reads('200 гр риса', 'риса', 200, 'g');
      reads('200 грамів рису', 'рису', 200, 'g');
      reads('2 кг картошки', 'картошки', 2000, 'g');
      reads('1 кило яблок', 'яблок', 1000, 'g');
      reads('2 килограмма муки', 'муки', 2000, 'g');
      reads('2 кілограми борошна', 'борошна', 2000, 'g');
      reads('250 миллилитров молока', 'молока', 250, 'ml');
      reads('250 мілілітрів молока', 'молока', 250, 'ml');
      reads('4 сантилитра рома', 'рома', 40, 'ml');
      reads('2 децилитра молока', 'молока', 200, 'ml');
      reads('2 децилітри молока', 'молока', 200, 'ml');
      reads('1,5 л воды', 'воды', 1500, 'ml');
      reads('2 литра воды', 'воды', 2000, 'ml');
      reads('5 літрів води', 'води', 5000, 'ml');
      reads('2 унции сыра', 'сыра', 2, 'oz');
      reads('2 унції сиру', 'сиру', 2, 'oz');
    });

    group('Chinese', () {
      reads('2公斤土豆', '土豆', 2000, 'g');
      reads('200公克米饭', '米饭', 200, 'g');
      reads('1公升牛奶', '牛奶', 1000, 'ml');
      reads('2分升牛奶', '牛奶', 200, 'ml');
      reads('33厘升啤酒', '啤酒', 330, 'ml');
      reads('4盎司牛排', '牛排', 4, 'oz');
      reads('1磅牛肉', '牛肉', 453.59237, 'g');
      reads('米饭200公克', '米饭', 200, 'g');
      // Nothing of the food goes into a unit in Latin letters.
      reads('1 liter牛奶 加糖', '牛奶 加糖', 1000, 'ml');
    });
  });

  group('however it is typed', () {
    reads('200г гречки', 'гречки', 200, 'g');
    reads('200grams rice', 'rice', 200, 'g');
    reads('гречка 200г', 'гречка', 200, 'g');
    reads('0,5 Liter Milch', 'Milch', 500, 'ml');
    reads('0,5кг картошки', 'картошки', 500, 'g');
    reads('200 gr. pilav', 'pilav', 200, 'g');
    reads('pilav 200 gr.', 'pilav', 200, 'g');
    reads('200 г. гречки', 'гречки', 200, 'g');
    reads('100 g. toast', 'toast', 100, 'g');
    reads('200 GRAMM REIS', 'REIS', 200, 'g');
    reads('200 Г ГРЕЧКИ', 'ГРЕЧКИ', 200, 'g');
    reads('200 МЛ МОЛОКА', 'МОЛОКА', 200, 'ml');
    reads('2 DL Milch', 'Milch', 200, 'ml');
    reads('200 grams Liter-Flasche', 'Liter-Flasche', 200, 'g');

    test('a list of them', () {
      final items = parseMealText('200 г риса, 2 яйца; 2 dl Milch').items;

      expect(items.map((i) => (i.query, i.quantity, i.unit)), [
        ('риса', 200, 'g'),
        ('яйца', 2, null),
        ('Milch', 200, 'ml'),
      ]);
    });

    test('the bounds apply to the converted amount', () {
      expect(parseMealText('15 килограммов муки').errors, [
        const QuantityTooLargeError(1, 10000),
      ]);
      expect(parseMealText('0 grams salt').errors, [
        const QuantityTooSmallError(1),
      ]);
      expect(parseMealText('-5 grams salt').errors, [
        const QuantityTooSmallError(1),
      ]);
    });
  });

  group('no unit, so the number is a count', () {
    for (final (count, food) in [
      // A word that only starts like a unit.
      (2, 'large eggs'),
      (3, 'granola bars'),
      (2, 'lemons'),
      (5, 'litchis'),
      (2, 'glasses milk'),
      (3, 'graham crackers'),
      (2, 'granny smith apples'),
      (1, 'kiwi smoothie'),
      (2, 'ozark burgers'),
      (2, 'pounded yams'),
      (3, 'Grapefruits rosa'),
      (2, 'Laugenbrezeln mit Butter'),
      (3, 'Grammelknödel mit Kraut'),
      (2, 'Pfundstücke Brot'),
      (2, 'gramigna alla salsiccia'),
      (1, 'literatka wina'),
      (2, 'literally huge eggs'),
      (2, 'груши спелые'),
      (3, 'граната больших'),
      (2, 'лаваша тонких'),
      (2, 'мандарина сладких'),
      (2, 'кивi свiжих'),
      (4, 'dlouhé rohlíky'),
      (2, 'dátiles frescos'),
      (2, 'lahmacun acılı'),
      (3, 'gözleme peynirli'),
      (2, 'dağ çileği'),
      (2, 'lángos sajtos'),
      (2, 'gołąbki z ryżem'),
      (2, 'uncooked eggs'),
      // A unit is not the first word.
      (2, 'cups dl milk'),
      (2, 'Liter-Flaschen Cola'),
      // As much the name of a food as a unit.
      (2, 'pound cakes'),
      (1, 'pound cake with cream'),
      (2, 'chili peppers'),
      (1, 'chili con carne'),
      (2, 'gram flour pancakes'),
      // Not the same amount everywhere.
      (2, 'libras de arroz'),
      (2, 'onzas de chocolate'),
      (2, 'funty mąki'),
      (2, 'фунта муки'),
      (2, 'ons kaas'),
      // Groß, as a cookbook writes it.
      (2, 'gr. Eier'),
      (1, 'gr. Zwiebel'),
      // Cups and spoons.
      (2, 'ст. л. сахара'),
      (2, 'EL Öl'),
      // The strength of a tablet.
      (500, 'mg vitamin C'),
      // Right to left, in a language the app does not ship.
      (200, 'غرام أرز'),
    ]) {
      test('$count $food', () {
        final item = parseMealText('$count $food').items.single;

        expect(item.query, food);
        expect(item.quantity, count);
        expect(item.unit, isNull);
      });
    }

    test('1磅蛋糕 is a cake', () {
      final item = parseMealText('1磅蛋糕').items.single;

      expect(item.query, '磅蛋糕');
      expect(item.quantity, 1);
      expect(item.unit, isNull);
    });

    test('a food name with a number at its end keeps it', () {
      for (final name in ['Magnesium 400 mg', 'patate 2 chili']) {
        final item = parseMealText(name).items.single;

        expect(item.query, name);
        expect(item.quantity, isNull);
      }
    });

    test('a food name that is or holds a unit word stays whole', () {
      for (final name in [
        'pound cake',
        'gram flour',
        'Literflasche Wasser',
        'chili con carne',
        'Gramm',
        'л',
      ]) {
        final item = parseMealText(name).items.single;

        expect(item.query, name);
        expect(item.quantity, isNull);
      }
    });
  });

  group('a line states a unit', () {
    for (final line in [
      'стакан 200 мл молока с мёдом',
      'два яйца и 200 г творога',
      'a bowl of 200 grams rice with herbs',
      'ein Glas mit 2 dl Milch und Honig',
      '一碗200公克米饭',
      '200克toast',
    ]) {
      test(line, () => expect(textStatesAUnit(line), isTrue));
    }

    for (final line in [
      'два яйца и 2 груши спелые',
      'eggs and 2 pound cakes with cream',
      'Salat mit 2 gr. Eiern und Brot',
      'tea with 3 granola bars and jam',
      'vitamin B12 грамм',
      '一个1磅蛋糕',
    ]) {
      test('but not $line', () => expect(textStatesAUnit(line), isFalse));
    }
  });

  test('no unit reaches the review row that it does not know', () {
    for (final name in ['g', 'gr', 'dl', 'cl', 'кг', '公斤', 'lbs', 'Pfund']) {
      final item = parseMealText('2 $name food').items.singleOrNull;

      expect(item?.unit, isIn(['g', 'ml', 'oz', 'fl.oz']), reason: name);
    }
  });
}
