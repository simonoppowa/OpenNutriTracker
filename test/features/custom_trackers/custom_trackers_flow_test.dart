import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/custom_tracker_data_source.dart';
import 'package:opennutritracker/core/data/data_source/hidden_recent_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/recipe_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/custom_tracker_dbo.dart';
import 'package:opennutritracker/core/data/dbo/custom_tracker_event_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/custom_tracker_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/custom_tracker_event_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_custom_tracker_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_custom_trackers_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/save_custom_tracker_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_user_activity_usecase.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/custom_trackers/presentation/bloc/custom_tracker_day_bloc.dart';
import 'package:opennutritracker/features/custom_trackers/presentation/bloc/manage_custom_trackers_bloc.dart';
import 'package:opennutritracker/features/custom_trackers/presentation/manage_custom_trackers_screen.dart';
import 'package:opennutritracker/features/custom_trackers/presentation/widgets/custom_tracker_day_section.dart';
import 'package:opennutritracker/features/diary/diary_page.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/day_info_widget.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/diary_table_calendar.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../helpers/fake_hive_db_provider.dart';
import '../../helpers/hive_test_setup.dart';
import '../../helpers/test_l10n.dart';

class _FakeMealDetailBloc extends Fake implements MealDetailBloc {
  @override
  Future<bool> addIntake(
    BuildContext context,
    String unit,
    String amountText,
    IntakeTypeEntity type,
    MealEntity meal,
    DateTime day,
  ) async => true;
}

class _FakeActivityDetailBloc extends Fake implements ActivityDetailBloc {
  @override
  Future<bool> persistActivity(
    String quantityText,
    double totalKcalBurned,
    PhysicalActivityEntity activityEntity,
    DateTime day, {
    double? sourceReportedKcal,
  }) async => true;
}

class _FakeHomeBloc extends Fake implements HomeBloc {
  @override
  void add(HomeEvent event) {}
}

class _FakeUpdateActivity extends Fake implements UpdateUserActivityUsecase {}

/// Can hold a delete back, as a slow disk would.
class _TrackerRepository extends CustomTrackerRepository {
  _TrackerRepository(super.dataSource);

  Completer<void>? heldDelete;

