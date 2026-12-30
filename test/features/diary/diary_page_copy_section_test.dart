import 'dart:async';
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
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_intakes_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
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
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/diary/diary_page.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/day_info_widget.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../helpers/fake_hive_db_provider.dart';
import '../../helpers/hive_test_setup.dart';
import '../../helpers/test_l10n.dart';

/// The boxes of two profiles, so that a switch swaps what a write reaches.
class _TwoProfilesDb extends FakeHiveDBProvider {
  final Box<IntakeDBO> otherIntakeBox;
  final Box<TrackedDayDBO> otherTrackedDayBox;
  bool switched = false;

  _TwoProfilesDb({
    super.configBox,
    super.intakeBox,
    super.trackedDayBox,
    super.userActivityBox,
    required this.otherIntakeBox,
    required this.otherTrackedDayBox,
  });

  @override
  Box<IntakeDBO> get intakeBox => switched ? otherIntakeBox : super.intakeBox;

  @override
  Box<TrackedDayDBO> get trackedDayBox =>
      switched ? otherTrackedDayBox : super.trackedDayBox;
}

/// Real storage in which a food can be made impossible to write or delete.
class _FailingIntakes extends IntakeDataSource {
  String? unwritable;
  String? undeletable;

  /// Holds a write open, as a slow disk would.
  Completer<void>? gate;

  _FailingIntakes(super.db);

  Future<void> _write(List<IntakeDBO> dbos) async {
    await gate?.future;
    if (dbos.any((dbo) => dbo.meal.name == unwritable)) {
      throw StateError('disk full');
    }
  }

  @override
  Future<void> addIntake(IntakeDBO intakeDBO) async {
    await _write([intakeDBO]);
    await super.addIntake(intakeDBO);
  }

  @override
  Future<void> upsertAllIntakes(List<IntakeDBO> intakeDBOList) async {
    await _write(intakeDBOList);
    await super.upsertAllIntakes(intakeDBOList);
  }

  @override
  Future<void> deleteIntakeFromId(String intakeId) async {
    final dbo = await getIntakeById(intakeId);
    if (dbo != null && dbo.meal.name == undeletable) {
      throw StateError('delete failed');
    }
    await super.deleteIntakeFromId(intakeId);
  }
}

/// Real rows whose macro update fails on the [failOnMacros]th call, after
/// changing the cached record, as a `save()` that throws does.
class _FailingDays extends TrackedDayDataSource {
  int? failOnMacros;
  var _calls = 0;

  _FailingDays(super.db);

  @override
  Future<void> addDayMacroTracked(
    DateTime day, {
    double? carbsAmount,
    double? fatAmount,
    double? proteinAmount,
  }) async {
    await super.addDayMacroTracked(
      day,
      carbsAmount: carbsAmount,
      fatAmount: fatAmount,
      proteinAmount: proteinAmount,
    );
    if (++_calls == failOnMacros) throw StateError('disk full');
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

class _FakeActivityDetailBloc extends Fake implements ActivityDetailBloc {}

class _FakeUpdateActivity extends Fake implements UpdateUserActivityUsecase {}

class _FakeHomeBloc extends Fake implements HomeBloc {
  var reloads = 0;

  @override
  void add(HomeEvent event) => reloads++;
}

class _SingleProfile extends Fake implements GetProfilesUsecase {
  @override
  List<ProfileEntity> getProfiles() => const [];
}

/// 100 g of it are [kcal] kcal, with a tenth of that in each macro.
IntakeEntity _entry(String name, double kcal, DateTime day) => IntakeEntity(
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
      carbohydrates100: kcal / 10,
      fat100: kcal / 10,
      proteins100: kcal / 10,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
    ),
    source: MealSourceEntity.custom,
  ),
  dateTime: day,
);

