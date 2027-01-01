import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/edit_meal/presentation/bloc/edit_meal_bloc.dart';
import 'package:opennutritracker/features/edit_meal/presentation/edit_meal_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../helpers/test_l10n.dart';

/// With "Total amount" the values are for the whole pack, so they are held
/// against the pack size, and cannot be saved without one.
void main() {
  final getIt = GetIt.instance;
  late _RecordingCustomMealDataSource dataSource;

  setUp(() {
    dataSource = _RecordingCustomMealDataSource();
    getIt.registerFactory<EditMealBloc>(
      () => EditMealBloc(
        _FakeGetConfigUsecase(),
        dataSource,
        _FakeConfigRepository(),
        _FakeFavouriteMealRepository(),
        _FakeIntakeRepository(),
      ),
    );
  });

  tearDown(() async {
    await getIt.reset();
  });

  Future<EnergyUnitProvider> pumpEditor(
    WidgetTester tester, {
    MealEntity? meal,
    bool imperial = false,
    bool kJ = false,
  }) async {
    final energyUnit = EnergyUnitProvider(usesKilojoules: kJ);
    // Tall enough that every field of the Advanced form is built.
    tester.view.physicalSize = const Size(1080, 9000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>.value(
        value: energyUnit,
        child: MaterialApp(
          localizationsDelegates: const [S.delegate],
          supportedLocales: S.supportedLocales,
          onGenerateInitialRoutes: (_) => [
            MaterialPageRoute<void>(
              builder: (_) => const Scaffold(body: Text('custom meals')),
            ),
            MaterialPageRoute<void>(
              settings: RouteSettings(
                arguments: EditMealScreenArguments(
                  DateTime(2026, 12, 29),
                  meal ?? MealEntity.empty(),
                  IntakeTypeEntity.breakfast,
                  imperial,
                  editOnly: true,
                ),
              ),
              builder: (_) => const EditMealScreen(),
            ),
          ],
          onGenerateRoute: (_) => null,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return energyUnit;
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);
  // The unit in the label depends on the selector and the user's settings.
  Finder sizeField(String label) => find.byWidgetPredicate(
    (w) =>
        w is TextField &&
        (w.decoration?.labelText?.startsWith('$label (') ?? false),
  );
  final packField = sizeField(l10nEn.mealSizeLabel);
  final servingField = sizeField(l10nEn.servingSizeLabelMetric);
  final baseField = sizeField(l10nEn.baseQuantityLabel);
  final energyField = sizeField(l10nEn.mealEnergyLabel);
  final packError = find.descendant(
    of: packField,
    matching: find.text(l10nEn.bulkAddRowQuantityTooSmall),
  );
  final packSnackBar = find.descendant(
    of: find.byType(SnackBar),
    matching: find.text(
      '${l10nEn.mealSizeLabel}: ${l10nEn.bulkAddRowQuantityTooSmall}',
    ),
  );

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).first);
    await tester.pumpAndSettle();
  }

  /// The two halves of the switch between "Per 100 g/ml" and "Total amount".
  Future<void> chooseTotal(WidgetTester tester, {bool total = true}) async {
    final segments = find.descendant(
      of: find.byType(SegmentedButton<bool>),
      matching: find.byType(Text),
    );
    await tester.tap(total ? segments.last : segments.first);
    await tester.pumpAndSettle();
  }

  Future<void> enterFood(
    WidgetTester tester, {
    String? pack,
    String energy = '',
    String carbs = '',
    String fat = '',
    String protein = '',
  }) async {
    await tester.enterText(field(l10nEn.mealNameLabel), 'Granola');
    if (pack != null) await tester.enterText(packField, pack);
    await tester.enterText(energyField, energy);
    await tester.enterText(field(l10nEn.mealCarbsLabel), carbs);
    await tester.enterText(field(l10nEn.mealFatLabel), fat);
    await tester.enterText(field(l10nEn.mealProteinLabel), protein);
    await tester.pumpAndSettle();
  }

  Future<void> pressSave(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(FilledButton, l10nEn.buttonSaveLabel));
    await tester.pumpAndSettle();
  }

  Future<MealDBO> save(WidgetTester tester) async {
    await pressSave(tester);
    expect(dataSource.saves, hasLength(1), reason: 'the save went through');
    return dataSource.saves.single;
  }

  Future<void> expectRefused(WidgetTester tester, String message) async {
    await pressSave(tester);
    expect(dataSource.saves, isEmpty);
    expect(find.text(message), findsOneWidget);
  }

  /// Opens [saved] again and saves it untouched.
  Future<MealDBO> reopenAndSave(
    WidgetTester tester,
    MealDBO saved, {
    bool imperial = false,
    bool kJ = false,
  }) async {
    dataSource.saves.clear();
    await tester.pumpWidget(const SizedBox());
    await pumpEditor(
      tester,
      meal: MealEntity.fromMealDBO(saved),
      imperial: imperial,
      kJ: kJ,
    );
    return save(tester);
  }

  MealNutrimentsEntity nutrimentsOf(MealDBO saved) =>
      MealEntity.fromMealDBO(saved).nutriments;

  group('a large pack', () {
    testWidgets('holds more than 100 g of a macro and 900 kcal', (
      tester,
    ) async {
      await pumpEditor(tester);
      await chooseTotal(tester);
      await enterFood(
        tester,
        pack: '500',
        energy: '1200',
        carbs: '120',
        fat: '60',
        protein: '45',
      );

      final saved = await save(tester);

      expect(saved.mealQuantity, '500');
      expect(saved.nutriments.energyKcal100, closeTo(240, 1e-9));
      expect(saved.nutriments.carbohydrates100, closeTo(24, 1e-9));
      expect(saved.nutriments.fat100, closeTo(12, 1e-9));
      expect(saved.nutriments.proteins100, closeTo(9, 1e-9));
    });

    testWidgets('is refused with the pack size in the message', (tester) async {
      await pumpEditor(tester);
      await chooseTotal(tester);
      await enterFood(tester, pack: '500', carbs: '500.01');
      await expectRefused(
        tester,
        l10nEn.mealMacroExceedsBaseQuantity(l10nEn.mealCarbsLabel, '500'),
      );
    });
  });

  group('a small pack', () {
    for (final label in [
      l10nEn.mealCarbsLabel,
      l10nEn.mealFatLabel,
      l10nEn.mealProteinLabel,
    ]) {
      testWidgets('cannot hold 50 g of $label in 30 g', (tester) async {
        await pumpEditor(tester);
        await chooseTotal(tester);
        await enterFood(tester, pack: '30');
        await tester.enterText(field(label), '50');

        await expectRefused(
          tester,
          l10nEn.mealMacroExceedsBaseQuantity(label, '30'),
        );
      });
    }

    testWidgets('cannot hold more than its size in macros together', (
      tester,
    ) async {
      await pumpEditor(tester);
      await chooseTotal(tester);
      await enterFood(tester, pack: '30', carbs: '20', fat: '10', protein: '5');

      await expectRefused(
        tester,
        l10nEn.mealTotalMacrosExceedBaseQuantity('35', '30'),
      );
    });

    testWidgets('cannot hold 300 kcal in 30 g', (tester) async {
      await pumpEditor(tester);
      await chooseTotal(tester);
      await enterFood(tester, pack: '30', energy: '300');

      await expectRefused(
        tester,
        l10nEn.mealEnergyTooHighForBaseQuantity('30'),
      );
    });

    testWidgets('warns about a gap that is large for its size', (tester) async {
      await pumpEditor(tester);
      await chooseTotal(tester);
      // 2 g of fat are 18 kcal. A gap of 4 kcal is rounding per 100 g only.
      await enterFood(
        tester,
        pack: '10',
        energy: '14',
        carbs: '0',
        fat: '2',
        protein: '0',
      );
      await pressSave(tester);

      expect(
        find.text(l10nEn.inconsistentNutritionWarningTitle),
        findsOneWidget,
      );
      await tapText(tester, l10nEn.inconsistentNutritionWarningSaveAnyway);
      expect(
        dataSource.saves.single.nutriments.energyKcal100,
        closeTo(140, 1e-9),
      );
    });
  });

  group('at the limits', () {
    // Pure fat at 9 kcal per gram, and the most the energy limit lets through.
    for (final (pack, kcal) in [
      ('0.5', '4.5'),
      ('7', '63'),
      ('11', '99'),
      ('30', '270'),
      ('333', '2997'),
      ('500', '4500.25'),
      ('1234.56', '11111.04'),
    ]) {
      testWidgets('$kcal kcal and $pack g of fat in $pack g are saved, and '
          'saved again', (tester) async {
        await pumpEditor(tester);
        await chooseTotal(tester);
        await enterFood(
          tester,
          pack: pack,
          energy: kcal,
          carbs: '0',
          fat: pack,
          protein: '0',
        );

        final first = await save(tester);
        expect(first.nutriments.fat100, closeTo(100, 1e-9));
        final second = await reopenAndSave(tester, first);

        expect(nutrimentsOf(second), nutrimentsOf(first));
        expect(second.mealQuantity, first.mealQuantity);
      });
    }

    // 5 % above the size is let through. Per 100 these add up to a rounding
    // error more than 105.
    for (final (pack, carbs, fat, protein) in [
      ('1.2', '0.63', '0.31', '0.32'),
      ('11', '5.77', '2.89', '2.89'),
    ]) {
      testWidgets('macros 5 % above $pack g are saved, and saved again', (
        tester,
      ) async {
        await pumpEditor(tester);
        await chooseTotal(tester);
        await enterFood(
          tester,
          pack: pack,
          carbs: carbs,
          fat: fat,
          protein: protein,
        );

        final first = await save(tester);
        final second = await reopenAndSave(tester, first);

        expect(nutrimentsOf(second), nutrimentsOf(first));
      });
    }

    testWidgets('one step above each limit is refused', (tester) async {
      await pumpEditor(tester);
      await chooseTotal(tester);
      await enterFood(tester, pack: '500', energy: '4500.26');
      await expectRefused(
        tester,
        l10nEn.mealEnergyTooHighForBaseQuantity('500'),
      );

      await enterFood(
        tester,
        pack: '30',
        carbs: '10.5',
        fat: '10.5',
        protein: '10.51',
      );
      await tester.pumpAndSettle(const Duration(seconds: 5));
      await expectRefused(
        tester,
        l10nEn.mealTotalMacrosExceedBaseQuantity('31.51', '30'),
      );
    });
  });

  group('without a pack size', () {
    for (final pack in ['', '0', '0.0', '.']) {
      testWidgets('"$pack" is an error at the field, and nothing is saved', (
        tester,
      ) async {
        await pumpEditor(tester);
        await enterFood(tester, pack: pack, energy: '100', carbs: '10');
        expect(packError, findsNothing);

        await chooseTotal(tester);
        expect(packError, findsOneWidget);
        await pressSave(tester);

        expect(dataSource.saves, isEmpty);
        expect(packSnackBar, findsOneWidget);

        // Filling it in clears the error, and the save goes through.
        await tester.enterText(packField, '200');
        await tester.pumpAndSettle();
        expect(packError, findsNothing);
        final saved = await save(tester);
        expect(saved.nutriments.energyKcal100, 50);
        expect(saved.nutriments.carbohydrates100, 5);
      });
    }

    testWidgets('a serving size does not stand in for it', (tester) async {
      await pumpEditor(tester);
      await enterFood(tester, energy: '100');
      await tester.enterText(servingField, '50');
      await chooseTotal(tester);
      await pressSave(tester);

      expect(dataSource.saves, isEmpty);
      expect(packSnackBar, findsOneWidget);
    });

    testWidgets('per 100 is saved as before', (tester) async {
      await pumpEditor(tester);
      await enterFood(tester, energy: '100', carbs: '10');
      await chooseTotal(tester);
      await chooseTotal(tester, total: false);
      expect(packError, findsNothing);

      final saved = await save(tester);

      expect(saved.mealQuantity, isNull);
      expect(saved.nutriments.energyKcal100, 100);
      expect(saved.nutriments.carbohydrates100, 10);
    });

    testWidgets('a stored size that is only text is not a pack size', (
      tester,
    ) async {
      await pumpEditor(
        tester,
        meal: MealEntity(
          code: 'uuid-soup',
          name: 'Soup',
          url: null,
          mealQuantity: '1 can',
          mealUnit: 'g',
          servingQuantity: null,
          servingUnit: 'g',
          servingSize: null,
          nutriments: MealNutrimentsEntity.empty(),
          source: MealSourceEntity.custom,
        ),
      );
      await chooseTotal(tester);
      await tester.enterText(energyField, '100');
      await pressSave(tester);

      expect(dataSource.saves, isEmpty);
      expect(packSnackBar, findsOneWidget);
    });
  });

  group('switching after typing', () {
    testWidgets('from per 100 to total and back holds the values against '
        'what they are for', (tester) async {
      await pumpEditor(tester);
      await enterFood(tester, pack: '500', carbs: '120');
      final per100 = l10nEn.mealMacroExceedsBaseQuantity(
        l10nEn.mealCarbsLabel,
        '100',
      );
      await expectRefused(tester, per100);
      await tester.pumpAndSettle(const Duration(seconds: 5));

      await chooseTotal(tester);
      await chooseTotal(tester, total: false);
      await expectRefused(tester, per100);

      await chooseTotal(tester);
      final saved = await save(tester);
      expect(saved.nutriments.carbohydrates100, closeTo(24, 1e-9));
    });

    // The amount "Nutrition is per" names is not what a total is for, and a 0
    // in it must not turn the totals into 0.
    for (final base in ['30', '1000', '0', '.']) {
      testWidgets('"Nutrition is per" $base does not change a total', (
        tester,
      ) async {
        await pumpEditor(tester);
        await enterFood(tester, pack: '500', energy: '1200', carbs: '120');
        await tester.enterText(baseField, base);
        await chooseTotal(tester);

        final saved = await save(tester);

        expect(saved.nutriments.energyKcal100, closeTo(240, 1e-9));
        expect(saved.nutriments.carbohydrates100, closeTo(24, 1e-9));
      });
    }

    testWidgets('to Simple keeps the total for the pack', (tester) async {
      await pumpEditor(tester);
      await chooseTotal(tester);
      await enterFood(tester, pack: '500', energy: '1200', carbs: '120');

      await tapText(tester, l10nEn.customMealFormSimple);
      final saved = await save(tester);

      expect(saved.nutriments.energyKcal100, closeTo(240, 1e-9));
      expect(saved.nutriments.carbohydrates100, closeTo(24, 1e-9));
    });

    testWidgets('to Simple waits for the pack size', (tester) async {
      await pumpEditor(tester);
      await chooseTotal(tester);
      await enterFood(tester, energy: '1200', carbs: '120');

      // Without it the totals were taken as the values of 100 g.
      await tapText(tester, l10nEn.customMealFormSimple);
      expect(packSnackBar, findsOneWidget);
      expect(packError, findsOneWidget);

      await tester.enterText(packField, '500');
      await tester.pumpAndSettle();
      await tapText(tester, l10nEn.customMealFormSimple);
      final saved = await save(tester);
      expect(saved.nutriments.carbohydrates100, closeTo(24, 1e-9));
    });

    testWidgets('to Simple needs no pack size while nothing is typed', (
      tester,
    ) async {
      await pumpEditor(tester);
      await chooseTotal(tester);

      await tapText(tester, l10nEn.customMealFormSimple);

      expect(packSnackBar, findsNothing);
      expect(packField, findsNothing);
    });

    testWidgets('a food counted in servings needs a pack size for a total', (
      tester,
    ) async {
      final counted = MealEntity(
        code: 'uuid-stew',
        name: 'Stew',
        url: null,
        mealQuantity: null,
        mealUnit: 'g/ml',
        servingQuantity: null,
        servingUnit: null,
        servingSize: null,
        nutriments: MealNutrimentsEntity.empty(),
        source: MealSourceEntity.custom,
      ).asCountedInServings();
      await pumpEditor(tester, meal: counted);
      await tester.enterText(energyField, '1200');
      await chooseTotal(tester);
      await pressSave(tester);
      expect(dataSource.saves, isEmpty);
      expect(packSnackBar, findsOneWidget);

      await chooseTotal(tester, total: false);
      final saved = await save(tester);
      expect(MealEntity.fromMealDBO(saved).isCountedInServings, isTrue);
      expect(saved.nutriments.energyKcal100, 1200);
    });
  });

  testWidgets('fibre, sugar, saturated fat, salt and the micronutrients are '
      'stored per 100 and survive a reopen', (tester) async {
    await pumpEditor(tester);
    await chooseTotal(tester);
    await enterFood(tester, pack: '500', carbs: '300', fat: '120');
    final totals = {
      l10nEn.fiberLabel: '110',
      l10nEn.saturatedFatLabel: '105',
      l10nEn.sugarLabel: '250',
      l10nEn.saltLabel: '6',
      l10nEn.calciumLabel: '1200',
      l10nEn.ironLabel: '14',
      l10nEn.potassiumLabel: '3500',
      l10nEn.magnesiumLabel: '375',
      l10nEn.vitaminDLabel: '5',
      l10nEn.vitaminB12Label: '2.5',
    };
    for (final MapEntry(key: label, value: total) in totals.entries) {
      await tester.enterText(field(label), total);
    }

    final first = await save(tester);
    final n = nutrimentsOf(first);
    final stored = {
      n.fiber100: 22,
      n.saturatedFat100: 21,
      n.sugars100: 50,
      // 6 g of salt are 2400 mg of sodium.
      n.sodium100: 480,
      n.calcium100: 240,
      n.iron100: 2.8,
      n.potassium100: 700,
      n.magnesium100: 75,
      n.vitaminD100: 1,
      n.vitaminB12100: 0.5,
    };
    for (final MapEntry(key: actual, value: expected) in stored.entries) {
      expect(actual, closeTo(expected, 1e-9));
    }
    expect(n.proteins100, isNull);

    final second = await reopenAndSave(tester, first);
    expect(nutrimentsOf(second), n);
  });

  testWidgets('a decimal comma is read in the pack size and the totals', (
    tester,
  ) async {
    await pumpEditor(tester);
    await chooseTotal(tester);
    await enterFood(tester, pack: '12,5', carbs: '12,6');
    await expectRefused(
      tester,
      l10nEn.mealMacroExceedsBaseQuantity(l10nEn.mealCarbsLabel, '12.5'),
    );

    await tester.enterText(field(l10nEn.mealCarbsLabel), '2,5');
    final saved = await save(tester);
    expect(saved.mealQuantity, '12.5');
    expect(saved.nutriments.carbohydrates100, 20);
  });

  group('imperial', () {
    for (final (unit, metric) in [
      (l10nEn.ozUnit, 453.59),
      (l10nEn.flOzUnit, 473.18),
    ]) {
      testWidgets('16 $unit are held against their size in metric', (
        tester,
      ) async {
        await pumpEditor(tester, imperial: true);
        await tapText(tester, unit);
        await chooseTotal(tester);
        await enterFood(tester, pack: '16', carbs: '480');
        await expectRefused(
          tester,
          l10nEn.mealMacroExceedsBaseQuantity(l10nEn.mealCarbsLabel, '$metric'),
        );

        await tester.enterText(field(l10nEn.mealCarbsLabel), '120');
        final first = await save(tester);
        expect(double.parse(first.mealQuantity!), closeTo(metric, 1e-9));
        expect(
          first.nutriments.carbohydrates100,
          closeTo(120 / metric * 100, 1e-9),
        );

        final second = await reopenAndSave(tester, first, imperial: true);
        expect(second.mealQuantity, first.mealQuantity);
        expect(nutrimentsOf(second), nutrimentsOf(first));
      });
    }

    testWidgets('a pack without a size is refused too', (tester) async {
      await pumpEditor(tester, imperial: true);
      await tapText(tester, l10nEn.ozUnit);
      await chooseTotal(tester);
      await enterFood(tester, energy: '100');
      await pressSave(tester);

      expect(dataSource.saves, isEmpty);
      expect(packError, findsOneWidget);
      expect(packSnackBar, findsOneWidget);
    });
  });

  group('kJ', () {
    testWidgets('a total is held against the pack size, and saved in kcal', (
      tester,
    ) async {
      await pumpEditor(tester, kJ: true);
      await chooseTotal(tester);
      // 5000 kcal in 500 g.
      await enterFood(tester, pack: '500', energy: '20920');
      await expectRefused(
        tester,
        l10nEn.mealEnergyTooHighForBaseQuantity('500'),
      );

      // 1200 kcal.
      await tester.enterText(energyField, '5020.8');
      final first = await save(tester);
      expect(first.nutriments.energyKcal100, closeTo(240, 1e-9));

      final second = await reopenAndSave(tester, first, kJ: true);
      expect(nutrimentsOf(second), nutrimentsOf(first));
    });

    testWidgets('switching from kcal to kJ keeps the total', (tester) async {
      final energyUnit = await pumpEditor(tester);
      await chooseTotal(tester);
      await enterFood(tester, pack: '500', energy: '1200');

      energyUnit.updateEnergyUnit(EnergyUnit.kJ);
      await tester.pumpAndSettle();
      final saved = await save(tester);

      expect(saved.nutriments.energyKcal100, closeTo(240, 1e-9));
    });
  });
}

class _RecordingCustomMealDataSource implements CustomMealDataSource {
  final saves = <MealDBO>[];

  @override
  List<MealDBO> getAllCustomMeals() => const [];

  @override
  Future<void> saveCustomMeal(MealDBO mealDBO, {MealDBO? previous}) async {
    saves.add(mealDBO);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeIntakeRepository implements IntakeRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeGetConfigUsecase implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeConfigRepository implements ConfigRepository {
  @override
  Future<String?> getCustomMealFormMode() async =>
      CustomMealFormMode.advanced.name;

  @override
  Future<void> setCustomMealFormMode(String mode) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeFavouriteMealRepository implements FavouriteMealRepository {
  @override
  Future<void> moveFavourite(MealEntity previous, MealEntity updated) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}