  @override
  Future<void> deleteEvent(String id) async {
    await heldDelete?.future;
    await super.deleteEvent(id);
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

/// The custom trackers (#1304) in the real Diary, down to in-memory boxes.
void main() {
  var boxTag = 0;

  late Box<TrackedDayDBO> trackedDayBox;
  late _TrackerRepository trackers;
  late ConfigDataSource config;
  late FakeHiveDBProvider db;

  /// The clock of the whole app, "today" included.
  late DateTime now;
  late DateTime today;

  setUpAll(registerHiveAdaptersOnce);

  Future<void> setUpDiary({bool enabled = true}) async {
    final tag = boxTag++;
    Future<Box<T>> box<T>(String name) =>
        Hive.openBox<T>('trackers_ui_${name}_$tag', bytes: Uint8List(0));

    // The calendar's last day is the real today, so the day is not made up.
    final real = DateTime.now();
    today = DateTime(real.year, real.month, real.day);
    now = today.copyWith(hour: 14, minute: 5);
    DayBoundaryCalc.clock = () => now;
    addTearDown(() => DayBoundaryCalc.clock = DateTime.now);

    db = FakeHiveDBProvider(
      configBox: await box<ConfigDBO>('config'),
      intakeBox: await box<IntakeDBO>('intake'),
      trackedDayBox: trackedDayBox = await box<TrackedDayDBO>('days'),
      userActivityBox: await box<UserActivityDBO>('activities'),
      customTrackerBox: await box<CustomTrackerDBO>('trackers'),
      customTrackerEventBox: await box<CustomTrackerEventDBO>('events'),
    );
    config = ConfigDataSource(db);
    await config.initializeConfig();
    if (enabled) await config.setConfigCustomTrackersEnabled(true);
    await trackedDayBox.put(
      today.toParsedDay(),
      TrackedDayDBO(day: today, calorieGoal: 2000, caloriesTracked: 500),
    );

    trackers = _TrackerRepository(CustomTrackerDataSource(db));
    final configRepository = ConfigRepository(config);
    final intakes = IntakeRepository(IntakeDataSource(db));
    final activities = UserActivityRepository(UserActivityDataSource(db));
    final days = TrackedDayRepository(TrackedDayDataSource(db));
    final getConfig = GetConfigUsecase(configRepository);
    final getTrackedDay = GetTrackedDayUsecase(days);
    final getIntake = GetIntakeUsecase(
      intakes,
      RecipeRepository(RecipeDataSource(db)),
      HiddenRecentDataSource(db),
    );
    final getTrackers = GetCustomTrackersUsecase(trackers, configRepository);
    locator
      ..registerSingleton<DiaryBloc>(
        DiaryBloc(
          getTrackedDay,
          getConfig,
          getIntake,
          getCustomTrackersUsecase: getTrackers,
        ),
      )
      ..registerSingleton<CalendarDayBloc>(
        CalendarDayBloc(
          GetUserActivityUsecase(activities),
          getIntake,
          DeleteIntakeUsecase(intakes),
          DeleteUserActivityUsecase(activities, configRepository),
          getTrackedDay,
          AddTrackedDayUsecase(days),
          UpdateIntakeUsecase(intakes),
          _FakeUpdateActivity(),
          getConfig,
          AddConfigUsecase(configRepository),
        ),
      )
      ..registerFactory<MealDetailBloc>(_FakeMealDetailBloc.new)
      ..registerFactory<ActivityDetailBloc>(_FakeActivityDetailBloc.new)
      ..registerSingleton<HomeBloc>(_FakeHomeBloc())
      ..registerFactory<GetProfilesUsecase>(_SingleProfile.new)
      ..registerFactory<CustomTrackerDayBloc>(
        () => CustomTrackerDayBloc(
          getTrackers,
          CustomTrackerEventUsecase(trackers, configRepository, now: () => now),
        ),
      )
      ..registerFactory<ManageCustomTrackersBloc>(
        () => ManageCustomTrackersBloc(
          getTrackers,
          SaveCustomTrackerUsecase(trackers),
          DeleteCustomTrackerUsecase(trackers),
        ),
      );
    addTearDown(locator.reset);
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> pumpDiary(
    WidgetTester tester, {
    Size size = const Size(1080, 4000),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          localizationsDelegates: const [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: S.supportedLocales,
          builder: (context, child) => MediaQuery.withClampedTextScaling(
            minScaleFactor: textScale,
            maxScaleFactor: textScale,
            child: child!,
          ),
          home: const Scaffold(body: DiaryPage()),
          routes: {
            NavigationOptions.manageCustomTrackersRoute: (_) =>
                const ManageCustomTrackersScreen(),
          },
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await settle(tester);
  }

  Future<void> store(String name, [List<DateTime> events = const []]) async {
    await db.customTrackerBox.put(
      name,
      CustomTrackerDBO(
        id: name,
        name: name,
        icon: 'cup',
        createdAt: DateTime(
          2026,
        ).add(Duration(minutes: db.customTrackerBox.length)),
      ),
    );
    for (final (index, moment) in events.indexed) {
      await db.customTrackerEventBox.put(
        '$name-$index',
        CustomTrackerEventDBO.at(moment, id: '$name-$index', trackerId: name),
      );
    }
  }

  List<DateTime> storedTimes() => [
    for (final event in db.customTrackerEventBox.values) event.loggedDateTime,
  ];

  final section = find.byType(CustomTrackerDaySection);

  /// The calendar's mark for the entries of [day].
  Finder markOf(DateTime day) =>
      find.byKey(DiaryTableCalendar.trackerMarkerKey(day.toParsedDay()));

  testWidgets('switched off, the Diary shows nothing of them and keeps what '
      'was logged', (tester) async {
    await setUpDiary(enabled: false);
    await store('Tea', [now]);
    await pumpDiary(tester);

    expect(find.byType(DayInfoWidget), findsOneWidget);
    expect(section, findsNothing);
    expect(markOf(today), findsNothing);
    expect(find.text('Tea'), findsNothing);
    expect(storedTimes(), [now]);
  });

  testWidgets('from no tracker to a counted one, and the day keeps its '
      'calories and goal', (tester) async {
    await setUpDiary();
    await pumpDiary(tester);
    expect(find.text(l10nEn.customTrackersEmptyLabel), findsOneWidget);

    await tap(tester, find.byTooltip(l10nEn.manageCustomTrackersLabel));
    await tap(tester, find.text(l10nEn.customTrackerAddLabel));
    await tap(tester, find.text(l10nEn.dialogOKLabel));
    expect(find.text(l10nEn.customTrackerNameRequiredLabel), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Tea');
    await tap(tester, find.bySemanticsIdentifier('custom-tracker-icon-moon'));
    await tap(tester, find.text(l10nEn.dialogOKLabel));
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byIcon(Icons.bedtime_rounded), findsOneWidget);
    await tester.pageBack();
    await settle(tester);

    final log = find.byTooltip(l10nEn.customTrackerLogLabel('Tea'));
    await tap(tester, log);
    now = now.add(const Duration(minutes: 7));
    await tap(tester, log);

    expect(find.descendant(of: section, matching: find.text('2')), findsOne);
    expect(find.text('2:05 PM'), findsOneWidget);
    expect(find.text('2:12 PM'), findsOneWidget);
    expect(storedTimes(), hasLength(2));

    final row = trackedDayBox.get(today.toParsedDay())!;
    expect(trackedDayBox, hasLength(1));
    expect((row.calorieGoal, row.caloriesTracked), (2000, 500));
  });

  testWidgets('an entry can be corrected and deleted, and a time to come is '
      'refused', (tester) async {
    await setUpDiary();
    await store('Tea', [today.copyWith(hour: 9)]);
    await pumpDiary(tester);

    /// Sets the time picker, in its input mode, to [hour] o'clock.
    Future<void> pickHour(String hour) async {
      await tap(tester, find.text(l10nEn.customTrackerEntryTimeLabel));
      await tap(tester, find.byIcon(Icons.keyboard_outlined));
      await tester.enterText(find.byType(TextField).first, hour);
      await tap(tester, find.text('OK').last);
    }

    await tap(tester, find.text('9:00 AM'));
    await pickHour('11');
    await tap(tester, find.text(l10nEn.dialogOKLabel));
    expect(find.text('11:00 AM'), findsOneWidget);
    expect(find.text(l10nEn.itemUpdatedSnackbar), findsOneWidget);
    expect(storedTimes(), [today.copyWith(hour: 11)]);

    now = today.copyWith(hour: 10);
    await tap(tester, find.text('11:00 AM'));
    // Unchanged, it closes without a word.
    await tap(tester, find.text(l10nEn.dialogOKLabel));
    expect(find.byType(AlertDialog), findsNothing);
    await tap(tester, find.text('11:00 AM'));
    await pickHour('10');
    await tap(tester, find.text(l10nEn.dialogOKLabel));
    expect(find.byType(AlertDialog), findsNothing);

    now = today.copyWith(hour: 9);
    await tap(tester, find.text('10:00 AM'));
    await pickHour('11');
    await tap(tester, find.text(l10nEn.dialogOKLabel));
    expect(find.text(l10nEn.customTrackerEntryFutureLabel), findsOneWidget);
    expect(storedTimes(), [today.copyWith(hour: 10)]);

    await tap(tester, find.text(l10nEn.dialogDeleteLabel));
    expect(find.byType(AlertDialog), findsNothing);
    expect(storedTimes(), isEmpty);
    expect(find.text('Tea'), findsOneWidget);
    expect(find.descendant(of: section, matching: find.text('0')), findsOne);
  });

  testWidgets('an entry moved to another date leaves this day', (tester) async {
    await setUpDiary();
    await store('Tea', [today.copyWith(hour: 9)]);
    await pumpDiary(tester);

    await tap(tester, find.text('9:00 AM'));
    await tap(tester, find.text(l10nEn.weightHistoryDateLabel));
    await tap(tester, find.byIcon(Icons.edit_outlined));
    final yesterday = DateUtils.addDaysToDate(today, -1);
    await tester.enterText(
      find.byType(TextField),
      '${yesterday.month}/${yesterday.day}/${yesterday.year}',
    );
    await tap(tester, find.text('OK').last);
    await tap(tester, find.text(l10nEn.dialogOKLabel));

    expect(storedTimes(), [yesterday.copyWith(hour: 9)]);
    expect(find.text('9:00 AM'), findsNothing);
    expect(find.text('Tea'), findsOneWidget);
  });

  testWidgets('a past day lists its own entries and has no button to log', (
    tester,
  ) async {
    await setUpDiary();
    await store('Tea', [
      DateUtils.addDaysToDate(today, -1).copyWith(hour: 8),
      today.copyWith(hour: 9),
    ]);
    await pumpDiary(tester);
    expect(find.text('9:00 AM'), findsOneWidget);
    expect(find.text('8:00 AM'), findsNothing);

    await tester.fling(section, const Offset(400, 0), 1500);
    await settle(tester);

    expect(find.text('8:00 AM'), findsOneWidget);
    expect(find.text('9:00 AM'), findsNothing);
    expect(find.byTooltip(l10nEn.customTrackerLogLabel('Tea')), findsNothing);
  });

  testWidgets('the calendar marks a day from its first entry to its last, '
      'and the Diary does not reload for it', (tester) async {
    await setUpDiary();
    await store('Tea');
    await pumpDiary(tester);
    expect(markOf(today), findsNothing);

    final states = <DiaryState>[];
    final subscription = locator<DiaryBloc>().stream.listen(states.add);
    addTearDown(subscription.cancel);
    final log = find.byTooltip(l10nEn.customTrackerLogLabel('Tea'));

    await tap(tester, log);
    expect(markOf(today), findsOneWidget);
    await tap(tester, log);
    // Trends reloads with each new state of the Diary, so the second entry of
    // a day has to make one too.
    expect(states, [isA<DiaryLoadedState>(), isA<DiaryLoadedState>()]);
    expect((states.last as DiaryLoadedState).trackerCounts.single.countByDay, {
      today.toParsedDay(): 2,
    });

    for (var left = 1; left >= 0; left--) {
      await tap(tester, find.text('2:05 PM').first);
      await tap(tester, find.text(l10nEn.dialogDeleteLabel));
      expect(markOf(today), left == 0 ? findsNothing : findsOneWidget);
    }
  });

  testWidgets('dismissing the dialog while an entry is being deleted leaves '
      'no mark behind', (tester) async {
    await setUpDiary();
    await store('Tea', [now]);
    await pumpDiary(tester);
    await tap(tester, find.text('2:05 PM'));

    final write = trackers.heldDelete = Completer<void>();
    await tester.tap(find.text(l10nEn.dialogDeleteLabel));
    await tap(tester, find.text(l10nEn.dialogCancelLabel));
    expect(find.byType(AlertDialog), findsNothing);
    expect(markOf(today), findsOneWidget);
    write.complete();
    await settle(tester);

    expect(section, findsOneWidget);
    expect(storedTimes(), isEmpty);
    expect(markOf(today), findsNothing);
  });

  testWidgets('deleting the tracker takes its marks from the calendar', (
    tester,
  ) async {
    await setUpDiary();
    await store('Tea', [now]);
    await pumpDiary(tester);
    expect(markOf(today), findsOneWidget);

    await tap(tester, find.byTooltip(l10nEn.manageCustomTrackersLabel));
    await tap(tester, find.byIcon(Icons.delete_outline));
    await tap(tester, find.text(l10nEn.dialogDeleteLabel));
    await tester.pageBack();
    await settle(tester);

    expect(markOf(today), findsNothing);
  });

  testWidgets('a tap after midnight moves the Diary on to the new day', (
    tester,
  ) async {
    await setUpDiary();
    await store('Tea', [today.copyWith(hour: 23)]);
    now = today.copyWith(hour: 23, minute: 59);
    await pumpDiary(tester);
    expect(find.text('11:00 PM'), findsOneWidget);

    final tomorrow = DateUtils.addDaysToDate(today, 1);
    now = tomorrow.copyWith(minute: 1);
    await tap(tester, find.byTooltip(l10nEn.customTrackerLogLabel('Tea')));

    expect(find.text('11:00 PM'), findsNothing);
    expect(find.text('12:01 AM'), findsOneWidget);
  });

  testWidgets('a tap that cannot be stored says so', (tester) async {
    await setUpDiary();
    await store('Tea');
    await pumpDiary(tester);
    await db.customTrackerEventBox.close();

    await tap(tester, find.byTooltip(l10nEn.customTrackerLogLabel('Tea')));

    expect(find.text(l10nEn.customTrackerSaveErrorLabel), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('the list of trackers', () {
    Future<void> openList(WidgetTester tester) async {
      await pumpDiary(tester);
      await tap(tester, find.byTooltip(l10nEn.manageCustomTrackersLabel));
    }

    testWidgets('deleting one with entries asks first', (tester) async {
      await setUpDiary();
      await store('Tea', [now, now]);
      await store('Coffee', [now]);
      await openList(tester);

      final delete = find.byTooltip(l10nEn.customTrackerDeleteLabel('Tea'));
      await tap(tester, delete);
      expect(
        find.text(
          '"Tea" has 2 entries, which are deleted with it. '
          'This cannot be undone.',
        ),
        findsOneWidget,
      );
      await tap(tester, find.text(l10nEn.dialogCancelLabel));
      expect(db.customTrackerBox, hasLength(2));
      expect(storedTimes(), hasLength(3));

      await tap(tester, delete);
      await tap(tester, find.text(l10nEn.dialogDeleteLabel));
      expect(find.text('Tea'), findsNothing);
      expect(db.customTrackerEventBox.values.single.trackerId, 'Coffee');

      await tester.pageBack();
      await settle(tester);
      expect(find.text('Coffee'), findsOneWidget);
      expect(find.text('Tea'), findsNothing);
    });

    testWidgets('one without entries is deleted at once', (tester) async {
      await setUpDiary();
      await store('Tea');
      await openList(tester);

      await tap(tester, find.byTooltip(l10nEn.customTrackerDeleteLabel('Tea')));

      expect(find.byType(AlertDialog), findsNothing);
      expect(db.customTrackerBox, isEmpty);
    });

    testWidgets('a rename to a taken name says so and can be corrected', (
      tester,
    ) async {
      await setUpDiary();
      await store('Tea', [now]);
      await store('Coffee');
      await openList(tester);

      await tap(tester, find.byTooltip(l10nEn.customTrackerEditLabel('Tea')));
      await tester.enterText(find.byType(TextField), ' coffee');
      await tap(tester, find.text(l10nEn.dialogOKLabel));
      expect(find.text(l10nEn.customTrackerNameTakenLabel), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'x' * 60);
      await tester.pump();
      expect(find.text(l10nEn.customTrackerNameTakenLabel), findsNothing);
      await tap(tester, find.text(l10nEn.dialogOKLabel));

      final renamed = db.customTrackerBox.get('Tea')!;
      expect(renamed.name, 'x' * 40);
      expect(storedTimes(), hasLength(1));
    });
  });

  testWidgets('a very long name fits a narrow screen with large text', (
    tester,
  ) async {
    await setUpDiary();
    // Longer than the field allows, as a backup can hold it.
    final name = 'Kopfschmerztablette nach dem Mittagessen ' * 5;
    await store(name, [
      for (var i = 0; i < 12; i++) today.copyWith(hour: 1 + i),
    ]);
    await pumpDiary(tester, size: const Size(320, 9000), textScale: 2);
    expect(tester.takeException(), isNull);
    expect(find.descendant(of: section, matching: find.text('12')), findsOne);

    await tap(tester, find.text('9:00 AM'));
    expect(tester.takeException(), isNull);
    await tap(tester, find.text(l10nEn.dialogCancelLabel));

    await tap(tester, find.byTooltip(l10nEn.manageCustomTrackersLabel));
    expect(tester.takeException(), isNull);
    await tap(tester, find.byIcon(Icons.delete_outline));
    expect(tester.takeException(), isNull);
  });
}
