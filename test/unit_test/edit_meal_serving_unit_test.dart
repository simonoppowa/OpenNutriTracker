import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/features/add_meal/data/dto/off/off_product_dto.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_estimate.dart';
import 'package:opennutritracker/features/add_meal/util/estimated_meal.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';
import 'package:opennutritracker/features/edit_meal/presentation/bloc/edit_meal_bloc.dart';

/// Regression test for #495 — custom-food serving size.
///
/// The custom-meal form has a single unit selector shared by the meal size
/// and the serving size. `createNewMealEntity` used to store the serving
/// *quantity* text in `servingUnit` (so a 50 g serving saved its unit as the
/// string "50"). The meal-detail serving option then read "Serving (50.0 50)"
/// instead of "Serving (50 g)", and the per-serving header carried the same
/// garbled unit. This pins the serving unit to the selected unit.
///
/// The fakes are unused stand-ins — `createNewMealEntity` is a pure transform
/// over its arguments and touches none of the bloc's dependencies.
class _FakeGetConfigUsecase implements GetConfigUsecase {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeCustomMealDataSource implements CustomMealDataSource {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeConfigRepository implements ConfigRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeIntakeRepository implements IntakeRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('createNewMealEntity serving unit (#495)', () {
    late EditMealBloc bloc;

    setUp(() {
      bloc = EditMealBloc(
        _FakeGetConfigUsecase(),
        _FakeCustomMealDataSource(),
        _FakeConfigRepository(),
        _FakeFavouriteMealRepository(),
        _FakeIntakeRepository(),
      );
    });

    tearDown(() async {
      await bloc.close();
    });

    MealEntity build({required String servingQuantity, required String unit}) {
      return bloc.createNewMealEntity(
        MealEntity.empty(),
        'Tomato',
        '',
        '100', // meal size
        servingQuantity,
        '100', // base quantity
        unit,
        '18', // kcal
        '4', // carbs
        '0', // fat
        '1', // protein
      );
    }

    test(
      'serving unit is the selected unit, not the serving quantity text',
      () {
        final meal = build(servingQuantity: '50', unit: 'g');
        expect(meal.servingUnit, 'g');
        expect(meal.servingQuantity, 50);
        // The old bug stored the quantity text as the unit.
        expect(meal.servingUnit, isNot('50'));
      },
    );

    test('serving and meal units agree (one shared selector)', () {
      final meal = build(servingQuantity: '30', unit: 'ml');
      expect(meal.servingUnit, 'ml');
      expect(meal.mealUnit, 'ml');
    });

    test(
      'omitted canonical micronutrients are not normalized a second time',
      () {
        const old = MealEntity(
          code: 'old-food',
          name: 'Food',
          url: null,
          mealQuantity: '60',
          mealUnit: 'g',
          servingQuantity: 60,
          servingUnit: 'g',
          servingSize: '60 g',
          source: MealSourceEntity.custom,
          nutriments: MealNutrimentsEntity(
            energyKcal100: 460,
            carbohydrates100: 60,
            fat100: 20,
            proteins100: 10,
            sugars100: null,
            saturatedFat100: null,
            fiber100: 8,
          ),
        );
        final meal = bloc.createNewMealEntity(
          old,
          'Food',
          '',
          '60',
          '60',
          '60',
          'g',
          '276',
          '36',
          '12',
          '6',
        );
        expect(meal.nutriments.energyKcal100, 460);
        expect(meal.nutriments.fiber100, 8);
        expect(meal.nutriments.sugars100, isNull);
      },
    );

    test('the g/ml default unit is preserved on the serving', () {
      final meal = build(servingQuantity: '100', unit: 'g/ml');
      expect(meal.servingUnit, 'g/ml');
    });
  });

  // The serving option on the detail page shows the record's own text and
  // falls back to it for the amount, so text left over from before the edit
  // hid a changed serving and undid a cleared one.
  group('createNewMealEntity serving text (#1597)', () {
    late EditMealBloc bloc;

    setUp(() {
      bloc = EditMealBloc(
        _FakeGetConfigUsecase(),
        _FakeCustomMealDataSource(),
        _FakeConfigRepository(),
        _FakeFavouriteMealRepository(),
        _FakeIntakeRepository(),
      );
    });

    tearDown(() => bloc.close());

    MealEntity edit(
      String serving, {
      String unit = 'g',
      double? oldServing = 30,
      String? oldUnit = 'g',
      String oldText = '1 slice (30 g)',
    }) => bloc.createNewMealEntity(
      MealEntity(
        code: '4061458245067',
        name: 'Bread',
        url: null,
        mealQuantity: '500',
        mealUnit: oldUnit,
        servingQuantity: oldServing,
        servingUnit: oldUnit,
        servingSize: oldText,
        nutriments: MealNutrimentsEntity.empty(),
        source: MealSourceEntity.off,
        detailed: true,
      ),
      'Bread',
      '',
      '500',
      serving,
      '100',
      unit,
      '250',
      '50',
      '1',
      '8',
    );

    test('an untouched serving keeps its text', () {
      expect(edit('30.0').servingSize, '1 slice (30 g)');
      // 30 g shown as 1.06 oz and read back.
      expect(edit('30.05').servingSize, '1 slice (30 g)');
    });

    test('a changed serving drops it', () {
      final meal = edit('40');
      expect(meal.servingSize, isNull);
      expect(meal.scalableServingQuantity, 40);
      expect(edit('30', unit: 'ml').servingSize, isNull);
    });

    test('a cleared serving does not come back from it', () {
      expect(edit('').scalableServingQuantity, isNull);
    });

    test('a serving known only as text stays when the field stays blank', () {
      final meal = edit(
        '',
        oldServing: null,
        oldUnit: null,
        unit: 'g/ml',
        oldText: '2 Tbsp (32 g)',
      );
      expect(meal.scalableServingQuantity, 32);
    });
  });

