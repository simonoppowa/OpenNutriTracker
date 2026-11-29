import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/add_meal/data/model_meal_dish_photo_interpreter.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_items_api.dart';
import 'package:opennutritracker/features/add_meal/domain/photo_dish.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/resolve_parsed_meals_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/resolve_photo_dish_usecase.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';

/// Records the one call the dish interpreter makes and answers it.
class _FakeApi implements MealItemsApi {
  final Map<dynamic, dynamic> reply;
  MealContent? content;
  String? system;
  MealTool? tool;

  _FakeApi(this.reply);

  @override
  Future<Map<dynamic, dynamic>> requestToolInput({
    required MealContent content,
    required String system,
    required MealTool tool,
  }) async {
    this.content = content;
    this.system = system;
    this.tool = tool;
    return reply;
  }

  @override
  Future<MealTextParseResult> requestItems({
    required MealContent content,
    required String system,
  }) => throw UnimplementedError('the dish path never lists foods');
}

class _FakeResolver extends Fake implements ResolveParsedMealsUseCase {
  final Map<String, List<MealEntity>> candidates;
  final asked = <ParsedMealItem>[];

  _FakeResolver(this.candidates);

  @override
  Future<List<ResolvedMealItem>> resolve(List<ParsedMealItem> items) async {
    asked.addAll(items);
    return [
      for (final item in items)
        ResolvedMealItem(
          parsed: item,
          candidates: candidates[item.query] ?? const [],
          selectedIndex: 0,
          confidence: 1,
        ),
    ];
  }
}

MealEntity _meal(String name, {double? kcal = 100}) => MealEntity(
  code: name,
  name: name,
  url: null,
  mealQuantity: null,
  mealUnit: 'g',
  servingQuantity: null,
  servingUnit: 'g',
  servingSize: null,
  nutriments: kcal == null
      ? MealNutrimentsEntity.empty()
      : MealNutrimentsEntity(
          energyKcal100: kcal,
          carbohydrates100: 10,
          fat100: 5,
          proteins100: 3,
          sugars100: null,
          saturatedFat100: null,
          fiber100: null,
        ),
  source: MealSourceEntity.fdc,
);

