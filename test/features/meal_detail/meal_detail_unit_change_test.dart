import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_portion_entity.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_detail_bottom_sheet.dart';
import 'package:opennutritracker/features/meal_detail/util/unit_change.dart';
import 'package:opennutritracker/generated/l10n.dart';

class _FakeAddIntakeUsecase extends Fake implements AddIntakeUsecase {}

class _FakeAddTrackedDayUsecase extends Fake implements AddTrackedDayUsecase {}

class _FakeGetKcalGoalUsecase extends Fake implements GetKcalGoalUsecase {}

class _FakeGetMacroGoalUsecase extends Fake implements GetMacroGoalUsecase {}

class _FakeGetTrackedDayUsecase extends Fake implements GetTrackedDayUsecase {}

class _FakeProductsRepository extends Fake implements ProductsRepository {}

class _FakeRemoteSearchCacheDataSource extends Fake
    implements RemoteSearchCacheDataSource {}

MealEntity _food({double? serving = 180}) => MealEntity(
  code: 'rice',
  name: 'Rice',
  url: null,
  mealQuantity: null,
  mealUnit: 'g',
  servingQuantity: serving,
  servingUnit: 'g',
  servingSize: null,
  nutriments: const MealNutrimentsEntity(
    energyKcal100: 130,
    carbohydrates100: 28,
    fat100: 0.3,
    proteins100: 2.7,
    sugars100: null,
    saturatedFat100: null,
    fiber100: null,
  ),
  source: MealSourceEntity.custom,
);

