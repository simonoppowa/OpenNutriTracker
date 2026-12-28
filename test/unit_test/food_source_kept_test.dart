import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_ingredient_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/features/add_meal/data/dto/sp/sp_const.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/edit_meal/presentation/bloc/edit_meal_bloc.dart';
import 'package:opennutritracker/features/home/domain/entity/shared_meal_payload.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_info_button.dart';
import 'package:opennutritracker/features/recipes/domain/entity/shared_recipe_payload.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../helpers/test_l10n.dart';

// The database a backend food came from (`MealEntity.backendSource`) has to
// survive an edit and a share: without it the food's page credits USDA.

MealEntity _food({
  String? code = '456',
  String name = 'Haferflocken',
  String? backendSource = 'bls',
  MealSourceEntity source = MealSourceEntity.fdc,
  bool machineTranslatedName = false,
  double kcal = 372.5,
  double carbs = 58.7,
  double fat = 7.1,
  double protein = 13.2,
}) => MealEntity(
  code: code,
  name: name,
  url: null,
  mealQuantity: null,
  mealUnit: 'g',
  servingQuantity: null,
  servingUnit: 'g',
  servingSize: null,
  nutriments: MealNutrimentsEntity(
    energyKcal100: kcal,
    carbohydrates100: carbs,
    fat100: fat,
    proteins100: protein,
    sugars100: 0.7,
    saturatedFat100: 1.3,
    fiber100: 10,
  ),
  source: source,
  backendSource: backendSource,
  machineTranslatedName: machineTranslatedName,
);

SharedMealPayload _mealShare(List<MealEntity> meals) =>
    SharedMealPayload.fromIntakeList([
      for (final meal in meals)
        IntakeEntity(
          id: 'i-${meal.code}',
          meal: meal,
          amount: 50,
          unit: 'g',
          dateTime: DateTime(2026, 12, 28),
          type: IntakeTypeEntity.breakfast,
        ),
    ]);

SharedRecipePayload _recipeShare(List<MealEntity> foods) =>
    SharedRecipePayload.fromRecipe(
      RecipeEntity(
        id: 'r',
        name: 'Porridge',
        description: null,
        ingredients: [
          for (final food in foods)
            RecipeIngredientEntity(
              snapshotMeal: food,
              amount: 50,
              unit: 'g',
              convertedAmountG: 50,
            ),
        ],
        totalWeightG: 50.0 * foods.length,
        aggregatedNutrimentsPer100: MealNutrimentsEntity.empty(),
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
        servingsCount: 1,
      ),
    );

MealEntity _mealAfterShare(MealEntity meal) => SharedMealPayload.fromJsonString(
  _mealShare([meal]).toJsonString(),
).toMealEntities().single;

MealEntity _ingredientAfterShare(MealEntity food) =>
    SharedRecipePayload.fromJsonString(
      _recipeShare([food]).toJsonString(),
    ).toRecipeEntity().ingredients.single.snapshotMeal;

class _FakeGetConfigUsecase extends Fake implements GetConfigUsecase {}

class _FakeCustomMealDataSource extends Fake implements CustomMealDataSource {}

class _FakeConfigRepository extends Fake implements ConfigRepository {}

class _FakeFavouriteMealRepository extends Fake
    implements FavouriteMealRepository {}

class _FakeIntakeRepository extends Fake implements IntakeRepository {}

