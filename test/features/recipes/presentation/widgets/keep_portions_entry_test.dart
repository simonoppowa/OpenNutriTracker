import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipe_detail_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipe_detail_screen.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/custom_meals_tab.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/prepared_food_dialogs.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/custom_meals_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../../helpers/test_l10n.dart';

const _nutriments = MealNutrimentsEntity(
  energyKcal100: 100,
  carbohydrates100: 10,
  fat100: 5,
  proteins100: 8,
  sugars100: null,
  saturatedFat100: null,
  fiber100: null,
);

final _recipe = RecipeEntity(
  id: 'stew',
  name: 'Stew',
  description: null,
  ingredients: const [],
  totalWeightG: 1200,
  aggregatedNutrimentsPer100: _nutriments,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
  servingsCount: 4,
);

class _CustomMeals extends Cubit<CustomMealsState> implements CustomMealsBloc {
  _CustomMeals(super.initialState);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RecipeDetail extends Cubit<RecipeDetailState>
    implements RecipeDetailBloc {
  _RecipeDetail(super.initialState);

  @override
  void add(RecipeDetailEvent event) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  tearDown(() => locator.reset());

  Widget app(Widget home) => ChangeNotifierProvider(
    create: (_) => EnergyUnitProvider(),
    child: MaterialApp(
      localizationsDelegates: S.localizationsDelegates,
      supportedLocales: S.supportedLocales,
      home: home,
    ),
  );

  testWidgets('a lone custom meal can be kept, but not merged', (tester) async {
    await tester.pumpWidget(
      app(
        Scaffold(
          body: BlocProvider<CustomMealsBloc>(
            create: (_) => _CustomMeals(
              CustomMealsLoadedState(meals: [_recipe.toMealEntity()]),
            ),
            child: const CustomMealsTab(usesImperialUnits: false),
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip(l10nEn.customMealsRowMoreTooltip));
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.customMealsMergeAction), findsNothing);

    await tester.tap(find.text(l10nEn.preparedFoodKeepLabel));
    await tester.pumpAndSettle();
    expect(find.byType(PrepareFoodDialog), findsOneWidget);
  });

  testWidgets('a recipe can be kept from its page', (tester) async {
    locator.registerFactory<RecipeDetailBloc>(
      () => _RecipeDetail(RecipeDetailLoaded(_recipe)),
    );
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                settings: const RouteSettings(
                  arguments: RecipeDetailArguments(recipeId: 'stew'),
                ),
                builder: (_) => const RecipeDetailScreen(),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text(l10nEn.preparedFoodKeepLabel),
      200,
    );
    await tester.tap(find.text(l10nEn.preparedFoodKeepLabel));
    await tester.pumpAndSettle();
    final dialog = tester.widget<PrepareFoodDialog>(
      find.byType(PrepareFoodDialog),
    );
    expect(dialog.recipeServings, 4);
  });
}