  // #1597: a scanned product with no nutrition data was edited, but the typed
  // values vanished on save. The edited meal came back with `detailed: false`,
  // so meal detail hydrated it from Open Food Facts and the empty record
  // replaced what the user had typed.
  group('createNewMealEntity detailed flag (#1597)', () {
    late EditMealBloc bloc;

    setUp(() {
      bloc = EditMealBloc(
        _FakeGetConfigUsecase(),
        _FakeCustomMealDataSource(),
        _FakeConfigRepository(),
        _FakeFavouriteMealRepository(),
        _FakeIntakeRepository(),
      );
    });

    tearDown(() async {
      await bloc.close();
    });

    MealEntity edit(MealEntity meal, {String base = '100'}) =>
        bloc.createNewMealEntity(
          meal,
          'Speiseröhre',
          '',
          '',
          '',
          base,
          'g',
          '250',
          '30',
          '10',
          '5',
        );

    MealEntity scannedProductWithoutNutrition() => MealEntity.fromOFFProduct(
      OFFProductDTO.fromJson(const {
        'code': '4061458245067',
        'product_name': 'Speiseröhre',
        'nutriments': <String, dynamic>{},
      }),
      detailed: true,
    );

    test('an edited Open Food Facts food is not hydrated over', () {
      final edited = edit(scannedProductWithoutNutrition());

      expect(edited.detailed, isTrue);
      expect(edited.nutriments.energyKcal100, 250);
    });

    // As a custom food it would no longer say what it is (#1640).
    test('an AI estimate stays one, also when asked to become an own food', () {
      final estimate = estimatedMeal(
        const ParsedMealItem(query: 'stew', quantity: 300, unit: 'g'),
        const MealEstimate(kcal: 360, carbs: 30, fat: 15, protein: 26),
      );

      final edited = bloc.createNewMealEntity(
        estimate,
        'Stew',
        '',
        '',
        '',
        '100',
        'g',
        '250',
        '30',
        '10',
        '5',
        asOwnFood: true,
      );

      expect(edited.isAiEstimate, isTrue);
      expect(edited.nutriments.energyKcal100, 250);
    });

    test('a custom meal is not marked detailed', () {
      expect(edit(MealEntity.empty()).detailed, isFalse);
    });

    // The form has no field for these. Hydration used to bring them back
    // after an edit; now that it leaves the edit alone, the edit has to.
    test('nutrients without a form field are kept as they were', () {
      const old = MealNutrimentsEntity(
        energyKcal100: 45,
        carbohydrates100: 10,
        fat100: 0.2,
        proteins100: 0.7,
        sugars100: 8,
        saturatedFat100: null,
        fiber100: null,
        monounsaturatedFat100: 1,
        polyunsaturatedFat100: 2,
        transFat100: 3,
        cholesterol100: 4,
        zinc100: 5,
        phosphorus100: 6,
        vitaminA100: 7,
        vitaminC100: 50,
        vitaminB6100: 9,
        niacin100: 11,
        thiamin100: 12,
        riboflavin100: 13,
        pantothenicAcid100: 14,
        folateTotal100: 15,
        vitaminE100: 16,
        vitaminK100: 17,
        copper100: 18,
        manganese100: 19,
        selenium100: 20,
      );
      const juice = MealEntity(
        code: '4061458245067',
        name: 'Orange juice',
        url: null,
        mealQuantity: '1000',
        mealUnit: 'ml',
        servingQuantity: 200,
        servingUnit: 'ml',
        servingSize: '200 ml',
        nutriments: old,
        source: MealSourceEntity.off,
        detailed: true,
      );

      for (final base in ['100', '50']) {
        final nutriments = edit(juice, base: base).nutriments;
        // Typed per [base], stored per 100.
        expect(nutriments.energyKcal100, 250 * 100 / double.parse(base));
        // Never shown, so never read as an amount per [base].
        expect(nutriments.monounsaturatedFat100, 1);
        expect(nutriments.polyunsaturatedFat100, 2);
        expect(nutriments.transFat100, 3);
        expect(nutriments.cholesterol100, 4);
        expect(nutriments.zinc100, 5);
        expect(nutriments.phosphorus100, 6);
        expect(nutriments.vitaminA100, 7);
        expect(nutriments.vitaminC100, 50);
        expect(nutriments.vitaminB6100, 9);
        expect(nutriments.niacin100, 11);
        expect(nutriments.thiamin100, 12);
        expect(nutriments.riboflavin100, 13);
        expect(nutriments.pantothenicAcid100, 14);
        expect(nutriments.folateTotal100, 15);
        expect(nutriments.vitaminE100, 16);
        expect(nutriments.vitaminK100, 17);
        expect(nutriments.copper100, 18);
        expect(nutriments.manganese100, 19);
        expect(nutriments.selenium100, 20);
      }
    });
  });
}

class _FakeFavouriteMealRepository implements FavouriteMealRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
