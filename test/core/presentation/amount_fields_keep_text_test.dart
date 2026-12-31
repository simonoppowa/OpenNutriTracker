import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/compute_recipe_nutrition_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/save_recipe_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/activity_detail/presentation/widget/activity_detail_bottom_sheet.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_detail_bottom_sheet.dart';
import 'package:opennutritracker/features/onboarding/presentation/widgets/onboarding_body_measurements_page_body.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/body_weight_input.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipe_builder_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipe_builder_screen.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/ingredient_quantity_dialog.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../helpers/amount_field_check.dart';
import '../../helpers/test_l10n.dart';

class _FakeAddIntake extends Fake implements AddIntakeUsecase {}

class _FakeAddTrackedDay extends Fake implements AddTrackedDayUsecase {}

class _FakeKcalGoal extends Fake implements GetKcalGoalUsecase {}

class _FakeMacroGoal extends Fake implements GetMacroGoalUsecase {}

class _FakeTrackedDay extends Fake implements GetTrackedDayUsecase {}

class _FakeProducts extends Fake implements ProductsRepository {}

class _FakeCache extends Fake implements RemoteSearchCacheDataSource {}

class _FakeActivityDetailBloc extends Fake implements ActivityDetailBloc {}

class _FakeRecipes extends Fake implements RecipeRepository {}

final _flour = MealEntity(
  code: 'flour',
  name: 'Flour',
  url: null,
  mealQuantity: null,
  mealUnit: 'g',
  servingQuantity: null,
  servingUnit: null,
  servingSize: null,
  nutriments: const MealNutrimentsEntity(
    energyKcal100: 340,
    carbohydrates100: 72,
    fat100: 1,
    proteins100: 10,
    sugars100: null,
    saturatedFat100: null,
    fiber100: null,
  ),
  source: MealSourceEntity.custom,
);

Widget _app(Widget home) => ChangeNotifierProvider<EnergyUnitProvider>(
  create: (_) => EnergyUnitProvider(),
  child: MaterialApp(
    localizationsDelegates: const [S.delegate],
    supportedLocales: S.supportedLocales,
    home: home,
  ),
);

/// An anchored `FilteringTextInputFormatter.allow` empties the field on the
/// first key that does not fit. The amounts in the bulk add have the same
/// check in `bulk_add_screen_test.dart`.
void main() {
  /// Tall enough for every form to be built whole.
  void useTallScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('the quantity on the food page', (tester) async {
    final bloc = MealDetailBloc(
      _FakeAddIntake(),
      _FakeAddTrackedDay(),
      _FakeKcalGoal(),
      _FakeMacroGoal(),
      _FakeTrackedDay(),
      _FakeProducts(),
      _FakeCache(),
    );
    addTearDown(bloc.close);
    final controller = TextEditingController(text: '100');
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: MealDetailBottomSheet(
            product: _flour,
            day: DateTime(2026, 12, 28),
            intakeTypeEntity: IntakeTypeEntity.lunch,
            quantityTextController: controller,
            mealDetailBloc: bloc,
            selectedUnit: 'g',
            onQuantityOrUnitChanged: (_, _) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await checkAmountField(tester, find.byType(TextFormField));
  });

  testWidgets('the amount of an ingredient', (tester) async {
    IngredientQuantitySelection? picked;
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  picked = await showIngredientQuantityDialog(
                    context,
                    meal: _flour,
                    initialAmount: 40 / 3,
                  ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('${40 / 3}'), findsOneWidget);

    await checkAmountField(tester, find.byType(TextFormField));

    await tester.enterText(find.byType(TextFormField), '12,34');
    await tester.tap(find.text(l10nEn.addLabel));
    await tester.pumpAndSettle();
    expect(picked!.amount, 12.34);
  });

  testWidgets('the total weight of a recipe', (tester) async {
    useTallScreen(tester);
    final compute = ComputeRecipeNutritionUseCase();
    final bloc = RecipeBuilderBloc(
      compute,
      SaveRecipeUseCase(_FakeRecipes(), compute),
    );
    GetIt.instance.registerSingleton<RecipeBuilderBloc>(bloc);
    addTearDown(GetIt.instance.reset);
    await tester.pumpWidget(_app(const RecipeBuilderScreen()));
    await tester.pumpAndSettle();
    bloc.add(AddIngredientEvent(meal: _flour, amount: 800, unit: 'g'));
    await tester.pumpAndSettle();
    final field = find.widgetWithText(TextField, l10nEn.recipeTotalWeightLabel);

    await checkAmountField(tester, field);

    await tester.enterText(field, '650,25');
    await tester.pumpAndSettle();
    expect(find.text('650,25'), findsOneWidget);
    expect(bloc.state.totalWeightG, 650.25);
  });

  testWidgets('the quantity of an activity, where a comma becomes a period', (
    tester,
  ) async {
    final controller = TextEditingController(text: '0');
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: ActivityDetailBottomSheet(
            activityEntity: const PhysicalActivityEntity(
              '01010',
              'bicycling',
              'leisure',
              4,
              [],
              PhysicalActivityTypeEntity.bicycling,
            ),
            quantityTextController: controller,
            activityDetailBloc: _FakeActivityDetailBloc(),
            onAddButtonPressed: (_, {customName, saveAsTemplate = false}) =>
                Future.value(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await checkAmountField(tester, find.byType(TextFormField), comma: '.');
  });

  for (final unit in [BodyWeightUnit.kg, BodyWeightUnit.lb]) {
    testWidgets('a body weight in ${unit.name}', (tester) async {
      double? kg;
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: BodyWeightInput(
              initialKg: 70,
              unit: unit,
              identifierPrefix: 'test',
              onChangedKg: (value) => kg = value,
            ),
          ),
        ),
      );

      await checkAmountField(tester, find.byType(TextField), maxDecimals: 1);

      await tester.enterText(find.byType(TextField), '180,5');
      expect(kg, unit == BodyWeightUnit.kg ? 180.5 : closeTo(81.87, 0.01));
    });
  }

  testWidgets('the pounds beside the stones', (tester) async {
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: BodyWeightInput(
            initialKg: 70,
            unit: BodyWeightUnit.st,
            identifierPrefix: 'test',
            onChangedKg: (_) {},
          ),
        ),
      ),
    );

    await checkAmountField(tester, find.byType(TextField).last, maxDecimals: 1);
  });

  for (final (name, index) in [('weight', 1), ('target weight', 2)]) {
    testWidgets('the $name in the onboarding', (tester) async {
      useTallScreen(tester);
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: OnboardingBodyMeasurementsPageBody(
              setButtonContent: (_, _, _, _, _, _, _) {},
            ),
          ),
        ),
      );

      await checkAmountField(
        tester,
        find.byType(TextFormField).at(index),
        maxDecimals: 1,
      );
    });
  }
}
