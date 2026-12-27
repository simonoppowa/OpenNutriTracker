import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_estimate.dart';
import 'package:opennutritracker/features/add_meal/util/estimated_meal.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';
import 'package:opennutritracker/features/edit_meal/presentation/bloc/edit_meal_bloc.dart';
import 'package:opennutritracker/features/edit_meal/presentation/edit_meal_screen.dart';
import 'package:opennutritracker/features/meal_detail/meal_detail_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../helpers/test_l10n.dart';

/// The food editor on an AI estimate (#1640).
void main() {
  // More than 100 g of carbs and 900 kcal in one serving.
  final counted = estimatedMeal(
    const ParsedMealItem(query: 'kottu roti', quantity: 1, unit: null),
    const MealEstimate(kcal: 1100, carbs: 120, fat: 45, protein: 55),
  );
  final weighed = estimatedMeal(
    const ParsedMealItem(query: 'stew', quantity: 300, unit: 'g'),
    const MealEstimate(kcal: 360, carbs: 30, fat: 15, protein: 26),
  );

  /// Opens the editor on [meal]. The returned list gets the food it saves.
  Future<List<MealEntity>> open(
    WidgetTester tester,
    MealEntity meal,
    CustomMealFormMode mode,
  ) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final getIt = GetIt.instance;
    addTearDown(getIt.reset);
    getIt
      ..registerSingleton<CacheManager>(_FakeCacheManager())
      ..registerFactory<EditMealBloc>(
        () => EditMealBloc(
          _FakeGetConfigUsecase(),
          _FakeCustomMealDataSource(),
          _FakeConfigRepository(mode),
          _FakeFavouriteMealRepository(),
          _FakeIntakeRepository(),
        ),
      );
    final saved = <MealEntity>[];
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          localizationsDelegates: const [S.delegate],
          supportedLocales: S.supportedLocales,
          onGenerateInitialRoutes: (_) => [
            MaterialPageRoute<void>(
              settings: RouteSettings(
                arguments: EditMealScreenArguments(
                  DateTime(2026, 8, 10),
                  meal,
                  IntakeTypeEntity.dinner,
                  false,
                ),
              ),
              builder: (_) => const EditMealScreen(),
            ),
          ],
          onGenerateRoute: (settings) {
            if (settings.name == NavigationOptions.mealDetailRoute) {
              final arguments =
                  settings.arguments! as MealDetailScreenArguments;
              saved.add(arguments.mealEntity);
            }
            return MaterialPageRoute<void>(builder: (_) => const Scaffold());
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    return saved;
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(FilledButton, l10nEn.buttonSaveLabel));
    await tester.pumpAndSettle();
  }

  for (final mode in CustomMealFormMode.values) {
    testWidgets('says it is an AI estimate, in the ${mode.name} form', (
      tester,
    ) async {
      for (final meal in [counted, weighed]) {
        await open(tester, meal, mode);
        expect(find.text(l10nEn.aiEstimateLabel), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        await GetIt.instance.reset();
      }
    });

    testWidgets('a counted one is saved per serving, in the ${mode.name} '
        'form', (tester) async {
      final saved = await open(tester, counted, mode);
      // Nothing shows the 100 underneath as a weight.
      expect(find.textContaining('g/ml'), findsNothing);
      expect(find.text('100'), findsNothing);

      await save(tester);
      final meal = saved.single;
      expect(meal.isCountedEstimate, isTrue);
      expect(meal.mealQuantity, isNull);
      expect(meal.nutriments.energyKcal100, closeTo(1100, 1e-6));
      expect(meal.nutriments.carbohydrates100, closeTo(120, 1e-6));
      expect(meal.nutriments.sugars100, isNull);
      expect(meal.nutriments.sodium100, isNull);
    });
  }

  testWidgets('a number changed there is kept, and an emptied one is unknown', (
    tester,
  ) async {
    final saved = await open(tester, counted, CustomMealFormMode.simple);
    Finder field(String label) => find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText == label,
    );
    await tester.enterText(field(l10nEn.mealCarbsLabel), '130');
    await tester.enterText(field(l10nEn.mealFatLabel), '');
    await save(tester);
    expect(saved.single.nutriments.carbohydrates100, 130);
    expect(saved.single.nutriments.fat100, isNull);
    expect(saved.single.source, MealSourceEntity.aiEstimate);
  });

  testWidgets('a weight typed for a counted one makes it a weighed estimate', (
    tester,
  ) async {
    final saved = await open(tester, counted, CustomMealFormMode.simple);
    await tester.enterText(
      find.widgetWithText(
        TextFormField,
        l10nEn.customMealServingWeightLabel(l10nEn.gramUnit),
      ),
      '100',
    );
    await save(tester);
    final meal = saved.single;
    expect(meal.isAiEstimate, isTrue);
    expect(meal.isCountedInServings, isFalse);
    expect((meal.servingQuantity, meal.servingUnit), (100, 'g'));
    expect(meal.nutriments.energyKcal100, closeTo(1100, 1e-6));
  });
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

class _FakeCustomMealDataSource extends Fake implements CustomMealDataSource {}

class _FakeFavouriteMealRepository extends Fake
    implements FavouriteMealRepository {}

class _FakeIntakeRepository extends Fake implements IntakeRepository {}

class _FakeCacheManager extends Fake implements CacheManager {}
