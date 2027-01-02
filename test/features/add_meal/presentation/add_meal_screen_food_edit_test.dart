import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/favourite_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/hidden_recent_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/recipe_data_source.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/data/dbo/favourite_meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/profile_dbo.dart';
import 'package:opennutritracker/core/data/dbo/recipe_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_favourite_meals_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_recent_ingredients_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/search_products_usecase.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_screen.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/add_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_toggle_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/food_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/products_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/recent_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/search_debounce.dart';
import 'package:opennutritracker/features/add_meal/presentation/log_tray.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/log_tray_widgets.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/meal_item_card.dart';
import 'package:opennutritracker/features/edit_meal/presentation/bloc/edit_meal_bloc.dart';
import 'package:opennutritracker/features/edit_meal/presentation/edit_meal_screen.dart';
import 'package:opennutritracker/features/meal_detail/meal_detail_screen.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipe_ingredient_recent_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/food_search_tab_view.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../helpers/fake_favourites.dart';
import '../../../helpers/fake_hive_db_provider.dart';
import '../../../helpers/hive_test_setup.dart';
import '../../../helpers/test_l10n.dart';

/// Search, open one of your own foods, correct it, go back, tap its +: what
/// lands on the To-log list is the corrected food. The real add-food, detail
/// and edit screens over real (in-memory) boxes; only the food servers are
/// faked, and count what they are asked.
void main() {
  final getIt = GetIt.instance;
  late Box<MealDBO> customMealBox;
  late Box<IntakeDBO> intakeBox;
  late Box<FavouriteMealDBO> favouriteBox;
  late _Library library;
  late _Servers servers;
  var run = 0;

  setUpAll(registerHiveAdaptersOnce);

  setUp(() async {
    run++;
    Future<Box<T>> open<T>(String name) =>
        Hive.openBox<T>('food_edit_${name}_$run', bytes: Uint8List(0));
    customMealBox = await open('custom');
    intakeBox = await open('intake');
    favouriteBox = await open('favourite');
    final db = FakeHiveDBProvider(
      customMealBox: customMealBox,
      intakeBox: intakeBox,
      favouriteMealBox: favouriteBox,
      recipeBox: await open<RecipeDBO>('recipe'),
      profileBox: await open<ProfileDBO>('profile'),
    );
    library = _Library(db);
    servers = _Servers();
    final recipes = RecipeDataSource(db);
    final config = _Config();
    final intakes = IntakeRepository(IntakeDataSource(db));
    final getIntake = GetIntakeUsecase(
      intakes,
      RecipeRepository(recipes),
      HiddenRecentDataSource(db),
    );
    final favourites = FavouriteMealRepository(
      FavouriteMealDataSource(db),
      library,
      recipes,
    );
    final getFavourites = GetFavouriteMealsUsecase(favourites);
    final cache = _NoCache();
    final search = SearchProductsUseCase(
      servers,
      getIntake,
      library,
      cache,
      recipes,
      config,
    );
    getIt
      ..registerFactory(() => AddMealBloc(config))
      ..registerFactory(
        () => ProductsBloc(
          search,
          config,
          ownFoodChanges: search.watchOwnFoods(),
        ),
      )
      ..registerFactory(
        () => FoodBloc(search, config, ownFoodChanges: search.watchOwnFoods()),
      )
      ..registerFactory(() => RecentMealBloc(getIntake, config))
      ..registerFactory(
        () => RecipeIngredientRecentBloc(
          GetRecentIngredientsUsecase(
            getIntake,
            RecipeRepository(recipes),
            library,
          ),
          config,
        ),
      )
      ..registerFactory(() => FavouriteMealBloc(getFavourites, config))
      ..registerFactory(
        () => FavouriteToggleBloc(getFavourites, FakeFavourites().toggle),
      )
      ..registerFactory(
        () => EditMealBloc(
          config,
          library,
          _ConfigRepository(),
          favourites,
          intakes,
        ),
      )
      ..registerFactory(
        () => MealDetailBloc(
          _AddIntake(),
          _AddTrackedDay(),
          _KcalGoal(),
          _MacroGoal(),
          _TrackedDay(),
          servers,
          cache,
        ),
      )
      ..registerSingleton<GetConfigUsecase>(config)
      ..registerSingleton<GetIntakeUsecase>(getIntake)
      ..registerSingleton<ProductsRepository>(servers)
      ..registerSingleton<RemoteSearchCacheDataSource>(cache)
      ..registerSingleton<CacheManager>(_NoImages());
  });

  tearDown(() => getIt.reset());

  Future<void> save(MealEntity meal) =>
      customMealBox.add(MealDBO.fromMealEntity(meal));

  Future<void> star(MealEntity meal) async {
    final starred = FavouriteMealDBO(
      meal: MealDBO.fromMealEntity(meal),
      addedAt: DateTime(2026, 12, 1),
    );
    await favouriteBox.put(starred.mealKey, starred);
  }

  Future<void> log(MealEntity meal) => intakeBox.add(
    IntakeDBO(
      id: 'intake-${meal.code}',
      unit: 'g',
      amount: 100,
      type: IntakeTypeDBO.lunch,
      meal: MealDBO.fromMealEntity(meal),
      dateTime: DateTime(2026, 12, 3, 12),
    ),
  );

  Future<void> openAddMeal(WidgetTester tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
  }

  Future<void> searchFor(
    WidgetTester tester,
    String query, {
    required String chip,
  }) async {
    await tester.enterText(find.byType(TextField).first, query);
    await tester.pump(
      searchDebounceDuration + const Duration(milliseconds: 50),
    );
    await tester.pumpAndSettle();
    final chipFinder = find.widgetWithText(ChoiceChip, chip);
    await tester.ensureVisible(chipFinder);
    await tester.pumpAndSettle();
    await tester.tap(chipFinder);
    await tester.pumpAndSettle();
  }

  /// Opens [name] from the results and its editor from there.
  Future<void> openEditor(WidgetTester tester, String name) async {
    await tester.ensureVisible(_card(name));
    await tester.pumpAndSettle();
    await tester.tap(_card(name));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsIdentifier('meal-detail-edit'));
    await tester.pumpAndSettle();
    expect(find.byType(EditMealScreen), findsOneWidget);
  }

  Future<void> type(WidgetTester tester, String label, String text) async {
    final field = find.ancestor(
      of: find.textContaining(label),
      matching: find.byType(TextFormField),
    );
    await tester.scrollUntilVisible(
      field,
      200,
      scrollable: find
          .descendant(
            of: find.byType(EditMealScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.enterText(field.first, text);
    await tester.pumpAndSettle();
  }

  Future<void> pressSave(WidgetTester tester) async {
    await tester.tap(find.bySemanticsIdentifier('edit-meal-save'));
    await tester.pumpAndSettle();
  }

  Future<void> goBack(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  Future<void> backToResults(WidgetTester tester) async {
    while (find.byType(MealDetailScreen).evaluate().isNotEmpty ||
        find.byType(EditMealScreen).evaluate().isNotEmpty) {
      await goBack(tester);
    }
    expect(find.byType(AddMealScreen), findsOneWidget);
  }

  Future<void> tapPlus(WidgetTester tester, String name) async {
    final plus = find.descendant(
      of: _card(name),
      matching: find.bySemanticsIdentifier('meal-item-add'),
    );
    await tester.ensureVisible(plus);
    await tester.pumpAndSettle();
    await tester.tap(plus);
    await tester.pumpAndSettle();
  }

  final chips = {
    'All': l10nEn.allItemsLabel,
    'Products': l10nEn.searchProductsPage,
    'Food': l10nEn.searchFoodPage,
    'Favourites': l10nEn.favouritesLabel,
  };

  for (final MapEntry(key: source, value: chip) in chips.entries) {
    testWidgets('$source: + after an edit adds the edited food', (
      tester,
    ) async {
      for (var i = 10; i < 25; i++) {
        final meal = _meal('own-$i', 'Soup $i');
        await save(meal);
        await star(meal);
      }
      await openAddMeal(tester);
      await searchFor(tester, 'soup', chip: chip);
      // Far enough down that the list has to be scrolled to reach it.
      final list = find.descendant(
        of: find.bySemanticsIdentifier(_listIdentifiers[source]!),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        _card('Soup 17'),
        60,
        scrollable: list.first,
      );
      await tester.pumpAndSettle();
      final scrolledTo = _offset(tester, list);
      expect(scrolledTo, greaterThan(0));
      final asked = servers.searches;

      await openEditor(tester, 'Soup 17');
      await type(tester, l10nEn.mealKcalLabel, '105');
      await pressSave(tester);
      expect(library.saved('own-17').nutriments.energyKcal100, 105);
      await backToResults(tester);

      // Same place: text, chip and scroll position, and no new request.
      expect(
        tester.widget<TextField>(find.byType(TextField).first).controller!.text,
        'soup',
      );
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, chip))
            .selected,
        isTrue,
      );
      expect(_offset(tester, list), scrolledTo);
      expect(servers.searches, asked);

      await tapPlus(tester, 'Soup 17');
      expect(_tray(tester).single.meal.code, 'own-17');
      expect(_tray(tester).single.meal.nutriments.energyKcal100, 105);
    });
  }

  for (final MapEntry(key: source, value: chip) in chips.entries) {
    testWidgets('$source: an edited name and barcode show, and the old ones '
        'are gone', (tester) async {
      await save(_meal('own-1', 'Soup'));
      await star(_meal('own-1', 'Soup'));
      await log(_meal('own-1', 'Soup'));
      await openAddMeal(tester);
      await searchFor(tester, 'soup', chip: chip);

      await openEditor(tester, 'Soup');
      await type(tester, l10nEn.mealNameLabel, 'Soup of the day');
      await type(tester, l10nEn.customMealBarcodeLabel, '4006381333931');
      await type(tester, l10nEn.mealKcalLabel, '105');
      await pressSave(tester);
      await backToResults(tester);

      expect(_ownCards(tester), ['Soup of the day']);
      await tapPlus(tester, 'Soup of the day');
      expect(_tray(tester).single.meal.code, '4006381333931');
      expect(_tray(tester).single.meal.nutriments.energyKcal100, 105);
    });
  }

  // The diary keeps the food as it was logged, so its old name still matches.
  testWidgets('a food renamed away from the search text does not come back '
      'as the copy it was logged as', (tester) async {
    await save(_meal('own-1', 'Soup'));
    await log(_meal('own-1', 'Soup'));
    await openAddMeal(tester);
    await searchFor(tester, 'soup', chip: chips['All']!);
    expect(_ownCards(tester), ['Soup']);

    await openEditor(tester, 'Soup');
    await type(tester, l10nEn.mealNameLabel, 'Stew');
    await type(tester, l10nEn.mealKcalLabel, '105');
    await pressSave(tester);
    await backToResults(tester);
    expect(_ownCards(tester), isEmpty);

    await searchFor(tester, 'stew', chip: chips['All']!);
    expect(_ownCards(tester), ['Stew']);
  });

  testWidgets('a cancelled edit leaves the food as it was', (tester) async {
    await save(_meal('own-1', 'Soup'));
    await openAddMeal(tester);
    await searchFor(tester, 'soup', chip: chips['All']!);

    await openEditor(tester, 'Soup');
    await type(tester, l10nEn.mealKcalLabel, '105');
    await backToResults(tester);

    await tapPlus(tester, 'Soup');
    expect(_tray(tester).single.meal.nutriments.energyKcal100, 97);
  });

  testWidgets('a failed save leaves the food as it was, a retry shows the '
      'edit', (tester) async {
    await save(_meal('own-1', 'Soup'));
    await openAddMeal(tester);
    await searchFor(tester, 'soup', chip: chips['All']!);

    library.failSaves = true;
    await openEditor(tester, 'Soup');
    await type(tester, l10nEn.mealKcalLabel, '105');
    await pressSave(tester);
    expect(find.byType(EditMealScreen), findsOneWidget);
    await backToResults(tester);
    await tapPlus(tester, 'Soup');
    expect(_tray(tester).single.meal.nutriments.energyKcal100, 97);

    library.failSaves = false;
    await openEditor(tester, 'Soup');
    await type(tester, l10nEn.mealKcalLabel, '105');
    await pressSave(tester);
    await backToResults(tester);
    await tapPlus(tester, 'Soup');
    // The helping picked before the edit keeps the values it was picked with.
    expect(_tray(tester).map((item) => item.meal.nutriments.energyKcal100), [
      97,
      105,
    ]);
  });

  group('a new food (#2002)', () {
    Future<void> openNewForm(WidgetTester tester) async {
      await openAddMeal(tester);
      await tester.tap(find.bySemanticsIdentifier('add-meal-custom-add'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10nEn.buttonYesLabel));
      await tester.pumpAndSettle();
      expect(find.byType(EditMealScreen), findsOneWidget);
    }

    /// Fills in the form and saves it, which opens the detail screen.
    Future<void> create(WidgetTester tester) async {
      await openNewForm(tester);
      await type(tester, l10nEn.mealNameLabel, 'Lentil curry');
      await type(tester, l10nEn.mealKcalLabel, '97');
      await type(tester, l10nEn.mealCarbsLabel, '10');
      await type(tester, l10nEn.mealFatLabel, '5');
      await type(tester, l10nEn.mealProteinLabel, '3');
      await pressSave(tester);
      expect(find.byType(MealDetailScreen), findsOneWidget);
    }

    Future<void> scrollFormToTop(WidgetTester tester) async {
      tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: find.byType(EditMealScreen),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position
          .jumpTo(0);
      await tester.pumpAndSettle();
    }

    String textIn(WidgetTester tester, String label) => tester
        .widget<TextFormField>(
          find
              .ancestor(
                of: find.textContaining(label),
                matching: find.byType(TextFormField),
              )
              .first,
        )
        .controller!
        .text;

    testWidgets('Back from the amount returns to the filled form, and Save '
        'updates the same food', (tester) async {
      await create(tester);
      final code = library.getAllCustomMeals().single.code;

      await goBack(tester);
      expect(find.byType(MealDetailScreen), findsNothing);
      expect(find.byType(EditMealScreen), findsOneWidget);
      await scrollFormToTop(tester);
      expect(textIn(tester, l10nEn.mealNameLabel), 'Lentil curry');
      await type(tester, l10nEn.mealNameLabel, 'Red lentil curry');
      await type(tester, l10nEn.mealKcalLabel, '105');
      expect(textIn(tester, l10nEn.mealCarbsLabel), '10');
      await pressSave(tester);

      expect(find.byType(MealDetailScreen), findsOneWidget);
      expect(find.text('Red lentil curry'), findsWidgets);
      final saved = library.getAllCustomMeals().single;
      expect(saved.code, code);
      expect(saved.name, 'Red lentil curry');
      expect(saved.nutriments.energyKcal100, 105);

      // One step at a time: the form, then the add-food screen.
      await goBack(tester);
      expect(find.byType(EditMealScreen), findsOneWidget);
      await goBack(tester);
      expect(find.byType(AddMealScreen), findsOneWidget);
    });

    testWidgets('a barcode typed, changed and cleared after going back stays '
        'on the one food', (tester) async {
      await create(tester);
      for (final barcode in ['4006381333931', '96385074', '']) {
        await goBack(tester);
        await scrollFormToTop(tester);
        await type(tester, l10nEn.customMealBarcodeLabel, barcode);
        await pressSave(tester);

        expect(find.byType(MealDetailScreen), findsOneWidget);
        final saved = library.getAllCustomMeals().single;
        expect(saved.name, 'Lentil curry');
        expect(
          saved.code,
          barcode.isEmpty
              ? isNot(anyOf(isNull, '4006381333931', '96385074'))
              : barcode,
        );
      }
    });

    testWidgets('turning "Save for next time" off after going back takes the '
        'food out of the library', (tester) async {
      Future<void> toggleSaveForLater() async {
        final box = find.bySemanticsIdentifier('edit-meal-save-for-later');
        await scrollFormToTop(tester);
        await tester.scrollUntilVisible(
          box,
          200,
          scrollable: find
              .descendant(
                of: find.byType(EditMealScreen),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.pumpAndSettle();
        await tester.tap(box);
        await tester.pumpAndSettle();
      }

      await create(tester);
      expect(library.getAllCustomMeals(), hasLength(1));

      await goBack(tester);
      await toggleSaveForLater();
      await pressSave(tester);
      expect(find.byType(MealDetailScreen), findsOneWidget);
      expect(library.getAllCustomMeals(), isEmpty);

      await goBack(tester);
      await toggleSaveForLater();
      await pressSave(tester);
      expect(library.getAllCustomMeals().single.name, 'Lentil curry');
    });

    testWidgets('a failed second save keeps the form and the food as first '
        'saved', (tester) async {
      await create(tester);
      await goBack(tester);
      await scrollFormToTop(tester);
      await type(tester, l10nEn.mealKcalLabel, '105');
      library.failSaves = true;
      await pressSave(tester);

      expect(find.byType(EditMealScreen), findsOneWidget);
      expect(library.getAllCustomMeals().single.nutriments.energyKcal100, 97);
      library.failSaves = false;
      await pressSave(tester);
      expect(library.getAllCustomMeals().single.nutriments.energyKcal100, 105);
    });

    testWidgets('the pencil on the amount goes back to the open form', (
      tester,
    ) async {
      await create(tester);
      await tester.tap(find.bySemanticsIdentifier('meal-detail-edit'));
      await tester.pumpAndSettle();

      expect(find.byType(MealDetailScreen, skipOffstage: false), findsNothing);
      expect(find.byType(EditMealScreen), findsOneWidget);
      await goBack(tester);
      expect(find.byType(AddMealScreen), findsOneWidget);
    });

    testWidgets('adding it to the list closes the form as well', (
      tester,
    ) async {
      await create(tester);
      await tester.tap(find.bySemanticsIdentifier('meal-detail-add-to-list'));
      await tester.pumpAndSettle();

      expect(find.byType(AddMealScreen), findsOneWidget);
      expect(find.byType(EditMealScreen, skipOffstage: false), findsNothing);
      expect(_tray(tester).single.meal.name, 'Lentil curry');
    });
  });

  testWidgets('an edit of an existing food still replaces its detail screen', (
    tester,
  ) async {
    await save(_meal('own-1', 'Soup'));
    await openAddMeal(tester);
    await searchFor(tester, 'soup', chip: chips['All']!);

    await openEditor(tester, 'Soup');
    await type(tester, l10nEn.mealKcalLabel, '105');
    await pressSave(tester);
    expect(find.byType(MealDetailScreen), findsOneWidget);
    await goBack(tester);

    expect(find.byType(AddMealScreen), findsOneWidget);
  });

  testWidgets('a deleted food leaves the results', (tester) async {
    await save(_meal('own-1', 'Soup one'));
    await save(_meal('own-2', 'Soup two'));
    await openAddMeal(tester);
    await searchFor(tester, 'soup', chip: chips['All']!);
    final asked = servers.searches;

    await library.deleteCustomMeal('own-1');
    await tester.pumpAndSettle();

    expect(_ownCards(tester), ['Soup two']);
    expect(servers.searches, asked);
  });

  testWidgets('the recipe ingredient picker hands back the edited food', (
    tester,
  ) async {
    await save(_meal('own-1', 'Soup one'));
    final picked = <MealEntity>[];
    await tester.pumpWidget(_picker(picked.add));
    await tester.pumpAndSettle();
    for (final tab in [l10nEn.searchProductsPage, l10nEn.searchFoodPage]) {
      await tester.tap(find.text(tab));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'soup');
      await tester.pump(
        searchDebounceDuration + const Duration(milliseconds: 50),
      );
      await tester.pumpAndSettle();
      final asked = servers.searches;
      final kcal = 100.0 + picked.length;

      await library.saveCustomMeal(
        MealDBO.fromMealEntity(_meal('own-1', 'Soup one', kcal: kcal)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Soup one', findRichText: true));
      await tester.pumpAndSettle();

      expect(picked.last.nutriments.energyKcal100, kcal);
      expect(servers.searches, asked);
    }
    expect(picked, hasLength(2));
  });
}

const _listIdentifiers = {
  'All': 'add-meal-all-list',
  'Products': 'add-meal-products-list',
  'Food': 'add-meal-food-list',
  'Favourites': 'add-meal-favourites-list',
};

Finder _card(String name) => find.byWidgetPredicate(
  (widget) => widget is MealItemCard && widget.mealEntity.name == name,
);

List<String?> _ownCards(WidgetTester tester) => [
  for (final card in tester.widgetList<MealItemCard>(find.byType(MealItemCard)))
    if (card.mealEntity.source == MealSourceEntity.custom) card.mealEntity.name,
];

double _offset(WidgetTester tester, Finder list) =>
    tester.state<ScrollableState>(list.first).position.pixels;

List<LogTrayItem> _tray(WidgetTester tester) =>
    tester.widget<LogTrayList>(find.byType(LogTrayList)).tray.items;

/// 97 kcal is what the macros add up to; 105 is close enough for the editor.
MealEntity _meal(
  String code,
  String name, {
  double kcal = 97,
  MealSourceEntity source = MealSourceEntity.custom,
}) => MealEntity(
  code: code,
  name: name,
  url: null,
  mealQuantity: '100',
  mealUnit: 'g',
  servingQuantity: null,
  servingUnit: 'g',
  servingSize: null,
  nutriments: MealNutrimentsEntity(
    energyKcal100: kcal,
    carbohydrates100: 10,
    fat100: 5,
    proteins100: 3,
    sugars100: null,
    saturatedFat100: null,
    fiber100: null,
  ),
  source: source,
);

Widget _app() => ChangeNotifierProvider(
  create: (_) => EnergyUnitProvider(usesKilojoules: false),
  child: MaterialApp(
    localizationsDelegates: const [
      S.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: S.supportedLocales,
    onGenerateInitialRoutes: (_) => [
      _route(
        RouteSettings(
          name: NavigationOptions.addMealRoute,
          arguments: AddMealScreenArguments(
            AddMealType.breakfastType,
            DateTime(2026, 12, 18),
          ),
        ),
      ),
    ],
    onGenerateRoute: _route,
  ),
);

Widget _picker(void Function(MealEntity) onPicked) => ChangeNotifierProvider(
  create: (_) => EnergyUnitProvider(usesKilojoules: false),
  child: MaterialApp(
    localizationsDelegates: const [
      S.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: S.supportedLocales,
    home: Scaffold(body: FoodSearchTabView(onMealSelected: onPicked)),
  ),
);

Route<void> _route(RouteSettings settings) => MaterialPageRoute<void>(
  settings: settings,
  builder: (_) => switch (settings.name) {
    NavigationOptions.addMealRoute => const AddMealScreen(),
    NavigationOptions.mealDetailRoute => const MealDetailScreen(),
    NavigationOptions.editMealRoute => const EditMealScreen(),
    _ => Scaffold(body: Text('${settings.name}-stub')),
  },
);

/// The real saved foods, with a switch that fails their writes.
class _Library extends CustomMealDataSource {
  _Library(super.db);

  bool failSaves = false;

  MealDBO saved(String code) =>
      getAllCustomMeals().singleWhere((meal) => meal.code == code);

  @override
  Future<void> saveCustomMeal(MealDBO mealDBO, {MealDBO? previous}) async {
    if (failSaves) throw StateError('disk full');
    await super.saveCustomMeal(mealDBO, previous: previous);
  }
}

/// Both food servers. They list a product of their own for any search.
class _Servers extends Fake implements ProductsRepository {
  int searches = 0;

  @override
  Future<List<MealEntity>> getOFFProductsByString(String searchString) async {
    searches++;
    return [_meal('off-1', 'Soup in a can', source: MealSourceEntity.off)];
  }

  @override
  Future<List<MealEntity>> getSupabaseFoodsByString(
    String searchString, {
    bool forResolution = false,
  }) async {
    searches++;
    return [_meal('fdc-1', 'Soup, vegetable', source: MealSourceEntity.fdc)];
  }
}

class _NoCache extends Fake implements RemoteSearchCacheDataSource {
  @override
  List<MealDBO> getAllByMostRecentlyTouched() => const [];

  @override
  Future<void> cacheFromSearch(Iterable<MealDBO> incoming) async {}

  @override
  Future<void> touch(String barcode) async {}
}

class _Config extends Fake implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);
}

class _ConfigRepository extends Fake implements ConfigRepository {
  @override
  Future<String?> getCustomMealFormMode() async =>
      CustomMealFormMode.advanced.name;
}

class _AddIntake extends Fake implements AddIntakeUsecase {}

class _AddTrackedDay extends Fake implements AddTrackedDayUsecase {}

class _KcalGoal extends Fake implements GetKcalGoalUsecase {}

class _MacroGoal extends Fake implements GetMacroGoalUsecase {}

class _TrackedDay extends Fake implements GetTrackedDayUsecase {
  @override
  Future<TrackedDayEntity?> getTrackedDay(DateTime day) async =>
      TrackedDayEntity(
        day: day,
        calorieGoal: 2200,
        caloriesTracked: 800,
        carbsGoal: 250,
        carbsTracked: 100,
        fatGoal: 70,
        fatTracked: 30,
        proteinGoal: 120,
        proteinTracked: 50,
      );
}

class _NoImages extends Fake implements CacheManager {
  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) => const Stream<FileResponse>.empty();
}
