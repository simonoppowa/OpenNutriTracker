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
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intakes_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_user_activity_usecase.dart';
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

/// Real storage in which a food can be made impossible to delete.
class _FailingIntakes extends IntakeDataSource {
  String? undeletable;

  /// Holds a delete open, as a slow disk would.
  Completer<void>? gate;

  _FailingIntakes(super.db);

  Future<void> _delete(Set<String> ids) async {
    await gate?.future;
    final names = [
      for (final dbo in await getAllIntakes())
        if (ids.contains(dbo.id)) dbo.meal.name,
    ];
    if (names.contains(undeletable)) throw StateError('delete failed');
  }

  @override
  Future<void> deleteIntakeFromId(String intakeId) async {
    await _delete({intakeId});
    await super.deleteIntakeFromId(intakeId);
  }

  @override
  Future<void> deleteIntakes(Set<String> intakeIds) async {
    await _delete(intakeIds);
    await super.deleteIntakes(intakeIds);
  }
}

/// Real rows whose [failOnWrite]th write of a day's totals fails after
/// changing the cached record, as a `save()` that throws does.
class _FailingDays extends TrackedDayDataSource {
  int? failOnWrite;
  var _writes = 0;

  _FailingDays(super.db);

  void _written() {
    if (++_writes == failOnWrite) throw StateError('disk full');
  }

  @override
  Future<void> decreaseDayCaloriesTracked(
    DateTime day,
    double addCalories,
  ) async {
    await super.decreaseDayCaloriesTracked(day, addCalories);
    _written();
  }

  @override
  Future<void> reconcileCaloriesAndMacrosTracked(
    DateTime day,
    double calories,
    double carbs,
    double fat,
    double protein,
  ) async {
    await super.reconcileCaloriesAndMacrosTracked(
      day,
      calories,
      carbs,
      fat,
      protein,
    );
    _written();
  }
}

