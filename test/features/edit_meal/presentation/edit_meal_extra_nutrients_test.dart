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
import 'package:opennutritracker/features/edit_meal/util/extra_nutrient.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../helpers/test_l10n.dart';

/// The food form draws its extra nutrients from the list it shares with
/// Quick Add (#818). Each label must still sit on its own value, and a Quick
/// Add entry opened here must keep its nutrients in both views.
void main() {
  final getIt = GetIt.instance;
  late _RecordingCustomMealDataSource dataSource;

  setUp(() => dataSource = _RecordingCustomMealDataSource());
  tearDown(getIt.reset);

  // As Quick Add stores it: totals per 100 g/ml.
  final quickAdd = MealEntity(
    code: 'uuid-canteen',
    name: 'Canteen lunch',
    url: null,
    mealQuantity: '100',
    mealUnit: 'gml',
    servingQuantity: null,
    servingUnit: 'gml',
    servingSize: '',
    nutriments: const MealNutrimentsEntity(
      energyKcal100: 640,
      carbohydrates100: 40,
      fat100: 22,
      proteins100: 31,
      fiber100: 1.5,
      saturatedFat100: 2.5,
      sugars100: 0,
      sodium100: 4.5,
      calcium100: 5.5,
      iron100: 6.5,
      potassium100: 7.5,
      magnesium100: 8.5,
      vitaminD100: 9.5,
      vitaminB12100: null,
    ),
    source: MealSourceEntity.custom,
  );

  Future<void> pumpEditor(WidgetTester tester, CustomMealFormMode mode) async {
    getIt.registerFactory<EditMealBloc>(
      () => EditMealBloc(
        _FakeGetConfigUsecase(),
        dataSource,
        _FakeConfigRepository(mode),
        _FakeFavouriteMealRepository(),
        _FakeIntakeRepository(),
      ),
    );
    // Tall enough for the whole Advanced form.
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(),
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
                  DateTime(2026, 12, 24),
                  quickAdd,
                  IntakeTypeEntity.lunch,
                  false,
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

  testWidgets('the Advanced fields keep their order, units and values', (
    tester,
  ) async {
    await pumpEditor(tester, CustomMealFormMode.advanced);

    final labels = {
      for (final nutrient in ExtraNutrient.values) nutrient.label(l10nEn),
    };
    final shown = [
      for (final field in tester.widgetList<TextField>(find.byType(TextField)))
        if (labels.contains(field.decoration!.labelText))
          (
            field.decoration!.labelText,
            field.decoration!.suffixText,
            field.controller!.text,
          ),
    ];
    expect(shown, [
      ('fiber', 'g', '1.5'),
      ('saturated fat', 'g', '2.5'),
      ('sugar', 'g', '0.0'),
      ('sodium', 'mg', '4.5'),
      ('calcium', 'mg', '5.5'),
      ('iron', 'mg', '6.5'),
      ('potassium', 'mg', '7.5'),
      ('magnesium', 'mg', '8.5'),
      ('vitamin D', 'µg', '9.5'),
      ('vitamin B12', 'µg', ''),
    ]);
    for (final nutrient in ExtraNutrient.values) {
      expect(
        find.descendant(
          of: find.bySemanticsIdentifier('edit-meal-${nutrient.identifier}'),
          matching: find.widgetWithText(TextField, nutrient.label(l10nEn)),
        ),
        findsOneWidget,
        reason: nutrient.name,
      );
    }
  });

  for (final mode in CustomMealFormMode.values) {
    testWidgets('a Quick Add saved from the ${mode.name} view keeps them', (
      tester,
    ) async {
      await pumpEditor(tester, mode);
      await tester.tap(
        find.widgetWithText(FilledButton, l10nEn.buttonSaveLabel),
      );
      await tester.pumpAndSettle();
      if (find.byType(AlertDialog).evaluate().isNotEmpty) {
        await tester.tap(
          find.text(l10nEn.inconsistentNutritionWarningSaveAnyway),
        );
        await tester.pumpAndSettle();
      }

      final n = dataSource.saves.single.nutriments;
      expect(
        [
          n.fiber100,
          n.saturatedFat100,
          n.sugars100,
          n.sodium100,
          n.calcium100,
          n.iron100,
          n.potassium100,
          n.magnesium100,
          n.vitaminD100,
          n.vitaminB12100,
        ],
        [1.5, 2.5, 0, 4.5, 5.5, 6.5, 7.5, 8.5, 9.5, null],
      );
    });
  }
}

class _RecordingCustomMealDataSource extends Fake
    implements CustomMealDataSource {
  final saves = <MealDBO>[];

  @override
  List<MealDBO> getAllCustomMeals() => [];

  @override
  Future<void> saveCustomMeal(MealDBO mealDBO, {MealDBO? previous}) async =>
      saves.add(mealDBO);
}

class _FakeGetConfigUsecase extends Fake implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);
}

class _FakeConfigRepository extends Fake implements ConfigRepository {
  final CustomMealFormMode mode;

  _FakeConfigRepository(this.mode);

  @override
  Future<String?> getCustomMealFormMode() async => mode.name;
}

class _FakeFavouriteMealRepository extends Fake
    implements FavouriteMealRepository {
  @override
  Future<void> moveFavourite(MealEntity previous, MealEntity updated) async {}
}

class _FakeIntakeRepository extends Fake implements IntakeRepository {}