/// Changing the unit keeps the amount of food, not the number typed.
void main() {
  group('amountInUnit', () {
    test('keeps what the amount weighs', () {
      final food = _food();
      expect(amountInUnit('180', 'g', 'serving', food), '1');
      expect(amountInUnit('1', 'serving', 'g', food), '180');
      expect(amountInUnit('30', 'g', 'serving', food), '0.17');
      expect(amountInUnit('10', 'g', 'serving', food), '0.06');
      expect(amountInUnit('1', 'oz', 'g', food), '28.35');
      expect(amountInUnit('1', 'fl.oz', 'ml', food), '29.57');
      expect(amountInUnit('100,5', 'g', 'g/ml', food), '100.5');
      expect(amountInUnit('0.2', 'g', 'g/ml', food), '0.2');
    });

    test('never rounds a small amount to nothing', () {
      expect(amountInUnit('4', 'g', 'serving', _food(serving: 100)), '0.04');
      expect(amountInUnit('0.1', 'g', 'serving', _food(serving: 100)), '0.01');
    });

    test('converts no amount to nothing', () {
      expect(amountInUnit('', 'g', 'serving', _food()), isNull);
      expect(amountInUnit('0', 'g', 'serving', _food()), isNull);
      expect(amountInUnit('abc', 'g', 'serving', _food()), isNull);
    });

    test('leaves the amount alone in the unit it is already in', () {
      expect(amountInUnit('0.4', 'g', 'g', _food()), isNull);
    });

    test('has nothing to convert to when a portion weighs nothing', () {
      final food = _food().withPortions(const [
        MealPortionEntity(label: '1 cup', gramWeight: 0, localized: false),
      ]);
      expect(amountInUnit('180', 'g', 'serving', food), isNull);
    });

    test('a serving that weighs nothing is not offered to convert to', () {
      expect(offersUnit(_food(), 'serving'), isTrue);
      expect(offersUnit(_food(serving: 0), 'serving'), isFalse);
    });
  });

  group('the unit dropdown', () {
    late TextEditingController controller;
    late List<(String?, String?)> changes;

    /// The sheet as the food page hosts it: a reported unit comes back as
    /// the selected one.
    Future<void> pumpSheet(
      WidgetTester tester, {
      required String amount,
      String unit = 'g',
    }) async {
      final bloc = MealDetailBloc(
        _FakeAddIntakeUsecase(),
        _FakeAddTrackedDayUsecase(),
        _FakeGetKcalGoalUsecase(),
        _FakeGetMacroGoalUsecase(),
        _FakeGetTrackedDayUsecase(),
        _FakeProductsRepository(),
        _FakeRemoteSearchCacheDataSource(),
      );
      addTearDown(bloc.close);
      controller = TextEditingController(text: amount);
      addTearDown(controller.dispose);
      changes = [];
      var selected = unit;

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [S.delegate],
          supportedLocales: S.supportedLocales,
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => MealDetailBottomSheet(
                product: _food(),
                day: DateTime(2026, 10, 5),
                intakeTypeEntity: IntakeTypeEntity.lunch,
                quantityTextController: controller,
                mealDetailBloc: bloc,
                selectedUnit: selected,
                onQuantityOrUnitChanged: (quantity, unit) {
                  changes.add((quantity, unit));
                  setState(() => selected = unit!);
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> pick(WidgetTester tester, String unit) async {
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(
        find
            .byWidgetPredicate(
              (w) => w is DropdownMenuItem<String> && w.value == unit,
            )
            .last,
      );
      await tester.pumpAndSettle();
    }

    testWidgets('picking a serving for 180 g of a 180 g serving gives 1', (
      tester,
    ) async {
      await pumpSheet(tester, amount: '180');
      await pick(tester, 'serving');

      expect(controller.text, '1');
      // One change, already in the new unit: never 1 g, never 180 servings.
      expect(changes, [('1', 'serving')]);
    });

    testWidgets('going through other units and back gives the amount typed', (
      tester,
    ) async {
      await pumpSheet(tester, amount: '10');
      await pick(tester, 'serving');
      expect(controller.text, '0.06');
      // From the 10 g typed, not from 0.06 servings (10.8 g).
      await pick(tester, 'oz');
      expect(controller.text, '0.35');
      await pick(tester, 'g');
      expect(controller.text, '10');
    });

    testWidgets('an amount typed after a change is the one converted next', (
      tester,
    ) async {
      await pumpSheet(tester, amount: '179');
      await pick(tester, 'serving');
      expect(controller.text, '0.99');
      await tester.enterText(find.byType(TextFormField), '2');
      await tester.enterText(find.byType(TextFormField), '0.99');
      await tester.pumpAndSettle();
      await pick(tester, 'g');
      // 0.99 servings, typed: not the 179 g from before.
      expect(controller.text, '178.2');
    });

    testWidgets('a chip tapped after a change is the one converted next', (
      tester,
    ) async {
      // 180.5 g reads as 1 serving; the chip then asks for exactly 1.
      await pumpSheet(tester, amount: '180.5');
      await pick(tester, 'serving');
      expect(controller.text, '1');
      await tester.tap(find.text('1×'));
      await tester.pumpAndSettle();
      await pick(tester, 'g');
      expect(controller.text, '180');
    });

    testWidgets('picking the unit already chosen reports the same amount', (
      tester,
    ) async {
      await pumpSheet(tester, amount: '0.4');
      await pick(tester, 'g');

      expect(controller.text, '0.4');
      // Still a choice: the page keeps it when the full record arrives.
      expect(changes, [('0.4', 'g')]);
    });

    testWidgets('picking the same unit again still goes back to the amount '
        'typed', (tester) async {
      await pumpSheet(tester, amount: '10');
      await pick(tester, 'serving');
      await pick(tester, 'serving');
      expect(controller.text, '0.06');
      expect(changes, [('0.06', 'serving'), ('0.06', 'serving')]);

      await pick(tester, 'g');
      expect(controller.text, '10');
    });

    testWidgets('a blank or 0 amount stays as it is in the new unit', (
      tester,
    ) async {
      for (final amount in ['', '0']) {
        await pumpSheet(tester, amount: amount);
        await pick(tester, 'serving');

        expect(controller.text, amount);
        expect(changes, [(amount, 'serving')]);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });
}
