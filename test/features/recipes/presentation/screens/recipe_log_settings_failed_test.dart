import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/data_source/meal_photo_usage_data_source.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/usecase/delete_recipe_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_recipe_by_id_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/meal_detail/meal_detail_screen.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipe_detail_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipe_detail_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../../helpers/test_l10n.dart';

/// "Log this recipe" opens the food page, where the amount is chosen, also
/// when the settings cannot be read. Only the units it opens in need them.
void main() {
  final day = DateTime.utc(2026, 10, 9);
  late _Config config;
  late List<MealDetailScreenArguments> opened;

  setUp(() {
    config = _Config();
    opened = [];
    final recipes = _Recipes();
    locator
      ..registerSingleton<GetConfigUsecase>(config)
      ..registerFactory<RecipeDetailBloc>(
        () => RecipeDetailBloc(
          GetRecipeByIdUseCase(recipes),
          DeleteRecipeUseCase(recipes, _Favourites(), _PhotoUsage()),
        ),
      );
  });

  tearDown(() async => locator.reset());

  Future<void> openPicker(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Route<void> routeFor(RouteSettings settings) => MaterialPageRoute<void>(
      settings: settings,
      builder: (_) {
        if (settings.name == NavigationOptions.recipeDetailRoute) {
          return const RecipeDetailScreen();
        }
        return Scaffold(body: Text('${settings.name}'));
      },
    );
    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          onGenerateInitialRoutes: (_) => [
            routeFor(
              RouteSettings(
                name: NavigationOptions.recipeDetailRoute,
                arguments: RecipeDetailArguments(recipeId: 'soup', day: day),
              ),
            ),
          ],
          onGenerateRoute: (settings) {
            if (settings.arguments case final MealDetailScreenArguments args) {
              opened.add(args);
            }
            return routeFor(settings);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nEn.recipeLogCtaLabel));
    await tester.pumpAndSettle();
  }

  Future<void> logForLunch(WidgetTester tester) async {
    await openPicker(tester);
    await tester.tap(find.text(l10nEn.lunchLabel));
    await tester.pumpAndSettle();
  }

  testWidgets('opens in metric when the settings cannot be read', (
    tester,
  ) async {
    config.fails = true;
    await logForLunch(tester);

    expect(opened.single.mealEntity.name, 'Soup');
    expect(opened.single.intakeTypeEntity, IntakeTypeEntity.lunch);
    expect(opened.single.day, day);
    expect(opened.single.usesImperialUnits, isFalse);
  });

  testWidgets('opens in the units of the settings otherwise', (tester) async {
    await logForLunch(tester);

    expect(opened.single.usesImperialUnits, isTrue);
  });

  testWidgets('the meals are in the order of the settings (#1562)', (
    tester,
  ) async {
    config
      ..extraMeals = ['Early', 'Supper']
      ..mealOrder = ['breakfast', 'extra:early', 'lunch'];
    await openPicker(tester);

    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(
      [
        l10nEn.breakfastLabel,
        'Early',
        l10nEn.lunchLabel,
        l10nEn.dinnerLabel,
        l10nEn.snackLabel,
        'Supper',
      ].map(top),
      isSorted<num>(),
    );

    await tester.tap(find.bySemanticsIdentifier('recipe-log-extra-meal-1'));
    await tester.pumpAndSettle();
    expect(opened.single.intakeTypeEntity, IntakeTypeEntity.extra('Early'));
  });
}

class _Config extends Fake implements GetConfigUsecase {
  bool fails = false;
  List<String> extraMeals = const [];
  List<String>? mealOrder;

  @override
  Future<ConfigEntity> getConfig() async {
    if (fails) throw StateError('box closed');
    return ConfigEntity(
      true,
      true,
      false,
      AppThemeEntity.system,
      usesImperialFoodUnits: true,
      extraMeals: extraMeals,
      mealOrder: mealOrder,
    );
  }
}

class _Recipes extends Fake implements RecipeRepository {
  @override
  RecipeEntity? getRecipeById(String id) => RecipeEntity(
    id: id,
    name: 'Soup',
    description: null,
    ingredients: const [],
    totalWeightG: 800,
    aggregatedNutrimentsPer100: MealNutrimentsEntity.empty(),
    createdAt: DateTime.utc(2026, 9, 1),
    updatedAt: DateTime.utc(2026, 9, 1),
    servingsCount: null,
  );
}

class _Favourites extends Fake implements FavouriteMealRepository {}

class _PhotoUsage extends Fake implements MealPhotoUsageDataSource {}