class _FakeMealDetailBloc extends Fake implements MealDetailBloc {}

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
IntakeEntity _entry(
  String name,
  double kcal,
  DateTime day, {
  IntakeTypeEntity type = IntakeTypeEntity.breakfast,
}) => IntakeEntity(
  id: name,
  unit: 'g',
  amount: 100,
  type: type,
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

/// A section's "Delete all" is one step: every entry goes, with its share of
/// the day's totals, or none does and the message says so. It used to delete
/// each entry on its own, so a failure or a profile switch partway left the
/// section half deleted.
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

  Future<Box<T>> openBox<T>(String name) => Hive.openBox<T>(
    'delete_section_${name}_${boxTag++}',
    bytes: Uint8List(0),
  );

  /// Yesterday's breakfast is Toast, Egg and Jam, 100, 200 and 300 kcal, and
  /// its lunch a Soup of 400. Today has 500 kcal on its row.
  Future<void> setUpDiary({bool yesterdayHasRow = true}) async {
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
    await intakeRepository.addIntake(
      _entry('Soup', 400, yesterday, type: IntakeTypeEntity.lunch),
    );
    for (final (day, kcal) in [(yesterday, 1000.0), (today, 500.0)]) {
      if (day == yesterday && !yesterdayHasRow) continue;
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
          deleteIntakes: DeleteIntakesUsecase(
            intakeRepository,
            trackedDayRepository,
          ),
        ),
      )
      ..registerFactory<MealDetailBloc>(_FakeMealDetailBloc.new)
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

  /// Breakfast's menu, then "Delete all": the question is open after.
  Future<void> openDeleteDialog(WidgetTester tester) async {
    await tester.tap(find.bySemanticsIdentifier('intake-section-menu').first);
    await settle(tester);
    await tester.tap(find.text(l10nEn.deleteAllLabel));
    await settle(tester);
  }

  Future<void> confirm(WidgetTester tester) async {
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await settle(tester);
  }

  List<String?> stored([Box<IntakeDBO>? box]) => [
    for (final dbo in (box ?? db.intakeBox).values) dbo.meal.name,
  ];

  /// A day's row: its kcal, then its carbs, fat and protein.
  List<double?> totalsOf(DateTime day) {
    final row = db.trackedDayBox.get(day.toParsedDay());
    return [
      row?.caloriesTracked,
      row?.carbsTracked,
      row?.fatTracked,
      row?.proteinTracked,
    ];
  }

  void expectUntouched() {
    expect(stored(), ['Toast', 'Egg', 'Jam', 'Soup']);
    expect(totalsOf(yesterday), [1000, 100, 100, 100]);
    expect(totalsOf(today), [500, 50, 50, 50]);
  }

  void expectBreakfastDeleted() {
    expect(stored(), ['Soup']);
    expect(totalsOf(yesterday), [400, 40, 40, 40]);
    expect(totalsOf(today), [500, 50, 50, 50]);
  }

  /// The SnackBars that were shown, counting the ones still queued.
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

  testWidgets('a section is deleted whole, with one message and one reload', (
    tester,
  ) async {
    await setUpDiary();
    await openYesterday(tester);

    await openDeleteDialog(tester);
    await confirm(tester);

    expectBreakfastDeleted();
    expect(find.text('Toast'), findsNothing);
    expect(home.reloads, 1);
    expect(await messages(tester), [l10nEn.itemDeletedSnackbar]);
  });

  testWidgets('cancelling deletes nothing', (tester) async {
    await setUpDiary();
    await openYesterday(tester);

    await openDeleteDialog(tester);
    await tester.tap(find.text(l10nEn.dialogCancelLabel));
    await settle(tester);

    expectUntouched();
    expect(home.reloads, 0);
    expect(await messages(tester), isEmpty);
  });

  testWidgets('a day without a row does not get one', (tester) async {
    await setUpDiary(yesterdayHasRow: false);
    await openYesterday(tester);

    await openDeleteDialog(tester);
    await confirm(tester);

    expect(stored(), ['Soup']);
    expect(db.trackedDayBox.get(yesterday.toParsedDay()), isNull);
    expect(totalsOf(today), [500, 50, 50, 50]);
  });

  testWidgets('when the second entry cannot be deleted, none is, and deleting '
      'again takes them all', (tester) async {
    await setUpDiary();
    await openYesterday(tester);
    intakes.undeletable = 'Egg';

    await openDeleteDialog(tester);
    await confirm(tester);

    expectUntouched();
    expect(find.text('Toast'), findsOneWidget);
    expect(await messages(tester), [l10nEn.infoEntryNotChangedLabel]);

    intakes.undeletable = null;
    await openDeleteDialog(tester);
    await confirm(tester);

    expectBreakfastDeleted();
    expect(await messages(tester), [l10nEn.itemDeletedSnackbar]);
  });

  testWidgets('when the totals cannot be written, they go back and no entry '
      'is deleted', (tester) async {
    await setUpDiary();
    await openYesterday(tester);
    days.failOnWrite = 1;

    await openDeleteDialog(tester);
    await confirm(tester);

    expectUntouched();
    expect(await messages(tester), [l10nEn.infoEntryNotChangedLabel]);

    await openDeleteDialog(tester);
    await confirm(tester);

    expectBreakfastDeleted();
  });

  testWidgets('only what was on file is taken off the totals', (tester) async {
    await setUpDiary();
    await openYesterday(tester);
    // Behind the page's back: the Toast is halved and the Egg is gone, each
    // with its share of the totals.
    await openDeleteDialog(tester);
    await intakes.updateIntake('Toast', {'amount': 50.0});
    await intakes.deleteIntakeFromId('Egg');
    await days.reconcileCaloriesAndMacrosTracked(yesterday, 750, 75, 75, 75);

    await confirm(tester);

    expectBreakfastDeleted();
  });

  testWidgets('both copies of an entry stored twice are counted', (
    tester,
  ) async {
    await setUpDiary();
    // As the import that used to append left them (#1357).
    await intakes.addIntake(
      IntakeDBO.fromIntakeEntity(_entry('Toast', 100, yesterday)),
    );
    await days.reconcileCaloriesAndMacrosTracked(
      yesterday,
      1100,
      110,
      110,
      110,
    );
    final calendar = locator<CalendarDayBloc>();

    final deleted = await calendar.deleteSection(
      [_entry('Toast', 100, yesterday)],
      yesterday,
      startedOn: ProfileStamp.now(),
    );

    expect(deleted, isTrue);
    expect(stored(), ['Egg', 'Jam', 'Soup']);
    expect(totalsOf(yesterday), [900, 90, 90, 90]);
  });

  testWidgets('an empty section offers no "Delete all", and deleting nothing '
      'writes nothing', (tester) async {
    await setUpDiary();
    await openYesterday(tester);
    // Dinner's menu.
    await tester.tap(find.bySemanticsIdentifier('intake-section-menu').at(2));
    await settle(tester);
    expect(find.text(l10nEn.importMealLabel), findsOneWidget);
    expect(find.text(l10nEn.deleteAllLabel), findsNothing);

    days.failOnWrite = 1;
    intakes.gate = Completer<void>();
    final deleted = await locator<CalendarDayBloc>().deleteSection(
      const [],
      yesterday,
      startedOn: ProfileStamp.now(),
    );

    expect(deleted, isTrue);
    expectUntouched();
  });

  testWidgets('a profile switch during the delete waits for all of it', (
    tester,
  ) async {
    await setUpDiary();
    await openYesterday(tester);
    await openDeleteDialog(tester);
    final gate = intakes.gate = Completer<void>();
    await confirm(tester);

    final switched = withProfileSwitchLock(() async => db.switched = true);
    await settle(tester);
    expect(db.switched, isFalse);
    gate.complete();
    await settle(tester);
    await switched;

    expect(db.otherTrackedDayBox.values, isEmpty);
    db.switched = false;
    expectBreakfastDeleted();
  });

  /// The other profile has the same day, with an entry of the same id.
  Future<void> fillOtherProfile() async {
    await db.otherIntakeBox.add(
      IntakeDBO.fromIntakeEntity(_entry('Toast', 100, yesterday)),
    );
    await db.otherTrackedDayBox.put(
      yesterday.toParsedDay(),
      TrackedDayDBO(day: yesterday, calorieGoal: 2000, caloriesTracked: 100),
    );
  }

  Future<void> expectNeitherProfileChanged(WidgetTester tester) async {
    expect(stored(db.otherIntakeBox), ['Toast']);
    expect(db.otherTrackedDayBox.values.single.caloriesTracked, 100);
    expect(await messages(tester), [l10nEn.infoEntryProfileChangedLabel]);
    db.switched = false;
    expectUntouched();
  }

  testWidgets('a profile switch the delete waited behind drops it, and says '
      'so', (tester) async {
    await setUpDiary();
    await fillOtherProfile();
    await openYesterday(tester);
    await openDeleteDialog(tester);
    final release = Completer<void>();
    // The lock is global: held on, it would hang the tests after this one.
    addTearDown(() {
      if (!release.isCompleted) release.complete();
    });
    final held = withTrackedDayLock(() => release.future);
    final switched = withProfileSwitchLock(() async => db.switched = true);

    await confirm(tester);
    release.complete();
    await settle(tester);
    await held;
    await switched;

    await expectNeitherProfileChanged(tester);
  });

  testWidgets('a profile switch while the question is open deletes nothing', (
    tester,
  ) async {
    await setUpDiary();
    await fillOtherProfile();
    await openYesterday(tester);
    await openDeleteDialog(tester);
    await withProfileSwitchLock(() async => db.switched = true);

    await confirm(tester);

    await expectNeitherProfileChanged(tester);
  });
}
