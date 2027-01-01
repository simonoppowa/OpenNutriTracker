import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/data/repository/kept_barcode_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/custom_activity_template_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/logged_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/shown_nutrients.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/export_diary_to_health_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_weight_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/import_workouts_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/day_rating_info_button.dart';
import 'package:opennutritracker/core/presentation/widgets/macro_nutriments_widget.dart';
import 'package:opennutritracker/core/utils/energy_macros_visibility.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_nutrients.dart';
import 'package:opennutritracker/features/activity_detail/activity_detail_screen.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_toggle_bloc.dart';
import 'package:opennutritracker/features/diary/diary_page.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/daily_nutrient_panel.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/diary_sort_type.dart';
import 'package:opennutritracker/features/fasting/presentation/bloc/fasting_bloc.dart';
import 'package:opennutritracker/features/home/home_page.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/meal_detail_screen.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_detail_macro_nutrients.dart';
import 'package:opennutritracker/features/trends/domain/entity/trends_nutrient.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/trends_page.dart';

import '../../fixture/physical_activity_entity_fixtures.dart';
import '../../fixture/user_entity_fixtures.dart';
import '../../helpers/fake_favourites.dart';
import '../../helpers/fake_kept_barcodes.dart';
import '../../helpers/no_health_export.dart';
import '../../helpers/shown_text.dart';
import '../../helpers/test_l10n.dart';
import '../../helpers/trends_tiles.dart';

/// #1312: with "Show calories and macros" off, no main screen says an
/// energy, carb or fat figure, in text or to a screen reader. With it on,
/// every screen says what it said before the setting existed.

/// 777 kcal, 88 g carbs, 44 g fat, 11 g protein per 100 g.
final _food = MealEntity(
  code: 'food',
  name: 'Granola',
  url: null,
  mealQuantity: '100',
  mealUnit: 'g',
  servingQuantity: null,
  servingUnit: 'g',
  servingSize: null,
  nutriments: MealNutrimentsEntity(
    energyKcal100: 777,
    carbohydrates100: 88,
    fat100: 44,
    proteins100: 11,
    sugars100: 21,
    saturatedFat100: 7,
    fiber100: 9,
  ),
  source: MealSourceEntity.custom,
);

final _now = DateTime.now();
final _today = DateTime(_now.year, _now.month, _now.day);

IntakeEntity _intake(IntakeTypeEntity type) => IntakeEntity(
  id: type.key,
  unit: 'g',
  amount: 100,
  type: type,
  meal: _food,
  dateTime: _today,
);

final _ride = UserActivityEntity(
  'ride',
  30,
  321,
  _today,
  PhysicalActivityFixtures.moderateBicycling,
);

final _trackedDay = TrackedDayEntity(
  day: _today,
  calorieGoal: 1111,
  caloriesTracked: 1554,
  carbsGoal: 333,
  carbsTracked: 176,
  fatGoal: 66,
  fatTracked: 88,
  proteinGoal: 99,
  proteinTracked: 22,
);

/// A goal under the recommended floor, so the safety card shows as well.
HomeLoadedState _homeState() => HomeLoadedState(
  showDisclaimerDialog: false,
  totalKcalDaily: 1111,
  totalKcalLeft: -443,
  totalKcalSupplied: 1554,
  totalKcalBurned: 321,
  totalCarbsIntake: 176,
  totalFatsIntake: 88,
  totalProteinsIntake: 22,
  totalCarbsGoal: 333,
  totalFatsGoal: 66,
  totalProteinsGoal: 99,
  userActivityList: [_ride],
  breakfastIntakeList: [_intake(IntakeTypeEntity.breakfast)],
  lunchIntakeList: [_intake(IntakeTypeEntity.lunch)],
  dinnerIntakeList: const [],
  snackIntakeList: const [],
  usesImperialUnits: false,
  bodyWeightUnit: BodyWeightUnit.kg,
  userWeightKg: 70,
  breakfastKcalTarget: 555,
  lunchKcalTarget: 555,
  dinnerKcalTarget: 555,
  snackKcalTarget: 555,
  breakfastSharePct: 25,
  lunchSharePct: 25,
  dinnerSharePct: 25,
  snackSharePct: 25,
  userGender: UserGenderEntity.female,
  userCaloriesProfile: null,
  waterMlToday: 750,
  waterGoalMl: 2000,
  waterIntakes: const [],
  // What Home holds while these are put at a glance.
  highlights: const [
    CalorieWidgetNutrient(id: 'fiber', consumed: 18, goal: 30, unit: 'g'),
    CalorieWidgetNutrient(id: 'saturated_fat', consumed: 14, goal: 20, unit: 'g'),
  ],
);