void main() {
  group('photoDishFromJson', () {
    test('reads a dish with its estimated weights', () {
      final dish = photoDishFromJson({
        'dishName': ' Spaghetti Bolognese ',
        'kind': 'dish',
        'items': [
          {'query': 'Spaghetti gekocht', 'grams': 250},
          {'query': 'Hackfleisch', 'grams': 120.4},
          {'query': 'Tomate', 'grams': '80,6'},
        ],
      });

      expect(dish.name, 'Spaghetti Bolognese');
      expect(dish.kind, PhotoDishKind.dish);
      expect(dish.ingredients.map((i) => i.query), [
        'Spaghetti gekocht',
        'Hackfleisch',
        'Tomate',
      ]);
      expect(dish.ingredients.map((i) => i.grams), [250, 120, 81]);
    });

    test('nutrition the model added goes nowhere', () {
      final dish = photoDishFromJson({
        'kind': 'single',
        'calories': 900,
        'items': [
          {'query': 'Apfel', 'grams': 150, 'calories': 80, 'protein': 1},
        ],
      });

      expect(dish.ingredients.single.query, 'Apfel');
      expect(dish.ingredients.single.grams, 150);
    });

    test('a weight out of bounds keeps the food and loses the number', () {
      final dish = photoDishFromJson({
        'kind': 'dish',
        'items': [
          {'query': 'Reis', 'grams': 0},
          {'query': 'Soße', 'grams': 2500},
          {'query': 'Erbsen', 'grams': -20},
          {'query': 'Möhre', 'grams': 'viel'},
          {'query': 'Butter', 'grams': 10},
        ],
      });

      expect(dish.ingredients.map((i) => i.grams), [
        null,
        null,
        null,
        null,
        10,
      ]);
    });

    test('estimates adding up to more than a plate holds are all dropped', () {
      final dish = photoDishFromJson({
        'kind': 'dish',
        'items': [
          {'query': 'Kartoffeln', 'grams': 1800},
          {'query': 'Braten', 'grams': 1500},
        ],
      });

      expect(dish.ingredients.map((i) => i.query), ['Kartoffeln', 'Braten']);
      expect(dish.ingredients.every((i) => i.grams == null), isTrue);
    });

    test('items without a usable name are dropped, and at most '
        '$photoDishMaxIngredients are kept', () {
      final dish = photoDishFromJson({
        'kind': 'dish',
        'items': [
          {'query': '   '},
          {'name': 'Ei'},
          'Ei',
          for (var i = 0; i < 40; i++) {'query': 'Zutat $i', 'grams': 10},
        ],
      });

      expect(dish.ingredients, hasLength(photoDishMaxIngredients));
      expect(dish.ingredients.first.query, 'Zutat 0');
    });

    test('a missing kind is read from the number of items', () {
      expect(
        photoDishFromJson({
          'items': [
            {'query': 'Banane'},
          ],
        }).kind,
        PhotoDishKind.single,
      );
      expect(
        photoDishFromJson({
          'kind': 'soup',
          'items': [
            {'query': 'Linsen'},
            {'query': 'Möhre'},
          ],
        }).kind,
        PhotoDishKind.dish,
      );
    });

    test('an empty list is a photo without food, not a failure', () {
      final dish = photoDishFromJson({'kind': 'dish', 'items': []});

      expect(dish.isEmpty, isTrue);
    });

    test('no items, or none surviving, is a reply other than the one asked '
        'for', () {
      expect(
        () => photoDishFromJson({'kind': 'dish'}),
        throwsA(isA<MealInterpreterException>()),
      );
      expect(
        () => photoDishFromJson({
          'items': [
            {'name': 'Ei'},
          ],
        }),
        throwsA(isA<MealInterpreterException>()),
      );
    });
  });

  group('ModelMealDishPhotoInterpreter', () {
    test(
      'asks for the dish tool with its own prompt and the app language',
      () async {
        final api = _FakeApi({
          'kind': 'dish',
          'dishName': 'Rührei',
          'items': [
            {'query': 'Ei', 'grams': 120},
          ],
        });

        final dish = await ModelMealDishPhotoInterpreter(api).interpret(
          MealPhoto(
            bytes: Uint8List.fromList([1, 2, 3]),
            mediaType: 'image/webp',
          ),
          localeCode: 'de',
        );

        expect(api.tool, same(photoDishTool));
        final content = api.content! as MealPhotoContent;
        expect(content.mediaType, 'image/webp');
        expect(content.base64Data, 'AQID');
        expect(content.prompt, isNot(mealPhotoContentPrompt));
        expect(api.system, contains('"de"'));
        expect(api.system, contains('Never return calories'));
        expect(dish.name, 'Rührei');
        expect(dish.ingredients.single.grams, 120);
      },
    );

    test('the schema carries no nutrition field', () {
      final items = (photoDishToolSchema['properties']! as Map)['items'] as Map;
      final fields = ((items['items'] as Map)['properties'] as Map).keys;

      expect(fields, unorderedEquals(['query', 'grams']));
    });
  });

  group('ResolvePhotoDishUseCase', () {
    test(
      'a bundled basic food is the first choice, and needs no search',
      () async {
        final egg = _meal('Hühnerei, gesamt, roh');
        final resolver = _FakeResolver({});
        final useCase = ResolvePhotoDishUseCase(
          resolver,
          (query, languageCode) async => query == 'Ei' ? [egg] : const [],
        );

        final draft = await useCase.resolve(
          const PhotoDish(
            name: 'Rührei',
            kind: PhotoDishKind.dish,
            ingredients: [PhotoDishIngredient(query: 'Ei', grams: 120)],
          ),
          localeCode: 'de',
        );

        expect(draft.matched.single.meal, same(egg));
        expect(resolver.asked, isEmpty);
      },
    );

    test(
      'the rest go through the resolver, skipping foods without energy',
      () async {
        final thin = _meal('Parmesan (Open Food Facts)', kcal: null);
        final cheese = _meal('Parmesan');
        final resolver = _FakeResolver({
          'Parmesan': [thin, cheese],
          'Trüffel': [_meal('Trüffel ohne Werte', kcal: null)],
        });
        final useCase = ResolvePhotoDishUseCase(
          resolver,
          (query, languageCode) async => const [],
        );

        final draft = await useCase.resolve(
          const PhotoDish(
            name: null,
            kind: PhotoDishKind.dish,
            ingredients: [
              PhotoDishIngredient(query: 'Parmesan', grams: 20),
              PhotoDishIngredient(query: 'Trüffel', grams: 5),
            ],
          ),
        );

        expect(draft.matches.first.meal, same(cheese));
        expect(draft.unmatched, ['Trüffel']);
        expect(resolver.asked.first.quantity, 20);
        expect(resolver.asked.first.unit, 'g');
      },
    );
  });
}
