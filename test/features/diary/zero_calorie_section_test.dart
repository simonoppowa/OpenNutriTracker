import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/hidden_recent_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/recipe_data_source.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_intakes_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intakes_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_user_activity_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/activity_vertial_list.dart';
import 'package:opennutritracker/core/presentation/widgets/share_qr_dialog.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/diary/diary_page.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/day_info_widget.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/diary_table_calendar.dart';
import 'package:opennutritracker/features/home/domain/entity/shared_meal_payload.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/home/presentation/widgets/intake_vertical_list.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../fixture/physical_activity_entity_fixtures.dart';
import '../../helpers/fake_hive_db_provider.dart';
import '../../helpers/hive_test_setup.dart';
import '../../helpers/test_l10n.dart';

/// Real storage that can refuse a write, as a full disk would.
class _Intakes extends IntakeDataSource {
  bool full = false;

  _Intakes(super.db);

  @override
  Future<void> upsertAllIntakes(List<IntakeDBO> intakeDBOList) async {
    if (full) throw StateError('disk full');
    await super.upsertAllIntakes(intakeDBOList);
  }
}

class _KcalGoal extends Fake implements GetKcalGoalUsecase {
  @override
  Future<double> getKcalGoal({
    dynamic userEntity,
    double? totalKcalActivitiesParam,
    double? kcalUserAdjustment,
    DateTime? day,
    bool applySchedule = true,
  }) async => 2000;
}

class _MacroGoal extends Fake implements GetMacroGoalUsecase {
  @override
  Future<double> getCarbsGoal(double totalCalorieGoal) async => 250;

  @override
  Future<double> getFatsGoal(double totalCalorieGoal) async => 70;

  @override
  Future<double> getProteinsGoal(double totalCalorieGoal) async => 100;
}

class _Products extends Fake implements ProductsRepository {}

class _Cache extends Fake implements RemoteSearchCacheDataSource {}

class _MealDetail extends Fake implements MealDetailBloc {}

class _ActivityDetail extends Fake implements ActivityDetailBloc {}

class _UpdateActivity extends Fake implements UpdateUserActivityUsecase {}

class _Home extends Fake implements HomeBloc {
  @override
  void add(HomeEvent event) {}
}

class _NoOtherProfiles extends Fake implements GetProfilesUsecase {
  @override
  List<ProfileEntity> getProfiles() => const [];
}

/// 100 g of a food with [kcal] kcal, unknown when null.
IntakeEntity _food(String name, {double? kcal = 0, double carbs = 0}) =>
    IntakeEntity(
      id: name,
      unit: 'g',
      amount: 100,
      type: IntakeTypeEntity.breakfast,
      meal: MealEntity(
        code: null,
        name: name,
        url: null,
        mealQuantity: '100',
        mealUnit: 'g',
        servingQuantity: 100,
        servingUnit: 'g',
        servingSize: null,
        nutriments: MealNutrimentsEntity(
          energyKcal100: kcal,
          carbohydrates100: carbs,
          fat100: 0,
          proteins100: 0,
          sugars100: null,
          saturatedFat100: null,
          fiber100: null,
        ),
        source: MealSourceEntity.custom,
      ),
      dateTime: DateTime(2026),
    );