class _HomeBloc extends Fake implements HomeBloc {
  @override
  DateTime currentDay = _today;
  @override
  HomeState get state => _homeState();
  @override
  Stream<HomeState> get stream => const Stream.empty();
  @override
  void add(HomeEvent event) {}
}

class _DiaryBloc extends Fake implements DiaryBloc {
  @override
  DateTime currentDay = _today;
  @override
  DiaryState get state => DiaryLoadedState(
    {_today.toParsedDay(): _trackedDay},
    false,
    daysWithEntries: {_today.toParsedDay()},
  );
  @override
  Stream<DiaryState> get stream => const Stream.empty();
  @override
  void add(DiaryEvent event) {}
}

class _CalendarDayBloc extends Fake implements CalendarDayBloc {
  /// Breakfast was last sorted by calories.
  final sortPreferences = {'breakfast': DiarySortType.kcal.index};

  @override
  CalendarDayState get state => CalendarDayLoaded(
    _trackedDay,
    [_ride],
    [_intake(IntakeTypeEntity.breakfast)],
    [_intake(IntakeTypeEntity.lunch)],
    const [],
    const [],
    555,
    555,
    555,
    555,
    25,
    25,
    25,
    25,
    diarySortPreferences: sortPreferences,
  );
  @override
  Stream<CalendarDayState> get stream => const Stream.empty();
  @override
  void add(CalendarDayEvent event) {}
}

class _FastingBloc extends Fake implements FastingBloc {
  @override
  FastingState get state => const FastingIdle();
  @override
  Stream<FastingState> get stream => const Stream.empty();
  @override
  void add(FastingEvent event) {}
  @override
  Future<void> close() async {}
}

class _ImportWorkouts extends Fake implements ImportWorkoutsUsecase {
  @override
  Future<int> importIfDue() async => 0;
}

class _ActivityDetailBloc extends Fake implements ActivityDetailBloc {
  @override
  ActivityDetailState get state => ActivityDetailLoadedState(
    321,
    UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight,
    60,
  );
  @override
  Stream<ActivityDetailState> get stream => const Stream.empty();
  @override
  void add(ActivityDetailEvent event) {}
  @override
  double getTotalKcalBurned(
    UserEntity user,
    PhysicalActivityEntity physicalActivity,
    double duration,
  ) => 321;
  @override
  Future<List<CustomActivityTemplateEntity>> loadCustomActivityTemplates() =>
      Future.value(const [
        CustomActivityTemplateEntity(name: 'Climbing', typicalKcal: 321),
      ]);
}

class _GetConfig extends Fake implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);
}

class _GetTrackedDay extends Fake implements GetTrackedDayUsecase {
  @override
  Future<TrackedDayEntity?> getTrackedDay(DateTime day) async => _trackedDay;
}

class _GetIntake extends Fake implements GetIntakeUsecase {
  @override
  Future<List<IntakeEntity>> getBreakfastIntakeByDay(
    DateTime day, {
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async => [];
}

class _AddIntake extends Fake implements AddIntakeUsecase {}

class _AddTrackedDay extends Fake implements AddTrackedDayUsecase {}

class _GetKcalGoal extends Fake implements GetKcalGoalUsecase {}

class _GetMacroGoal extends Fake implements GetMacroGoalUsecase {}

class _Products extends Fake implements ProductsRepository {}

class _SearchCache extends Fake implements RemoteSearchCacheDataSource {
  @override
  Future<void> touch(String barcode) async {}
}

class _CacheManager extends Fake implements CacheManager {
  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) => const Stream.empty();
}

class _GetWeightLog extends Fake implements GetWeightLogUsecase {}

class _GetUser extends Fake implements GetUserUsecase {}

class _GetWater extends Fake implements GetWaterIntakeUsecase {}

class _TrendsBloc extends TrendsBloc {
  _TrendsBloc()
    : super(
        _GetTrackedDay(),
        _GetWeightLog(),
        _GetUser(),
        _GetConfig(),
        _GetWater(),
      ) {
    emit(
      TrendsLoaded(
        rangeDays: 7,
        windowDays: 7,
        days: [_trackedDay],
        priorWeek: const [],
        weight: const [],
        bodyWeightUnit: BodyWeightUnit.kg,
        targetWeightKg: null,
        waterByDay: {_today: 750},
        waterGoalMl: 2000,
        nutrients: const [
          TrendsNutrient.carbs,
          TrendsNutrient.fat,
          TrendsNutrient.fiber,
        ],
        // Shows the balance card, which sums calories, carbs and fat.
        loggedDays: {
          _today.toParsedDay(): const LoggedDayEntity(
            entries: 1,
            withEnergy: 1,
            withCarbs: 1,
            withFat: 1,
            withProtein: 1,
          ),
        },
      ),
    );
  }

