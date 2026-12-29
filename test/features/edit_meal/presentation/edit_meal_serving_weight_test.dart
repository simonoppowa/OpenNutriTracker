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
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/edit_meal/presentation/bloc/edit_meal_bloc.dart';
import 'package:opennutritracker/features/edit_meal/presentation/edit_meal_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../helpers/test_l10n.dart';

/// The optional "Weight of one serving" of the Simple form (#1751): what a
/// food is stored as with and without it, what an unusable weight does, and
/// that neither reopening nor switching the view changes a food by itself.
void main() {
  final getIt = GetIt.instance;
  late List<MealDBO> saves;
  late CustomMealFormMode mode;
  late bool imperial;

  setUp(() {
    saves = [];
    mode = CustomMealFormMode.simple;
    imperial = false;
    getIt.registerFactory<EditMealBloc>(
      () => EditMealBloc(
        _FakeGetConfigUsecase(() => imperial),
        _RecordingCustomMealDataSource(saves),
        _FakeConfigRepository(() => mode),
        _FakeFavouriteMealRepository(),
        _FakeIntakeRepository(),
      ),
    );
  });

  tearDown(() async {
    await getIt.reset();
  });

  MealEntity food({
    String? mealQuantity = '100',
    double? servingQuantity = 100,
    String mealUnit = 'g/ml',
    String servingUnit = 'g/ml',
    double kcal = 370,
    double carbs = 60,
    double fat = 7,
    double protein = 13,
    double? sodium,
    double? vitaminB12,
    String? servingSize,
  }) => MealEntity(
    code: 'uuid-food',
    name: 'Oat bake',
    url: null,
    mealQuantity: mealQuantity,
    mealUnit: mealUnit,
    servingQuantity: servingQuantity,
    servingUnit: servingUnit,
    servingSize: servingSize,
    nutriments: MealNutrimentsEntity(
      energyKcal100: kcal,
      carbohydrates100: carbs,
      fat100: fat,
      proteins100: protein,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
      sodium100: sodium,
      vitaminB12100: vitaminB12,
    ),
    source: MealSourceEntity.custom,
  );

  MealEntity countedFood() => food(
    mealQuantity: null,
    servingUnit: MealEntity.countedServingUnit,
    kcal: 420,
    carbs: 50,
    fat: 12,
    protein: 25,
    sodium: 300,
  );

  Future<void> pumpEditor(
    WidgetTester tester,
    MealEntity meal, {
    double width = 1080,
    double textScale = 1,
    bool kilojoules = false,
  }) async {
    tester.view.physicalSize = Size(width, 3600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearAllTestValues);

    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(usesKilojoules: kilojoules),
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
                  DateTime(2026, 10, 18),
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
  }

  Finder weightField() => find.descendant(
    of: find.byWidgetPredicate(
      (w) =>
          w is Semantics &&
          w.properties.identifier == 'edit-meal-serving-weight',
    ),
    matching: find.byType(TextFormField),
  );

  Finder field(String label) =>
      find.ancestor(of: find.text(label), matching: find.byType(TextFormField));

  String textIn(WidgetTester tester, Finder finder) =>
      tester.widget<TextFormField>(finder).controller!.text;

  final energy = '${l10nEn.mealEnergyLabel} (${l10nEn.kcalLabel})';
  final invalid = l10nEn.customMealServingWeightInvalid;

  Future<void> enterTotals(WidgetTester tester) async {
    await tester.enterText(field(l10nEn.mealNameLabel), 'Oat bake');
    await tester.enterText(field(energy), '420');
    await tester.enterText(field(l10nEn.mealCarbsLabel), '50');
    await tester.enterText(field(l10nEn.mealFatLabel), '12');
    await tester.enterText(field(l10nEn.mealProteinLabel), '25');
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(FilledButton, l10nEn.buttonSaveLabel));
    await tester.pumpAndSettle();
  }

  Future<void> switchTo(WidgetTester tester, String view) async {
    await tester.tap(find.text(view));
    await tester.pumpAndSettle();
  }

  void expectNutrients(
    MealDBO meal, {
    required double kcal,
    required double carbs,
    required double fat,
    required double protein,
  }) {
    expect(meal.nutriments.energyKcal100, closeTo(kcal, 1e-6));
    expect(meal.nutriments.carbohydrates100, closeTo(carbs, 1e-6));
    expect(meal.nutriments.fat100, closeTo(fat, 1e-6));
    expect(meal.nutriments.proteins100, closeTo(protein, 1e-6));
  }

  void expectCounted(MealDBO meal) {
    expect(MealEntity.fromMealDBO(meal).isCountedInServings, isTrue);
    expect(meal.mealQuantity, isNull);
    expect(meal.servingSize, isNull);
    expectNutrients(meal, kcal: 420, carbs: 50, fat: 12, protein: 25);
  }

  group('a new food', () {
    testWidgets('without a weight is counted in servings only', (tester) async {
      await pumpEditor(tester, MealEntity.empty());
      expect(textIn(tester, weightField()), isEmpty);

      await enterTotals(tester);
      await save(tester);

      expectCounted(saves.single);
    });

    testWidgets('with a weight is stored per 100 g with that serving', (
      tester,
    ) async {
      await pumpEditor(tester, MealEntity.empty());
      await enterTotals(tester);
      await tester.enterText(weightField(), '250');
      await save(tester);

      final saved = saves.single;
      expectNutrients(saved, kcal: 168, carbs: 20, fat: 4.8, protein: 10);
      expect(saved.servingQuantity, 250);
      expect(saved.servingUnit, 'g');
      expect(saved.mealUnit, 'g');
      expect(saved.mealQuantity, '250');
      expect(MealEntity.fromMealDBO(saved).isCountedInServings, isFalse);
    });

    testWidgets('takes a comma and ounces', (tester) async {
      imperial = true;
      await pumpEditor(tester, MealEntity.empty());
      expect(
        find.text(l10nEn.customMealServingWeightLabel(l10nEn.ozUnit)),
        findsOneWidget,
      );
      await enterTotals(tester);
      await tester.enterText(weightField(), '3,5');
      await save(tester);

      expect(saves.single.servingQuantity, closeTo(99.22, 0.01));
      expect(saves.single.servingUnit, 'g');
    });

    for (final weight in ['0', '0.00', '.']) {
      testWidgets('is not saved with the weight "$weight"', (tester) async {
        await pumpEditor(tester, MealEntity.empty());
        await enterTotals(tester);
        await tester.enterText(weightField(), weight);
        await tester.pump();
        expect(find.text(invalid), findsOneWidget);

        await save(tester);
        expect(saves, isEmpty);
        // The field and the message at the bottom.
        expect(find.text(invalid), findsNWidgets(2));

        await tester.enterText(weightField(), '');
        await save(tester);
        expectCounted(saves.single);
      });
    }

    for (final weight in ['-50', 'abc', 'NaN', 'Infinity']) {
      testWidgets('takes no "$weight" as a weight', (tester) async {
        await pumpEditor(tester, MealEntity.empty());
        await enterTotals(tester);
        await tester.enterText(weightField(), '250');
        await tester.enterText(weightField(), weight);
        await tester.pump();
        expect(textIn(tester, weightField()), '250');
        expect(find.text(invalid), findsNothing);
      });
    }
  });

  group('reopening and saving unchanged', () {
    testWidgets('keeps a food counted in servings', (tester) async {
      await pumpEditor(tester, countedFood());
      expect(textIn(tester, weightField()), isEmpty);
      expect(textIn(tester, field(energy)), '420.0');

      await save(tester);
      expectCounted(saves.single);
      expect(saves.single.nutriments.sodium100, 300);
    });

    testWidgets('keeps it in Advanced too, without a made-up size', (
      tester,
    ) async {
      mode = CustomMealFormMode.advanced;
      await pumpEditor(tester, countedFood());
      expect(find.textContaining('Per 100'), findsNothing);
      expect(
        textIn(
          tester,
          field(
            '${l10nEn.servingSizeLabelMetric} (${l10nEn.gramMilliliterUnit})',
          ),
        ),
        isEmpty,
      );
      expect(find.text(l10nEn.perServingLabel), findsWidgets);

      await save(tester);
      expectCounted(saves.single);
    });

    testWidgets('keeps an old food stored as 100 g, which may be real', (
      tester,
    ) async {
      await pumpEditor(tester, food());
      expect(textIn(tester, weightField()), '100');

      await save(tester);
      final saved = saves.single;
      expectNutrients(saved, kcal: 370, carbs: 60, fat: 7, protein: 13);
      expect(saved.servingQuantity, 100);
      expect(saved.servingUnit, 'g/ml');
      expect(saved.mealUnit, 'g/ml');
    });

    for (final view in CustomMealFormMode.values) {
      for (final useImperial in [false, true]) {
        testWidgets('a serving of 0 is a blank field, and none is saved '
            '(${view.name}, imperial: $useImperial)', (tester) async {
          mode = view;
          imperial = useImperial;
          await pumpEditor(
            tester,
            food(
              mealUnit: 'g',
              servingUnit: 'g',
              servingQuantity: 0,
              servingSize: '0 g',
            ),
          );
          if (view == CustomMealFormMode.advanced) {
            final serving = find.byWidgetPredicate(
              (w) =>
                  w is TextField &&
                  (w.decoration?.labelText ?? '').startsWith(
                    l10nEn.servingSizeLabelMetric,
                  ),
            );
            expect(tester.widget<TextField>(serving).controller!.text, isEmpty);
            await tester.enterText(serving, '0');
          }

          await save(tester);
          final saved = MealEntity.fromMealDBO(saves.single);
          expect(saved.hasServingValues, isFalse);
          expect(saved.isCountedInServings, isFalse);
          expectNutrients(
            saves.single,
            kcal: 370,
            carbs: 60,
            fat: 7,
            protein: 13,
          );
        });
      }
    }

    for (final useImperial in [false, true]) {
      testWidgets('keeps the serving, package and unit of a food '
          '(imperial: $useImperial)', (tester) async {
        imperial = useImperial;
        await pumpEditor(
          tester,
          food(
            mealQuantity: '330',
            servingQuantity: 30,
            mealUnit: 'ml',
            servingUnit: 'ml',
            sodium: 1.234,
            vitaminB12: 0.004,
          ),
        );
        // One serving of it: 30 % of the values per 100.
        expect(textIn(tester, field(energy)), '111.0');
        expect(textIn(tester, field(l10nEn.mealFatLabel)), '2.1');

        await save(tester);
        final saved = saves.single;
        expectNutrients(saved, kcal: 370, carbs: 60, fat: 7, protein: 13);
        expect(saved.nutriments.sodium100, closeTo(1.234, 1e-9));
        expect(saved.nutriments.vitaminB12100, closeTo(0.004, 1e-9));
        expect(saved.servingQuantity, 30);
        expect(saved.mealQuantity, '330');
        expect(saved.mealUnit, 'ml');
        expect(saved.servingUnit, 'ml');
      });
    }

    for (final kilojoules in [false, true]) {
      testWidgets('shows and keeps the calories typed for an odd weight '
          '(kJ: $kilojoules)', (tester) async {
        // 650 kcal for a serving of 350 g.
        const kcal = 185.714285714;
        await pumpEditor(
          tester,
          food(
            mealQuantity: '350',
            servingQuantity: 350,
            mealUnit: 'g',
            servingUnit: 'g',
            kcal: kcal,
          ),
          kilojoules: kilojoules,
        );
        expect(
          textIn(
            tester,
            kilojoules
                ? field('${l10nEn.mealEnergyLabel} (${l10nEn.kjLabel})')
                : field(energy),
          ),
          kilojoules ? '2719.6' : '650.0',
        );

        await save(tester);
        expect(saves.single.nutriments.energyKcal100, closeTo(kcal, 1e-6));
      });
    }

    testWidgets('reads the weight in a serving size that is only text', (
      tester,
    ) async {
      final slice = food(
        mealQuantity: '500',
        servingQuantity: null,
        mealUnit: 'g',
        servingSize: '1 slice (30 g)',
      );
      await pumpEditor(tester, slice);
      expect(textIn(tester, weightField()), '30');
      expect(textIn(tester, field(energy)), '111.0');

      await save(tester);
      final saved = saves.single;
      expectNutrients(saved, kcal: 370, carbs: 60, fat: 7, protein: 13);
      expect(saved.servingSize, '1 slice (30 g)');
      expect(saved.servingQuantity, isNull);
      expect(saved.mealQuantity, '500');
    });

    testWidgets('does not give a food without a serving size one', (
      tester,
    ) async {
      await pumpEditor(
        tester,
        food(mealQuantity: '500', servingQuantity: null, mealUnit: 'g'),
      );
      // What the values are for.
      expect(textIn(tester, weightField()), '100');

      await save(tester);
      expect(saves.single.servingQuantity, isNull);
      expect(saves.single.mealQuantity, '500');
      expect(saves.single.mealUnit, 'g');
      expectNutrients(saves.single, kcal: 370, carbs: 60, fat: 7, protein: 13);
    });
  });

  group('changing the weight', () {
    testWidgets('of a food counted in servings makes it a weighed one', (
      tester,
    ) async {
      await pumpEditor(tester, countedFood());
      await tester.enterText(weightField(), '200');
      await save(tester);

      final saved = saves.single;
      expectNutrients(saved, kcal: 210, carbs: 25, fat: 6, protein: 12.5);
      // Not shown in Simple, but part of the same serving.
      expect(saved.nutriments.sodium100, closeTo(150, 1e-9));
      expect(saved.servingQuantity, 200);
      expect(saved.servingUnit, 'g');
    });

    testWidgets('keeps the totals of the serving, and a package size', (
      tester,
    ) async {
      await pumpEditor(
        tester,
        food(
          mealQuantity: '330',
          servingQuantity: 50,
          mealUnit: 'g',
          servingUnit: 'g',
        ),
      );
      await tester.enterText(weightField(), '100');
      await save(tester);

      expectNutrients(
        saves.single,
        kcal: 185,
        carbs: 30,
        fat: 3.5,
        protein: 6.5,
      );
      expect(saves.single.servingQuantity, 100);
      expect(saves.single.mealQuantity, '330');
    });

    testWidgets('to nothing makes an old food counted in servings', (
      tester,
    ) async {
      await pumpEditor(tester, food());
      await tester.enterText(weightField(), '');
      await save(tester);

      final saved = saves.single;
      expect(MealEntity.fromMealDBO(saved).isCountedInServings, isTrue);
      expect(saved.mealQuantity, isNull);
      expectNutrients(saved, kcal: 370, carbs: 60, fat: 7, protein: 13);
    });
  });

  group('switching the view', () {
    testWidgets('and back changes nothing', (tester) async {
      await pumpEditor(
        tester,
        food(
          mealQuantity: '330',
          servingQuantity: 30,
          mealUnit: 'g',
          servingUnit: 'g',
          fat: 23.33,
        ),
      );
      for (var i = 0; i < 3; i++) {
        await switchTo(tester, l10nEn.customMealFormAdvanced);
        expect(textIn(tester, field(energy)), '370.0');
        await switchTo(tester, l10nEn.customMealFormSimple);
        expect(textIn(tester, field(energy)), '111.0');
      }
      await save(tester);
      expectNutrients(
        saves.single,
        kcal: 370,
        carbs: 60,
        fat: 23.33,
        protein: 13,
      );
      expect(saves.single.servingQuantity, 30);
      expect(saves.single.mealQuantity, '330');
    });

    testWidgets('and saving in Advanced keeps the stored values exactly', (
      tester,
    ) async {
      // Shown to two decimals at most (#1466).
      const kcal = 185.714285714;
      await pumpEditor(
        tester,
        food(
          mealQuantity: '350',
          servingQuantity: 350,
          mealUnit: 'g',
          servingUnit: 'g',
          kcal: kcal,
          carbs: 20.123,
          protein: 10.68,
        ),
      );
      await switchTo(tester, l10nEn.customMealFormAdvanced);
      expect(textIn(tester, field(energy)), '185.71');

      await save(tester);
      final saved = saves.single;
      expect(saved.nutriments.energyKcal100, closeTo(kcal, 1e-9));
      expect(saved.nutriments.carbohydrates100, closeTo(20.123, 1e-9));
      expect(saved.servingQuantity, 350);
      expect(saved.mealUnit, 'g');
    });

    testWidgets('carries a typed weight over as the serving size', (
      tester,
    ) async {
      await pumpEditor(tester, MealEntity.empty());
      await enterTotals(tester);
      await tester.enterText(weightField(), '250');
      await switchTo(tester, l10nEn.customMealFormAdvanced);

      expect(textIn(tester, field(energy)), '168.0');
      expect(
        textIn(
          tester,
          field('${l10nEn.servingSizeLabelMetric} (${l10nEn.gramUnit})'),
        ),
        '250',
      );
      await save(tester);
      expectNutrients(
        saves.single,
        kcal: 168,
        carbs: 20,
        fat: 4.8,
        protein: 10,
      );
      expect(saves.single.servingQuantity, 250);
      expect(saves.single.servingUnit, 'g');
    });

    testWidgets('without a weight keeps the totals for one serving', (
      tester,
    ) async {
      await pumpEditor(tester, MealEntity.empty());
      await enterTotals(tester);
      await switchTo(tester, l10nEn.customMealFormAdvanced);
      expect(textIn(tester, field(energy)), '420');
      expect(find.text(l10nEn.perServingLabel), findsWidgets);

      await save(tester);
      expectCounted(saves.single);
    });

    testWidgets('and giving the serving a size there keeps its totals', (
      tester,
    ) async {
      await pumpEditor(tester, countedFood());
      await switchTo(tester, l10nEn.customMealFormAdvanced);
      await tester.enterText(
        field(
          '${l10nEn.servingSizeLabelMetric} (${l10nEn.gramMilliliterUnit})',
        ),
        '200',
      );
      await tester.pumpAndSettle();
      expect(
        find.text(
          l10nEn.mealNutrientsPerQtyLabel('200', l10nEn.gramMilliliterUnit),
        ),
        findsWidgets,
      );

      await save(tester);
      expectNutrients(
        saves.single,
        kcal: 210,
        carbs: 25,
        fat: 6,
        protein: 12.5,
      );
      expect(saves.single.servingQuantity, 200);
      expect(MealEntity.fromMealDBO(saves.single).isCountedInServings, isFalse);
    });

    testWidgets('waits for a weight it can convert with', (tester) async {
      await pumpEditor(tester, food());
      await tester.enterText(weightField(), '0');
      await switchTo(tester, l10nEn.customMealFormAdvanced);

      expect(weightField(), findsOneWidget);
      expect(find.text(invalid), findsNWidgets(2));
      expect(textIn(tester, field(energy)), '370.0');
    });

    testWidgets('before anything is typed leaves Advanced as it was', (
      tester,
    ) async {
      await pumpEditor(tester, MealEntity.empty());
      await switchTo(tester, l10nEn.customMealFormAdvanced);
      expect(
        find.text(
          l10nEn.mealNutrientsPerQtyLabel('100', l10nEn.gramMilliliterUnit),
        ),
        findsWidgets,
      );
      await enterTotals(tester);
      await save(tester);

      expect(MealEntity.fromMealDBO(saves.single).isCountedInServings, isFalse);
      expect(saves.single.servingQuantity, isNull);
      expectNutrients(saves.single, kcal: 420, carbs: 50, fat: 12, protein: 25);
    });
  });

  testWidgets('the field fits a narrow screen with large text', (tester) async {
    await pumpEditor(tester, MealEntity.empty(), width: 320, textScale: 2);
    await tester.enterText(weightField(), '0');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

class _RecordingCustomMealDataSource implements CustomMealDataSource {
  final List<MealDBO> saves;

  _RecordingCustomMealDataSource(this.saves);

  @override
  List<MealDBO> getAllCustomMeals() => const [];

  @override
  Future<void> saveCustomMeal(MealDBO mealDBO, {MealDBO? previous}) async =>
      saves.add(mealDBO);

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
  final bool Function() imperial;

  _FakeGetConfigUsecase(this.imperial);

  @override
  Future<ConfigEntity> getConfig() async => ConfigEntity(
    true,
    true,
    false,
    AppThemeEntity.system,
    usesImperialFoodUnits: imperial(),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeConfigRepository implements ConfigRepository {
  final CustomMealFormMode Function() mode;

  _FakeConfigRepository(this.mode);

  @override
  Future<String?> getCustomMealFormMode() async => mode().name;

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
