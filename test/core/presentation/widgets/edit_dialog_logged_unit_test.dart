import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/edit_dialog.dart';
import 'package:opennutritracker/core/utils/json_import_unit_repair.dart';
import 'package:opennutritracker/core/utils/json_meal_importer.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/meal_detail/util/logged_amount_unit.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../helpers/test_l10n.dart';

/// #1637: a logged food's amount is changed in the unit it was logged in.
MealEntity _meal({
  String? mealUnit = 'g',
  double? servingQuantity,
  String? servingSize,
  MealSourceEntity source = MealSourceEntity.off,
}) => MealEntity(
  code: 'food',
  name: 'Food',
  url: null,
  mealQuantity: null,
  mealUnit: mealUnit,
  servingQuantity: servingQuantity,
  servingUnit: mealUnit,
  servingSize: servingSize,
  nutriments: MealNutrimentsEntity.empty(),
  source: source,
);

final _bar = _meal(servingQuantity: 42, servingSize: '1 bar (42 g)');

IntakeEntity _logged(MealEntity meal, String unit, double amount) =>
    IntakeEntity(
      id: 'i',
      unit: unit,
      amount: amount,
      type: IntakeTypeEntity.snack,
      meal: meal,
      dateTime: DateTime.utc(2026, 11, 3),
    );

/// 400 kcal of a food pasted as JSON, as it comes back out of the diary box.
IntakeEntity _imported(num amount, String unit, {num? servingSize}) =>
    IntakeEntity.fromIntakeDBO(
      IntakeDBO.fromIntakeEntity(
        JsonMealImporter.parse(
          '{"name": "Food", "kcal": 400, "protein": 8, "carbs": 40, "fat": 4, '
          '"amount": $amount, "unit": "$unit", "serving_size": $servingSize}',
        ).intakes.single,
      ),
    );

/// The same as an older version stored it, per 100 of the pasted [unit]. One
/// the app cannot place is left that way by `JsonImportUnitRepair`.
IntakeEntity _importedBefore(
  double amount,
  String unit, {
  double? servingSize,
}) {
  final entry = IntakeDBO.fromIntakeEntity(
    _logged(
      MealEntity(
        code: 'food',
        name: 'Food',
        url: null,
        mealQuantity: '$amount',
        mealUnit: unit,
        servingQuantity: servingSize,
        servingUnit: unit,
        servingSize: '${servingSize?.toStringAsFixed(0) ?? amount} $unit',
        nutriments: MealNutrimentsEntity(
          energyKcal100: 400 / amount * 100,
          carbohydrates100: null,
          fat100: null,
          proteins100: null,
          sugars100: null,
          saturatedFat100: null,
          fiber100: null,
        ),
        source: MealSourceEntity.custom,
      ),
      unit,
      amount,
    ),
  );
  final repaired = JsonImportUnitRepair.repairIntake(entry);
  expect(repaired, same(entry));
  return IntakeEntity.fromIntakeDBO(repaired);
}

class _Opened {
  IntakeEdit? edit;
  bool closed = false;
}

