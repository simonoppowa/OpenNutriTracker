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

/// Opening a custom meal in the editor and saving it must not change what
/// the user did not change (#1466).
///
/// The form shows some values rounded (energy to one decimal, imperial
/// sizes to two), and the save used to read them back from the rounded
/// text. A field left as it was seeded now saves the stored value at full
/// precision. A field cleared to blank is "not set" for every nutrient, and
/// changing only the base quantity still rescales, with a note saying so.
void main() {
  final getIt = GetIt.instance;
  late _RecordingCustomMealDataSource dataSource;
  late _FakeConfigRepository configRepository;

  setUp(() {
    dataSource = _RecordingCustomMealDataSource();
    configRepository = _FakeConfigRepository();
    getIt.registerFactory<EditMealBloc>(
      () => EditMealBloc(
        _FakeGetConfigUsecase(),
        dataSource,
        configRepository,
        _FakeFavouriteMealRepository(),
        _FakeIntakeRepository(),
      ),
    );
  });

  tearDown(() async {
    await getIt.reset();
  });

  /// 7 kcal per 30 g, stored per 100 g: the per-100 values have more
  /// decimals than the form shows (the issue's Case A).
  const thirds = MealNutrimentsEntity(
    energyKcal100: 7 / 30 * 100,
    carbohydrates100: 1 / 30 * 100,
    fat100: 0.1 / 30 * 100,
    proteins100: 0.5 / 30 * 100,
    sugars100: 5 / 30 * 100,
    saturatedFat100: null,
    fiber100: 0.1,
    sodium100: 123.45678,
  );

  MealEntity customMeal({
    MealNutrimentsEntity nutriments = thirds,
    String? mealQuantity = '30',
    double? servingQuantity = 30,
    String unit = 'g',
  }) => MealEntity(
    code: 'uuid-oats',
    name: 'Oats',
    url: null,
    mealQuantity: mealQuantity,
    mealUnit: unit,
    servingQuantity: servingQuantity,
    servingUnit: unit,
    servingSize: '',
    nutriments: nutriments,
    source: MealSourceEntity.custom,
  );

  /// A meal the Simple form can hold: sized 100 g/ml, which is what that
  /// form saves. The editor may open any other meal in Advanced, whatever
  /// the saved form mode is.
  MealEntity simpleMeal({MealNutrimentsEntity nutriments = thirds}) =>
      customMeal(
        nutriments: nutriments,
        mealQuantity: '100',
        servingQuantity: 100,
        unit: 'g/ml',
      );

  Future<EnergyUnitProvider> pumpEditor(
    WidgetTester tester,
    MealEntity meal, {
    CustomMealFormMode mode = CustomMealFormMode.advanced,
    bool imperial = false,
    bool kJ = false,
    EnergyUnit? unit,
  }) async {
    configRepository.mode = mode;
    final energyUnit = EnergyUnitProvider(
      energyUnit: unit ?? (kJ ? EnergyUnit.kJ : EnergyUnit.kcal),
    );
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
                  DateTime(2026, 11, 9),
                  meal,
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

  Future<MealDBO> save(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(FilledButton, l10nEn.buttonSaveLabel));
    await tester.pumpAndSettle();
    expect(dataSource.saves, hasLength(1), reason: 'the save went through');
    return dataSource.saves.single;
  }

  /// Taps save and expects it to be refused with [message].
  Future<void> expectRefused(WidgetTester tester, String message) async {
    await tester.tap(find.widgetWithText(FilledButton, l10nEn.buttonSaveLabel));
    await tester.pumpAndSettle();
    expect(dataSource.saves, isEmpty);
    expect(find.textContaining(message), findsOneWidget);
  }

  MealNutrimentsEntity nutrimentsOf(MealDBO saved) =>
      MealEntity.fromMealDBO(saved).nutriments;

  Finder field(String label) => find.widgetWithText(TextFormField, label);
  Finder energyField({bool kJ = false}) => field(
    '${l10nEn.mealEnergyLabel} (${kJ ? l10nEn.kjLabel : l10nEn.kcalLabel})',
  );
  Finder baseField() =>
      field('${l10nEn.baseQuantityLabel} (${l10nEn.gramUnit})');

  group('saving without changes keeps the meal as it was', () {
    testWidgets('metric, kcal, Advanced (Case A)', (tester) async {
      await pumpEditor(tester, customMeal());
      // What the field shows is rounded; what is saved must not be.
      expect(find.text('23.3'), findsOneWidget);

      final saved = await save(tester);

      expect(nutrimentsOf(saved), thirds);
      expect(saved.nutriments.energyKcal100, 7 / 30 * 100);
      expect(saved.mealQuantity, '30');
      expect(saved.servingQuantity, 30);
      expect(saved.mealUnit, 'g');
    });

    testWidgets('metric, kJ, Advanced', (tester) async {
      await pumpEditor(tester, customMeal(), kJ: true);
      expect(find.text('97.6'), findsOneWidget);

      final saved = await save(tester);

      expect(nutrimentsOf(saved), thirds);
    });

    testWidgets('imperial, Advanced (Case B)', (tester) async {
      await pumpEditor(
        tester,
        customMeal(mealQuantity: '100', servingQuantity: 100),
        imperial: true,
      );
      expect(find.text('3.53'), findsNWidgets(2));

      final saved = await save(tester);

      expect(saved.mealQuantity, '100');
      expect(saved.servingQuantity, 100);
      expect(nutrimentsOf(saved), thirds);
    });

    testWidgets('imperial and kJ together, Advanced', (tester) async {
      await pumpEditor(tester, customMeal(), imperial: true, kJ: true);

      final saved = await save(tester);

      expect(saved.mealQuantity, '30');
      expect(saved.servingQuantity, 30);
      expect(nutrimentsOf(saved), thirds);
    });

    testWidgets('kcal, Simple', (tester) async {
      await pumpEditor(tester, simpleMeal(), mode: CustomMealFormMode.simple);
      // Only the Advanced form shows micronutrients.
      expect(field(l10nEn.sugarLabel), findsNothing);

      final saved = await save(tester);

      expect(nutrimentsOf(saved), thirds);
    });

    testWidgets('kJ, Simple', (tester) async {
      await pumpEditor(
        tester,
        simpleMeal(),
        mode: CustomMealFormMode.simple,
        kJ: true,
      );
      expect(field(l10nEn.sugarLabel), findsNothing);

      final saved = await save(tester);

      expect(nutrimentsOf(saved), thirds);
    });

    for (final mode in CustomMealFormMode.values) {
      testWidgets('Wh, ${mode.name}', (tester) async {
        await pumpEditor(
          tester,
          simpleMeal(),
          mode: mode,
          unit: EnergyUnit.wh,
        );

        final saved = await save(tester);

        expect(nutrimentsOf(saved), thirds);
      });
    }

    testWidgets('switching from kJ to Wh and on to kcal keeps an untouched '
        'energy', (tester) async {
      final energyUnit = await pumpEditor(tester, customMeal(), kJ: true);
      expect(find.text('97.6'), findsOneWidget);

      energyUnit.updateEnergyUnit(EnergyUnit.wh);
      await tester.pumpAndSettle();
      expect(find.text('27.1'), findsOneWidget);
      expect(
        field('${l10nEn.mealEnergyLabel} (${l10nEn.whLabel})'),
        findsOneWidget,
      );
      energyUnit.updateEnergyUnit(EnergyUnit.kcal);
      await tester.pumpAndSettle();
      expect(find.text('23.3'), findsOneWidget);

      final saved = await save(tester);

      expect(saved.nutriments.energyKcal100, 7 / 30 * 100);
    });

    testWidgets(
      'switching kcal to kJ while editing keeps an untouched energy',
      (tester) async {
        final energyUnit = await pumpEditor(tester, customMeal());

        energyUnit.updateEnergyUnit(EnergyUnit.kJ);
        await tester.pumpAndSettle();
        expect(find.text('97.6'), findsOneWidget);

        final saved = await save(tester);

        expect(saved.nutriments.energyKcal100, 7 / 30 * 100);
      },
    );

    testWidgets('a meal with no micronutrients keeps them unset', (
      tester,
    ) async {
      const noMicros = MealNutrimentsEntity(
        energyKcal100: 7 / 30 * 100,
        carbohydrates100: 1 / 30 * 100,
        fat100: 0.1 / 30 * 100,
        proteins100: 0.5 / 30 * 100,
        sugars100: null,
        saturatedFat100: null,
        fiber100: null,
      );
      await pumpEditor(tester, customMeal(nutriments: noMicros));

      final saved = await save(tester);

      expect(nutrimentsOf(saved), noMicros);
    });

    testWidgets('a meal with no size keeps it unset in imperial', (
      tester,
    ) async {
      await pumpEditor(
        tester,
        customMeal(mealQuantity: null, servingQuantity: null),
        imperial: true,
      );

      final saved = await save(tester);

      expect(saved.mealQuantity, isNull);
      expect(saved.servingQuantity, isNull);
    });

    testWidgets('very small values', (tester) async {
      const tiny = MealNutrimentsEntity(
        energyKcal100: 0.004,
        carbohydrates100: null,
        fat100: null,
        proteins100: null,
        sugars100: 0.0001,
        saturatedFat100: null,
        fiber100: 1e-7,
        sodium100: 0.00042,
      );
      await pumpEditor(tester, customMeal(nutriments: tiny));
      expect(find.text('0.0'), findsOneWidget);

      final saved = await save(tester);

      expect(nutrimentsOf(saved), tiny);
    });

    testWidgets('very large values, imperial', (tester) async {
      const large = MealNutrimentsEntity(
        energyKcal100: 899.96,
        carbohydrates100: 0,
        fat100: 99.99,
        proteins100: 0,
        sugars100: null,
        saturatedFat100: 65.4321,
        fiber100: null,
        sodium100: 123456.789,
        potassium100: 98765.4321,
      );
      await pumpEditor(
        tester,
        customMeal(
          nutriments: large,
          mealQuantity: '123456.789',
          servingQuantity: 98765.4321,
        ),
        imperial: true,
      );
      expect(find.text('900.0'), findsOneWidget);

      final saved = await save(tester);

      expect(nutrimentsOf(saved), large);
      expect(saved.mealQuantity, '123456.789');
      expect(saved.servingQuantity, 98765.4321);
    });

    testWidgets('a pure fat stored a rounding error above 900 kcal', (
      tester,
    ) async {
      // 108 kcal and 12 g of fat per 12 g, as the editor stores it.
      const oil = MealNutrimentsEntity(
        energyKcal100: 108 * (100 / 12),
        carbohydrates100: 0,
        fat100: 12 * (100 / 12),
        proteins100: 0,
        sugars100: null,
        saturatedFat100: null,
        fiber100: null,
      );
      expect(oil.energyKcal100, greaterThan(900));
      await pumpEditor(tester, customMeal(nutriments: oil));

      final saved = await save(tester);

      expect(nutrimentsOf(saved), oil);
    });

    testWidgets('a pure fat stored a rounding error above 100 g', (
      tester,
    ) async {
      // 99 kcal and 11 g of fat per 11 g.
      const oil = MealNutrimentsEntity(
        energyKcal100: 99 * (100 / 11),
        carbohydrates100: 0,
        fat100: 11 * (100 / 11),
        proteins100: 0,
        sugars100: null,
        saturatedFat100: null,
        fiber100: null,
      );
      expect(oil.fat100, greaterThan(100));
      await pumpEditor(tester, customMeal(nutriments: oil));

      final saved = await save(tester);

      expect(nutrimentsOf(saved), oil);
    });

    testWidgets('an energy that shows as 900.0 but is stored above it', (
      tester,
    ) async {
      const fat = MealNutrimentsEntity(
        energyKcal100: 900.04,
        carbohydrates100: 0,
        fat100: 100,
        proteins100: 0,
        sugars100: null,
        saturatedFat100: null,
        fiber100: null,
      );
      await pumpEditor(tester, customMeal(nutriments: fat));
      expect(find.text('900.0'), findsOneWidget);

      final saved = await save(tester);

      expect(nutrimentsOf(saved), fat);
    });

    testWidgets('a size stored with a decimal comma keeps its value', (
      tester,
    ) async {
      await pumpEditor(tester, customMeal(mealQuantity: '137,5'));

      final saved = await save(tester);

      // Same number; the comma becomes a period as the form loads it.
      expect(saved.mealQuantity, '137.5');
      expect(nutrimentsOf(saved), thirds);
    });

    testWidgets('switching to Total reads the untouched values as totals', (
      tester,
    ) async {
      await pumpEditor(tester, customMeal());

      await tester.tap(find.text(l10nEn.mealNutrientsTotalLabel));
      await tester.pumpAndSettle();
      final saved = await save(tester);

      // The shown per-100 numbers now mean "for the whole 30 g", as before,
      // but from the stored value rather than the rounded text.
      expect(saved.nutriments.energyKcal100, (7 / 30 * 100) / 30 * 100);
      expect(saved.nutriments.sugars100, (5 / 30 * 100) / 30 * 100);
    });
  });

  group('editing one field changes only that field', () {
    testWidgets('energy', (tester) async {
      await pumpEditor(tester, customMeal());

      await tester.enterText(energyField(), '23.5');
      final saved = await save(tester);

      expect(nutrimentsOf(saved), thirds.replace(energyKcal100: 23.5));
      expect(saved.mealQuantity, '30');
    });

    testWidgets('a micronutrient, typed with a decimal comma', (tester) async {
      await pumpEditor(tester, customMeal());

      await tester.enterText(field(l10nEn.sugarLabel), '12,5');
      final saved = await save(tester);

      expect(nutrimentsOf(saved), thirds.replace(sugars100: 12.5));
    });

    testWidgets('energy typed with a decimal comma', (tester) async {
      await pumpEditor(tester, customMeal());

      await tester.enterText(energyField(), '23,25');
      final saved = await save(tester);

      expect(saved.nutriments.energyKcal100, 23.25);
      expect(saved.nutriments.carbohydrates100, 1 / 30 * 100);
    });

    testWidgets('the meal size in imperial', (tester) async {
      await pumpEditor(
        tester,
        customMeal(mealQuantity: '100', servingQuantity: 100),
        imperial: true,
      );

      await tester.enterText(
        field('${l10nEn.mealSizeLabel} (${l10nEn.ozUnit})'),
        '2',
      );
      final saved = await save(tester);

      expect(double.parse(saved.mealQuantity!), closeTo(56.7, 0.01));
      expect(saved.servingQuantity, 100);
      expect(nutrimentsOf(saved), thirds);
    });

    testWidgets('an energy above 9 kcal per gram is still refused', (
      tester,
    ) async {
      await pumpEditor(tester, customMeal());

      await tester.enterText(energyField(), '900.1');

      await expectRefused(
        tester,
        l10nEn.mealEnergyTooHighForBaseQuantity('100'),
      );
    });

    // The converted number equals the text the field opened with, in the
    // other unit: 23.9 kcal is 100.0 kJ, and 418.4 kJ is 100.0 kcal.
    const hundredKcal = MealNutrimentsEntity(
      energyKcal100: 100,
      carbohydrates100: null,
      fat100: null,
      proteins100: null,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
    );
    for (final mode in CustomMealFormMode.values) {
      testWidgets('energy, then switching kcal to kJ, ${mode.name}', (
        tester,
      ) async {
        final energyUnit = await pumpEditor(
          tester,
          simpleMeal(nutriments: hundredKcal),
          mode: mode,
        );

        await tester.enterText(energyField(), '23.9');
        energyUnit.updateEnergyUnit(EnergyUnit.kJ);
        await tester.pumpAndSettle();
        final energy = tester.widget<TextFormField>(energyField(kJ: true));
        expect(energy.controller!.text, '100.0');
        final saved = await save(tester);

        expect(saved.nutriments.energyKcal100, 23.9);
      });
    }

    for (final mode in CustomMealFormMode.values) {
      testWidgets('energy in Wh is stored in kcal, ${mode.name}', (
        tester,
      ) async {
        await pumpEditor(
          tester,
          simpleMeal(nutriments: hundredKcal),
          mode: mode,
          unit: EnergyUnit.wh,
        );
        expect(find.text('116.2'), findsOneWidget);

        await tester.enterText(
          field('${l10nEn.mealEnergyLabel} (${l10nEn.whLabel})'),
          '500',
        );
        final saved = await save(tester);

        // 500 Wh / 1.16222 = 430.21 kcal, kept to one decimal.
        expect(saved.nutriments.energyKcal100, closeTo(430.2, 1e-9));
      });
    }

    testWidgets('energy typed in kJ, then switching to Wh', (tester) async {
      final energyUnit = await pumpEditor(
        tester,
        customMeal(nutriments: hundredKcal),
        kJ: true,
      );

      // 836.8 kJ is 200 kcal.
      await tester.enterText(energyField(kJ: true), '836.8');
      energyUnit.updateEnergyUnit(EnergyUnit.wh);
      await tester.pumpAndSettle();
      expect(find.text('232.4'), findsOneWidget);
      final saved = await save(tester);

      expect(saved.nutriments.energyKcal100, 200);
    });

    testWidgets('energy, then switching kJ to kcal', (tester) async {
      final energyUnit = await pumpEditor(
        tester,
        customMeal(nutriments: hundredKcal),
        kJ: true,
      );
      expect(find.text('418.4'), findsOneWidget);

      await tester.enterText(energyField(kJ: true), '1750.6');
      energyUnit.updateEnergyUnit(EnergyUnit.kcal);
      await tester.pumpAndSettle();
      expect(find.text('418.4'), findsOneWidget);
      final saved = await save(tester);

      expect(saved.nutriments.energyKcal100, 418.4);
    });

    testWidgets('energy cleared, then typed after switching to kJ', (
      tester,
    ) async {
      final energyUnit = await pumpEditor(
        tester,
        customMeal(nutriments: hundredKcal),
      );

      await tester.enterText(energyField(), '');
      energyUnit.updateEnergyUnit(EnergyUnit.kJ);
      await tester.pumpAndSettle();
      await tester.enterText(energyField(kJ: true), '100.0');
      final saved = await save(tester);

      expect(saved.nutriments.energyKcal100, 23.9);
    });

    for (final (unit, label) in [
      ('g', l10nEn.ozUnit),
      ('ml', l10nEn.flOzUnit),
    ]) {
      testWidgets('both sizes cleared in imperial become unset, $unit', (
        tester,
      ) async {
        await pumpEditor(
          tester,
          customMeal(mealQuantity: '100', servingQuantity: 100, unit: unit),
          imperial: true,
        );

        await tester.enterText(field('${l10nEn.mealSizeLabel} ($label)'), '');
        await tester.enterText(
          field('${l10nEn.servingSizeLabelMetric} ($label)'),
          '',
        );
        final saved = await save(tester);

        expect(saved.mealQuantity, isNull);
        expect(saved.servingQuantity, isNull);
      });
    }

    testWidgets('an unset size stays unset after an imperial unit change', (
      tester,
    ) async {
      await pumpEditor(
        tester,
        customMeal(mealQuantity: null, servingQuantity: null),
        imperial: true,
      );
      expect(find.text('0.00'), findsNothing);

      await tester.tap(find.text(l10nEn.flOzUnit));
      await tester.pumpAndSettle();
      final saved = await save(tester);

      expect(saved.mealUnit, 'ml');
      expect(saved.mealQuantity, isNull);
      expect(saved.servingQuantity, isNull);
    });

    testWidgets('the unit in imperial reconverts the shown size', (
      tester,
    ) async {
      await pumpEditor(
        tester,
        customMeal(mealQuantity: '100', servingQuantity: 100),
        imperial: true,
      );

      // The field keeps showing 3.53, now read as fl oz.
      await tester.tap(find.text(l10nEn.flOzUnit));
      await tester.pumpAndSettle();
      final saved = await save(tester);

      expect(saved.mealUnit, 'ml');
      expect(double.parse(saved.mealQuantity!), closeTo(104.4, 0.1));
    });
  });

  group('changing only the base quantity (Case C)', () {
    testWidgets('shows that the values below are read per that amount', (
      tester,
    ) async {
      await pumpEditor(tester, customMeal());

      expect(find.text(l10nEn.baseQuantityRescaleHelper), findsOneWidget);
    });

    testWidgets('is labelled and read in metric with imperial units', (
      tester,
    ) async {
      await pumpEditor(tester, customMeal(), imperial: true);

      // The sizes are in oz; the amount the nutrition is per is not.
      expect(
        field('${l10nEn.mealSizeLabel} (${l10nEn.ozUnit})'),
        findsOneWidget,
      );
      expect(baseField(), findsOneWidget);
      expect(
        find.text(l10nEn.mealNutrientsPerQtyLabel('100', l10nEn.gramUnit)),
        findsWidgets,
      );
      expect(
        find.text(l10nEn.mealNutrientsPerQtyLabel('100', l10nEn.ozUnit)),
        findsNothing,
      );

      await tester.enterText(baseField(), '50');
      final saved = await save(tester);

      // "Per 50 g" doubles to per 100 g.
      expect(saved.nutriments.energyKcal100, (7 / 30 * 100) * 2);
    });

    testWidgets('follows the unit selector to ml with imperial units', (
      tester,
    ) async {
      await pumpEditor(tester, customMeal(unit: 'ml'), imperial: true);

      expect(
        field('${l10nEn.baseQuantityLabel} (${l10nEn.milliliterUnit})'),
        findsOneWidget,
      );
    });

    testWidgets('rescales the untouched values from their stored precision', (
      tester,
    ) async {
      await pumpEditor(tester, customMeal());

      await tester.enterText(baseField(), '50');
      final saved = await save(tester);

      final n = nutrimentsOf(saved);
      expect(n.energyKcal100, (7 / 30 * 100) * 2);
      expect(n.carbohydrates100, (1 / 30 * 100) * 2);
      expect(n.sugars100, (5 / 30 * 100) * 2);
      expect(n.fiber100, 0.2);
      expect(n.saturatedFat100, isNull);
      expect(saved.mealQuantity, '30');
    });

    testWidgets('a base quantity of 100 changes nothing', (tester) async {
      await pumpEditor(tester, customMeal());

      await tester.enterText(baseField(), '100');
      final saved = await save(tester);

      expect(nutrimentsOf(saved), thirds);
    });
  });

  group('the nutrition limits', () {
    const noFatYet = MealNutrimentsEntity(
      energyKcal100: null,
      carbohydrates100: 0,
      fat100: null,
      proteins100: 0,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
    );

    Future<void> enterFat(
      WidgetTester tester, {
      required String base,
      required String kcal,
    }) async {
      await pumpEditor(tester, customMeal(nutriments: noFatYet));
      await tester.enterText(baseField(), base);
      await tester.enterText(energyField(), kcal);
      await tester.enterText(field(l10nEn.mealFatLabel), base);
    }

    // Pure fat at exactly 9 kcal per gram, then the most the limit lets
    // through. What it accepts it must accept again when the meal, by then
    // stored per 100, is reopened.
    for (final (base, kcal) in [
      ('1', '9'),
      ('5', '45'),
      ('5.5', '49.5'),
      ('12', '108'),
      ('50', '450'),
      ('100', '900'),
      ('333', '2997'),
      ('50', '450.02'),
      ('200', '1800.1'),
    ]) {
      testWidgets('$kcal kcal per $base g saves, and saves again', (
        tester,
      ) async {
        await enterFat(tester, base: base, kcal: kcal);
        final first = await save(tester);
        dataSource.saves.clear();
        await tester.pumpWidget(const SizedBox());

        await pumpEditor(tester, MealEntity.fromMealDBO(first));
        final second = await save(tester);

        expect(nutrimentsOf(second), nutrimentsOf(first));
      });
    }

    // Each is more than 900.05 kcal per 100 g, which a reopened meal could
    // not be saved with.
    for (final (base, kcal) in [
      ('1', '9.04'),
      ('5', '45.04'),
      ('50', '450.05'),
      ('100', '900.06'),
    ]) {
      testWidgets('$kcal kcal per $base g is refused', (tester) async {
        await enterFat(tester, base: base, kcal: kcal);

        await expectRefused(
          tester,
          l10nEn.mealEnergyTooHighForBaseQuantity(base),
        );
      });
    }

    for (final label in [
      l10nEn.mealCarbsLabel,
      l10nEn.mealFatLabel,
      l10nEn.mealProteinLabel,
    ]) {
      for (final (base, amount) in [('100', '101'), ('5', '5.01')]) {
        testWidgets('$amount g of $label per $base g is refused', (
          tester,
        ) async {
          await pumpEditor(
            tester,
            customMeal(nutriments: MealNutrimentsEntity.empty()),
          );
          await tester.enterText(baseField(), base);
          await tester.enterText(field(label), amount);

          await expectRefused(
            tester,
            l10nEn.mealMacroExceedsBaseQuantity(label, base),
          );
        });
      }
    }
  });

  group('a field cleared to blank (Case D)', () {
    testWidgets('a macronutrient and a micronutrient both become unset', (
      tester,
    ) async {
      await pumpEditor(tester, customMeal());

      await tester.enterText(field(l10nEn.mealFatLabel), '');
      await tester.enterText(field(l10nEn.sugarLabel), '');
      final saved = await save(tester);

      expect(
        nutrimentsOf(saved),
        thirds.replace(fat100: null, sugars100: null),
      );
    });

    testWidgets('energy and sodium both become unset', (tester) async {
      await pumpEditor(tester, customMeal());

      await tester.enterText(energyField(), '');
      await tester.enterText(field(l10nEn.sodiumLabel), '');
      final saved = await save(tester);

      final n = nutrimentsOf(saved);
      expect(n.energyKcal100, isNull);
      expect(n.sodium100, isNull);
      expect(n.carbohydrates100, 1 / 30 * 100);
      expect(n.sugars100, 5 / 30 * 100);
    });

    testWidgets('a cleared field opens blank the next time', (tester) async {
      await pumpEditor(tester, customMeal());
      await tester.enterText(field(l10nEn.sugarLabel), '');
      final saved = await save(tester);
      await tester.pumpWidget(const SizedBox());

      await pumpEditor(tester, MealEntity.fromMealDBO(saved));

      final sugar = tester.widget<TextFormField>(field(l10nEn.sugarLabel));
      expect(sugar.controller!.text, isEmpty);
    });

    testWidgets('Simple mode keeps saving a cleared macro as 0', (
      tester,
    ) async {
      await pumpEditor(tester, simpleMeal(), mode: CustomMealFormMode.simple);
      // Only the Advanced form shows micronutrients.
      expect(field(l10nEn.sugarLabel), findsNothing);

      await tester.enterText(field(l10nEn.mealFatLabel), '');
      final saved = await save(tester);

      expect(saved.nutriments.fat100, 0);
      expect(saved.nutriments.carbohydrates100, 1 / 30 * 100);
    });
  });

  group('EditMealBloc.createNewMealEntity', () {
    late EditMealBloc bloc;
    setUp(() => bloc = getIt<EditMealBloc>());

    MealEntity build({String? sugarsText, String fatText = '1'}) =>
        bloc.createNewMealEntity(
          customMeal(),
          'Oats',
          '',
          '30',
          '30',
          '',
          'g',
          '23.3',
          '3',
          fatText,
          '1',
          sugarsText: sugarsText,
        );

    test('a blank micronutrient is unset, like a blank macronutrient', () {
      final meal = build(sugarsText: '', fatText: '');
      expect(meal.nutriments.fat100, isNull);
      expect(meal.nutriments.sugars100, isNull);
    });

    test('a micronutrient the form does not pass keeps its stored value', () {
      expect(build().nutriments.sugars100, 5 / 30 * 100);
    });
  });
}

const _keep = Object();

extension on MealNutrimentsEntity {
  /// This entity with the given fields replaced; unlike a `copyWith`, a
  /// field can be replaced with null.
  MealNutrimentsEntity replace({
    Object? energyKcal100 = _keep,
    Object? fat100 = _keep,
    Object? sugars100 = _keep,
  }) => MealNutrimentsEntity(
    energyKcal100: identical(energyKcal100, _keep)
        ? this.energyKcal100
        : energyKcal100 as double?,
    carbohydrates100: carbohydrates100,
    fat100: identical(fat100, _keep) ? this.fat100 : fat100 as double?,
    proteins100: proteins100,
    sugars100: identical(sugars100, _keep)
        ? this.sugars100
        : sugars100 as double?,
    saturatedFat100: saturatedFat100,
    fiber100: fiber100,
    sodium100: sodium100,
    calcium100: calcium100,
    iron100: iron100,
    potassium100: potassium100,
    magnesium100: magnesium100,
    vitaminD100: vitaminD100,
    vitaminB12100: vitaminB12100,
  );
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
  CustomMealFormMode mode = CustomMealFormMode.advanced;

  @override
  Future<String?> getCustomMealFormMode() async => mode.name;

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
