import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/usecase/export_weights_to_health_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/import_workouts_usecase.dart';
import 'package:opennutritracker/core/presentation/main_screen.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/add_activity/presentation/add_activity_screen.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_screen.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/diary_table_calendar.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/meal_detail_screen.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/prepared_food_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipe_detail_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipes_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipe_detail_screen.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipes_page.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/custom_meals_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../helpers/fake_prepared_food_bloc.dart';
import '../../helpers/test_l10n.dart';

// The + button logs to the day on screen: the picked day on the Diary tab,
// now everywhere else. It used to log to today with a past day in view.

class _IdleHomeBloc extends Cubit<HomeState> implements HomeBloc {
  _IdleHomeBloc() : super(HomeLoadingState());

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _IdleProfileBloc extends Cubit<ProfileState> implements ProfileBloc {
  _IdleProfileBloc() : super(ProfileLoadingState());

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _IdleTrendsBloc extends Cubit<TrendsState> implements TrendsBloc {
  _IdleTrendsBloc() : super(const TrendsLoading());

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _LoadedDiaryBloc extends Cubit<DiaryState> implements DiaryBloc {
  _LoadedDiaryBloc(this.currentDay) : super(const DiaryLoadedState({}, false));

  @override
  DateTime currentDay;

  void reloadOn(DateTime today) {
    emit(DiaryLoadingState());
    currentDay = today;
    emit(const DiaryLoadedState({}, false));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeCalendarDayBloc extends Cubit<CalendarDayState>
    implements CalendarDayBloc {
  _FakeCalendarDayBloc() : super(CalendarDayInitial());

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeMealDetailBloc extends Fake implements MealDetailBloc {
  final stored = <IntakeEntity>[];

  @override
  Future<bool> storeIntake(IntakeEntity intake) async {
    stored.add(intake);
    return true;
  }
}

class _FakeActivityDetailBloc extends Fake implements ActivityDetailBloc {}

class _NoWeightExport extends Fake implements ExportWeightsToHealthUsecase {
  @override
  Future<void> writePending() async {}
}

class _NoWorkouts extends Fake implements ImportWorkoutsUsecase {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future.value(0);
}

class _FakeConfig extends Fake implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);
}

final _recipe = RecipeEntity(
  id: 'stew',
  name: 'Lentil stew',
  description: null,
  ingredients: const [],
  totalWeightG: 600,
  aggregatedNutrimentsPer100: MealNutrimentsEntity.empty(),
  createdAt: DateTime(2026, 11, 1),
  updatedAt: DateTime(2026, 11, 1),
  servingsCount: 2,
);

MealEntity _crisps({required String? packageGrams}) => MealEntity(
  code: '4000000000001',
  name: 'Crisps',
  url: null,
  mealQuantity: packageGrams,
  mealUnit: 'g',
  servingQuantity: null,
  servingUnit: null,
  servingSize: null,
  source: MealSourceEntity.off,
  nutriments: const MealNutrimentsEntity(
    energyKcal100: 520,
    carbohydrates100: 50,
    fat100: 32,
    proteins100: 6,
    sugars100: null,
    saturatedFat100: null,
    fiber100: null,
  ),
);

class _LoadedRecipesBloc extends Cubit<RecipesState> implements RecipesBloc {
  _LoadedRecipesBloc() : super(RecipesLoaded([_recipe]));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _LoadedRecipeDetailBloc extends Cubit<RecipeDetailState>
    implements RecipeDetailBloc {
  _LoadedRecipeDetailBloc() : super(RecipeDetailLoaded(_recipe));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _IdleCustomMealsBloc extends Cubit<CustomMealsState>
    implements CustomMealsBloc {
  _IdleCustomMealsBloc() : super(CustomMealsLoadedState(meals: []));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final pastDay = DateUtils.addDaysToDate(today, -3);

  late _LoadedDiaryBloc diaryBloc;
  late _FakeMealDetailBloc mealDetailBloc;
  late List<RouteSettings> opened;

  setUp(() {
    diaryBloc = _LoadedDiaryBloc(today);
    mealDetailBloc = _FakeMealDetailBloc();
    opened = [];
    locator
      ..registerSingleton<GetConfigUsecase>(_FakeConfig())
      ..registerSingleton<HomeBloc>(_IdleHomeBloc())
      ..registerSingleton<DiaryBloc>(diaryBloc)
      ..registerSingleton<CalendarDayBloc>(_FakeCalendarDayBloc())
      ..registerSingleton<MealDetailBloc>(mealDetailBloc)
      ..registerSingleton<ActivityDetailBloc>(_FakeActivityDetailBloc())
      ..registerSingleton<ImportWorkoutsUsecase>(_NoWorkouts())
      ..registerSingleton<ExportWeightsToHealthUsecase>(_NoWeightExport())
      ..registerSingleton<ProfileBloc>(_IdleProfileBloc())
      ..registerSingleton<TrendsBloc>(_IdleTrendsBloc())
      ..registerSingleton<RecipesBloc>(_LoadedRecipesBloc())
      ..registerSingleton<RecipeDetailBloc>(_LoadedRecipeDetailBloc())
      ..registerSingleton<PreparedFoodBloc>(FakePreparedFoodBloc())
      ..registerSingleton<CustomMealsBloc>(_IdleCustomMealsBloc());
  });

  tearDown(() async => locator.reset());

  // The idle tabs show a spinner that never ends, so nothing can settle.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await settle(tester);
  }

  Finder id(String identifier) => find.bySemanticsIdentifier(identifier);

  Future<void> pumpDiary(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => EnergyUnitProvider(usesKilojoules: false),
        child: MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: const MainScreen(),
          onGenerateRoute: (settings) {
            opened.add(settings);
            return MaterialPageRoute(
              settings: settings,
              builder: (_) => switch (settings.name) {
                NavigationOptions.recipesRoute => const RecipesPage(),
                NavigationOptions.recipeDetailRoute =>
                  const RecipeDetailScreen(),
                _ => const Scaffold(),
              },
            );
          },
        ),
      ),
    );
    await settle(tester);
    await tap(tester, id('nav-diary'));
  }

  Future<void> pick(WidgetTester tester, DateTime day) async {
    tester
        .widget<DiaryTableCalendar>(find.byType(DiaryTableCalendar))
        .onDateSelected(day, const {});
    await settle(tester);
  }

  Future<DateTime> dayOfAddedBreakfast(WidgetTester tester) async {
    await tap(tester, id('fab-add-item'));
    await tap(tester, id('add-item-breakfast'));
    expect(opened.last.name, NavigationOptions.addMealRoute);
    return (opened.last.arguments! as AddMealScreenArguments).day;
  }

  /// A clock reading from this test, not a day label at midnight: entries
  /// logged now keep their time, and the day start setting files them.
  void expectNow(DateTime day) {
    expect(day.isBefore(now), isFalse, reason: '$day');
    expect(day.isAfter(DateTime.now()), isFalse, reason: '$day');
  }

  testWidgets('a meal goes to the past day the Diary shows', (tester) async {
    await pumpDiary(tester);
    await pick(tester, pastDay);

    expect(await dayOfAddedBreakfast(tester), pastDay);
  });

  testWidgets('an activity goes to the past day the Diary shows', (
    tester,
  ) async {
    await pumpDiary(tester);
    await pick(tester, pastDay);

    await tap(tester, id('fab-add-item'));
    await tap(tester, id('add-item-activity'));

    expect(opened.last.name, NavigationOptions.addActivityRoute);
    expect((opened.last.arguments! as AddActivityScreenArguments).day, pastDay);
  });

  Future<DateTime> dayOfLoggedRecipe(WidgetTester tester) async {
    await tap(tester, find.text(_recipe.name));
    await tap(tester, find.text(l10nEn.recipeLogCtaLabel));
    await tap(tester, find.text(l10nEn.lunchLabel));
    expect(opened.last.name, NavigationOptions.mealDetailRoute);
    return (opened.last.arguments! as MealDetailScreenArguments).day;
  }

  testWidgets('a recipe goes to the past day the Diary shows', (tester) async {
    await pumpDiary(tester);
    await pick(tester, pastDay);

    await tap(tester, id('fab-add-item'));
    await tap(tester, id('add-item-recipes'));

    expect(await dayOfLoggedRecipe(tester), pastDay);
  });

  /// Holds +, picks half a package and lets the scanner find [meal].
  Future<void> quickSnack(WidgetTester tester, MealEntity meal) async {
    await tester.longPress(id('fab-add-item'));
    await settle(tester);
    await tap(tester, find.text('½'));
    expect(opened.last.name, NavigationOptions.scannerRoute);
    tester.state<NavigatorState>(find.byType(Navigator).first).pop(meal);
    await settle(tester);
  }

  testWidgets('a quick snack goes to the past day the Diary shows', (
    tester,
  ) async {
    await pumpDiary(tester);
    await pick(tester, pastDay);

    await quickSnack(tester, _crisps(packageGrams: '200'));

    expect(mealDetailBloc.stored.single.dateTime, pastDay);
    expect(mealDetailBloc.stored.single.amount, 100);
  });

  testWidgets('so does one whose package weight has to be entered', (
    tester,
  ) async {
    await pumpDiary(tester);
    await pick(tester, pastDay);

    await quickSnack(tester, _crisps(packageGrams: null));

    expect(opened.last.name, NavigationOptions.mealDetailRoute);
    expect(
      (opened.last.arguments! as MealDetailScreenArguments).day,
      pastDay,
    );
  });

  testWidgets('a quick snack is logged now from another tab', (tester) async {
    await pumpDiary(tester);
    await pick(tester, pastDay);
    await tap(tester, id('nav-home'));

    await quickSnack(tester, _crisps(packageGrams: '200'));

    expectNow(mealDetailBloc.stored.single.dateTime);
  });

  testWidgets('a recipe is logged now while the Diary is on today', (
    tester,
  ) async {
    await pumpDiary(tester);

    await tap(tester, id('fab-add-item'));
    await tap(tester, id('add-item-recipes'));

    expectNow(await dayOfLoggedRecipe(tester));
  });

  testWidgets('recipes opened from You log now', (tester) async {
    await pumpDiary(tester);
    await pick(tester, pastDay);

    // As the You tab opens them: with no day.
    Navigator.of(
      tester.element(find.byType(MainScreen)),
    ).pushNamed(NavigationOptions.recipesRoute);
    await settle(tester);

    expectNow(await dayOfLoggedRecipe(tester));
  });

  testWidgets('a meal is logged now while the Diary is on today', (
    tester,
  ) async {
    await pumpDiary(tester);

    expectNow(await dayOfAddedBreakfast(tester));
  });

  testWidgets('a meal is logged now once the Diary is back on today', (
    tester,
  ) async {
    await pumpDiary(tester);
    await pick(tester, pastDay);
    await tap(tester, find.byIcon(Icons.today_rounded));

    expectNow(await dayOfAddedBreakfast(tester));
  });

  testWidgets('another tab logs now, whatever day the Diary was left on', (
    tester,
  ) async {
    await pumpDiary(tester);
    await pick(tester, pastDay);
    await tap(tester, id('nav-home'));

    expectNow(await dayOfAddedBreakfast(tester));
  });

  testWidgets('a picked day that has become today logs now', (tester) async {
    await pumpDiary(tester);
    diaryBloc.reloadOn(pastDay);
    await settle(tester);
    await pick(tester, today);
    diaryBloc.reloadOn(today);
    await settle(tester);

    expectNow(await dayOfAddedBreakfast(tester));
  });
}