Future<_Opened> _open(
  WidgetTester tester,
  IntakeEntity intake, {
  bool imperial = false,
  Locale locale = const Locale('en'),
}) async {
  final opened = _Opened();
  await tester.pumpWidget(
    ChangeNotifierProvider(
      create: (_) => EnergyUnitProvider(usesKilojoules: false),
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: const [
          S.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: S.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              opened.edit = await showDialog<IntakeEdit>(
                context: context,
                builder: (_) => EditDialog(
                  intakeEntity: intake,
                  usesImperialUnits: imperial,
                ),
              );
              opened.closed = true;
            },
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return opened;
}

String _amount(WidgetTester tester) =>
    tester.widget<TextFormField>(find.byType(TextFormField)).controller!.text;

final _unitField = find.bySemanticsIdentifier('edit-item-unit');

Future<void> _type(WidgetTester tester, String text) =>
    tester.enterText(find.byType(TextFormField), text);

Future<void> _pickUnit(WidgetTester tester, String label) async {
  await tester.tap(find.byType(DropdownButtonFormField<String>));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

Future<void> _ok(WidgetTester tester) async {
  await tester.tap(find.text(l10nEn.dialogOKLabel));
  await tester.pumpAndSettle();
}

void main() {
  group('a food without a weight (#1751)', () {
    final stew = _meal(source: MealSourceEntity.custom).asCountedInServings();

    test('offers servings only, whatever unit it was logged in', () {
      for (final imperial in [false, true]) {
        for (final unit in ['serving', 'g', 'g/ml', 'oz', 'fl.oz']) {
          final intake = _logged(stew, unit, 200);
          expect(unitsForLogged(intake, usesImperialUnits: imperial), [
            'serving',
          ], reason: '$unit, imperial: $imperial');
          expect(
            openingUnitForLogged(intake, usesImperialUnits: imperial),
            'serving',
          );
        }
      }
    });

    testWidgets('an amount that is no round count of servings survives an '
        'untouched OK', (tester) async {
      final opened = await _open(tester, _logged(stew, 'serving', 33.333));

      expect(_amount(tester), '0.33');
      expect(find.text(l10nEn.servingLabel), findsOneWidget);
      expect(find.textContaining('100'), findsNothing);
      await _ok(tester);
      expect(opened.edit!.amount, 33.333);
      expect(opened.edit!.unit, 'serving');
    });
  });

  group('servings', () {
    testWidgets('an entry logged as servings opens and saves as servings', (
      tester,
    ) async {
      final opened = await _open(tester, _logged(_bar, 'serving', 84));

      expect(_amount(tester), '2');
      expect(_unitField, findsOneWidget);
      expect(find.text('1 bar (42 g)'), findsOneWidget);

      await _type(tester, '1.5');
      await _ok(tester);
      expect(opened.edit!.amount, 63);
      expect(opened.edit!.unit, 'serving');
      expect(opened.edit!.fieldsFor(_logged(_bar, 'serving', 84)), {
        'amount': 63.0,
      });
    });

    testWidgets('a serving given only as text scales too', (tester) async {
      final meal = _meal(servingSize: '2 Tbsp (32 g)');
      final opened = await _open(tester, _logged(meal, 'serving', 32));

      expect(_amount(tester), '1');
      await _type(tester, '3');
      await _ok(tester);
      expect(opened.edit!.amount, 96);
    });

    testWidgets('changing the unit keeps the amount of food', (tester) async {
      final opened = await _open(tester, _logged(_bar, 'serving', 84));

      await _pickUnit(tester, 'g');
      expect(_amount(tester), '84');
      await _type(tester, '63');
      await _pickUnit(tester, '1 bar (42 g)');
      expect(_amount(tester), '1.5');
      await _pickUnit(tester, 'g');
      await _ok(tester);

      expect(opened.edit!.amount, 63);
      expect(opened.edit!.fieldsFor(_logged(_bar, 'serving', 84)), {
        'amount': 63.0,
        'unit': 'g',
      });
    });

    testWidgets('a weight that is no round count of servings survives the '
        'round trip through servings', (tester) async {
      final opened = await _open(tester, _logged(_bar, 'g', 50));

      expect(_amount(tester), '50');
      await _pickUnit(tester, '1 bar (42 g)');
      expect(_amount(tester), '1.19');
      await _ok(tester);

      expect(opened.edit!.amount, 50, reason: 'not 1.19 x 42 = 49.98');
      expect(opened.edit!.unit, 'serving');
    });

    testWidgets('a serving entry whose weight is another portion opens as '
        'its weight', (tester) async {
      final opened = await _open(tester, _logged(_bar, 'serving', 50));

      expect(_amount(tester), '50');
      await _type(tester, '84');
      await _ok(tester);
      expect(opened.edit!.amount, 84);
      expect(opened.edit!.unit, 'g');
    });

    testWidgets('OK without a change keeps the unit of a serving entry that '
        'opened as its weight', (tester) async {
      final recipe = _meal(
        servingQuantity: 290 / 3,
        servingSize: '3 servings',
        source: MealSourceEntity.recipe,
      );
      for (final intake in [
        _logged(_bar, 'serving', 50),
        // A shared recipe: the share code rounds 96.67 g to one decimal.
        _logged(recipe, 'serving', 96.7),
      ]) {
        final opened = await _open(tester, intake);
        expect(_amount(tester), formatAmountInUnit(intake.amount));
        await _pickUnit(tester, 'g');
        await _ok(tester);
        expect(opened.edit!.fieldsFor(intake), {'amount': intake.amount});
      }
    });

    testWidgets('a label left over from another serving size is not shown', (
      tester,
    ) async {
      // Editing a food's serving size keeps the text it was fetched with.
      final edited = _meal(servingQuantity: 50, servingSize: '1 slice (30 g)');
      for (final (imperial, label) in [
        (false, 'Serving (50 g)'),
        (true, 'Serving (1.76 oz)'),
      ]) {
        await _open(
          tester,
          _logged(edited, 'serving', 100),
          imperial: imperial,
        );
        expect(_amount(tester), '2');
        expect(find.text(label), findsOneWidget);
        await tester.tap(find.text(l10nEn.dialogCancelLabel));
        await tester.pumpAndSettle();
      }
    });

    testWidgets('a label that rounds the weight, or gives none, is kept', (
      tester,
    ) async {
      for (final (quantity, size) in [
        (28.35, '1 oz (28 g)'),
        (42.0, '1 bar'),
      ]) {
        await _open(
          tester,
          _logged(
            _meal(servingQuantity: quantity, servingSize: size),
            'serving',
            quantity,
          ),
        );
        expect(find.text(size), findsOneWidget);
        await tester.tap(find.text(l10nEn.dialogCancelLabel));
        await tester.pumpAndSettle();
      }
    });

    testWidgets('a recipe names one serving, not how many it makes', (
      tester,
    ) async {
      final recipe = _meal(
        servingQuantity: 290 / 3,
        servingSize: '3 servings',
        source: MealSourceEntity.recipe,
      );
      await _open(tester, _logged(recipe, 'serving', 290 / 3));

      expect(_amount(tester), '1');
      expect(find.text('Serving (96.67 g)'), findsOneWidget);
      expect(find.text('3 servings'), findsNothing);
    });
  });

  group('weight and volume', () {
    testWidgets('an entry logged in grams opens in grams', (tester) async {
      final opened = await _open(tester, _logged(_bar, 'g', 60));

      expect(_amount(tester), '60');
      await _type(tester, '70,5');
      await _ok(tester);
      expect(opened.edit!.amount, 70.5);
      expect(opened.edit!.unit, 'g');
    });

    testWidgets('a food without a serving offers no unit to pick', (
      tester,
    ) async {
      final opened = await _open(tester, _logged(_meal(), 'g', 150));

      expect(_unitField, findsNothing);
      expect(find.text('g'), findsOneWidget);
      await _type(tester, '200');
      await _ok(tester);
      expect(opened.edit!.amount, 200);
    });

    testWidgets('a serving that cannot be scaled is not offered', (
      tester,
    ) async {
      for (final meal in [
        _meal(servingSize: '1 egg'),
        _meal(servingQuantity: 0, servingSize: '0 g'),
      ]) {
        final opened = await _open(tester, _logged(meal, 'serving', 55));
        expect(_unitField, findsNothing);
        expect(_amount(tester), '55');
        expect(tester.takeException(), isNull);
        await _type(tester, '84');
        await _ok(tester);
        expect(opened.edit!.amount, 84);
        expect(opened.edit!.unit, 'serving', reason: 'no other was picked');
      }
    });

    testWidgets('a drink opens in millilitres', (tester) async {
      await _open(tester, _logged(_meal(mealUnit: 'ml'), 'ml', 250));
      expect(_amount(tester), '250');
      expect(find.text('ml'), findsOneWidget);
    });

    testWidgets('a Quick add entry keeps its unit', (tester) async {
      final opened = await _open(
        tester,
        _logged(_meal(mealUnit: 'gml', servingSize: ''), 'g', 100),
      );
      expect(find.text('g/ml'), findsOneWidget);
      await _type(tester, '50');
      await _ok(tester);
      expect(opened.edit!.amount, 50);
      expect(opened.edit!.unit, 'g');
    });
  });

  group('imperial units', () {
    testWidgets('grams show as ounces and stay stored in grams', (
      tester,
    ) async {
      final opened = await _open(
        tester,
        _logged(_meal(), 'g', 100),
        imperial: true,
      );

      expect(_amount(tester), '3.53');
      expect(find.text('oz'), findsOneWidget);
      await _type(tester, '4');
      await _ok(tester);
      expect(opened.edit!.amount, closeTo(113.398, 0.001));
      expect(opened.edit!.unit, 'g');
    });

    testWidgets('OK without a change keeps the stored amount', (tester) async {
      final opened = await _open(
        tester,
        _logged(_meal(), 'g', 100),
        imperial: true,
      );
      await _ok(tester);
      expect(opened.edit!.amount, 100, reason: 'not 3.53 oz = 100.07 g');
    });

    testWidgets('a drink shows as fluid ounces', (tester) async {
      final opened = await _open(
        tester,
        _logged(_meal(mealUnit: 'ml'), 'fl.oz', 236.588),
        imperial: true,
      );
      expect(_amount(tester), '8');
      await _type(tester, '10');
      await _ok(tester);
      expect(opened.edit!.amount, closeTo(295.735, 0.001));
      expect(opened.edit!.unit, 'fl.oz');
    });

    testWidgets('servings stay servings, their weight in ounces', (
      tester,
    ) async {
      await _open(tester, _logged(_bar, 'serving', 84), imperial: true);
      expect(_amount(tester), '2');
      expect(find.text('1 bar (1.48 oz)'), findsOneWidget);
      await _pickUnit(tester, 'oz');
      expect(_amount(tester), '2.96');
    });

    testWidgets('an entry logged in ounces opens in ounces for a user of '
        'grams, who can pick grams', (tester) async {
      final opened = await _open(tester, _logged(_meal(), 'oz', 113.398));

      expect(_amount(tester), '4');
      await _pickUnit(tester, 'g');
      expect(_amount(tester), '113.4');
      await _type(tester, '120');
      await _ok(tester);
      expect(opened.edit!.amount, 120);
      expect(opened.edit!.unit, 'g');
    });
  });

  // The JSON import stores an amount as pasted, 4 for 4 oz, and nutrients per
  // 100 of that same unit. Nothing about it is in grams.
  group('foods imported in a unit of their own', () {
    for (final (amount, unit, metric, imperial) in [
      (4, 'oz', '113.4', '4'),
      (8, 'fl.oz', '236.59', '8'),
      (0.5, 'kg', '500', '17.64'),
      (2, 'l', '2000', '67.63'),
      // Counted in servings, whatever the setting.
      (2, 'slice', '2', '2'),
      (2, 'serving', '2', '2'),
    ]) {
      for (final (setting, shown) in [
        ('metric', metric),
        ('imperial', imperial),
      ]) {
        testWidgets('$amount $unit opens converted and keeps its calories in '
            'proportion, $setting', (tester) async {
          final intake = _imported(amount, unit);
          expect(intake.totalKcal, closeTo(400, 0.001));
          final opened = await _open(
            tester,
            intake,
            imperial: setting == 'imperial',
          );

          expect(_amount(tester), shown);
          await _type(tester, formatAmountInUnit(double.parse(shown) * 2));
          await _ok(tester);

          // Twice the food, give or take the two decimals shown.
          expect(
            opened.edit!.amount * intake.meal.nutriments.energyPerUnit!,
            closeTo(800, 0.5),
          );
        });
      }
    }

    for (final imperial in [false, true]) {
      final setting = imperial ? 'imperial' : 'metric';

      testWidgets('OK without a change keeps the entry, $setting', (
        tester,
      ) async {
        final intake = _imported(4.125, 'oz');
        final opened = await _open(tester, intake, imperial: imperial);
        await _ok(tester);
        expect(opened.edit!.fieldsFor(intake), {'amount': intake.amount});
      });

      testWidgets('an older entry in a unit the app does not know opens as '
          'such, $setting', (tester) async {
        final intake = _importedBefore(2, 'bunch');
        expect(intake.totalKcal, closeTo(400, 0.001));
        final opened = await _open(tester, intake, imperial: imperial);

        expect(_amount(tester), '2');
        expect(find.text('bunch'), findsOneWidget);
        expect(_unitField, findsNothing);
        await _type(tester, '3');
        await _ok(tester);

        expect(opened.edit!.fieldsFor(intake), {'amount': 3});
      });
    }

    testWidgets('a serving size of such an entry does not add a second unit', (
      tester,
    ) async {
      await _open(tester, _importedBefore(4, 'bunch', servingSize: 2));
      expect(_unitField, findsNothing);
      expect(_amount(tester), '4');
      expect(find.text('bunch'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an import in grams is in grams, so it follows the setting', (
      tester,
    ) async {
      final opened = await _open(tester, _imported(100, 'g'), imperial: true);
      expect(_amount(tester), '3.53');
      await _type(tester, '4');
      await _ok(tester);
      expect(opened.edit!.amount, closeTo(113.398, 0.001));
    });

    testWidgets('a product whose package is in ounces is stored in grams, and '
        'its ounces still convert', (tester) async {
      for (final source in [MealSourceEntity.off, MealSourceEntity.fdc]) {
        final opened = await _open(
          tester,
          _logged(_meal(mealUnit: 'oz', source: source), 'oz', 113.398),
        );
        expect(_amount(tester), '4');
        await _type(tester, '5');
        await _ok(tester);
        expect(opened.edit!.amount, closeTo(141.7475, 0.001));
        expect(opened.edit!.unit, 'oz');
      }
    });
  });

  group('invalid amounts', () {
    for (final text in ['', '0', '0.00', '.']) {
      testWidgets('"$text" is refused with a reason', (tester) async {
        final opened = await _open(tester, _logged(_bar, 'serving', 84));

        await _type(tester, text);
        await _ok(tester);
        expect(opened.closed, isFalse);
        expect(find.text(l10nEn.bulkAddRowQuantityTooSmall), findsOneWidget);

        await _type(tester, '1');
        await tester.pump();
        expect(find.text(l10nEn.bulkAddRowQuantityTooSmall), findsNothing);
        await _ok(tester);
        expect(opened.edit!.amount, 42);
      });
    }

    // The decimal field refuses these as typed (#1604), so the amount that was
    // there stays, and OK keeps the entry as it is.
    for (final text in ['-5', 'abc', 'NaN', 'Infinity']) {
      testWidgets('"$text" cannot be typed', (tester) async {
        final opened = await _open(tester, _logged(_bar, 'serving', 84));

        await _type(tester, text);
        expect(_amount(tester), '2');
        await _ok(tester);
        expect(opened.edit!.amount, 84);
      });
    }

    testWidgets('an amount typed after picking a unit with an empty field is '
        'read in that unit', (tester) async {
      final opened = await _open(tester, _logged(_bar, 'serving', 84));

      await _type(tester, '');
      await _pickUnit(tester, 'g');
      expect(_amount(tester), '');
      // The figure the field first showed, now in grams.
      await _type(tester, '2');
      await _ok(tester);
      expect(opened.edit!.amount, 2);
      expect(opened.edit!.unit, 'g');
    });

    testWidgets('Cancel returns nothing', (tester) async {
      final opened = await _open(tester, _logged(_bar, 'serving', 84));
      await _type(tester, '9');
      await tester.tap(find.text(l10nEn.dialogCancelLabel));
      await tester.pumpAndSettle();
      expect(opened.closed, isTrue);
      expect(opened.edit, isNull);
    });
  });

  testWidgets('fits a small screen at a large font, in German', (tester) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await _open(
      tester,
      _logged(_bar, 'serving', 84),
      locale: const Locale('de'),
    );
    expect(_amount(tester), '2');
    expect(tester.takeException(), isNull);
  });
}
