import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/prepared_food_bloc.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipes_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipes_page.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/custom_meals_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';
import '../../../../helpers/fake_prepared_food_bloc.dart';

/// The search field over the recipes finds a name with or without accents,
/// and puts the names that hold the text as typed first (#576).
void main() {
  setUp(() async {
    await locator.reset();
    locator
      ..registerSingleton<RecipesBloc>(
        _Recipes(['Crème brûlée', 'Creme caramel', 'Suppe']),
      )
      ..registerSingleton<CustomMealsBloc>(_CustomMeals())
      ..registerSingleton<PreparedFoodBloc>(FakePreparedFoodBloc())
      ..registerSingleton<GetConfigUsecase>(_Config());
  });
  tearDown(() => locator.reset());

  testWidgets('accents', (tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => EnergyUnitProvider(),
        child: const MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: RecipesPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<List<String>> found(String query) async {
      await tester.enterText(find.byType(TextField), query);
      await tester.pumpAndSettle();
      final top = <String, double>{};
      for (final name in ['Crème brûlée', 'Creme caramel', 'Suppe']) {
        final row = find.text(name);
        if (row.evaluate().isNotEmpty) top[name] = tester.getTopLeft(row).dy;
      }
      return top.keys.toList()..sort((a, b) => top[a]!.compareTo(top[b]!));
    }

    expect(await found('creme'), ['Creme caramel', 'Crème brûlée']);
    expect(await found('crème'), ['Crème brûlée', 'Creme caramel']);
    expect(await found('brulee'), ['Crème brûlée']);
    expect(await found('kuchen'), isEmpty);
    expect(await found(''), ['Crème brûlée', 'Creme caramel', 'Suppe']);
  });
}

class _Recipes extends Cubit<RecipesState> implements RecipesBloc {
  _Recipes(List<String> names)
    : super(
        RecipesLoaded([
          for (final name in names)
            RecipeEntity(
              id: name,
              name: name,
              description: null,
              ingredients: const [],
              totalWeightG: 100,
              aggregatedNutrimentsPer100: MealNutrimentsEntity.empty(),
              createdAt: DateTime(2026),
              updatedAt: DateTime(2026),
              servingsCount: null,
            ),
        ]),
      );

  @override
  void add(RecipesEvent event) {}

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _CustomMeals extends Cubit<CustomMealsState> implements CustomMealsBloc {
  _CustomMeals() : super(CustomMealsLoadedState(meals: const []));

  @override
  void add(CustomMealsEvent event) {}

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _Config implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}
