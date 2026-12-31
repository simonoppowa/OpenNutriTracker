import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_all_recipes_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/merge_custom_meals_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/other_profile_diaries_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/edit_meal/presentation/bloc/edit_meal_bloc.dart';
import 'package:opennutritracker/features/edit_meal/presentation/edit_meal_screen.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/prepared_food_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipes_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipes_page.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/custom_meals_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';
import '../../../../helpers/fake_prepared_food_bloc.dart';

import '../../../../helpers/test_l10n.dart';

/// Recipes > + > New custom meal opens the form in the user's food units, and
/// what is typed there is stored in g or ml whichever units those are.
void main() {
  late _Fakes fakes;

  setUp(() {
    fakes = _Fakes();
    locator
      ..registerSingleton<GetConfigUsecase>(fakes)
      ..registerLazySingleton(() => RecipesBloc(fakes))
      ..registerSingleton<PreparedFoodBloc>(FakePreparedFoodBloc())
      ..registerLazySingleton(
        () => CustomMealsBloc(fakes, fakes, fakes, fakes, fakes, fakes, fakes),
      )
      ..registerFactory(() => EditMealBloc(fakes, fakes, fakes, fakes, fakes));
  });

  tearDown(() => locator.reset());

  /// Opens the page afresh, as after leaving it to change the setting.
  Future<void> openPage(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 5000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        key: UniqueKey(),
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: const RecipesPage(),
          routes: {
            NavigationOptions.editMealRoute: (_) => const EditMealScreen(),
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openNewCustomMeal(WidgetTester tester) async {
    await openPage(tester);
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nEn.newCustomMealLabel));
    await tester.pumpAndSettle();
  }

  Future<void> openSavedMeal(WidgetTester tester) async {
    await openPage(tester);
    await tester.tap(find.text(l10nEn.settingsCustomMealsLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oat bake'));
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);
  Finder weight(String unit) =>
      field(l10nEn.customMealServingWeightLabel(unit));
  Finder packSize(String unit) => field('${l10nEn.mealSizeLabel} ($unit)');
  Finder serving(String unit) =>
      field('${l10nEn.servingSizeLabelMetric} ($unit)');

  String textIn(WidgetTester tester, Finder finder) =>
      tester.widget<TextFormField>(finder).controller!.text;

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(FilledButton, l10nEn.buttonSaveLabel));
    await tester.pumpAndSettle();
  }

  for (final (imperial, unit, typed, grams, metricText) in [
    (false, 'g', '250', 250.0, '250'),
    (true, 'oz', '8', 226.8, '226.8'),
  ]) {
    group('imperial: $imperial', () {
      setUp(() => fakes.imperial = imperial);

      testWidgets('a weight in Simple is typed in $unit and stored in g', (
        tester,
      ) async {
        await openNewCustomMeal(tester);
        await tester.enterText(field(l10nEn.mealNameLabel), 'Oat bake');
        await tester.enterText(weight(unit), typed);
        await save(tester);

        final saved = fakes.library.single;
        expect(saved.servingQuantity, closeTo(grams, 0.01));
        expect(double.parse(saved.mealQuantity!), closeTo(grams, 0.01));
        expect(saved.servingUnit, 'g');

        // Reopened from the list, first in these units, then in metric.
        await openSavedMeal(tester);
        expect(double.parse(textIn(tester, weight(unit))), double.parse(typed));
        fakes.imperial = false;
        await openSavedMeal(tester);
        expect(textIn(tester, weight('g')), metricText);
      });

      testWidgets('the sizes in Advanced are stored in g', (tester) async {
        fakes.mode = CustomMealFormMode.advanced;
        await openNewCustomMeal(tester);
        await tester.enterText(field(l10nEn.mealNameLabel), 'Oat bake');
        await tester.tap(
          find.descendant(
            of: find.bySemanticsIdentifier('edit-meal-unit-selector'),
            matching: find.text(unit),
          ),
        );
        await tester.pumpAndSettle();
        await tester.enterText(packSize(unit), typed);
        await tester.enterText(serving(unit), typed);
        await save(tester);

        final saved = fakes.library.single;
        expect(saved.mealUnit, 'g');
        expect(saved.servingQuantity, closeTo(grams, 0.01));
        expect(double.parse(saved.mealQuantity!), closeTo(grams, 0.01));
      });

      // g/ml is not converted, so the field must not ask for ounces.
      testWidgets('the sizes in Advanced are in g/ml until a unit is chosen', (
        tester,
      ) async {
        fakes.mode = CustomMealFormMode.advanced;
        await openNewCustomMeal(tester);
        await tester.enterText(field(l10nEn.mealNameLabel), 'Oat bake');
        await tester.enterText(packSize(l10nEn.gramMilliliterUnit), '100');
        await tester.enterText(serving(l10nEn.gramMilliliterUnit), '100');
        await save(tester);

        final saved = fakes.library.single;
        expect(saved.mealUnit, 'g/ml');
        expect(saved.mealQuantity, '100');
        expect(saved.servingQuantity, 100);
      });
    });
  }

  testWidgets('a setting that changes under the open form leaves its unit and '
      'what is stored alone', (tester) async {
    fakes.imperial = true;
    await openNewCustomMeal(tester);
    fakes.imperial = false;
    await tester.enterText(field(l10nEn.mealNameLabel), 'Oat bake');
    await tester.enterText(weight('oz'), '8');
    await save(tester);

    expect(fakes.library.single.servingQuantity, closeTo(226.8, 0.01));
  });

  testWidgets('a failed save keeps the ounces, and a second one stores them '
      'once', (tester) async {
    fakes
      ..imperial = true
      ..failNextSave = true;
    await openNewCustomMeal(tester);
    await tester.enterText(field(l10nEn.mealNameLabel), 'Oat bake');
    await tester.enterText(weight('oz'), '8');
    await save(tester);
    expect(find.text(l10nEn.errorMealSave), findsOneWidget);
    expect(fakes.library, isEmpty);
    expect(textIn(tester, weight('oz')), '8');

    await save(tester);
    expect(fakes.library.single.servingQuantity, closeTo(226.8, 0.01));
  });
}

class _Fakes
    implements
        GetConfigUsecase,
        ConfigRepository,
        GetAllRecipesUseCase,
        CustomMealDataSource,
        GetIntakeUsecase,
        IntakeRepository,
        DeleteIntakeUsecase,
        AddTrackedDayUsecase,
        MergeCustomMealsUseCase,
        FavouriteMealRepository,
        OtherProfileDiariesUsecase {
  bool imperial = false;
  bool failNextSave = false;
  CustomMealFormMode mode = CustomMealFormMode.simple;
  final library = <MealDBO>[];

  @override
  Future<ConfigEntity> getConfig() async => ConfigEntity(
    true,
    true,
    false,
    AppThemeEntity.system,
    usesImperialFoodUnits: imperial,
  );

  @override
  Future<String?> getCustomMealFormMode() async => mode.name;

  @override
  List<RecipeEntity> getAll() => const [];

  @override
  List<MealDBO> getAllCustomMeals() => library;

  @override
  Future<void> saveCustomMeal(MealDBO mealDBO, {MealDBO? previous}) async {
    if (failNextSave) {
      failNextSave = false;
      throw StateError('disk full');
    }
    library
      ..removeWhere((meal) => meal.code == previous?.code)
      ..add(mealDBO);
  }

  @override
  Future<void> moveFavourite(MealEntity previous, MealEntity updated) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}