void main() {
  group('an edited food', () {
    late EditMealBloc bloc;

    setUp(
      () => bloc = EditMealBloc(
        _FakeGetConfigUsecase(),
        _FakeCustomMealDataSource(),
        _FakeConfigRepository(),
        _FakeFavouriteMealRepository(),
        _FakeIntakeRepository(),
      ),
    );
    tearDown(() => bloc.close());

    MealEntity edit(
      MealEntity old, {
      String? name,
      bool countedInServings = false,
    }) => bloc.createNewMealEntity(
      old,
      name ?? old.name ?? '',
      '',
      '',
      '',
      '100',
      'g',
      '350',
      '60',
      '7',
      '13',
      countedInServings: countedInServings,
    );

    test('keeps its database, also once stored', () {
      final edited = edit(_food(), name: 'Meine Haferflocken');

      expect(edited.backendSource, 'bls');
      expect(
        MealEntity.fromMealDBO(MealDBO.fromMealEntity(edited)).backendSource,
        'bls',
      );
    });

    test('keeps its database when counted in servings', () {
      expect(edit(_food(), countedInServings: true).backendSource, 'bls');
    });

    test('without a database gets none', () {
      expect(edit(_food(backendSource: null)).backendSource, isNull);
      expect(edit(MealEntity.empty(), name: 'Soup').backendSource, isNull);
    });

    test('keeps the machine translation mark while its name stays', () {
      final old = _food(machineTranslatedName: true);

      expect(edit(old).machineTranslatedName, isTrue);
      expect(edit(old, name: ' Haferflocken ').machineTranslatedName, isTrue);
    });

    test('loses the machine translation mark with a name the user typed', () {
      final old = _food(machineTranslatedName: true);

      expect(edit(old, name: 'Porridge').machineTranslatedName, isFalse);
      expect(edit(_food(), name: 'Porridge').machineTranslatedName, isFalse);
    });
  });

  group('a food in a shared meal', () {
    test('keeps its database', () {
      final meal = _mealAfterShare(_food());

      expect(meal.backendSource, 'bls');
      expect(meal.source, MealSourceEntity.fdc);
      expect(meal.code, '456');
      expect(meal.isCountedInServings, isFalse);
    });

    test('keeps its database when counted in servings', () {
      final meal = _mealAfterShare(_food().asCountedInServings());

      expect(meal.backendSource, 'bls');
      expect(meal.isCountedInServings, isTrue);
    });

    test('keeps the layout older versions read', () {
      final items = _mealShare([
        _food(),
        _food(backendSource: null),
        _food(source: MealSourceEntity.custom),
        _food(backendSource: null).asCountedInServings(),
      ]).items.map((item) => item.toArray()).toList();

      // Older versions take 1 at index 15 for "counted in servings".
      expect(items[0].sublist(13), ['fdc', '456', 0, 'bls']);
      expect(items[1].sublist(13), ['fdc', '456']);
      expect(items[2].sublist(13), ['custom', '456']);
      expect(items[3].sublist(13), ['fdc', '456', 1]);
    });

    MealEntity read(List<Object?> tail) => SharedMealPayload.fromJsonString(
      jsonEncode([
        2,
        <Object>[],
        [
          [
            'Oats', null, 'g', 50, 372.5, 58.7, 7.1, 13.2, 0.7, 1.3, 10, //
            null, null, ...tail,
          ],
        ],
        <Object>[],
      ]),
    ).toMealEntities().single;

    test('is read from payloads of older versions, without a database', () {
      for (final tail in [
        <Object?>[],
        ['fdc', '456'],
        ['fdc', '456', 1],
      ]) {
        expect(read(tail).backendSource, isNull, reason: '$tail');
        expect(read(tail).name, 'Oats');
      }
    });

    test('keeps a code this version does not know', () {
      expect(
        read(['fdc', '456', 0, 'some_new_table']).backendSource,
        'some_new_table',
      );
    });

    test('has no database for an empty or malformed code', () {
      for (final code in ['', '  ', null, 7, <Object>[]]) {
        final meal = read(['fdc', '456', 0, code]);
        expect(meal.backendSource, isNull, reason: '$code');
        expect(meal.source, MealSourceEntity.fdc);
      }
    });

    test('has no database when it is a custom food', () {
      expect(read(['custom', '456', 0, 'bls']).backendSource, isNull);
    });
  });

  group('an ingredient of a shared recipe', () {
    test('keeps its database and is the same food again', () {
      final food = _ingredientAfterShare(_food());

      expect(food.backendSource, 'bls');
      // The page only names and links a database for this source.
      expect(food.source, MealSourceEntity.fdc);
      expect(food.code, '456');
      expect(food.isCountedInServings, isFalse);
    });

    test('keeps its database when counted in servings', () {
      final food = _ingredientAfterShare(_food().asCountedInServings());

      expect(food.backendSource, 'bls');
      expect(food.isCountedInServings, isTrue);
    });

    test('keeps its database inside a shared meal', () {
      final nested = SharedMealRecipeItem.fromArray(
        jsonDecode(
              jsonEncode(
                SharedMealRecipeItem(
                  recipe: _recipeShare([_food()]),
                  amount: 1,
                  unit: 'serving',
                ).toArray(),
              ),
            )
            as List<dynamic>,
      );

      final recipe = nested.recipe.toRecipeEntity();
      expect(recipe.ingredients.single.snapshotMeal.backendSource, 'bls');
    });

    test('keeps the layout older versions read', () {
      final items = _recipeShare([
        _food(),
        _food(backendSource: null),
        _food(source: MealSourceEntity.custom),
        _food(backendSource: null).asCountedInServings(),
      ]).ingredients.map((item) => item.toArray()).toList();

      // Older versions take 1 at index 13 for "counted in servings".
      expect(items[0].sublist(12), [null, 0, 'bls', '456']);
      expect(items[1].sublist(12), [null]);
      expect(items[2].sublist(12), [null]);
      expect(items[3].sublist(12), [null, 1]);
    });

    MealEntity read(List<Object?> tail) => SharedRecipePayload.fromJsonString(
      jsonEncode([
        1, 'Porridge', null, null, 50, List<Object?>.filled(7, null), //
        [
          [
            'Oats', null, 50, 'g', 50, 372.5, 58.7, 7.1, 13.2, 0.7, 1.3, 10, //
            null, ...tail,
          ],
        ],
      ]),
    ).toRecipeEntity().ingredients.single.snapshotMeal;

    test('is read from payloads of older versions as before', () {
      for (final tail in [
        <Object?>[],
        [1],
      ]) {
        final food = read(tail);
        expect(food.backendSource, isNull, reason: '$tail');
        expect(food.source, MealSourceEntity.custom, reason: '$tail');
      }
    });

    test('keeps a code this version does not know', () {
      final food = read([0, 'some_new_table', '9']);

      expect(food.backendSource, 'some_new_table');
      expect(food.source, MealSourceEntity.fdc);
    });

    test('stays a custom food for an empty or malformed code', () {
      for (final code in ['', '  ', null, 7, <Object>[]]) {
        final food = read([0, code, '9']);
        expect(food.backendSource, isNull, reason: '$code');
        expect(food.source, MealSourceEntity.custom, reason: '$code');
      }
    });

    test('gets a code of its own when the payload has none', () {
      for (final tail in [
        [0, 'bls'],
        [0, 'bls', ''],
        [0, 'bls', 9],
      ]) {
        final food = read(tail);
        expect(food.backendSource, 'bls', reason: '$tail');
        expect(food.code, isNotEmpty, reason: '$tail');
      }
    });
  });

  group('the QR code', () {
    // Distinct names, codes and values, so gzip gets no help from the test.
    List<MealEntity> foods(int count) => [
      for (var i = 0; i < count; i++)
        _food(
          code: '${100000 + i * 7919 % 900000}',
          name: 'Food ${i * 7919 % 997} variety ${i * 104729 % 9973}',
          kcal: (i * 7907 % 9000) / 10,
          carbs: (i * 6151 % 1000) / 10,
          fat: (i * 5077 % 1000) / 10,
          protein: (i * 4219 % 1000) / 10,
          backendSource: i.isEven ? 'bls' : 'fdc_survey',
        ),
    ];

    // As ShareQrDialog checks it.
    bool fits(String code) {
      final qr = QrValidator.validate(
        data: code,
        version: QrVersions.auto,
        errorCorrectionLevel: QrErrorCorrectLevel.M,
      ).qrCode;
      if (qr == null) return false;
      try {
        QrImage(qr);
        return true;
      } on InputTooLongException {
        return false;
      }
    }

    test('still holds a large meal or recipe with the databases in it', () {
      final many = foods(40);

      expect(fits(_mealShare(many).toJsonString()), isTrue);
      expect(fits(_recipeShare(many).toJsonString()), isTrue);
    });
  });

  group('the page of a shared food', () {
    Future<void> pumpButton(WidgetTester tester, String backendSource) {
      final meal = _mealAfterShare(_food(backendSource: backendSource));
      return tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [S.delegate],
          supportedLocales: S.supportedLocales,
          home: Scaffold(
            body: MealInfoButton(
              url: meal.url,
              source: meal.source,
              backendSource: meal.backendSource,
            ),
          ),
        ),
      );
    }

    testWidgets('names its database', (tester) async {
      await pumpButton(tester, 'bls');
      await tester.pump();

      expect(
        find.text(
          l10nEn.additionalInfoLabelSource(
            SPConst.foodSourceDisplayNames['bls']!,
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('still opens for a code this version does not know', (
      tester,
    ) async {
      await pumpButton(tester, 'some_new_table');
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.byType(TextButton), findsOneWidget);
    });
  });
}
