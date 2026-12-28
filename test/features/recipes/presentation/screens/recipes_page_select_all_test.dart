import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_recipe_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_all_recipes_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/merge_custom_meals_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/other_profile_diaries_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/prepared_food_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipes_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipes_page.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/custom_meals_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../../helpers/fake_prepared_food_bloc.dart';

/// "Select all" on the Recipes tab (#1138), in the real page.
void main() {
  late _Fakes fakes;

  setUp(() {
    fakes = _Fakes(['Linseneintopf', 'Nudelsalat', 'Nudelauflauf']);
    locator
      ..registerSingleton<GetConfigUsecase>(fakes)
      ..registerSingleton<DeleteRecipeUseCase>(fakes)
      ..registerSingleton<PreparedFoodBloc>(FakePreparedFoodBloc())
      ..registerLazySingleton(() => RecipesBloc(fakes))
      ..registerLazySingleton(
        () => CustomMealsBloc(fakes, fakes, fakes, fakes, fakes, fakes, fakes),
      );
  });

  tearDown(() => locator.reset());

  testWidgets('it takes the recipes the search shows, and the confirmation '
      'counts them', (tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: const RecipesPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'nudel');
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Nudelsalat'));
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsIdentifier('recipes-selection-all'));
    await tester.pumpAndSettle();
    expect(find.text('2 selected'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.delete_outline_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Delete 2 recipe(s)?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'DELETE'));
    await tester.pumpAndSettle();

    expect(fakes.names, ['Linseneintopf']);
  });

  testWidgets('a tap while they are deleted does not stop the rest', (
    tester,
  ) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: const RecipesPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Nudelsalat'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsIdentifier('recipes-selection-all'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.delete_outline_rounded));
    await tester.pumpAndSettle();
    fakes.holdDelete = Completer<void>();
    await tester.tap(find.widgetWithText(FilledButton, 'DELETE'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Nudelauflauf'));
    await tester.pumpAndSettle();
    fakes.holdDelete!.complete();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(fakes.names, isEmpty);
  });
}

class _Fakes
    implements
        GetConfigUsecase,
        GetAllRecipesUseCase,
        DeleteRecipeUseCase,
        CustomMealDataSource,
        GetIntakeUsecase,
        DeleteIntakeUsecase,
        AddTrackedDayUsecase,
        MergeCustomMealsUseCase,
        FavouriteMealRepository,
        OtherProfileDiariesUsecase {
  _Fakes(this.names);

  final List<String> names;

  /// Holds each delete until completed, as a slow one would.
  Completer<void>? holdDelete;

  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);

  @override
  List<RecipeEntity> getAll() => [
    for (final name in names)
      RecipeEntity(
        id: name,
        name: name,
        description: null,
        ingredients: const [],
        totalWeightG: 100,
        aggregatedNutrimentsPer100: MealNutrimentsEntity.empty(),
        createdAt: DateTime.utc(2026, 12, 1),
        updatedAt: DateTime.utc(2026, 12, 1),
        servingsCount: null,
      ),
  ];

  @override
  Future<void> delete(String recipeId) async {
    await holdDelete?.future;
    names.remove(recipeId);
  }

  @override
  List<MealDBO> getAllCustomMeals() => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}
