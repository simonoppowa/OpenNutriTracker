import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/hidden_recent_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/recipe_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intakes_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_user_activity_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/activity_card.dart';
import 'package:opennutritracker/core/presentation/widgets/delete_dialog.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/diary/diary_page.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/day_info_widget.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/diary_selection_bar.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/home/presentation/widgets/intake_vertical_list.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../fixture/physical_activity_entity_fixtures.dart';
import '../../fixture/user_entity_fixtures.dart';
import '../../helpers/fake_hive_db_provider.dart';
import '../../helpers/hive_test_setup.dart';
import '../../helpers/test_l10n.dart';

/// #1317: deleting an entry from a past Diary day changes that day's row.
///
/// The Diary's delete handlers used to fall back to `DateTime.now()` when
/// the selected day had no tracked-day row, so deleting a past day's food
/// debited today's row and deleting its activity lowered today's goal.
/// These drive the delete through the page itself — swipe back a day,
/// long-press the entry, confirm — and check which row changed.
class _FakeMealDetailBloc extends Fake implements MealDetailBloc {
  _FakeMealDetailBloc([this.outcome]);

  /// How a copy ends; stored when null.
  final Future<bool> Function()? outcome;

  @override
  Future<bool> addIntake(
    BuildContext context,
    String unit,
    String amountText,
    IntakeTypeEntity type,
    MealEntity meal,
    DateTime day,
  ) async => await outcome?.call() ?? true;
}

class _FakeActivityDetailBloc extends Fake implements ActivityDetailBloc {
  _FakeActivityDetailBloc([this.outcome]);

  /// What the copies said their health store had reported.
  final reported = <double?>[];

  /// How a copy ends; stored when null.
  final Future<bool> Function()? outcome;

  @override
  Future<bool> persistActivity(
    String quantityText,
    double totalKcalBurned,
    PhysicalActivityEntity activityEntity,
    DateTime day, {
    double? sourceReportedKcal,
  }) async {
    reported.add(sourceReportedKcal);
    return await outcome?.call() ?? true;
  }

  @override
  Future<bool> copyActivities(
    List<UserActivityEntity> activities,
    DateTime day,
  ) async {
    reported.addAll(activities.map((activity) => activity.sourceReportedKcal));
    return await outcome?.call() ?? true;
  }
}

/// Reads the profile's weight only once [_gate] opens.
class _SlowGetUser extends Fake implements GetUserUsecase {
  _SlowGetUser(this._gate);

  final Future<void> _gate;

  @override
  Future<UserEntity> getUserData() async {
    await _gate;
    return UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
  }
}

class _FakeHomeBloc extends Fake implements HomeBloc {
  @override
  void add(HomeEvent event) {}
}

class _FakeUpdateActivity extends Fake implements UpdateUserActivityUsecase {}

/// Fails to delete the entries in [undeletable], as a full or damaged store
/// would.
class _FailingIntakeDataSource extends IntakeDataSource {
  final Set<String> undeletable;

  _FailingIntakeDataSource(super.hive, this.undeletable);

  @override
  Future<void> deleteIntakeFromId(String intakeId) {
    if (undeletable.contains(intakeId)) throw StateError('no space left');
    return super.deleteIntakeFromId(intakeId);
  }
}

class _SingleProfile implements GetProfilesUsecase {
  static final _profile = ProfileEntity(
    id: 'p1',
    name: 'Me',
    createdAt: DateTime(2026, 1, 1),
    boxSuffix: '',
  );

  @override
  List<ProfileEntity> getProfiles() => [_profile];

  @override
  String get activeProfileId => 'p1';

  @override
  ProfileEntity? getActiveProfile() => _profile;
}

/// 200 kcal per 100 g.
final _meal = _mealNamed('Toast');

MealEntity _mealNamed(String name) => MealEntity(
  code: null,
  name: name,
  url: null,
  mealQuantity: '100',
  mealUnit: 'g',
  servingQuantity: 100,
  servingUnit: 'g',
  servingSize: null,
  nutriments: MealNutrimentsEntity(
    energyKcal100: 200,
    carbohydrates100: 40,
    fat100: 2,
    proteins100: 6,
    sugars100: null,
    saturatedFat100: null,
    fiber100: null,
  ),
  source: MealSourceEntity.custom,
);

TrackedDayDBO _row(DateTime day, {required double goal, double kcal = 0}) =>
    TrackedDayDBO(
      day: day,
      calorieGoal: goal,
      caloriesTracked: kcal,
      carbsGoal: 250,
      carbsTracked: kcal / 5,
      fatGoal: 70,
      fatTracked: kcal / 100,
      proteinGoal: 100,
      proteinTracked: kcal * 3 / 100,
    );

