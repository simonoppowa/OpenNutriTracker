import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/edit_dialog.dart';
import 'package:opennutritracker/core/presentation/widgets/meal_value_unit_text.dart';
import 'package:opennutritracker/core/utils/csv_data_exporter.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/log_tray.dart';
import 'package:opennutritracker/features/home/domain/entity/shared_meal_payload.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_detail_bottom_sheet.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_detail_nutriments_table.dart';
import 'package:opennutritracker/features/meal_detail/util/quick_serving_option.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/ingredient_quantity_dialog.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../helpers/test_l10n.dart';

/// A custom food saved without the weight of a serving (#1751) is offered,
/// logged and shown in servings only, never as the 100 it is stored with.
void main() {
  MealEntity food({
    String? mealUnit = 'g/ml',
    String? servingUnit = MealEntity.countedServingUnit,
    double? servingQuantity = MealEntity.countedServing,
  }) => MealEntity(
    code: 'uuid-stew',
    name: 'Stew',
    url: null,
    mealQuantity: null,
    mealUnit: mealUnit,
    servingQuantity: servingQuantity,
    servingUnit: servingUnit,
    servingSize: null,
    nutriments: const MealNutrimentsEntity(
      energyKcal100: 420,
      carbohydrates100: 50,
      fat100: 12,
      proteins100: 25,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
    ),
    source: MealSourceEntity.custom,
  );

  IntakeEntity logged(double servings, {MealEntity? meal}) => IntakeEntity(
    id: 'intake',
    unit: 'serving',
    amount: servings * MealEntity.countedServing,
    type: IntakeTypeEntity.lunch,
    meal: meal ?? food(),
    dateTime: DateTime(2026, 12, 1, 12),
  );

  Future<void> pump(WidgetTester tester, Widget child) => tester.pumpWidget(
    ChangeNotifierProvider<EnergyUnitProvider>(
      create: (_) => EnergyUnitProvider(),
      child: MaterialApp(
        localizationsDelegates: const [S.delegate],
        supportedLocales: S.supportedLocales,
        home: Scaffold(body: child),
      ),
    ),
  );

  test('only the form\'s own marker makes a food one', () {
    expect(food().isCountedInServings, isTrue);
    expect(food(mealUnit: 'gml').isCountedInServings, isTrue);
    // What the form stored before, which may be a real 100 g.
    expect(food(servingUnit: 'g/ml').isCountedInServings, isFalse);
    expect(food(servingUnit: 'gml').isCountedInServings, isFalse);
    // An imported food measured in its own "serving" unit.
    expect(food(mealUnit: 'serving').isCountedInServings, isFalse);
    expect(food(mealUnit: 'g').isCountedInServings, isFalse);
    expect(food(mealUnit: null).isCountedInServings, isFalse);
    expect(food(servingQuantity: 50).isCountedInServings, isFalse);
    expect(food(servingQuantity: null).isCountedInServings, isFalse);
    expect(MealEntity.empty().isCountedInServings, isFalse);
  });

  test('the unit dropdown and the chips offer servings only', () {
    final meal = food();
    expect(offersUnit(meal, 'serving'), isTrue);
    for (final unit in ['g', 'ml', 'g/ml', 'oz', 'fl.oz']) {
      expect(offersUnit(meal, unit), isFalse, reason: unit);
      expect(offersUnit(food(servingUnit: 'g/ml'), unit), isTrue, reason: unit);
    }
    expect(quickServingOptionsFor(meal, 'g').map((o) => o.id), [
      'half-serving',
      'one-serving',
      'double-serving',
    ]);
    expect(
      quickServingOptionsFor(food(servingUnit: 'g/ml'), 'g').map((o) => o.id),
      contains('100g'),
    );
  });

  testWidgets('quick add logs one serving despite the raw-units preference', (
    tester,
  ) async {
    late LogTrayItem item;
    await pump(
      tester,
      Builder(
        builder: (context) {
          item = defaultLogTrayItem(
            context,
            food(),
            usesImperialUnits: false,
            defaultToRawFoodUnits: true,
          )!;
          return const SizedBox();
        },
      ),
    );
    expect(item.unit, 'serving');
    expect(item.quantity, 1);
    expect(item.amount, 100);
    expect(item.amountLabel, isNot(contains('100')));
  });

  for (final imperial in [false, true]) {
    testWidgets('an amount reads in servings (imperial: $imperial)', (
      tester,
    ) async {
      for (final (amount, text) in [
        (100.0, '1 serving'),
        (250.0, '2.5 servings'),
        (50.0, '0.5 servings'),
      ]) {
        await pump(
          tester,
          MealValueUnitText(
            value: amount,
            meal: food(),
            usesImperialUnits: imperial,
          ),
        );
        expect(find.text(text), findsOneWidget);
      }
    });

    testWidgets('an entry is edited in servings (imperial: $imperial)', (
      tester,
    ) async {
      double? result;
      await pump(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showDialog<double>(
              context: context,
              builder: (_) => EditDialog(
                intakeEntity: logged(2),
                usesImperialUnits: imperial,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('2.00'), findsOneWidget);
      expect(find.text(l10nEn.servingLabel), findsOneWidget);

      await tester.enterText(find.byType(TextFormField), '1.5');
      await tester.tap(find.text(l10nEn.dialogOKLabel));
      await tester.pumpAndSettle();
      expect(result, 150);
    });

    testWidgets('the nutrition table is per serving (imperial: $imperial)', (
      tester,
    ) async {
      await pump(
        tester,
        SingleChildScrollView(
          child: MealDetailNutrimentsTable(
            product: food(),
            usesImperialUnits: imperial,
            servingQuantity: food().servingQuantity,
            servingUnit: food().servingUnit,
          ),
        ),
      );
      expect(find.text(l10nEn.perServingLabel), findsOneWidget);
      expect(find.textContaining('420'), findsOneWidget);
    });
  }

  testWidgets('as a recipe ingredient it is measured in servings', (
    tester,
  ) async {
    IngredientQuantitySelection? selection;
    await pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () async => selection = await showIngredientQuantityDialog(
            context,
            meal: food(),
          ),
          child: const Text('open'),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final units = tester
        .widget<DropdownButton<String>>(find.byType(DropdownButton<String>))
        .items!
        .map((i) => i.value);
    expect(units, ['serving']);

    await tester.enterText(find.byType(TextFormField).first, '2');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(selection?.unit, 'serving');
    expect(selection?.amount, 2);
  });

  group('survives', () {
    test('the database, and the JSON export and import', () {
      final dbo = MealDBO.fromMealEntity(food());
      final restored = MealDBO.fromJson(
        jsonDecode(jsonEncode(dbo.toJson())) as Map<String, dynamic>,
      );
      expect(MealEntity.fromMealDBO(dbo).isCountedInServings, isTrue);
      expect(MealEntity.fromMealDBO(restored).isCountedInServings, isTrue);
    });

    test('the CSV export and import', () {
      final entry = IntakeDBO.fromIntakeEntity(logged(2));
      final parsed = CsvDataExporter.parseIntakesFromCsv(
        CsvDataExporter.intakesToCsv([entry]),
      ).single;
      final intake = IntakeEntity.fromIntakeDBO(parsed);
      expect(intake.meal.isCountedInServings, isTrue);
      expect(intake.unit, 'serving');
      expect(intake.amount, 200);
      expect(intake.totalKcal, 840);
    });

    test('a QR code', () {
      final json = SharedMealPayload.fromIntakeList([logged(2)]).toJsonString();
      final item = SharedMealPayload.fromJsonString(json).items.single;
      expect(item.toMealEntity().isCountedInServings, isTrue);
      expect(item.amount, 200);
      expect(item.unit, 'serving');
    });
  });

  test('a QR code of any other food stays as it was', () {
    final item = SharedMealItem.fromIntakeEntity(
      logged(1, meal: food(servingUnit: 'g/ml')),
    );
    expect(item.toArray(), hasLength(15));
    expect(item.toMealEntity().isCountedInServings, isFalse);

    // A code from an app that does not know the marker, and an odd marker.
    final counted = SharedMealItem.fromIntakeEntity(logged(1)).toArray();
    expect(counted, hasLength(16));
    for (final array in [
      counted.sublist(0, 15),
      [...counted.sublist(0, 15), 0],
      [...counted.sublist(0, 15), null],
      [...counted.sublist(0, 15), 'x'],
    ]) {
      expect(SharedMealItem.fromArray(array).countedInServings, isFalse);
    }
  });
}