/// Copying a whole meal section to today is one step: every entry is copied,
/// or none is and the message says so. It used to copy each entry on its own,
/// so after a failure a second try stored the others twice.
void main() {
  final locator = GetIt.instance;
  var boxTag = 0;

  late _TwoProfilesDb db;
  late _FailingIntakes intakes;
  late _FailingDays days;
  late _FakeHomeBloc home;
  late DateTime today;
  late DateTime yesterday;

  setUpAll(registerHiveAdaptersOnce);

  tearDown(() async => locator.reset());

  Future<Box<T>> openBox<T>(String name) =>
      Hive.openBox<T>('copy_section_${name}_${boxTag++}', bytes: Uint8List(0));

  /// Yesterday's breakfast is Toast, Egg and Jam: 100, 200 and 300 kcal.
  /// Today has 500 kcal on its row unless [todayHasRow] is false.
  Future<void> setUpDiary({bool todayHasRow = true}) async {
    db = _TwoProfilesDb(
      configBox: await openBox<ConfigDBO>('config'),
      intakeBox: await openBox<IntakeDBO>('intake'),
      trackedDayBox: await openBox<TrackedDayDBO>('day'),
      userActivityBox: await openBox<UserActivityDBO>('activity'),
      otherIntakeBox: await openBox<IntakeDBO>('other_intake'),
      otherTrackedDayBox: await openBox<TrackedDayDBO>('other_day'),
    );
    final configDataSource = ConfigDataSource(db);
    await configDataSource.initializeConfig();
    intakes = _FailingIntakes(db);
    days = _FailingDays(db);
    home = _FakeHomeBloc();

    final now = DateTime.now();
    today = DateTime(now.year, now.month, now.day);
    yesterday = DateUtils.addDaysToDate(today, -1);

    final intakeRepository = IntakeRepository(intakes);
    final activityRepository = UserActivityRepository(
      UserActivityDataSource(db),
    );
    final configRepository = ConfigRepository(configDataSource);
    final trackedDayRepository = TrackedDayRepository(days);

    await intakeRepository.addIntake(_entry('Toast', 100, yesterday));
    await intakeRepository.addIntake(_entry('Egg', 200, yesterday));
    await intakeRepository.addIntake(_entry('Jam', 300, yesterday));
    for (final (day, kcal) in [(yesterday, 600.0), (today, 500.0)]) {
      if (day == today && !todayHasRow) continue;
      await db.trackedDayBox.put(
        day.toParsedDay(),
        TrackedDayDBO(
          day: day,
          calorieGoal: 2000,
          caloriesTracked: kcal,
          carbsGoal: 250,
          carbsTracked: kcal / 10,
          fatGoal: 70,
          fatTracked: kcal / 10,
          proteinGoal: 100,
          proteinTracked: kcal / 10,
        ),
      );
    }

    final getConfig = GetConfigUsecase(configRepository);
    final getTrackedDay = GetTrackedDayUsecase(trackedDayRepository);
    final addTrackedDay = AddTrackedDayUsecase(trackedDayRepository);
    final getIntake = GetIntakeUsecase(
      intakeRepository,
      RecipeRepository(RecipeDataSource(db)),
      HiddenRecentDataSource(db),
    );
    locator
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
          _FakeUpdateActivity(),
          getConfig,
          AddConfigUsecase(configRepository),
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
      ..registerFactory<ActivityDetailBloc>(_FakeActivityDetailBloc.new)
      ..registerSingleton<HomeBloc>(home)
      ..registerFactory<GetProfilesUsecase>(_SingleProfile.new);
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// Pumps the Diary and swipes back to yesterday.
  Future<void> openYesterday(WidgetTester tester) async {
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
    await tester.fling(find.byType(DayInfoWidget), const Offset(400, 0), 1500);
    await settle(tester);
    expect(find.text('Toast'), findsOneWidget);
    home.reloads = 0;
  }

  /// Breakfast's menu, then "Copy to today": the meal picker is open after.
  Future<void> openCopyDialog(WidgetTester tester) async {
    await tester.tap(find.bySemanticsIdentifier('intake-section-menu').first);
    await settle(tester);
    await tester.tap(find.text(l10nEn.dialogCopyLabel));
    await settle(tester);
  }

  Future<void> confirm(WidgetTester tester) async {
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await settle(tester);
  }

  List<String?> namesOn(Box<IntakeDBO> box, DateTime day) => [
    for (final dbo in box.values)
      if (DateUtils.isSameDay(dbo.dateTime, day)) dbo.meal.name,
  ];

  /// Today's row: its kcal, then its carbs, fat and protein.
  List<double?> totalsToday() {
    final row = db.trackedDayBox.get(today.toParsedDay());
    return [
      row?.caloriesTracked,
      row?.carbsTracked,
      row?.fatTracked,
      row?.proteinTracked,
    ];
  }

  /// How many SnackBars were shown, counting the ones still queued.
  Future<List<String?>> messages(WidgetTester tester) async {
    final shown = <String?>[];
    while (find.byType(SnackBar).evaluate().isNotEmpty) {
      final bar = tester.widget<SnackBar>(find.byType(SnackBar));
      shown.add((bar.content as Text).data);
      ScaffoldMessenger.of(
        tester.element(find.byType(DiaryPage)),
      ).removeCurrentSnackBar();
      await settle(tester);
    }
    return shown;
  }

  testWidgets('a section is copied whole, with one reload', (tester) async {
    await setUpDiary();
    await openYesterday(tester);

    await openCopyDialog(tester);
    await confirm(tester);

    expect(namesOn(db.intakeBox, today), ['Toast', 'Egg', 'Jam']);
    expect(namesOn(db.intakeBox, yesterday), ['Toast', 'Egg', 'Jam']);
    expect(db.intakeBox.values.map((dbo) => dbo.id).toSet(), hasLength(6));
    expect(totalsToday(), [1100, 110, 110, 110]);
    expect(home.reloads, 1);
    expect(await messages(tester), isEmpty);
  });

  testWidgets('when the second entry cannot be written, none is copied, and '
      'copying again stores each one once', (tester) async {
    await setUpDiary();
    await openYesterday(tester);
    intakes.unwritable = 'Egg';

    await openCopyDialog(tester);
    await confirm(tester);

    expect(namesOn(db.intakeBox, today), isEmpty);
    expect(totalsToday(), [500, 50, 50, 50]);
    expect(home.reloads, 0);
    expect(await messages(tester), [l10nEn.infoIntakeNotSavedLabel]);

    intakes.unwritable = null;
    await openCopyDialog(tester);
    await confirm(tester);

    expect(namesOn(db.intakeBox, today), ['Toast', 'Egg', 'Jam']);
    expect(totalsToday(), [1100, 110, 110, 110]);
    expect(home.reloads, 1);
  });

  for (final todayHasRow in [true, false]) {
    testWidgets('when the totals fail at the second entry, the entries and the '
        "day's totals go back, "
        '${todayHasRow ? 'on a day with a row' : 'on a day without one'}', (
      tester,
    ) async {
      await setUpDiary(todayHasRow: todayHasRow);
      await openYesterday(tester);
      days.failOnMacros = 2;

      await openCopyDialog(tester);
      await confirm(tester);

      expect(namesOn(db.intakeBox, today), isEmpty);
      expect(totalsToday(), todayHasRow ? [500, 50, 50, 50] : [0, 0, 0, 0]);
      expect(await messages(tester), [l10nEn.infoIntakeNotSavedLabel]);

      await openCopyDialog(tester);
      await confirm(tester);

      expect(namesOn(db.intakeBox, today), ['Toast', 'Egg', 'Jam']);
      expect(
        totalsToday(),
        todayHasRow ? [1100, 110, 110, 110] : [600, 60, 60, 60],
      );
    });
  }

  testWidgets('an entry that cannot be taken back is counted, and the message '
      'does not say that nothing was copied', (tester) async {
    await setUpDiary();
    await openYesterday(tester);
    days.failOnMacros = 2;
    intakes.undeletable = 'Toast';

    await openCopyDialog(tester);
    await confirm(tester);

    expect(namesOn(db.intakeBox, today), ['Toast']);
    expect(totalsToday(), [600, 60, 60, 60]);
    expect(home.reloads, 1, reason: 'what is left has to show');
    expect(await messages(tester), [l10nEn.copyToProfileFailedSnackbar]);
  });

  testWidgets('a profile switch during the copy waits for all of it', (
    tester,
  ) async {
    await setUpDiary();
    await openYesterday(tester);
    await openCopyDialog(tester);
    final gate = intakes.gate = Completer<void>();
    await confirm(tester);

    final switched = withProfileSwitchLock(() async => db.switched = true);
    await settle(tester);
    expect(db.switched, isFalse);
    gate.complete();
    await settle(tester);
    await switched;

    expect(db.otherIntakeBox.values, isEmpty);
    expect(db.otherTrackedDayBox.values, isEmpty);
    db.switched = false;
    expect(namesOn(db.intakeBox, today), ['Toast', 'Egg', 'Jam']);
    expect(totalsToday(), [1100, 110, 110, 110]);
  });

  testWidgets('a profile switch while the meal is picked copies nothing', (
    tester,
  ) async {
    await setUpDiary();
    await openYesterday(tester);
    await openCopyDialog(tester);
    await withProfileSwitchLock(() async => db.switched = true);

    await confirm(tester);

    expect(db.otherIntakeBox.values, isEmpty);
    expect(db.otherTrackedDayBox.values, isEmpty);
    expect(await messages(tester), [l10nEn.infoIntakeProfileChangedLabel]);
    db.switched = false;
    expect(namesOn(db.intakeBox, today), isEmpty);
    expect(totalsToday(), [500, 50, 50, 50]);
  });
}