void main() {
  final locator = GetIt.instance;
  var boxTag = 0;

  late Box<TrackedDayDBO> trackedDayBox;
  late Box<IntakeDBO> intakeBox;
  late Box<UserActivityDBO> activityBox;
  late DateTime today;
  late DateTime yesterday;

  setUpAll(registerHiveAdaptersOnce);

  tearDown(() async {
    await locator.reset();
  });

  /// Opens in-memory boxes, so every write completes within a pump, and
  /// registers what the page resolves through the locator. Yesterday
  /// lists a 200 kcal toast and a 150 kcal ride; today has a row of its
  /// own holding 500 kcal against a 2000 kcal goal.
  Future<void> setUpDiary({
    required bool yesterdayHasRow,
    bool entriesToday = false,
    List<IntakeEntity> Function(DateTime day)? moreEntries,
    Set<String> undeletable = const {},
    List<IntakeTypeEntity>? meals,
  }) async {
    final tag = boxTag++;
    final configBox = await Hive.openBox<ConfigDBO>(
      'diary_delete_config_$tag',
      bytes: Uint8List(0),
    );
    intakeBox = await Hive.openBox<IntakeDBO>(
      'diary_delete_intake_$tag',
      bytes: Uint8List(0),
    );
    trackedDayBox = await Hive.openBox<TrackedDayDBO>(
      'diary_delete_day_$tag',
      bytes: Uint8List(0),
    );
    activityBox = await Hive.openBox<UserActivityDBO>(
      'diary_delete_act_$tag',
      bytes: Uint8List(0),
    );
    final db = FakeHiveDBProvider(
      customMealBox: await Hive.openBox<MealDBO>(
        'diary_delete_meals_$tag',
        bytes: Uint8List(0),
      ),
      configBox: configBox,
      intakeBox: intakeBox,
      trackedDayBox: trackedDayBox,
      userActivityBox: activityBox,
    );
    final configDataSource = ConfigDataSource(db);
    await configDataSource.initializeConfig();
    if (meals != null) await configDataSource.setConfigMeals(meals);

    final now = DateTime.now();
    today = DateTime(now.year, now.month, now.day);
    yesterday = DateUtils.addDaysToDate(today, -1);

    final intakeRepository = IntakeRepository(
      _FailingIntakeDataSource(db, undeletable),
    );
    final activityRepository = UserActivityRepository(
      UserActivityDataSource(db),
    );
    final configRepository = ConfigRepository(configDataSource);
    final trackedDayRepository = TrackedDayRepository(TrackedDayDataSource(db));

    await intakeRepository.addIntake(
      IntakeEntity(
        id: 'toast',
        unit: 'g',
        amount: 100,
        type: IntakeTypeEntity.breakfast,
        meal: _meal,
        dateTime: entriesToday ? today : yesterday,
      ),
    );
    for (final entry
        in moreEntries?.call(entriesToday ? today : yesterday) ??
            const <IntakeEntity>[]) {
      await intakeRepository.addIntake(entry);
    }
    await activityRepository.addUserActivity(
      UserActivityEntity(
        'ride',
        30,
        150,
        entriesToday ? today : yesterday,
        PhysicalActivityFixtures.moderateBicycling,
      ),
    );
    await trackedDayBox.put(
      today.toParsedDay(),
      _row(today, goal: 2000, kcal: 500),
    );
    if (yesterdayHasRow) {
      await trackedDayBox.put(
        yesterday.toParsedDay(),
        _row(yesterday, goal: 2150, kcal: 200),
      );
    }

    final getConfig = GetConfigUsecase(configRepository);
    final getTrackedDay = GetTrackedDayUsecase(trackedDayRepository);
    final getIntake = GetIntakeUsecase(
      intakeRepository,
      RecipeRepository(RecipeDataSource(db)),
      HiddenRecentDataSource(db),
    );
    locator
      ..registerSingleton<CustomMealDataSource>(CustomMealDataSource(db))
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
          AddTrackedDayUsecase(trackedDayRepository),
          UpdateIntakeUsecase(intakeRepository),
          _FakeUpdateActivity(),
          getConfig,
          AddConfigUsecase(configRepository),
          deleteIntakes: DeleteIntakesUsecase(
            intakeRepository,
            trackedDayRepository,
          ),
        ),
      )
      ..registerFactory<MealDetailBloc>(_FakeMealDetailBloc.new)
      ..registerFactory<ActivityDetailBloc>(() => _FakeActivityDetailBloc())
      ..registerSingleton<HomeBloc>(_FakeHomeBloc())
      ..registerFactory<GetProfilesUsecase>(_SingleProfile.new);
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> pumpDiary(WidgetTester tester) async {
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
  }

  /// Pumps the Diary on today, then swipes the day's detail back to
  /// yesterday, as a user would.
  Future<void> openYesterday(WidgetTester tester) async {
    await pumpDiary(tester);
    expect(find.text('Toast'), findsNothing, reason: 'today lists nothing');

    await tester.fling(find.byType(DayInfoWidget), const Offset(400, 0), 1500);
    await settle(tester);
    expect(find.text('Toast'), findsOneWidget);
  }

  Future<void> deleteToast(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Toast'));
    await tester.longPress(find.text('Toast'));
    await settle(tester);
    await tester.tap(find.text(l10nEn.dialogDeleteLabel.toUpperCase()));
    await settle(tester);
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await settle(tester);
  }

  Future<void> deleteRide(WidgetTester tester) async {
    await tester.ensureVisible(find.byType(ActivityCard));
    await tester.longPress(find.byType(ActivityCard));
    await settle(tester);
    await tester.tap(find.text(l10nEn.dialogDeleteLabel.toUpperCase()));
    await settle(tester);
  }

  TrackedDayDBO? rowOf(DateTime day) => trackedDayBox.get(day.toParsedDay());

  // A local midnight reads as 7 am after a flight from Berlin to Tokyo, and
  // is 1 am where the clocks skip midnight, as in Cairo on this 24 April.
  // The card would show that as the time of the food (#1218).
  testWidgets('today and a day swiped to are UTC day labels for a food added '
      'there', (tester) async {
    DayBoundaryCalc.clock = () => DateTime(2026, 4, 25, 12);
    addTearDown(() => DayBoundaryCalc.clock = DateTime.now);
    await setUpDiary(yesterdayHasRow: false);
    await pumpDiary(tester);

    Set<DateTime> sectionDays() => tester
        .widgetList<IntakeVerticalList>(find.byType(IntakeVerticalList))
        .map((section) => section.day)
        .toSet();
    expect(sectionDays(), {DateTime.utc(2026, 4, 25)});

    await tester.fling(find.byType(DayInfoWidget), const Offset(400, 0), 1500);
    await settle(tester);
    expect(sectionDays(), {DateTime.utc(2026, 4, 24)});
  });

  testWidgets('food menu on a past day cancels then deletes only that intake '
      'and refreshes totals', (tester) async {
    await setUpDiary(yesterdayHasRow: true);
    await intakeBox.put(
      'sibling',
      IntakeDBO.fromIntakeEntity(
        IntakeEntity(
          id: 'sibling',
          unit: 'g',
          amount: 50,
          type: IntakeTypeEntity.breakfast,
          meal: _meal,
          dateTime: yesterday,
        ),
      ),
    );
    await trackedDayBox.put(
      yesterday.toParsedDay(),
      _row(yesterday, goal: 2150, kcal: 300),
    );
    await pumpDiary(tester);
    await tester.fling(find.byType(DayInfoWidget), const Offset(400, 0), 1500);
    await settle(tester);
    expect(find.text('Toast'), findsNWidgets(2));

    Future<void> openDelete() async {
      final menu = find.descendant(
        of: find.byKey(const ValueKey('toast')),
        matching: find.bySemanticsIdentifier('intake-item-menu'),
      );
      await tester.ensureVisible(menu);
      await tester.tap(menu);
      await settle(tester);
      await tester.tap(find.text('Delete'));
      await settle(tester);
      expect(find.text(l10nEn.deleteTimeDialogTitle), findsOneWidget);
      expect(find.text(l10nEn.copyOrDeleteTimeDialogTitle), findsNothing);
    }

    await openDelete();
    await tester.tap(find.text(l10nEn.dialogCancelLabel));
    await settle(tester);
    expect(
      intakeBox.values.map((entry) => entry.id),
      unorderedEquals(['toast', 'sibling']),
    );
    expect(rowOf(yesterday)!.caloriesTracked, 300);

    await openDelete();
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await settle(tester);
    expect(intakeBox.values.single.id, 'sibling');
    expect(find.text('Toast'), findsOneWidget);
    expect(find.byKey(const ValueKey('toast')), findsNothing);
    final row = rowOf(yesterday)!;
    expect(row.caloriesTracked, 100);
    expect(row.carbsTracked, 20);
    expect(row.fatTracked, 1);
    expect(row.proteinTracked, 3);
    expect(rowOf(today)!.caloriesTracked, 500);
    expect(find.text('100/2150 ${l10nEn.kcalLabel}'), findsOneWidget);
  });

  testWidgets('deleting a past day\'s entries changes only that day\'s row', (
    tester,
  ) async {
    await setUpDiary(yesterdayHasRow: true);
    await openYesterday(tester);

    await deleteToast(tester);
    expect(intakeBox.isEmpty, isTrue);
    expect(rowOf(yesterday)!.caloriesTracked, 0);
    expect(rowOf(today)!.caloriesTracked, 500);

    await deleteRide(tester);
    expect(activityBox.isEmpty, isTrue);
    expect(rowOf(yesterday)!.calorieGoal, 2000);
    expect(rowOf(today)!.calorieGoal, 2000);
    expect(rowOf(today)!.caloriesTracked, 500);
  });

  testWidgets('deleting the entries of a past day without a row leaves '
      'today\'s row alone', (tester) async {
    await setUpDiary(yesterdayHasRow: false);
    await openYesterday(tester);

    await deleteToast(tester);
    expect(intakeBox.isEmpty, isTrue);
    expect(rowOf(today)!.caloriesTracked, 500, reason: 'was debited to 300');

    await deleteRide(tester);
    expect(activityBox.isEmpty, isTrue);
    expect(rowOf(today)!.calorieGoal, 2000, reason: 'was lowered to 1850');
    expect(rowOf(yesterday), isNull);
  });

  testWidgets('the edit dialog\'s Delete asks, then deletes on the entry\'s '
      'day', (tester) async {
    await setUpDiary(yesterdayHasRow: true);
    await openYesterday(tester);

    await tester.tap(find.text('Toast'));
    await settle(tester);
    await tester.tap(find.bySemanticsIdentifier('edit-item-delete'));
    await settle(tester);
    expect(find.byType(DeleteDialog), findsOneWidget);
    await tester.tap(find.text(l10nEn.dialogCancelLabel));
    await settle(tester);
    expect(intakeBox.length, 1, reason: 'Cancel keeps the entry');

    await tester.tap(find.text('Toast'));
    await settle(tester);
    await tester.tap(find.bySemanticsIdentifier('edit-item-delete'));
    await settle(tester);
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await settle(tester);

    expect(intakeBox.isEmpty, isTrue);
    expect(rowOf(yesterday)!.caloriesTracked, 0);
    expect(rowOf(today)!.caloriesTracked, 500);
  });

  testWidgets('the edit dialog\'s Delete still asks when the day was reloaded '
      'behind it', (tester) async {
    await setUpDiary(yesterdayHasRow: true);
    await openYesterday(tester);
    await tester.tap(find.text('Toast'));
    await settle(tester);

    // What coming back to the app does: the tapped card is gone for a frame.
    final calendarDayBloc = locator<CalendarDayBloc>();
    calendarDayBloc.emit(CalendarDayLoading());
    await tester.pump();
    await tester.pump();
    expect(find.text('Toast', skipOffstage: false), findsNothing);
    calendarDayBloc.add(LoadCalendarDayEvent(yesterday));
    await settle(tester);
    await tester.tap(find.bySemanticsIdentifier('edit-item-delete'));
    await settle(tester);

    expect(find.byType(DeleteDialog), findsOneWidget);
  });

  testWidgets('an amount changed in servings is stored in grams, with the '
      'unit, and the day\'s row follows (#1637)', (tester) async {
    await setUpDiary(yesterdayHasRow: true);
    await openYesterday(tester);

    await tester.tap(find.text('Toast'));
    await settle(tester);
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await settle(tester);
    await tester.tap(find.text('Serving (100 g)').last);
    await settle(tester);
    await tester.enterText(find.byType(TextFormField), '1.5');
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await settle(tester);

    expect(intakeBox.values.single.amount, 150);
    expect(intakeBox.values.single.unit, 'serving');
    expect(rowOf(yesterday)!.caloriesTracked, 300);
    expect(rowOf(today)!.caloriesTracked, 500);

    await tester.tap(find.text('Toast'));
    await settle(tester);
    expect(find.text('1.5'), findsOneWidget, reason: 'reopens in servings');
  });

  group('#1360: "today" moving on while a dialog is open', () {
    late DateTime tomorrow;

    /// Opens the Diary on today, which lists the toast and the ride.
    Future<void> openToday(WidgetTester tester) async {
      await setUpDiary(yesterdayHasRow: false, entriesToday: true);
      tomorrow = DateUtils.addDaysToDate(today, 1);
      addTearDown(() => DayBoundaryCalc.clock = DateTime.now);
      await pumpDiary(tester);
      expect(find.text('Toast'), findsOneWidget);
    }

    /// Midnight passes and the Diary reloads, as a resume does: it
    /// follows "today" on to tomorrow, which lists nothing.
    Future<void> passMidnight(WidgetTester tester) async {
      DayBoundaryCalc.clock = () =>
          DateTime(tomorrow.year, tomorrow.month, tomorrow.day, 0, 30);
      locator<DiaryBloc>().add(const LoadDiaryYearEvent());
      await settle(tester);
      expect(find.text('Toast'), findsNothing, reason: 'followed today');
    }

    testWidgets('an edit adjusts the row of the day the entry is on', (
      tester,
    ) async {
      await openToday(tester);

      await tester.tap(find.text('Toast'));
      await settle(tester);
      await tester.enterText(find.byType(TextFormField), '50');
      await passMidnight(tester);
      await tester.tap(find.text(l10nEn.dialogOKLabel));
      await settle(tester);

      expect(intakeBox.values.single.amount, 50);
      expect(rowOf(today)!.caloriesTracked, 400, reason: 'was left at 500');
      expect(rowOf(tomorrow), isNull);
    });

    for (final useMenu in [false, true]) {
      testWidgets(
        'a ${useMenu ? 'food menu' : 'long-press'} delete stays bound '
        'to its day during confirmation',
        (tester) async {
          await openToday(tester);

          if (useMenu) {
            await tester.tap(find.bySemanticsIdentifier('intake-item-menu'));
            await settle(tester);
            await tester.tap(find.text('Delete'));
          } else {
            await tester.longPress(find.text('Toast'));
          }
          await settle(tester);
          await passMidnight(tester);
          await tester.tap(find.text(l10nEn.dialogOKLabel));
          await settle(tester);

          expect(intakeBox.isEmpty, isTrue);
          expect(rowOf(today)!.caloriesTracked, 300, reason: 'was left at 500');
          expect(rowOf(tomorrow), isNull);
        },
      );
    }

    testWidgets('an activity delete lowers the goal of its own day', (
      tester,
    ) async {
      await openToday(tester);

      await tester.ensureVisible(find.byType(ActivityCard));
      await tester.longPress(find.byType(ActivityCard));
      await settle(tester);
      await passMidnight(tester);
      await tester.tap(find.text(l10nEn.dialogOKLabel));
      await settle(tester);

      expect(activityBox.isEmpty, isTrue);
      expect(rowOf(today)!.calorieGoal, 1850, reason: 'was left at 2000');
      expect(rowOf(tomorrow), isNull);
    });
  });

  group('#546: deleting several entries with one confirmation', () {
    /// Next to the 200 kcal toast: 100 kcal of soup at lunch and 50 kcal of
    /// nuts as a snack.
    List<IntakeEntity> soupAndNuts(DateTime day) => [
      for (final (id, name, amount, type) in [
        ('soup', 'Soup', 50.0, IntakeTypeEntity.lunch),
        ('nuts', 'Nuts', 25.0, IntakeTypeEntity.snack),
      ])
        IntakeEntity(
          id: id,
          unit: 'g',
          amount: amount,
          type: type,
          meal: _mealNamed(name),
          dateTime: day,
        ),
    ];

    final deleteButton = find.byTooltip(l10nEn.dialogDeleteLabel);
    final dialog = find.byType(AlertDialog);

    Future<void> startSelecting(WidgetTester tester) async {
      final menu = find.descendant(
        of: find.bySemanticsIdentifier('intake-section-menu').first,
        matching: find.byIcon(Icons.more_vert_rounded),
      );
      await tester.ensureVisible(menu);
      await tester.tap(menu);
      await settle(tester);
      await tester.tap(find.text(l10nEn.diarySelectEntriesLabel));
      await settle(tester);
    }

    Future<void> tapText(WidgetTester tester, String text) async {
      await tester.ensureVisible(find.text(text));
      await tester.tap(find.text(text));
      await settle(tester);
    }

    Future<void> confirmDelete(WidgetTester tester) async {
      await tester.tap(deleteButton);
      await settle(tester);
      await tester.tap(
        find.descendant(of: dialog, matching: find.byType(FilledButton)),
      );
      await settle(tester);
    }

    Iterable<String> storedIds() => intakeBox.values.map((dbo) => dbo.id);

    testWidgets('deletes the selected ones and lowers only their day', (
      tester,
    ) async {
      await setUpDiary(yesterdayHasRow: true, moreEntries: soupAndNuts);
      await openYesterday(tester);
      await trackedDayBox.put(
        yesterday.toParsedDay(),
        _row(yesterday, goal: 2150, kcal: 350),
      );

      await startSelecting(tester);
      expect(find.text(l10nEn.selectionCountLabel(0)), findsOneWidget);
      await tester.tap(deleteButton);
      await settle(tester);
      expect(dialog, findsNothing, reason: 'nothing is selected');

      await tapText(tester, 'Toast');
      await tapText(tester, 'Soup');
      await tapText(tester, 'Nuts');
      await tapText(tester, 'Nuts');
      expect(find.text(l10nEn.selectionCountLabel(2)), findsOneWidget);
      await confirmDelete(tester);

      expect(storedIds(), ['nuts']);
      final row = rowOf(yesterday)!;
      expect(row.caloriesTracked, 50);
      expect(row.carbsTracked, closeTo(10, 1e-9));
      expect(row.fatTracked, closeTo(0.5, 1e-9));
      expect(row.proteinTracked, closeTo(1.5, 1e-9));
      expect(rowOf(today)!.caloriesTracked, 500);
      expect(find.text(l10nEn.diaryEntriesDeletedSnackbar(2)), findsOneWidget);
      expect(find.byType(DiarySelectionBar), findsNothing);
      expect(find.byType(Checkbox), findsNothing);
    });

    testWidgets('an entry of an extra meal is selected and deleted like the '
        'others (#1562)', (tester) async {
      await setUpDiary(
        yesterdayHasRow: true,
        meals: [IntakeTypeEntity.extra('Supper'), ...IntakeTypeEntity.values],
        moreEntries: (day) => [
          IntakeEntity(
            id: 'soup',
            unit: 'g',
            amount: 50,
            type: IntakeTypeEntity.extra('Supper'),
            meal: _mealNamed('Soup'),
            dateTime: day,
          ),
        ],
      );
      await openYesterday(tester);
      await trackedDayBox.put(
        yesterday.toParsedDay(),
        _row(yesterday, goal: 2150, kcal: 300),
      );

      expect(
        tester.getTopLeft(find.text('Supper')).dy,
        lessThan(tester.getTopLeft(find.text(l10nEn.breakfastLabel)).dy),
        reason: 'in the order of the settings',
      );

      await startSelecting(tester);
      await tapText(tester, 'Soup');
      expect(find.text(l10nEn.selectionCountLabel(1)), findsOneWidget);
      await confirmDelete(tester);

      expect(storedIds(), isNot(contains('soup')));
      expect(rowOf(yesterday)!.caloriesTracked, 200);
      expect(find.byType(DiarySelectionBar), findsNothing);
    });

    testWidgets('one that fails keeps the others going and stays selected', (
      tester,
    ) async {
      final undeletable = {'soup'};
      await setUpDiary(
        yesterdayHasRow: true,
        moreEntries: soupAndNuts,
        undeletable: undeletable,
      );
      await openYesterday(tester);
      await trackedDayBox.put(
        yesterday.toParsedDay(),
        _row(yesterday, goal: 2150, kcal: 350),
      );

      await startSelecting(tester);
      await tester.tap(find.byIcon(Icons.select_all_rounded));
      await settle(tester);
      await confirmDelete(tester);

      expect(storedIds(), ['soup']);
      expect(rowOf(yesterday)!.caloriesTracked, 100);
      expect(
        find.text(l10nEn.diaryEntriesPartlyDeletedSnackbar(2, 3)),
        findsOneWidget,
      );
      expect(find.text(l10nEn.selectionCountLabel(1)), findsOneWidget);

      undeletable.clear();
      await confirmDelete(tester);
      expect(storedIds(), isEmpty);
      expect(rowOf(yesterday)!.caloriesTracked, 0);
    });

    testWidgets('cancelling the question deletes nothing', (tester) async {
      await setUpDiary(yesterdayHasRow: true, moreEntries: soupAndNuts);
      await openYesterday(tester);
      await startSelecting(tester);
      await tapText(tester, 'Toast');
      await tester.tap(deleteButton);
      await settle(tester);
      await tester.tap(
        find.descendant(of: dialog, matching: find.byType(TextButton)).first,
      );
      await settle(tester);

      expect(storedIds(), hasLength(3));
      expect(rowOf(yesterday)!.caloriesTracked, 200);
      expect(find.text(l10nEn.selectionCountLabel(1)), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close_rounded));
      await settle(tester);
      expect(find.byType(DiarySelectionBar), findsNothing);
    });

    testWidgets('midnight while the question is open: the day the entries '
        'are on is lowered, and the new day starts unselected', (tester) async {
      await setUpDiary(
        yesterdayHasRow: false,
        entriesToday: true,
        moreEntries: soupAndNuts,
      );
      addTearDown(() => DayBoundaryCalc.clock = DateTime.now);
      await pumpDiary(tester);
      await startSelecting(tester);
      await tapText(tester, 'Toast');
      await tapText(tester, 'Soup');
      await tester.tap(deleteButton);
      await settle(tester);

      final tomorrow = DateUtils.addDaysToDate(today, 1);
      DayBoundaryCalc.clock = () =>
          DateTime(tomorrow.year, tomorrow.month, tomorrow.day, 0, 30);
      locator<DiaryBloc>().add(const LoadDiaryYearEvent());
      await settle(tester);
      expect(find.byType(DiarySelectionBar), findsNothing);
      await tester.tap(
        find.descendant(of: dialog, matching: find.byType(FilledButton)),
      );
      await settle(tester);

      expect(storedIds(), ['nuts']);
      expect(rowOf(today)!.caloriesTracked, 200);
      expect(rowOf(tomorrow), isNull);
    });

    testWidgets('fits a narrow screen with large text', (tester) async {
      await setUpDiary(yesterdayHasRow: true, moreEntries: soupAndNuts);
      // The activity card overflows at this size on its own.
      await activityBox.clear();
      await openYesterday(tester);
      await startSelecting(tester);
      tester.view.physicalSize = const Size(320, 4000);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await settle(tester);

      expect(find.byType(DiarySelectionBar), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('entries that are gone count, even if the row cannot be '
        'saved', () async {
      await setUpDiary(yesterdayHasRow: true, moreEntries: soupAndNuts);
      await trackedDayBox.close();

      final deleted = await locator<CalendarDayBloc>().deleteIntakeItems(
        soupAndNuts(yesterday),
        yesterday,
      );

      expect(deleted, (deleted: 2, left: 0));
      expect(storedIds(), ['toast']);
    });

    testWidgets('an entry that went with its saved meal in the meantime is '
        'not taken off the day again', (tester) async {
      await setUpDiary(yesterdayHasRow: true, moreEntries: soupAndNuts);
      await openYesterday(tester);
      await startSelecting(tester);
      await tapText(tester, 'Toast');
      await tapText(tester, 'Soup');
      // The Diary still lists the soup; the row no longer holds it.
      await intakeBox.values.singleWhere((dbo) => dbo.id == 'soup').delete();
      await trackedDayBox.put(
        yesterday.toParsedDay(),
        _row(yesterday, goal: 2150, kcal: 250),
      );
      await confirmDelete(tester);

      expect(storedIds(), ['nuts']);
      expect(rowOf(yesterday)!.caloriesTracked, 50);
      expect(find.text(l10nEn.diaryEntriesDeletedSnackbar(1)), findsOneWidget);
    });

    test('copies that share an id go together and all count (#1357)', () async {
      List<IntakeEntity> twoSoups(DateTime day) => [
        soupAndNuts(day).first,
        soupAndNuts(day).first,
      ];
      await setUpDiary(yesterdayHasRow: true, moreEntries: twoSoups);
      await trackedDayBox.put(
        yesterday.toParsedDay(),
        _row(yesterday, goal: 2150, kcal: 400),
      );

      final result = await locator<CalendarDayBloc>().deleteIntakeItems(
        twoSoups(yesterday),
        yesterday,
      );

      expect(result, (deleted: 2, left: 0));
      expect(storedIds(), ['toast']);
      expect(rowOf(yesterday)!.caloriesTracked, 200);
    });

    test('a profile switch that comes first keeps every entry', () async {
      await setUpDiary(yesterdayHasRow: true, moreEntries: soupAndNuts);
      final switching = withProfileSwitchLock(() async {});

      final deleted = await locator<CalendarDayBloc>().deleteIntakeItems(
        soupAndNuts(yesterday),
        yesterday,
      );
      await switching;

      expect(deleted, (deleted: 0, left: 2));
      expect(storedIds(), hasLength(3));
      expect(rowOf(yesterday)!.caloriesTracked, 200);
    });
  });

  UserActivityEntity customActivity() => UserActivityEntity(
    'custom',
    0,
    150,
    yesterday,
    const PhysicalActivityEntity(
      PhysicalActivityEntity.customCode,
      'Yoga',
      '',
      0,
      [],
      PhysicalActivityTypeEntity.sport,
    ),
    userKcal: 150,
  );

  for (final (what, outcome, message) in [
    (
      'a profile switch dropped',
      () async => false,
      l10nEn.infoIntakeProfileChangedLabel,
    ),
    (
      'that failed',
      () async => throw StateError('disk full'),
      l10nEn.infoIntakeNotSavedLabel,
    ),
  ]) {
    testWidgets('a copy to today $what says so', (tester) async {
      await setUpDiary(yesterdayHasRow: true);
      locator.unregister<MealDetailBloc>();
      locator.registerFactory<MealDetailBloc>(
        () => _FakeMealDetailBloc(outcome),
      );
      await openYesterday(tester);
      var reloads = 0;
      final subscription = locator<DiaryBloc>().stream.listen((state) {
        if (state is DiaryLoadedState) reloads++;
      });
      addTearDown(subscription.cancel);
      final day = tester.widget<DayInfoWidget>(find.byType(DayInfoWidget));

      day.onCopyIntake(day.breakfastIntake.single, null, null);
      await tester.pump();
      await tester.pump();

      expect(find.text(message), findsOneWidget);
      expect(reloads, 0);
    });

    testWidgets('a copied activity $what says so', (tester) async {
      await setUpDiary(yesterdayHasRow: true);
      locator.unregister<ActivityDetailBloc>();
      locator.registerFactory<ActivityDetailBloc>(
        () => _FakeActivityDetailBloc(outcome),
      );
      await openYesterday(tester);
      var reloads = 0;
      final subscription = locator<DiaryBloc>().stream.listen((state) {
        if (state is DiaryLoadedState) reloads++;
      });
      addTearDown(subscription.cancel);
      final day = tester.widget<DayInfoWidget>(find.byType(DayInfoWidget));

      day.onCopyActivity(customActivity(), null);
      await tester.pump();
      await tester.pump();

      expect(find.text(message), findsOneWidget);
      expect(reloads, 0);
    });
  }

  testWidgets('a copied activity that failed but could not be taken back does '
      'not read as not added, and shows', (tester) async {
    await setUpDiary(yesterdayHasRow: true);
    locator.unregister<ActivityDetailBloc>();
    locator.registerFactory<ActivityDetailBloc>(
      () => _FakeActivityDetailBloc(
        () async => throw ActivityNotUndoneException('disk full'),
      ),
    );
    await openYesterday(tester);
    var reloads = 0;
    final subscription = locator<DiaryBloc>().stream.listen((state) {
      if (state is DiaryLoadedState) reloads++;
    });
    addTearDown(subscription.cancel);
    final day = tester.widget<DayInfoWidget>(find.byType(DayInfoWidget));

    day.onCopyActivity(customActivity(), null);
    await settle(tester);

    expect(find.text(l10nEn.copyToProfileFailedSnackbar), findsOneWidget);
    expect(reloads, 1);
  });

  // The weight that decides the calories is read first, and a switch can
  // finish during that read. The write alone would not notice.
  testWidgets('a copied activity is not stored in a profile switched to '
      'while its calories are worked out', (tester) async {
    await setUpDiary(yesterdayHasRow: true);
    var writes = 0;
    locator.unregister<ActivityDetailBloc>();
    locator.registerFactory<ActivityDetailBloc>(
      () => _FakeActivityDetailBloc(() async {
        writes++;
        return true;
      }),
    );
    final userRead = Completer<void>();
    locator.registerSingleton<GetUserUsecase>(_SlowGetUser(userRead.future));
    await openYesterday(tester);
    final day = tester.widget<DayInfoWidget>(find.byType(DayInfoWidget));

    day.onCopyActivity(
      UserActivityEntity(
        'ride',
        30,
        240,
        yesterday,
        PhysicalActivityFixtures.moderateBicycling,
      ),
      null,
    );
    await withProfileSwitchLock(() async {});
    userRead.complete();
    await tester.pump();
    await tester.pump();

    expect(writes, 0);
    expect(find.text(l10nEn.infoIntakeProfileChangedLabel), findsOneWidget);
  });

  // #1689: the calendar dots, and the streak that follows the Diary, have to
  // count the copy.
  testWidgets('copying an entry to today reloads the Diary', (tester) async {
    await setUpDiary(yesterdayHasRow: true);
    await openYesterday(tester);
    var reloads = 0;
    final subscription = locator<DiaryBloc>().stream.listen((state) {
      if (state is DiaryLoadedState) reloads++;
    });
    addTearDown(subscription.cancel);
    final day = tester.widget<DayInfoWidget>(find.byType(DayInfoWidget));

    day.onCopyIntake(day.breakfastIntake.single, null, null);
    await settle(tester);
    expect(reloads, 1);

    day.onCopyActivity(customActivity(), null);
    await settle(tester);
    expect(reloads, 2);
  });

  // What Apple Health or Health Connect measured is never sent anywhere, so
  // a copy has to stay known as theirs.
  testWidgets('a copy of an imported workout keeps what was reported for it', (
    tester,
  ) async {
    await setUpDiary(yesterdayHasRow: true);
    final bloc = _FakeActivityDetailBloc();
    locator.unregister<ActivityDetailBloc>();
    locator.registerFactory<ActivityDetailBloc>(() => bloc);
    await openYesterday(tester);
    final day = tester.widget<DayInfoWidget>(find.byType(DayInfoWidget));
    final typed = customActivity();

    day.onCopyActivity(
      UserActivityEntity(
        'imported',
        0,
        200,
        yesterday,
        typed.physicalActivityEntity,
        userKcal: 200,
        externalId: 'hc-1',
        sourceReportedKcal: 400,
      ),
      null,
    );
    await settle(tester);
    day.onCopyActivity(typed, null);
    await settle(tester);
    // Not a Custom activity: copied on another path.
    locator.registerSingleton<GetUserUsecase>(_SlowGetUser(Future.value()));
    day.onCopyActivity(
      UserActivityEntity(
        'imported-run',
        30,
        300,
        yesterday,
        PhysicalActivityFixtures.vigorousRunning,
        externalId: 'hc-2',
        sourceReportedKcal: 350,
      ),
      null,
    );
    await settle(tester);

    expect(bloc.reported, [400, null, 350]);
  });

  group(
    'a profile switch the write waited behind drops it, and it says so:',
    () {
      /// Confirms the open dialog while a switch is queued ahead of the write.
      Future<void> confirmBehindSwitch(
        WidgetTester tester,
        String button,
      ) async {
        final release = Completer<void>();
        // The lock is global: held on, it would hang the tests after this one.
        addTearDown(() {
          if (!release.isCompleted) release.complete();
        });
        final held = withTrackedDayLock(() => release.future);
        final switched = withProfileSwitchLock(() async {});
        await tester.tap(find.text(button));
        await settle(tester);
        release.complete();
        await settle(tester);
        await held;
        await switched;
      }

      void expectNothingChanged() {
        expect(find.text(l10nEn.infoEntryProfileChangedLabel), findsOneWidget);
        expect(intakeBox.values.single.amount, 100);
        expect(activityBox.values.single.duration, 30);
        expect(rowOf(today)!.caloriesTracked, 500);
        expect(rowOf(today)!.calorieGoal, 2000);
      }

      Future<void> openToday(WidgetTester tester) async {
        await setUpDiary(yesterdayHasRow: false, entriesToday: true);
        await pumpDiary(tester);
      }

      testWidgets('deleting a food', (tester) async {
        await openToday(tester);
        await tester.longPress(find.text('Toast'));
        await settle(tester);
        await confirmBehindSwitch(tester, l10nEn.dialogOKLabel);
        expectNothingChanged();
      });

      testWidgets('editing a food', (tester) async {
        await openToday(tester);
        await tester.tap(find.text('Toast'));
        await settle(tester);
        await tester.enterText(find.byType(TextFormField), '50');
        await confirmBehindSwitch(tester, l10nEn.dialogOKLabel);
        expectNothingChanged();
      });

      testWidgets('deleting an activity', (tester) async {
        await openToday(tester);
        await tester.ensureVisible(find.byType(ActivityCard));
        await tester.longPress(find.byType(ActivityCard));
        await settle(tester);
        await confirmBehindSwitch(tester, l10nEn.dialogOKLabel);
        expectNothingChanged();
      });

      testWidgets('editing an activity', (tester) async {
        await openToday(tester);
        await tester.ensureVisible(find.byType(ActivityCard));
        await tester.tap(find.byType(ActivityCard));
        await settle(tester);
        await tester.enterText(find.byType(TextFormField), '60');
        await confirmBehindSwitch(tester, l10nEn.dialogOKLabel);
        expectNothingChanged();
      });
    },
  );
}