/// The menu of a meal section, and its sort button, are there for the foods
/// in it, not for their calories. A breakfast of black coffee used to have
/// neither Copy, Delete all and Share meal nor the sort button.
void main() {
  final locator = GetIt.instance;
  var boxTag = 0;

  late Box<IntakeDBO> intakeBox;
  late Box<TrackedDayDBO> dayBox;
  late _Intakes intakes;
  late DateTime today;

  setUpAll(registerHiveAdaptersOnce);

  tearDown(() async => locator.reset());

  Future<Box<T>> openBox<T>(String name) =>
      Hive.openBox<T>('zero_kcal_${name}_${boxTag++}', bytes: Uint8List(0));

  DateTime dayAt(int offset) => DateUtils.addDaysToDate(today, offset);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// Opens the Diary on the day [offset] days from today, whose breakfast is
  /// [breakfast]. That day and today have 500 kcal on their rows.
  Future<void> openDiary(
    WidgetTester tester,
    List<IntakeEntity> breakfast, {
    int offset = -1,
    List<UserActivityEntity> activities = const [],
  }) async {
    intakeBox = await openBox<IntakeDBO>('intake');
    dayBox = await openBox<TrackedDayDBO>('day');
    final db = FakeHiveDBProvider(
      configBox: await openBox<ConfigDBO>('config'),
      intakeBox: intakeBox,
      trackedDayBox: dayBox,
      userActivityBox: await openBox<UserActivityDBO>('activity'),
    );
    final configDataSource = ConfigDataSource(db);
    await configDataSource.initializeConfig();
    intakes = _Intakes(db);
    final now = DateTime.now();
    today = DateTime(now.year, now.month, now.day);

    final intakeRepository = IntakeRepository(intakes);
    final activityRepository = UserActivityRepository(
      UserActivityDataSource(db),
    );
    final configRepository = ConfigRepository(configDataSource);
    final trackedDayRepository = TrackedDayRepository(TrackedDayDataSource(db));
    final recipeRepository = RecipeRepository(RecipeDataSource(db));

    for (final food in breakfast) {
      await intakeRepository.addIntake(
        IntakeEntity(
          id: food.id,
          unit: food.unit,
          amount: food.amount,
          type: food.type,
          meal: food.meal,
          dateTime: dayAt(offset),
        ),
      );
    }
    for (final activity in activities) {
      await activityRepository.addUserActivity(
        UserActivityEntity(
          activity.id,
          activity.duration,
          activity.burnedKcal,
          dayAt(offset),
          activity.physicalActivityEntity,
        ),
      );
    }
    for (final day in {dayAt(offset), today}) {
      await dayBox.put(
        day.toParsedDay(),
        TrackedDayDBO(
          day: day,
          calorieGoal: 2000,
          caloriesTracked: 500,
          carbsGoal: 250,
          carbsTracked: 50,
          fatGoal: 70,
          fatTracked: 20,
          proteinGoal: 100,
          proteinTracked: 30,
        ),
      );
    }

    final getConfig = GetConfigUsecase(configRepository);
    final getTrackedDay = GetTrackedDayUsecase(trackedDayRepository);
    final addTrackedDay = AddTrackedDayUsecase(trackedDayRepository);
    final getIntake = GetIntakeUsecase(
      intakeRepository,
      recipeRepository,
      HiddenRecentDataSource(db),
    );
    locator
      ..registerSingleton<RecipeRepository>(recipeRepository)
      ..registerSingleton<DiaryBloc>(
        DiaryBloc(getTrackedDay, getConfig, getIntake),
      )
      ..registerSingleton<CalendarDayBloc>(
        CalendarDayBloc(
          GetUserActivityUsecase(activityRepository),
          getIntake,
          DeleteIntakeUsecase(intakeRepository),
          DeleteUserActivityUsecase(activityRepository, configRepository),
          getTrackedDay,
          addTrackedDay,
          UpdateIntakeUsecase(intakeRepository),
          _UpdateActivity(),
          getConfig,
          AddConfigUsecase(configRepository),
          deleteIntakes: DeleteIntakesUsecase(
            intakeRepository,
            trackedDayRepository,
          ),
        ),
      )
      ..registerFactory<MealDetailBloc>(
        () => MealDetailBloc(
          AddIntakeUsecase(intakeRepository),
          addTrackedDay,
          _KcalGoal(),
          _MacroGoal(),
          getTrackedDay,
          _Products(),
          _Cache(),
          deleteIntake: DeleteIntakeUsecase(intakeRepository),
          addIntakes: AddIntakesUsecase(intakeRepository),
        ),
      )
      ..registerFactory<ActivityDetailBloc>(_ActivityDetail.new)
      ..registerSingleton<HomeBloc>(_Home())
      ..registerFactory<GetProfilesUsecase>(_NoOtherProfiles.new);

    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(),
        child: const MaterialApp(
          localizationsDelegates: [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: S.supportedLocales,
          home: Scaffold(body: DiaryPage()),
        ),
      ),
    );
    await settle(tester);
    if (offset != 0) {
      // As a tap in the calendar does: a swipe does not go past today.
      tester
          .widget<DiaryTableCalendar>(find.byType(DiaryTableCalendar))
          .onDateSelected(dayAt(offset), const {});
      await settle(tester);
    }
    expect(
      tester
          .widget<DayInfoWidget>(find.byType(DayInfoWidget))
          .breakfastIntake
          .map((food) => food.meal.name),
      breakfast.map((food) => food.meal.name),
      reason: 'the day under test is shown',
    );
  }

  Finder sortButtons() => find.bySemanticsIdentifier('diary-section-sort-menu');

  /// Opens the menu of Breakfast, the first meal section.
  Future<void> openMenu(WidgetTester tester) async {
    await tester.tap(find.bySemanticsIdentifier('intake-section-menu').first);
    await settle(tester);
  }

  Future<void> choose(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await settle(tester);
  }

  /// The entries of the open menu, top to bottom.
  List<String?> menuEntries(WidgetTester tester) => [
    for (final text in tester.widgetList<Text>(
      find.descendant(
        of: find.byWidgetPredicate((widget) => widget is PopupMenuItem),
        matching: find.byType(Text),
      ),
    ))
      text.data,
  ];

  List<String?> namesOn(DateTime day) => [
    for (final dbo in intakeBox.values)
      if (DateUtils.isSameDay(dbo.dateTime, day)) dbo.meal.name,
  ];

  List<double?> totalsOn(DateTime day) {
    final row = dayBox.get(day.toParsedDay())!;
    return [
      row.caloriesTracked,
      row.carbsTracked,
      row.fatTracked,
      row.proteinTracked,
    ];
  }

  final onFoods = [
    l10nEn.copyToOtherMealLabel,
    l10nEn.deleteAllLabel,
    l10nEn.diarySelectEntriesLabel,
    l10nEn.shareMealLabel,
    l10nEn.createRecipeTitle,
  ];
  final always = [l10nEn.importMealLabel, l10nEn.pasteCodeLabel];

  for (final (what, breakfast, offset, expected) in [
    (
      'only foods with 0 kcal',
      [_food('Coffee'), _food('Diet cola')],
      -1,
      [l10nEn.dialogCopyLabel, ...onFoods, ...always],
    ),
    (
      'foods with and without calories',
      [_food('Coffee'), _food('Toast', kcal: 200)],
      -1,
      [l10nEn.dialogCopyLabel, ...onFoods, ...always],
    ),
    (
      'only a food with unknown calories',
      [_food('Mystery', kcal: null)],
      -1,
      [l10nEn.dialogCopyLabel, ...onFoods, ...always],
    ),
    (
      'only a 0 kcal food planned for tomorrow',
      [_food('Coffee')],
      1,
      [l10nEn.dialogCopyLabel, ...onFoods, ...always],
    ),
    (
      'only a 0 kcal food today, which is not copied to today',
      [_food('Coffee')],
      0,
      [...onFoods, ...always],
    ),
    ('no food', <IntakeEntity>[], -1, always),
  ]) {
    testWidgets('the menu and sort button of a section with $what', (
      tester,
    ) async {
      await openDiary(tester, breakfast, offset: offset);

      expect(
        sortButtons(),
        breakfast.isEmpty ? findsNothing : findsOneWidget,
        reason: 'the other sections are empty',
      );
      await openMenu(tester);
      expect(menuEntries(tester), expected);
    });
  }

  for (final target in [null, 600.0]) {
    testWidgets('the header of a section with 0 kcal shows them, '
        '${target == null ? 'without' : 'with'} a target', (tester) async {
      locator
        ..registerFactory<MealDetailBloc>(_MealDetail.new)
        ..registerFactory<HomeBloc>(_Home.new);
      await tester.pumpWidget(
        ChangeNotifierProvider<EnergyUnitProvider>(
          create: (_) => EnergyUnitProvider(),
          child: MaterialApp(
            localizationsDelegates: const [S.delegate],
            supportedLocales: S.supportedLocales,
            home: Scaffold(
              body: IntakeVerticalList(
                day: DateTime(2026),
                title: 'Breakfast',
                listIcon: Icons.bakery_dining_outlined,
                addMealType: AddMealType.breakfastType,
                intakeList: [_food('Coffee')],
                usesImperialUnits: false,
                mealKcalTarget: target,
                onDeleteIntakeCallback: (_, _) {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final kcal = [
        for (final text in tester.widgetList<Text>(
          find.textContaining(l10nEn.kcalLabel),
        ))
          text.data,
      ];
      // The last one is the food's own row.
      expect(kcal, [
        target != null
            ? '0 / 600 ${l10nEn.kcalLabel}'
            : '0 ${l10nEn.kcalLabel}',
        '0 ${l10nEn.kcalLabel}',
      ]);
    });
  }

  testWidgets('Copy copies foods with 0 kcal, and again after a failed write', (
    tester,
  ) async {
    await openDiary(tester, [_food('Coffee'), _food('Diet cola')]);
    intakes.full = true;

    await openMenu(tester);
    await choose(tester, l10nEn.dialogCopyLabel);
    await choose(tester, l10nEn.dialogOKLabel);
    expect(namesOn(today), isEmpty);
    expect(find.text(l10nEn.infoIntakeNotSavedLabel), findsOneWidget);

    intakes.full = false;
    await openMenu(tester);
    await choose(tester, l10nEn.dialogCopyLabel);
    await choose(tester, l10nEn.dialogOKLabel);

    expect(namesOn(today), ['Coffee', 'Diet cola']);
    expect(namesOn(dayAt(-1)), ['Coffee', 'Diet cola']);
    expect(totalsOn(today), [500, 50, 20, 30]);
  });

  testWidgets('Delete all deletes foods with 0 and with unknown calories', (
    tester,
  ) async {
    await openDiary(tester, [_food('Coffee'), _food('Mystery', kcal: null)]);

    await openMenu(tester);
    await choose(tester, l10nEn.deleteAllLabel);
    await choose(tester, l10nEn.dialogCancelLabel);
    expect(intakeBox.values, hasLength(2));

    await openMenu(tester);
    await choose(tester, l10nEn.deleteAllLabel);
    await choose(tester, l10nEn.dialogOKLabel);

    expect(intakeBox.values, isEmpty);
    expect(totalsOn(dayAt(-1)), [500, 50, 20, 30]);
    expect(sortButtons(), findsNothing, reason: 'the section is empty now');
  });

  testWidgets('Share meal shares foods with 0 and with unknown calories', (
    tester,
  ) async {
    await openDiary(tester, [_food('Coffee'), _food('Mystery', kcal: null)]);

    await openMenu(tester);
    await choose(tester, l10nEn.shareMealLabel);

    final shared = SharedMealPayload.fromJsonString(
      tester.widget<ShareQrDialog>(find.byType(ShareQrDialog)).code,
    );
    expect(
      [for (final item in shared.items) (item.name, item.energyKcal100)],
      [('Coffee', 0), ('Mystery', null)],
    );
  });

  testWidgets('the sort button sorts foods with 0 kcal', (tester) async {
    await openDiary(tester, [
      _food('Coffee'),
      _food('Sweetened tea', carbs: 3),
    ]);
    double top(String name) => tester.getTopLeft(find.text(name)).dy;
    expect(top('Coffee'), lessThan(top('Sweetened tea')));

    await tester.tap(sortButtons());
    await settle(tester);
    await choose(tester, l10nEn.diarySortByCarbs);

    expect(top('Sweetened tea'), lessThan(top('Coffee')));
  });

  testWidgets('a section of activities that burned 0 kcal has Copy and Share', (
    tester,
  ) async {
    await openDiary(
      tester,
      const [],
      activities: [
        UserActivityEntity(
          'ride',
          30,
          0,
          DateTime(2026),
          PhysicalActivityFixtures.moderateBicycling,
        ),
      ],
    );

    await tester.tap(
      find.descendant(
        of: find.byType(ActivityVerticalList),
        matching: find.byIcon(Icons.more_vert),
      ),
    );
    await settle(tester);
    expect(menuEntries(tester), [
      l10nEn.dialogCopyLabel,
      l10nEn.shareActivityLabel,
      l10nEn.importActivityLabel,
    ]);
    await choose(tester, l10nEn.shareActivityLabel);
    expect(find.byType(ShareQrDialog), findsOneWidget);
  });
}
