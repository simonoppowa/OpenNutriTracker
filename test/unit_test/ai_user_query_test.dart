import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/add_meal/data/app_language_note.dart';
import 'package:opennutritracker/features/add_meal/data/model_meal_photo_interpreter.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_estimate.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_items_api.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_photo_interpreter.dart';
import 'package:opennutritracker/features/add_meal/util/estimated_meal.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';

/// The second name a model gives where it writes `query` in English: the food
/// as the user calls it, which is what their own foods are saved under.
void main() {
  ParsedMealItem read(Map<String, Object?> reply, {String? statedIn}) =>
      validateParsedMealItems(
        mealItemsFromJson([reply]),
        statedIn: statedIn,
      ).items.single;

  group('the prompt', () {
    test('asks for it wherever it asks for English names', () {
      for (final code in ['en', 'es', 'hu', 'ru']) {
        expect(appLanguageNote(code), contains('"user_query"'), reason: code);
      }
    });

    test('does not where the query is in the user\'s language already', () {
      for (final code in ['de', 'pl', 'zh', 'cs', 'it', 'sk', 'tr', 'uk']) {
        expect(
          appLanguageNote(code),
          isNot(contains('user_query')),
          reason: code,
        );
      }
    });
  });

  group('the reply', () {
    test('keeps both names', () {
      final item = read({'query': 'eggs', 'user_query': ' huevos '});

      expect(item.query, 'eggs');
      expect(item.userQuery, 'huevos');
      expect(item.nameForUser, 'huevos');
    });

    test('without one is as before', () {
      final item = read({'query': 'eggs'});

      expect(item.userQuery, isNull);
      expect(item.nameForUser, 'eggs');
    });

    test('that repeats the query has no second name', () {
      expect(
        read({'query': 'Toast', 'user_query': 'toast '}).userQuery,
        isNull,
      );
    });

    for (final (reason, bad) in <(String, Object?)>[
      ('a number', 3),
      ('a list', ['huevos']),
      ('blank', '  '),
      ('null', null),
      ('no food name', '???'),
    ]) {
      test('loses a second name that is $reason, and keeps the food', () {
        final item = read({'query': 'eggs', 'user_query': bad, 'quantity': 2});

        expect(item.query, 'eggs');
        expect(item.quantity, 2);
        expect(item.userQuery, isNull);
      });
    }

    test('does not stand in for a missing query', () {
      expect(
        () => mealItemsFromJson([
          {'user_query': 'huevos'},
        ]),
        throwsA(isA<MealInterpreterException>()),
      );
    });

    test('keeps it when a unit the line does not state is dropped', () {
      final item = read({
        'query': 'milk',
        'user_query': 'leche',
        'quantity': 1,
        'unit': 'l',
      }, statedIn: 'un vaso de leche');

      expect(item.unit, isNull);
      expect(item.userQuery, 'leche');
    });
  });

  group('a photo', () {
    Future<ParsedMealItem> photo(ParsedMealItem item) async =>
        (await ModelMealPhotoInterpreter(_Api(item)).interpret(
          MealPhoto(bytes: Uint8List(1), mediaType: 'image/webp'),
        )).items.single;

    test('keeps it on a counted food', () async {
      final item = await photo(
        const ParsedMealItem(
          query: 'eggs',
          userQuery: 'huevos',
          quantity: 2,
          portion: 'large',
        ),
      );

      expect(item.portion, 'large');
      expect(item.userQuery, 'huevos');
    });

    test('keeps it where the amount is dropped', () async {
      final item = await photo(
        const ParsedMealItem(
          query: 'rice',
          userQuery: 'arroz',
          quantity: 200,
          unit: 'g',
        ),
      );

      expect(item.quantity, isNull);
      expect(item.userQuery, 'arroz');
    });
  });

  test('an accepted estimate is logged under the user\'s name', () {
    final meal = estimatedMeal(
      const ParsedMealItem(query: 'meat stew', userQuery: 'estofado de carne'),
      const MealEstimate(kcal: 400, carbs: 30, fat: 20, protein: 25),
    );

    expect(meal.name, 'estofado de carne');
  });
}

class _Api implements MealItemsApi {
  final ParsedMealItem item;

  _Api(this.item);

  @override
  Future<MealTextParseResult> requestItems({
    required MealContent content,
    required String system,
  }) async => MealTextParseResult(items: [item], errors: const []);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