  @override
  void add(TrendsEvent event) {}
}

void main() {
  final getIt = GetIt.instance;

  setUp(() {
    final favourites = FakeFavourites();
    getIt
      ..registerSingleton<HomeBloc>(_HomeBloc())
      ..registerSingleton<KeptBarcodeRepository>(FakeKeptBarcodeRepository())
      ..registerSingleton<DiaryBloc>(_DiaryBloc())
      ..registerSingleton<CalendarDayBloc>(_CalendarDayBloc())
      ..registerSingleton<ActivityDetailBloc>(_ActivityDetailBloc())
      ..registerFactory<FastingBloc>(_FastingBloc.new)
      ..registerSingleton<ImportWorkoutsUsecase>(_ImportWorkouts())
      ..registerSingleton<ExportDiaryToHealthUsecase>(NoHealthExport())
      ..registerSingleton<TrendsBloc>(_TrendsBloc())
      ..registerSingleton<GetConfigUsecase>(_GetConfig())
      ..registerSingleton<GetIntakeUsecase>(_GetIntake())
      ..registerSingleton<CacheManager>(_CacheManager())
      ..registerFactory<FavouriteToggleBloc>(
        () => FavouriteToggleBloc(favourites.get, favourites.toggle),
      )
      ..registerFactory<MealDetailBloc>(
        () => MealDetailBloc(
          _AddIntake(),
          _AddTrackedDay(),
          _GetKcalGoal(),
          _GetMacroGoal(),
          _GetTrackedDay(),
          _Products(),
          _SearchCache(),
        ),
      );
  });

  tearDown(getIt.reset);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> pump(
    WidgetTester tester,
    Widget screen, {
    bool? shown,
    bool usesKilojoules = false,
    EnergyUnit? energyUnit,
    EnergyMacrosVisibilityProvider? visibility,
    ShownNutrients? nutrients,
    TextScaler? textScaler,
  }) async {
    // Tall enough that every list builds all of its rows.
    tester.view.physicalSize = const Size(1080, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      appShowingEnergyAndMacros(
        screen,
        shown: shown,
        usesKilojoules: usesKilojoules,
        energyUnit: energyUnit,
        visibility: visibility,
        nutrients: nutrients,
        textScaler: textScaler,
      ),
    );
    await settle(tester);
  }

  Widget mealDetail() => Navigator(
    onGenerateRoute: (_) => MaterialPageRoute<void>(
      settings: RouteSettings(
        arguments: MealDetailScreenArguments(
          _food,
          IntakeTypeEntity.breakfast,
          _today,
          false,
        ),
      ),
      builder: (_) => const MealDetailScreen(),
    ),
  );

  Widget activityDetail([
    PhysicalActivityEntity activity =
        PhysicalActivityFixtures.moderateBicycling,
  ]) => Navigator(
    onGenerateRoute: (_) => MaterialPageRoute<void>(
      settings: RouteSettings(
        arguments: ActivityDetailScreenArguments(activity, _today),
      ),
      builder: (_) => const ActivityDetailScreen(),
    ),
  );

  final screens = <String, Widget Function()>{
    'Home': () => const Scaffold(body: HomePage()),
    'Diary': () => const Scaffold(body: DiaryPage()),
    'Trends': () => const Scaffold(body: TrendsPage()),
    'food detail': mealDetail,
    'activity detail': activityDetail,
  };
  // The safety card keeps its words and only loses its figure.
  final allowed = [
    l10nEn.lowKcalWarningTitle,
    l10nEn.lowKcalWarningBodyNoFigure,
  ];

  screens.forEach((name, screen) {
    for (final kilojoules in [false, true]) {
      final unit = kilojoules ? 'kJ' : 'kcal';

      testWidgets('$name in $unit says no energy, carbs or fat when off', (
        tester,
      ) async {
        await pump(tester, screen(), shown: false, usesKilojoules: kilojoules);

        expectNoEnergyOrMacros(tester, allowed: allowed);
        // It explains the calorie goal the total and the streak are rated by.
        expect(find.byType(DayRatingInfoButton), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('$name in $unit is unchanged when on', (tester) async {
        await pump(tester, screen(), shown: null, usesKilojoules: kilojoules);
        final before = shownStrings(tester);
        expectEnergyOrMacros(tester);

        await tester.pumpWidget(const SizedBox());
        await pump(tester, screen(), shown: true, usesKilojoules: kilojoules);

        expect(shownStrings(tester), before);
      });
    }

    testWidgets('$name shows everything again when switched back on', (
      tester,
    ) async {
      final visibility = EnergyMacrosVisibilityProvider(shown: true);
      addTearDown(visibility.dispose);
      await pump(tester, screen(), shown: null, visibility: visibility);
      final before = shownStrings(tester);

      visibility.update(const ShownNutrients.ofSwitch(false));
      await settle(tester);
      expectNoEnergyOrMacros(tester, allowed: allowed);

      visibility.update(const ShownNutrients());
      await settle(tester);
      expect(shownStrings(tester), before);
    });
  });

  for (final metric in ['macros', 'nutrients', 'water', 'weight']) {
    testWidgets('the Trends page of $metric says no energy, carbs or fat when '
        'off', (tester) async {
      await pump(tester, const Scaffold(body: TrendsPage()), shown: false);
      expect(trendsTile('calories'), findsNothing);

      await openTrendsTile(tester, metric);
      expectNoEnergyOrMacros(tester);
      if (metric == 'macros') {
        expect(find.text(l10nEn.proteinLabel), findsOneWidget);
      }
    });
  }

  for (final metric in ['calories', 'macros', 'nutrients']) {
    testWidgets('switching the setting off empties an open Trends page of '
        '$metric too', (tester) async {
      final visibility = EnergyMacrosVisibilityProvider(shown: true);
      addTearDown(visibility.dispose);
      await pump(
        tester,
        const Scaffold(body: TrendsPage()),
        shown: null,
        visibility: visibility,
      );
      await openTrendsTile(tester, metric);
      expectEnergyOrMacros(tester);

      visibility.update(const ShownNutrients.ofSwitch(false));
      await settle(tester);
      expectNoEnergyOrMacros(
        tester,
        // Only the page's own title is left of it.
        allowed: [if (metric == 'calories') l10nEn.trendsCaloriesLabel],
      );
    });
  }

  testWidgets('the Trends nutrient menu offers what is left, no carbs or fat', (
    tester,
  ) async {
    await pump(tester, const Scaffold(body: TrendsPage()), shown: false);
    await openTrendsTile(tester, 'nutrients');

    final menu = tester.widget<DropdownButton<TrendsNutrient>>(
      find.byType(DropdownButton<TrendsNutrient>),
    );
    expect([for (final item in menu.items!) item.value], [
      TrendsNutrient.fiber,
    ]);
  });

  testWidgets('Home keeps protein, water, minutes and the safety card', (
    tester,
  ) async {
    await pump(tester, const Scaffold(body: HomePage()), shown: false);

    final said = shownStrings(tester).join('\n');
    expect(said, contains(l10nEn.proteinLabel));
    expect(said, contains('750'));
    expect(said, contains('30 min'));
    expect(find.text('Granola'), findsNWidgets(2));
    expect(find.text(l10nEn.lowKcalWarningTitle), findsOneWidget);
    expect(find.text(l10nEn.lowKcalWarningBodyNoFigure), findsOneWidget);
    // The protein tile above has a goal too, so the card says which it means.
    expect(l10nEn.lowKcalWarningBodyNoFigure, contains('calorie goal'));
  });

  testWidgets('the Diary sort menu offers no hidden value and leaves the '
      'stored order alone', (tester) async {
    await pump(tester, const Scaffold(body: DiaryPage()), shown: false);

    await tester.tap(find.byIcon(Icons.sort_rounded).first);
    await settle(tester);

    expectNoEnergyOrMacros(tester, allowed: allowed);
    expect(find.byType(CheckedPopupMenuItem<DiarySortType>), findsWidgets);
    final bloc = getIt<CalendarDayBloc>() as _CalendarDayBloc;
    expect(bloc.sortPreferences, {'breakfast': DiarySortType.kcal.index});
  });

  testWidgets('food detail keeps sugar, saturated fat, fibre and protein', (
    tester,
  ) async {
    await pump(tester, mealDetail(), shown: false);

    for (final label in [
      l10nEn.sugarLabel,
      l10nEn.saturatedFatLabel,
      l10nEn.fiberLabel,
      l10nEn.proteinLabel,
    ]) {
      expect(find.textContaining(label), findsWidgets, reason: label);
    }
    // Not indented under the fat and carbohydrate rows that are gone.
    expect(find.text(l10nEn.saturatedFatLabel), findsOneWidget);
    expect(find.text(l10nEn.sugarLabel), findsOneWidget);
  });

  for (final shown in [true, false]) {
    testWidgets('activity templates ${shown ? 'show' : 'leave out'} their '
        'energy with the setting ${shown ? 'on' : 'off'}', (tester) async {
      // The "Save as template" row asserts on its own background in debug
      // builds, with or without this setting.
      final report = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exceptionAsString().contains('ListTile background')) return;
        report?.call(details);
      };
      try {
        await pump(
          tester,
          activityDetail(PhysicalActivityEntity.custom),
          shown: shown,
        );
        await tester.tap(find.byTooltip(l10nEn.customActivityPickFromTemplate));
        await settle(tester);
      } finally {
        FlutterError.onError = report;
      }

      expect(find.text('Climbing'), findsOneWidget);
      expect(find.textContaining('321'), shown ? findsWidgets : findsNothing);
    });
  }

  group('a choice for each nutrient', () {
    /// What gives each of them away on these screens. Totals, goals and the
    /// food's own value, without those that another one shares.
    final traces = {
      ShownNutrients.energyKey: RegExp(
        r'(?<![\d.,])(777|1554|1,554|1111|1,111|555|321|'
        r'3251|3,251|4648|4,648|903|1292|1,292)(?!\d)|'
        r'\b(kcal|kJ|Wh)\b|(?<!in )\bcalories\b(?! goal)',
        caseSensitive: false,
      ),
      ShownNutrients.carbsKey: RegExp(
        r'(?<!\d)(176|333)(?!\d)|\bcarb',
        caseSensitive: false,
      ),
      ShownNutrients.fatKey: RegExp(
        r'(?<!\d)(44|66)(?!\d)|(?<!saturated )\bfat\b',
        caseSensitive: false,
      ),
      ShownNutrients.proteinKey: RegExp(
        r'(?<!\d)99(?!\d)|\bprotein',
        caseSensitive: false,
      ),
    };

    Iterable<String> traced(WidgetTester tester, String key) =>
        shownStrings(tester)
            .map((s) => allowed.fold(s, (rest, a) => rest.replaceAll(a, '')))
            .where(traces[key]!.hasMatch);

    for (final name in ['Home', 'Diary', 'Trends', 'food detail']) {
      for (final hidden in ShownNutrients.macroKeys) {
        for (final unit in EnergyUnit.values) {
          testWidgets('$name in ${unit.name} without $hidden says all but '
              'that', (tester) async {
            await pump(
              tester,
              screens[name]!(),
              energyUnit: unit,
              nutrients: const ShownNutrients().withKey(hidden, shown: false),
            );

            for (final key in ShownNutrients.macroKeys) {
              expect(
                traced(tester, key),
                key == hidden ? isEmpty : isNotEmpty,
                reason: key,
              );
            }
            expect(tester.takeException(), isNull);
          });
        }
      }

      testWidgets('$name says none of them when nothing is chosen', (
        tester,
      ) async {
        await pump(
          tester,
          screens[name]!(),
          nutrients: ShownNutrients.read(const [], showEnergyAndMacros: true),
        );

        for (final key in ShownNutrients.macroKeys) {
          expect(traced(tester, key), isEmpty, reason: key);
        }
        expect(tester.takeException(), isNull);
      });
    }

    for (final metric in ['calories', 'macros']) {
      for (final hidden in ShownNutrients.macroKeys.skip(1)) {
        testWidgets('the Trends page of $metric without $hidden does not say '
            'it', (tester) async {
          await pump(
            tester,
            screens['Trends']!(),
            nutrients: const ShownNutrients().withKey(hidden, shown: false),
          );
          await openTrendsTile(tester, metric);
          for (final key in ShownNutrients.macroKeys.skip(1)) {
            expect(
              traced(tester, key),
              key == hidden ? isEmpty : isNotEmpty,
              reason: key,
            );
          }
        });
      }
    }

    testWidgets('Trends has no macros tile without a macro', (tester) async {
      await pump(
        tester,
        screens['Trends']!(),
        nutrients: const ShownNutrients(
          carbs: false,
          fat: false,
          protein: false,
        ),
      );
      expect(trendsTile('macros'), findsNothing);
      expect(trendsTile('calories'), findsOneWidget);
    });

    for (final scale in [1.0, 2.0, 3.0]) {
      testWidgets('everything fits on Home, in the Diary and in a food at '
          'text size $scale', (tester) async {
        final all = ShownNutrients(
          highlights: NutrientPanelKeys.all.toSet(),
        );
        for (final name in ['Home', 'Diary', 'food detail']) {
          await tester.pumpWidget(const SizedBox());
          await pump(
            tester,
            screens[name]!(),
            nutrients: all,
            textScaler: TextScaler.linear(scale),
          );
          expect(tester.takeException(), isNull, reason: name);
          expect(shownStrings(tester).join(), contains(l10nEn.fiberLabel));
        }
      });
    }

    testWidgets('Home adds a tile for each nutrient at a glance, with its '
        'name, amount and goal for a screen reader', (tester) async {
      final semantics = tester.ensureSemantics();
      await pump(
        tester,
        screens['Home']!(),
        nutrients: const ShownNutrients(highlights: {'saturated_fat', 'fiber'}),
      );

      for (final (key, label) in [
        ('fiber', 'fiber\n18/30 g'),
        ('saturated_fat', 'saturated fat\n14/20 g limit'),
      ]) {
        final node = find.semantics.byPredicate(
          (node) => node.identifier == 'home-nutrient-$key',
        );
        expect(node.evaluate().single.getSemanticsData().label, label);
      }
      semantics.dispose();
    });

    testWidgets('a nutrient at a glance is not on Home, in the Diary card or '
        'on top of a food unless chosen', (tester) async {
      await pump(tester, screens['Home']!(), nutrients: const ShownNutrients());
      expect(find.textContaining('18/30'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await pump(tester, screens['Diary']!(), nutrients: const ShownNutrients());
      expect(
        find.descendant(
          of: find.byType(MacroNutrientsView),
          matching: find.text(l10nEn.fiberLabel),
        ),
        findsNothing,
      );
      await tester.pumpWidget(const SizedBox());
      await pump(
        tester,
        screens['food detail']!(),
        nutrients: const ShownNutrients(),
      );
      expect(
        find.byType(MealDetailMacroNutrients),
        findsNWidgets(3),
      );
    });

    testWidgets('the Diary adds a ring, and a food says its amount', (
      tester,
    ) async {
      const nutrients = ShownNutrients(
        energy: false,
        carbs: false,
        fat: false,
        protein: false,
        highlights: {'fiber', 'calcium'},
      );
      await pump(tester, screens['Diary']!(), nutrients: nutrients);
      // Two foods of 100 g with 9 g each.
      expect(
        find.descendant(
          of: find.byType(MacroNutrientsView),
          matching: find.textContaining(RegExp(r'^18/\d+ g$')),
        ),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox());
      await pump(tester, screens['food detail']!(), nutrients: nutrients);
      final headline = tester
          .widgetList<MealDetailMacroNutrients>(
            find.byType(MealDetailMacroNutrients),
          )
          .map((w) => (w.typeString, w.value, w.unit));
      expect(headline, [
        (l10nEn.fiberLabel, 9, 'g'),
        // The food does not say, which is not the same as none.
        (l10nEn.calciumLabel, null, 'mg'),
      ]);
    });
  });
}
