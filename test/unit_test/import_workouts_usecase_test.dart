import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:health/health.dart';
import 'package:hive_ce/hive.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/health/calorie_record.dart';
import 'package:opennutritracker/core/data/data_source/health/external_workout.dart';
import 'package:opennutritracker/core/data/data_source/health/health_connect_workout_reader.dart';
import 'package:opennutritracker/core/data/data_source/health/health_package_service.dart';
import 'package:opennutritracker/core/data/data_source/health/health_service.dart';
import 'package:opennutritracker/core/data/data_source/physical_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/data_source/user_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/physical_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/health_import_repository.dart';
import 'package:opennutritracker/core/data/repository/physical_activity_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/workout_import_report.dart';
import 'package:opennutritracker/core/domain/usecase/add_custom_activity_template_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_activities_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_activity_usercase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_custom_activity_templates_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_physical_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/import_workouts_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/log_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/set_day_boundary_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_user_activity_usecase.dart';
import 'package:opennutritracker/core/utils/calc/macro_calc.dart';
import 'package:opennutritracker/core/utils/csv_data_exporter.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/core/utils/tracked_day_reconciler.dart';
import 'package:opennutritracker/features/activity_detail/presentation/bloc/activity_detail_bloc.dart';

import '../fixture/user_entity_fixtures.dart';
import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

/// Stands in for the platform health store. The `health` plugin can't run
/// under `flutter test` at all, which is exactly why every call to it sits
/// behind [HealthService].
class _FakeHealthService extends Fake implements HealthService {
  List<ExternalWorkout> workouts = const [];
  double? bodyFatPercent;
  bool throwOnRead = false;

  /// Thrown by a read instead of the revoked-permission error, when set.
  Object? errorOnRead;

  /// Holds a read open so a second caller can arrive mid-import.
  Completer<void>? readGate;

  int readWorkoutsCalls = 0;
  DateTime? lastFrom;
  DateTime? lastTo;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<bool> requestPermissions() async => true;

  @override
  Future<List<ExternalWorkout>> readWorkouts({
    required DateTime from,
    required DateTime to,
  }) async {
    readWorkoutsCalls++;
    lastFrom = from;
    lastTo = to;
    final gate = readGate;
    if (gate != null) await gate.future;
    final error = errorOnRead;
    if (error != null) throw error;
    if (throwOnRead) {
      throw StateError('Health Connect permission revoked');
    }
    return workouts;
  }

  @override
  Future<double?> readLatestBodyFatPercent() async => bodyFatPercent;
}

/// The plugin, which the Android workout path must no longer touch at all:
/// any call into it fails the test.
class _UntouchableHealth extends Fake implements Health {}

/// The app's own Health Connect channel, without a platform.
class _FakeWorkoutReader extends Fake implements HealthConnectWorkoutReader {
  List<ExternalWorkout> sessions = const [];
  List<CalorieRecord> calorieRecords = const [];
  Object? calorieError;

  @override
  Future<bool> hasWorkoutReadPermissions() async => true;

  @override
  Future<List<ExternalWorkout>> readExerciseSessions({
    required DateTime from,
    required DateTime to,
  }) async => [
    for (final session in sessions)
      if (!session.start.isBefore(from) && session.start.isBefore(to)) session,
  ];

  @override
  Future<List<CalorieRecord>> readTotalCaloriesBurned({
    required DateTime from,
    required DateTime to,
  }) async {
    final error = calorieError;
    if (error != null) throw error;
    return calorieRecords;
  }

  List<CalorieRecord> activeCalorieRecords = const [];
  Object? activeCalorieError;

  @override
  Future<List<CalorieRecord>> readActiveCaloriesBurned({
    required DateTime from,
    required DateTime to,
  }) async {
    final error = activeCalorieError;
    if (error != null) throw error;
    return activeCalorieRecords;
  }
}

/// Editing an imported workout never needs the user's metrics.
class _UnusedGetUser extends Fake implements GetUserUsecase {}

/// Copying an activity never touches the saved templates.
class _UnusedAddTemplate extends Fake
    implements AddCustomActivityTemplateUsecase {}

class _UnusedGetTemplates extends Fake
    implements GetCustomActivityTemplatesUsecase {}

ExternalWorkout _workout({
  String id = 'record-1',
  String activityTypeName = 'RUNNING',
  required DateTime start,
  Duration duration = const Duration(hours: 1),
  double? energyBurnedKcal = 500,
}) => ExternalWorkout(
  id: id,
  start: start,
  end: start.add(duration),
  activityTypeName: activityTypeName,
  energyBurnedKcal: energyBurnedKcal,
  sourceAppName: 'Fake Watch',
);

void main() {
  // A fixed "now", well clear of both midnight and any configurable day
  // boundary, so the window arithmetic below reads the same in every zone.
  final now = DateTime(2026, 5, 23, 12, 0);

  late Box<ConfigDBO> configBox;
  late Box<UserActivityDBO> activityBox;
  late Box<TrackedDayDBO> trackedDayBox;
  late Box<UserDBO> userBox;
  // Only read by the boundary move, which regroups the rows by the entries.
  late Box<IntakeDBO> intakeBox;

  late ConfigDataSource configDataSource;
  late ConfigRepository configRepository;
  late UserActivityRepository userActivityRepository;
  late TrackedDayRepository trackedDayRepository;
  late GetKcalGoalUsecase getKcalGoalUsecase;
  late GetMacroGoalUsecase getMacroGoalUsecase;
  late _FakeHealthService healthService;
  late FakeHiveDBProvider provider;
  late ImportWorkoutsUsecase usecase;
  late DeleteUserActivityUsecase deleteUsecase;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    registerHiveAdaptersOnce();
  });

  setUp(() async {
    Hive.init('.');
    configBox = await Hive.openBox<ConfigDBO>('health_import_config_test');
    activityBox = await Hive.openBox<UserActivityDBO>(
      'health_import_activity_test',
    );
    trackedDayBox = await Hive.openBox<TrackedDayDBO>(
      'health_import_tracked_day_test',
    );
    userBox = await Hive.openBox<UserDBO>('health_import_user_test');
    intakeBox = await Hive.openBox<IntakeDBO>('health_import_intake_test');
    // Explicit rather than relying on the teardown's delete: a box that
    // survives into the next test carries a watermark and an already-imported
    // record with it, which is precisely what these tests are checking.
    await configBox.clear();
    await activityBox.clear();
    await trackedDayBox.clear();
    await userBox.clear();
    await intakeBox.clear();

    provider = FakeHiveDBProvider(
      activeProfileId: 'profile-a',
      configBox: configBox,
      userActivityBox: activityBox,
      trackedDayBox: trackedDayBox,
      userBox: userBox,
      intakeBox: intakeBox,
    );

    configDataSource = ConfigDataSource(provider);
    await configDataSource.initializeConfig();
    configRepository = ConfigRepository(configDataSource);
    userActivityRepository = UserActivityRepository(
      UserActivityDataSource(provider),
    );
    trackedDayRepository = TrackedDayRepository(TrackedDayDataSource(provider));

    final userRepository = UserRepository(UserDataSource(provider));
    await userRepository.updateUserData(
      UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight,
    );

    getKcalGoalUsecase = GetKcalGoalUsecase(
      userRepository,
      configRepository,
      userActivityRepository,
    );
    getMacroGoalUsecase = GetMacroGoalUsecase(configRepository);

    healthService = _FakeHealthService();
    usecase = ImportWorkoutsUsecase(
      HealthImportRepository(healthService),
      configRepository,
      userActivityRepository,
      GetPhysicalActivityUsecase(
        PhysicalActivityRepository(PhysicalActivityDataSource()),
      ),
      LogUserActivityUsecase(
        AddUserActivityUsecase(userActivityRepository),
        AddTrackedDayUsecase(trackedDayRepository),
        getKcalGoalUsecase,
        getMacroGoalUsecase,
      ),
      provider,
    );

    deleteUsecase = DeleteUserActivityUsecase(
      userActivityRepository,
      configRepository,
    );

    ImportWorkoutsUsecase.clock = () => now;
    await configDataSource.setConfigHealthImportEnabled(true);
  });

  tearDown(() async {
    ImportWorkoutsUsecase.clock = DateTime.now;
    // deleteFromDisk removes only open boxes, so it runs before any close
    await Hive.deleteFromDisk();
  });

  // #1309: a backup wrote only the clock a workout was logged on, so one
  // logged in UTC−3 and restored in another zone moved by the difference.
  // Near the start of the window that put it outside, where the import did
  // not recognise it and filed it, and its credit, again.
  for (final (format, restore) in [
    (
      'JSON',
      (UserActivityDBO a) =>
          UserActivityDBO.fromJson(jsonDecode(jsonEncode(a.toJson()))),
    ),
    (
      'CSV',
      (UserActivityDBO a) => CsvDataExporter.parseUserActivitiesFromCsv(
        CsvDataExporter.userActivitiesToCsv([a]),
      ).single,
    ),
  ]) {
    test('a workout restored from $format after travel is not imported '
        'again', () async {
      // Each zone moves it one way or the other in the test's own zone.
      for (final offset in [-11 * 60, -180, 13 * 60]) {
        await activityBox.clear();
        // Ten minutes inside the window.
        final from = now.subtract(ImportWorkoutsUsecase.overlapTolerance);
        await configDataSource.setConfigHealthLastImportAt(now);
        final start = from.add(const Duration(minutes: 10));
        healthService.workouts = [_workout(start: start)];
        expect(await usecase.importNow(), 1);

        final filed = activityBox.values.single;
        final logged = UserActivityDBO(
          filed.id,
          filed.duration,
          filed.burnedKcal,
          filed.date,
          filed.physicalActivityDBO,
          userKcal: filed.userKcal,
          externalId: filed.externalId,
          sourceReportedKcal: filed.sourceReportedKcal,
          loggedUtcOffsetMinutes: offset,
        );
        await userActivityRepository.upsertAllUserActivityDBOs([
          restore(logged),
        ]);

        expect(await usecase.importNow(), 0, reason: 'offset $offset');
        expect(activityBox.length, 1);
      }
    });
  }

  group('ImportWorkoutsUsecase budget invariant', () {
    test(
      'an exact-midnight workout is listed on its credited logical day',
      () async {
        await configDataSource.setConfigDayStartOffsetHours(4);
        healthService.workouts = [_workout(start: DateTime(2026, 5, 23))];
        final base = await getKcalGoalUsecase.getKcalGoal(
          totalKcalActivitiesParam: 0,
        );

        expect(await usecase.importNow(), 1);
        expect(
          await userActivityRepository.getAllUserActivityByDate(
            DateTime(2026, 5, 22),
            dayStartOffsetHours: 4,
          ),
          hasLength(1),
        );
        expect(
          await userActivityRepository.getAllUserActivityByDate(
            DateTime(2026, 5, 23),
            dayStartOffsetHours: 4,
          ),
          isEmpty,
        );
        expect(
          (await trackedDayRepository.getTrackedDay(
            DateTime(2026, 5, 22),
          ))!.calorieGoal,
          closeTo(base + 500, 0.001),
        );
      },
    );

    test(
      'reconciliation never credits an exact-midnight workout twice',
      () async {
        await configDataSource.setConfigDayStartOffsetHours(4);
        healthService.workouts = [_workout(start: DateTime(2026, 5, 23))];
        final base = await getKcalGoalUsecase.getKcalGoal(
          totalKcalActivitiesParam: 0,
        );
        await usecase.importNow();

        for (var pass = 0; pass < 2; pass++) {
          await ensureTrackedDaysMatchEntries(provider, configDataSource);
          expect(trackedDayBox.keys, ['2026-05-22']);
          expect(
            trackedDayBox.get('2026-05-22')!.calorieGoal,
            closeTo(base + 500, 0.001),
          );
        }
        await SetDayBoundaryUsecase(
          provider,
          configDataSource,
        ).setDayBoundary(0, 0);
        expect(trackedDayBox.keys, ['2026-05-22', '2026-05-23']);
        expect(
          trackedDayBox.get('2026-05-23')!.calorieGoal,
          closeTo(base + 500, 0.001),
        );
        // The 22nd keeps its row for its goals (#1440), but counts nothing
        // and no longer carries the workout's credit.
        final left = trackedDayBox.get('2026-05-22')!;
        expect(left.calorieGoal, closeTo(base, 0.001));
        expect(left.caloriesTracked, 0);
        expect(TrackedDayEntity.fromTrackedDayDBO(left).hasConsumed, isFalse);
      },
    );

    test(
      'an imported workout becomes an activity and raises the day goal',
      () async {
        healthService.workouts = [_workout(start: DateTime(2026, 5, 23, 7, 0))];
        // Read before importing: the goal excluding activities is the base the
        // tracked day is created from, and it must not move afterwards.
        final baseKcalGoal = await getKcalGoalUsecase.getKcalGoal(
          totalKcalActivitiesParam: 0,
        );
        final baseCarbsGoal = await getMacroGoalUsecase.getCarbsGoal(
          baseKcalGoal,
        );

        final imported = await usecase.importNow();

        expect(imported, equals(1));
        final activities = await userActivityRepository.getAllUserActivityDBO();
        expect(activities, hasLength(1));
        expect(activities.single.burnedKcal, closeTo(500, 0.001));
        expect(activities.single.duration, closeTo(60, 0.001));
        expect(activities.single.externalId, equals('record-1'));
        expect(activities.single.date, equals(DateTime(2026, 5, 23, 7, 0)));

        final trackedDay = await trackedDayRepository.getTrackedDay(
          DateTime(2026, 5, 23),
        );
        expect(trackedDay, isNotNull);
        expect(trackedDay!.calorieGoal, closeTo(baseKcalGoal + 500, 0.001));
        expect(
          trackedDay.carbsGoal,
          closeTo(baseCarbsGoal + MacroCalc.getTotalCarbsGoal(500), 0.001),
        );
        expect(
          trackedDay.fatGoal,
          closeTo(
            await getMacroGoalUsecase.getFatsGoal(baseKcalGoal) +
                MacroCalc.getTotalFatsGoal(500),
            0.001,
          ),
        );
        expect(
          trackedDay.proteinGoal,
          closeTo(
            await getMacroGoalUsecase.getProteinsGoal(baseKcalGoal) +
                MacroCalc.getTotalProteinsGoal(500),
            0.001,
          ),
        );
      },
    );

    test(
      'a workout before the day boundary is filed on the previous day',
      () async {
        // 00:30 with a 03:00 boundary belongs to the 22nd's diary column, so
        // that is the day whose goal has to rise (#139).
        await configDataSource.setConfigDayStartOffsetHours(3);
        healthService.workouts = [
          _workout(start: DateTime(2026, 5, 23, 0, 30)),
        ];

        await usecase.importNow();

        expect(
          await trackedDayRepository.getTrackedDay(DateTime(2026, 5, 22)),
          isNotNull,
        );
        expect(
          await trackedDayRepository.getTrackedDay(DateTime(2026, 5, 23)),
          isNull,
        );
      },
    );

    test('the multiplier scales the credit, not the record', () async {
      await configDataSource.setConfigHealthWorkoutKcalMultiplier(0.7);
      healthService.workouts = [_workout(start: DateTime(2026, 5, 23, 7, 0))];
      final baseKcalGoal = await getKcalGoalUsecase.getKcalGoal(
        totalKcalActivitiesParam: 0,
      );

      await usecase.importNow();

      // 500 kcal reported, 70% credited: 350 toward the goal, 500 kept as
      // what the device actually said.
      final activity =
          (await userActivityRepository.getAllUserActivityDBO()).single;
      expect(activity.burnedKcal, closeTo(350, 0.001));
      expect(activity.userKcal, closeTo(350, 0.001));
      expect(activity.sourceReportedKcal, closeTo(500, 0.001));

      final trackedDay = await trackedDayRepository.getTrackedDay(
        DateTime(2026, 5, 23),
      );
      expect(trackedDay!.calorieGoal, closeTo(baseKcalGoal + 350, 0.001));
    });
  });

  group('ImportWorkoutsUsecase filtering', () {
    test('a record already imported is never imported again', () async {
      healthService.workouts = [_workout(start: DateTime(2026, 5, 23, 7, 0))];

      expect(await usecase.importNow(), equals(1));
      expect(await usecase.importNow(), equals(0));
      expect(
        await userActivityRepository.getAllUserActivityDBO(),
        hasLength(1),
      );
    });

    test('two records with the same id in one batch import once', () async {
      healthService.workouts = [
        _workout(start: DateTime(2026, 5, 23, 7, 0)),
        _workout(start: DateTime(2026, 5, 23, 9, 0)),
      ];

      expect(await usecase.importNow(), equals(1));
    });

    test('records without usable energy or duration are skipped', () async {
      healthService.workouts = [
        _workout(
          id: 'no-energy',
          start: DateTime(2026, 5, 23, 7, 0),
          energyBurnedKcal: null,
        ),
        _workout(
          id: 'zero-energy',
          start: DateTime(2026, 5, 23, 8, 0),
          energyBurnedKcal: 0,
        ),
        _workout(
          id: 'instant',
          start: DateTime(2026, 5, 23, 9, 0),
          duration: Duration.zero,
        ),
      ];

      expect(await usecase.importNow(), equals(0));
      expect(await userActivityRepository.getAllUserActivityDBO(), isEmpty);
      expect(await trackedDayRepository.getAllTrackedDaysDBO(), isEmpty);
    });

    // #948: on device the import read its window, stamped "Last import" and
    // filed nothing, with not one line in logcat to say why. A run now says
    // what it read and what it dropped, in counts only.
    test('a run reports what it skipped, in counts', () async {
      healthService.workouts = [
        _workout(
          id: 'no-energy',
          start: DateTime(2026, 5, 23, 7, 0),
          energyBurnedKcal: null,
        ),
        _workout(
          id: 'instant',
          start: DateTime(2026, 5, 23, 9, 0),
          duration: Duration.zero,
        ),
        _workout(id: 'good', start: DateTime(2026, 5, 23, 10, 0)),
      ];
      final messages = <String>[];
      final subscription = Logger.root.onRecord
          .where((record) => record.loggerName == 'ImportWorkoutsUsecase')
          .listen((record) => messages.add(record.message));
      addTearDown(subscription.cancel);

      await usecase.importNow();
      await usecase.importNow();

      expect(messages, [
        'Workout import read 3 workout(s): 1 imported, 0 updated, '
            '2 without energy or duration, 0 already imported or deleted',
        'Workout import read 3 workout(s): 0 imported, 0 updated, '
            '2 without energy or duration, 1 already imported or deleted',
      ]);
    });

    test('an empty window is reported too', () async {
      final messages = <String>[];
      final subscription = Logger.root.onRecord
          .where((record) => record.loggerName == 'ImportWorkoutsUsecase')
          .listen((record) => messages.add(record.message));
      addTearDown(subscription.cancel);

      await usecase.importNow();

      expect(messages, ['Workout import read 0 workout(s)']);
    });

    test('nothing is read at all while the user has not opted in', () async {
      await configDataSource.setConfigHealthImportEnabled(false);
      healthService.workouts = [_workout(start: DateTime(2026, 5, 23, 7, 0))];

      expect(await usecase.importNow(), equals(0));
      expect(healthService.readWorkoutsCalls, isZero);
    });
  });

  group('ImportWorkoutsUsecase window and watermark', () {
    test('the first run backfills, later runs follow the watermark', () async {
      await usecase.importNow();

      expect(
        healthService.lastFrom,
        equals(
          now
              .subtract(const Duration(days: 30))
              .subtract(ImportWorkoutsUsecase.overlapTolerance),
        ),
      );
      expect(healthService.lastTo, equals(now));

      final later = now.add(const Duration(hours: 2));
      ImportWorkoutsUsecase.clock = () => later;
      await usecase.importNow();

      // The watermark from the first run, pulled back by the overlap
      // tolerance so a late-syncing workout still gets picked up.
      expect(
        healthService.lastFrom,
        equals(now.subtract(ImportWorkoutsUsecase.overlapTolerance)),
      );
    });

    test('the watermark advances even when nothing was imported', () async {
      await usecase.importNow();

      final config = await configRepository.getConfig();
      expect(config.healthLastImportAt, equals(now));
    });
  });

  group('ImportWorkoutsUsecase background entry point', () {
    test('importIfDue debounces repeated resumes', () async {
      healthService.workouts = [_workout(start: DateTime(2026, 5, 23, 7, 0))];

      expect(await usecase.importIfDue(), equals(1));
      expect(healthService.readWorkoutsCalls, equals(1));

      ImportWorkoutsUsecase.clock = () => now.add(const Duration(minutes: 5));
      expect(await usecase.importIfDue(), equals(0));
      expect(healthService.readWorkoutsCalls, equals(1));

      ImportWorkoutsUsecase.clock = () => now.add(const Duration(minutes: 20));
      expect(await usecase.importIfDue(), equals(0));
      expect(healthService.readWorkoutsCalls, equals(2));
    });

    test('a failing health store is swallowed in the background and raised '
        'on the user-initiated path', () async {
      healthService.throwOnRead = true;

      expect(await usecase.importIfDue(), equals(0));
      expect(() => usecase.importNow(), throwsStateError);
    });

    // Health Connect meters every app's requests; once the quota is spent each
    // read is refused until it refills. Retrying at every resume only spends
    // it again, so the background path waits the back-off out.
    test('a rate-limited read parks background imports for the back-off, '
        'then retries', () async {
      healthService.errorOnRead = PlatformException(
        code: 'health_connect_rate_limited',
        message: 'Rate limited request quota has been exceeded.',
      );

      expect(await usecase.importIfDue(), equals(0));
      expect(healthService.readWorkoutsCalls, equals(1));

      // Still inside the back-off: not even the 15-minute debounce applies,
      // because the watermark never moved.
      ImportWorkoutsUsecase.clock = () => now.add(const Duration(minutes: 30));
      expect(await usecase.importIfDue(), equals(0));
      expect(healthService.readWorkoutsCalls, equals(1));

      healthService.errorOnRead = null;
      healthService.workouts = [_workout(start: DateTime(2026, 5, 23, 7, 0))];
      ImportWorkoutsUsecase.clock = () =>
          now.add(ImportWorkoutsUsecase.rateLimitBackoff);
      expect(await usecase.importIfDue(), equals(1));
      expect(healthService.readWorkoutsCalls, equals(2));
    });

    test('a rate limit leaves the watermark alone and the user-initiated '
        'path still asks', () async {
      healthService.errorOnRead = PlatformException(
        code: 'health_connect_rate_limited',
      );

      await usecase.importIfDue();

      final config = await configRepository.getConfig();
      expect(config.healthLastImportAt, isNull);
      expect(() => usecase.importNow(), throwsA(isA<PlatformException>()));
    });

    test('any other platform error does not start a back-off', () async {
      healthService.errorOnRead = PlatformException(
        code: 'health_connect_unavailable',
      );

      await usecase.importIfDue();
      await usecase.importIfDue();

      expect(healthService.readWorkoutsCalls, equals(2));
    });
  });

  // #944: the boxes every write below goes through are resolved from
  // HiveDBProvider at the moment of the call, and switching profiles swaps
  // that box-set in place. A run that read profile A's opt-in flag and came
  // back from the platform under profile B used to file A's workouts, and A's
  // watermark, into B — a profile that never opted in.
  group('ImportWorkoutsUsecase profile isolation', () {
    test('a switch during the platform read files nothing', () async {
      healthService.workouts = [_workout(start: DateTime(2026, 5, 23, 7, 0))];
      healthService.readGate = Completer<void>();

      final run = usecase.importNow();
      // The switch lands while the health store is still answering, which is
      // the long await and the likeliest moment for it.
      provider.activeProfileId = 'profile-b';
      healthService.readGate!.complete();

      expect(await run, equals(0));
      expect(await userActivityRepository.getAllUserActivityDBO(), isEmpty);
    });

    test(
      'a switch during the platform read leaves the watermark alone',
      () async {
        // The watermark matters as much as the rows: written into B it would
        // debounce B's own first import and silently narrow its backfill window.
        healthService.workouts = [_workout(start: DateTime(2026, 5, 23, 7, 0))];
        healthService.readGate = Completer<void>();

        final run = usecase.importNow();
        provider.activeProfileId = 'profile-b';
        healthService.readGate!.complete();
        await run;

        expect((await configRepository.getConfig()).healthLastImportAt, isNull);
      },
    );

    test('the abandoned window is imported again on the next run', () async {
      // Abandoning is only cheap if nothing is lost by it. Switching back and
      // running again has to produce the workout the first run walked away
      // from.
      healthService.workouts = [_workout(start: DateTime(2026, 5, 23, 7, 0))];
      healthService.readGate = Completer<void>();

      final abandoned = usecase.importNow();
      provider.activeProfileId = 'profile-b';
      healthService.readGate!.complete();
      expect(await abandoned, equals(0));

      provider.activeProfileId = 'profile-a';
      expect(await usecase.importNow(), equals(1));
      expect(
        await userActivityRepository.getAllUserActivityDBO(),
        hasLength(1),
      );
    });

    test('a switch while the workout waits for the tracked-day lock files '
        'nothing', () async {
      // #1317 review: the switch holds the lock from the box swap on, so
      // the run gets past its own profile check and then waits for it.
      healthService.workouts = [_workout(start: DateTime(2026, 5, 23, 7, 0))];
      final switchDone = Completer<void>();
      final switching = withTrackedDayLock(() => switchDone.future);

      final run = usecase.importNow();
      await pumpEventQueue();
      provider.activeProfileId = 'profile-b';
      switchDone.complete();
      await switching;

      expect(await run, equals(0));
      expect(await userActivityRepository.getAllUserActivityDBO(), isEmpty);
      expect(trackedDayBox.isEmpty, isTrue);
    });

    test(
      'a caller on another profile does not join the run in flight',
      () async {
        // The serialization guard is only sound for callers asking the same
        // question. Handing B the answer to A's question would report A's count
        // as B's and skip the import B asked for.
        healthService.workouts = [_workout(start: DateTime(2026, 5, 23, 7, 0))];
        healthService.readGate = Completer<void>();

        final onA = usecase.importNow();
        provider.activeProfileId = 'profile-b';
        final onB = usecase.importNow();
        healthService.readGate!.complete();

        await onA;
        await onB;
        expect(
          healthService.readWorkoutsCalls,
          equals(2),
          reason: 'B must read the platform for itself, not inherit A\'s read',
        );
      },
    );
  });

  group('ImportWorkoutsUsecase serialization', () {
    test('two overlapping runs import the workout once', () async {
      // Startup and a resume landing on top of each other: without a guard
      // both read the same window, both find nothing filed against the
      // record yet, and both write it — one session, two diary rows, the
      // day's goal raised twice.
      healthService.workouts = [_workout(start: DateTime(2026, 5, 23, 7, 0))];
      healthService.readGate = Completer<void>();

      final first = usecase.importNow();
      final second = usecase.importNow();
      healthService.readGate!.complete();

      expect(await first, equals(1));
      expect(await second, equals(1));
      expect(healthService.readWorkoutsCalls, equals(1));
      expect(
        await userActivityRepository.getAllUserActivityDBO(),
        hasLength(1),
      );
    });

    test('a background run joins the manual one already in flight', () async {
      healthService.workouts = [_workout(start: DateTime(2026, 5, 23, 7, 0))];
      healthService.readGate = Completer<void>();

      final manual = usecase.importNow();
      final background = usecase.importIfDue();
      healthService.readGate!.complete();

      expect(await manual, equals(1));
      expect(await background, equals(1));
      expect(healthService.readWorkoutsCalls, equals(1));
    });

    test('a background run that joins one hears of updated workouts', () async {
      healthService.workouts = [
        _workout(start: DateTime(2026, 5, 23, 7, 0), energyBurnedKcal: 100),
      ];
      await usecase.importNow();
      healthService.workouts = [_workout(start: DateTime(2026, 5, 23, 7, 0))];
      healthService.readGate = Completer<void>();

      final manual = usecase.importNow();
      final background = usecase.importIfDue();
      healthService.readGate!.complete();

      expect(await manual, 0);
      expect(await background, 1);
    });

    test('a failed run does not wedge the next one', () async {
      healthService.throwOnRead = true;
      await expectLater(usecase.importNow(), throwsStateError);

      healthService.throwOnRead = false;
      healthService.workouts = [_workout(start: DateTime(2026, 5, 23, 7, 0))];

      expect(await usecase.importNow(), equals(1));
    });
  });

  group('ImportWorkoutsUsecase deletion', () {
    test('a deleted workout is not imported again', () async {
      // The window deliberately overlaps the last one, and the dedupe set is
      // built from the activities on file — so without a tombstone the very
      // next run would hand the user back the workout they just deleted.
      healthService.workouts = [_workout(start: DateTime(2026, 5, 23, 7, 0))];
      expect(await usecase.importNow(), equals(1));

      final imported =
          (await userActivityRepository.getAllUserActivityDBO()).single;
      await deleteUsecase.deleteUserActivity(
        UserActivityEntity.fromUserActivityDBO(imported),
      );

      ImportWorkoutsUsecase.clock = () => now.add(const Duration(hours: 2));

      expect(await usecase.importNow(), equals(0));
      expect(await userActivityRepository.getAllUserActivityDBO(), isEmpty);
    });

    test('the tombstone outlives a re-import of the whole window', () async {
      healthService.workouts = [
        _workout(id: 'kept', start: DateTime(2026, 5, 23, 7, 0)),
        _workout(id: 'unwanted', start: DateTime(2026, 5, 23, 9, 0)),
      ];
      await usecase.importNow();

      final unwanted = (await userActivityRepository.getAllUserActivityDBO())
          .firstWhere((activity) => activity.externalId == 'unwanted');
      await deleteUsecase.deleteUserActivity(
        UserActivityEntity.fromUserActivityDBO(unwanted),
      );

      // Back to a full backfill, as a fresh watermark-less run would do.
      await configRepository.setConfigHealthLastImportAt(null);
      ImportWorkoutsUsecase.clock = () => now.add(const Duration(hours: 2));

      expect(await usecase.importNow(), equals(0));
      final remaining = await userActivityRepository.getAllUserActivityDBO();
      expect(remaining, hasLength(1));
      expect(remaining.single.externalId, equals('kept'));
    });

    test('deleting a manually logged activity records nothing', () async {
      await userActivityRepository.addUserActivity(
        UserActivityEntity(
          'manual-1',
          30,
          200,
          DateTime(2026, 5, 23, 7, 0),
          PhysicalActivityEntity.custom,
          userKcal: 200,
        ),
      );

      await deleteUsecase.deleteUserActivity(
        UserActivityEntity.fromUserActivityDBO(
          (await userActivityRepository.getAllUserActivityDBO()).single,
        ),
      );

      final config = await configRepository.getConfig();
      expect(config.healthDeletedExternalIds, isEmpty);
    });
  });

  group('ImportWorkoutsUsecase activity mapping', () {
    test(
      'a known workout type is filed under its compendium activity',
      () async {
        healthService.workouts = [
          _workout(
            activityTypeName: 'RUNNING',
            start: DateTime(2026, 5, 23, 7, 0),
          ),
        ];

        await usecase.importNow();

        final activity =
            (await userActivityRepository.getAllUserActivityDBO()).single;
        expect(activity.physicalActivityDBO.code, equals('12150'));
        expect(
          activity.physicalActivityDBO.specificActivity,
          equals('running'),
        );
      },
    );

    test('an unmapped workout type becomes a named Custom activity', () async {
      healthService.workouts = [
        _workout(
          activityTypeName: 'ROWING_MACHINE',
          start: DateTime(2026, 5, 23, 7, 0),
        ),
      ];

      await usecase.importNow();

      final activity =
          (await userActivityRepository.getAllUserActivityDBO()).single;
      expect(
        activity.physicalActivityDBO.code,
        equals(PhysicalActivityEntity.customCode),
      );
      expect(
        activity.physicalActivityDBO.specificActivity,
        equals('Rowing machine'),
      );
    });
  });

  // A health store can hold a session before all of its calories have
  // synced. The row filed from the first part used to keep that figure.
  group('ImportWorkoutsUsecase energy refresh', () {
    final start = DateTime(2026, 5, 23, 7, 0);
    final day = DateTime(2026, 5, 23);

    /// Of the last [importWith].
    late WorkoutImportReport report;

    Future<UserActivityEntity> row() async =>
        UserActivityEntity.fromUserActivityDBO(
          (await userActivityRepository.getAllUserActivityDBO()).single,
        );

    /// The base goals of a day with no activity on it, and what they have to
    /// be with [kcal] credited.
    Future<void> expectDayCredited(double kcal, {DateTime? on}) async {
      final base = await getKcalGoalUsecase.getKcalGoal(
        totalKcalActivitiesParam: 0,
      );
      final tracked = (await trackedDayRepository.getTrackedDay(on ?? day))!;
      expect(tracked.calorieGoal, closeTo(base + kcal, 0.001));
      expect(
        tracked.carbsGoal,
        closeTo(
          await getMacroGoalUsecase.getCarbsGoal(base) +
              MacroCalc.getTotalCarbsGoal(kcal),
          0.001,
        ),
      );
      expect(
        tracked.fatGoal,
        closeTo(
          await getMacroGoalUsecase.getFatsGoal(base) +
              MacroCalc.getTotalFatsGoal(kcal),
          0.001,
        ),
      );
      expect(
        tracked.proteinGoal,
        closeTo(
          await getMacroGoalUsecase.getProteinsGoal(base) +
              MacroCalc.getTotalProteinsGoal(kcal),
          0.001,
        ),
      );
    }

    Future<void> importWith(double? kcal, {String type = 'RUNNING'}) async {
      healthService.workouts = [
        _workout(start: start, energyBurnedKcal: kcal, activityTypeName: type),
      ];
      report = await usecase.syncNow();
    }

    test('a higher figure raises the row and its day', () async {
      await importWith(40);
      await importWith(500);

      expect((await row()).burnedKcal, closeTo(500, 0.001));
      expect((await row()).userKcal, closeTo(500, 0.001));
      expect((await row()).sourceReportedKcal, closeTo(500, 0.001));
      expect((await row()).externalId, 'record-1');
      expect(report.energyUpdated, 1);
      await expectDayCredited(500);
    });

    test('a lower figure takes the difference back', () async {
      await importWith(500);
      await importWith(320);

      expect((await row()).burnedKcal, closeTo(320, 0.001));
      await expectDayCredited(320);
    });

    test("a workout goes by the user's macro split, from the import over two "
        'corrections to deleting it', () async {
      await configRepository.setUserMacroPct(0.05, 0.2, 0.75);
      final base = await getKcalGoalUsecase.getKcalGoal(
        totalKcalActivitiesParam: 0,
      );

      Future<void> expectSplitOf(double kcal) async {
        final tracked = (await trackedDayRepository.getTrackedDay(day))!;
        expect(tracked.calorieGoal, closeTo(kcal, 0.001));
        expect(tracked.carbsGoal, closeTo(kcal * 0.05 / 4, 0.001));
        expect(tracked.fatGoal, closeTo(kcal * 0.75 / 9, 0.001));
        expect(tracked.proteinGoal, closeTo(kcal * 0.2 / 4, 0.001));
      }

      await importWith(500);
      await expectSplitOf(base + 500);
      await importWith(620);
      await expectSplitOf(base + 620);
      await importWith(320);
      await expectSplitOf(base + 320);

      final deleted = await deleteUsecase.deleteUserActivity(await row());
      final addTrackedDay = AddTrackedDayUsecase(trackedDayRepository);
      await addTrackedDay.reduceDayCalorieGoal(day, deleted!.burnedKcal);
      await addTrackedDay.addDayActivityMacroGoals(day, -deleted.burnedKcal);
      await expectSplitOf(base);
    });

    test('an unchanged figure writes nothing', () async {
      await importWith(500);
      await importWith(500);

      expect(report.energyUpdated, 0);
      await expectDayCredited(500);
    });

    test('a figure that went missing leaves the row alone', () async {
      await importWith(500);
      await importWith(null);

      expect((await row()).burnedKcal, closeTo(500, 0.001));
      await expectDayCredited(500);
    });

    test('the credit share the row was filed with is kept', () async {
      await configDataSource.setConfigHealthWorkoutKcalMultiplier(0.7);
      await importWith(100);
      // Moving the slider never changed rows already on file.
      await configDataSource.setConfigHealthWorkoutKcalMultiplier(1);
      await importWith(500);

      expect((await row()).burnedKcal, closeTo(350, 0.001));
      expect((await row()).sourceReportedKcal, closeTo(500, 0.001));
      await expectDayCredited(350);
    });

    test('a workout whose length the user edited keeps their figure', () async {
      await importWith(100);
      final edited = await UpdateUserActivityUsecase(
        userActivityRepository,
        _UnusedGetUser(),
      ).updateUserActivity(await row(), 30);
      await importWith(500);

      expect(edited!.burnedKcal, closeTo(50, 0.001));
      expect((await row()).burnedKcal, closeTo(50, 0.001));
      expect((await row()).duration, 30);
      expect(report.energyUpdated, 0);
    });

    test('a custom workout whose kcal the user edited keeps it', () async {
      await importWith(100, type: 'OTHER');
      expect((await row()).physicalActivityEntity.isCustom, isTrue);
      await UpdateUserActivityUsecase(
        userActivityRepository,
        _UnusedGetUser(),
      ).updateUserActivity(await row(), 250);
      await importWith(500, type: 'OTHER');

      expect((await row()).burnedKcal, 250);
      expect(report.energyUpdated, 0);
    });

    for (final (format, restore) in [
      (
        'JSON',
        (UserActivityDBO a) =>
            UserActivityDBO.fromJson(jsonDecode(jsonEncode(a.toJson()))),
      ),
      (
        'CSV',
        (UserActivityDBO a) => CsvDataExporter.parseUserActivitiesFromCsv(
          CsvDataExporter.userActivitiesToCsv([a]),
        ).single,
      ),
    ]) {
      test('a custom workout edited twice keeps its kcal through a $format '
          'backup', () async {
        await importWith(100, type: 'OTHER');
        final edit = UpdateUserActivityUsecase(
          userActivityRepository,
          _UnusedGetUser(),
        );
        await edit.updateUserActivity(await row(), 250);
        await edit.updateUserActivity(await row(), 180);
        final backup = restore(activityBox.values.single);
        await activityBox.clear();
        await userActivityRepository.upsertAllUserActivityDBOs([backup]);

        await importWith(500, type: 'OTHER');

        expect((await row()).burnedKcal, 180);
        expect(report.imported, 0);
        expect(report.energyUpdated, 0);

        // The restored row can be edited again and is still left alone.
        await edit.updateUserActivity(await row(), 90);
        await importWith(600, type: 'OTHER');

        expect((await row()).burnedKcal, 90);
        expect(report.imported, 0);
        expect(report.energyUpdated, 0);
      });
    }

    for (final (what, editedTo, copiedKcal, copiedMinutes, originalKcal) in [
      ('an edited', 250.0, 250.0, 0.0, 250.0),
      // The next import still completes the original, not the copy.
      ('an unedited', null, 100.0, 60.0, 500.0),
    ]) {
      test('a copy of $what custom workout is an entry of its own', () async {
        await importWith(100, type: 'OTHER');
        final edit = UpdateUserActivityUsecase(
          userActivityRepository,
          _UnusedGetUser(),
        );
        if (editedTo != null) {
          await edit.updateUserActivity(await row(), editedTo);
        }
        final original = await row();
        final otherDay = DateTime(2026, 5, 22);
        final detail = ActivityDetailBloc(
          GetUserUsecase(UserRepository(UserDataSource(provider))),
          AddUserActivityUsecase(userActivityRepository),
          AddTrackedDayUsecase(trackedDayRepository),
          getKcalGoalUsecase,
          getMacroGoalUsecase,
          _UnusedAddTemplate(),
          _UnusedGetTemplates(),
          addUserActivities: AddUserActivitiesUsecase(userActivityRepository),
        );
        addTearDown(detail.close);
        expect(await detail.copyActivities([original], otherDay), isTrue);
        final copyId = activityBox.values.last.id;
        expect(copyId, isNot(original.id));

        await importWith(500, type: 'OTHER');

        expect(report.imported, 0);
        expect(report.energyUpdated, editedTo == null ? 1 : 0);
        expect(activityBox.length, 2);
        Future<UserActivityEntity> stored(String id) async =>
            (await userActivityRepository.getUserActivityById(id))!;
        final kept = await stored(original.id);
        expect(kept.externalId, 'record-1');
        expect(kept.burnedKcal, closeTo(originalKcal, 0.001));
        expect(kept.duration, original.duration);
        final copy = await stored(copyId);
        expect(copy.externalId, isNull);
        // Still marked as coming from the health store, so that the daily
        // totals leave its energy out (#1674).
        expect(copy.sourceReportedKcal, original.sourceReportedKcal);
        expect(copy.sourceReportedKcal, isNotNull);
        expect(copy.burnedKcal, closeTo(copiedKcal, 0.001));
        expect(copy.duration, closeTo(copiedMinutes, 0.001));
        await expectDayCredited(copiedKcal, on: otherDay);

        await edit.updateUserActivity(copy, 90);
        expect((await stored(copyId)).duration, copy.duration);
        expect(await stored(original.id), kept);
      });
    }

    // Versions up to 2.7.0 wrote the same 0, and it is all that marks these
    // rows, on file or in a backup.
    test('a custom workout edited by an older version is kept', () async {
      await importWith(100, type: 'OTHER');
      final filed = await row();
      await activityBox.clear();
      await activityBox.add(
        UserActivityDBO(
          filed.id,
          0,
          250,
          filed.date,
          PhysicalActivityDBO.fromPhysicalActivityEntity(
            filed.physicalActivityEntity,
          ),
          userKcal: 250,
          externalId: filed.externalId,
          sourceReportedKcal: filed.sourceReportedKcal,
        ),
      );

      await importWith(500, type: 'OTHER');

      expect((await row()).burnedKcal, 250);
      expect(report.imported, 0);
      expect(report.energyUpdated, 0);
    });

    test('a hand-logged custom activity at the same time is none of the '
        "import's business", () async {
      await activityBox.add(
        UserActivityDBO(
          'by-hand',
          60,
          200,
          start,
          PhysicalActivityDBO.fromPhysicalActivityEntity(
            PhysicalActivityEntity.customNamed('Gardening'),
          ),
          userKcal: 200,
        ),
      );
      final byHand = await userActivityRepository.getUserActivityById(
        'by-hand',
      );
      await UpdateUserActivityUsecase(
        userActivityRepository,
        _UnusedGetUser(),
      ).updateUserActivity(byHand!, 320);

      await importWith(100, type: 'OTHER');
      await importWith(500, type: 'OTHER');

      expect(activityBox.length, 2);
      final after = await userActivityRepository.getUserActivityById('by-hand');
      expect(after!.duration, 60);
      expect(after.burnedKcal, 320);
      expect(report.energyUpdated, 1);
    });

    test('an unedited custom workout is updated', () async {
      await importWith(100, type: 'OTHER');
      await importWith(500, type: 'OTHER');

      expect((await row()).burnedKcal, closeTo(500, 0.001));
      expect((await row()).duration, closeTo(60, 0.001));
      await expectDayCredited(500);
    });

    test('a deleted workout stays deleted', () async {
      await importWith(100);
      await deleteUsecase.deleteUserActivity(await row());
      await importWith(500);

      expect(await userActivityRepository.getAllUserActivityDBO(), isEmpty);
      expect(report.energyUpdated, 0);
    });

    test('two rows holding one record are left alone', () async {
      await importWith(100);
      await activityBox.add(
        UserActivityDBO.fromUserActivityEntity(await row()),
      );
      await importWith(500);

      expect(report.energyUpdated, 0);
      await expectDayCredited(100);
    });

    test(
      'the difference lands on the logical day the row is listed on',
      () async {
        await configDataSource.setConfigDayStartOffsetHours(3);
        healthService.workouts = [
          _workout(start: DateTime(2026, 5, 23, 0, 30), energyBurnedKcal: 100),
        ];
        await usecase.importNow();
        healthService.workouts = [
          _workout(start: DateTime(2026, 5, 23, 0, 30), energyBurnedKcal: 500),
        ];
        await usecase.importNow();

        await expectDayCredited(500, on: DateTime(2026, 5, 22));
        expect(await trackedDayRepository.getTrackedDay(day), isNull);
      },
    );

    test('a profile switch before the lock is taken changes nothing', () async {
      await importWith(100);
      healthService.workouts = [_workout(start: start)];
      final switchDone = Completer<void>();
      final switching = withTrackedDayLock(() => switchDone.future);

      final run = usecase.importNow();
      await pumpEventQueue();
      provider.activeProfileId = 'profile-b';
      switchDone.complete();
      await switching;
      await run;

      expect((await row()).burnedKcal, closeTo(100, 0.001));
      await expectDayCredited(100);
    });
  });

  group('ImportWorkoutsUsecase day boundary', () {
    test('a boundary moved during the platform read is the one the workout '
        'is credited under', () async {
      // 02:30 is the 23rd at a 00:00 boundary and the 22nd at 04:00.
      healthService.workouts = [_workout(start: DateTime(2026, 5, 23, 2, 30))];
      healthService.readGate = Completer<void>();

      final run = usecase.importNow();
      await SetDayBoundaryUsecase(
        provider,
        configDataSource,
      ).setDayBoundary(4, 0);
      healthService.readGate!.complete();

      expect(await run, equals(1));
      expect(
        trackedDayBox.containsKey('2026-05-22'),
        isTrue,
        reason: 'the Diary lists the workout on the 22nd now',
      );
      expect(trackedDayBox.containsKey('2026-05-23'), isFalse);
    });
  });

  // The same use case over the real Android service, so the failure paths of
  // the Health Connect reads are checked where they matter: in the diary and
  // the watermark.
  group('ImportWorkoutsUsecase over Health Connect', () {
    late _FakeWorkoutReader reader;
    late ImportWorkoutsUsecase androidUsecase;

    final sessionStart = DateTime(2026, 5, 22, 18, 0);

    setUp(() {
      reader = _FakeWorkoutReader();
      androidUsecase = ImportWorkoutsUsecase(
        HealthImportRepository(
          HealthPackageService(
            _UntouchableHealth(),
            workoutReader: reader,
            platform: HealthTargetPlatform.android,
          ),
        ),
        configRepository,
        userActivityRepository,
        GetPhysicalActivityUsecase(
          PhysicalActivityRepository(PhysicalActivityDataSource()),
        ),
        LogUserActivityUsecase(
          AddUserActivityUsecase(userActivityRepository),
          AddTrackedDayUsecase(trackedDayRepository),
          getKcalGoalUsecase,
          getMacroGoalUsecase,
        ),
        provider,
      );
      reader.sessions = [
        ExternalWorkout(
          id: 'hc-session-1',
          start: sessionStart,
          end: sessionStart.add(const Duration(hours: 1)),
          activityTypeName: 'FLEXIBILITY',
          sourceAppName: 'com.fitbit.FitbitMobile',
        ),
      ];
    });

    // #948: the bucket began before the session, so no record started inside
    // it and the workout was dropped as having no energy.
    test('a workout whose calories began before it lands on its day, '
        'once', () async {
      reader.calorieRecords = [
        CalorieRecord(
          start: sessionStart.subtract(const Duration(minutes: 5)),
          end: sessionStart.add(const Duration(hours: 1, minutes: 5)),
          kcal: 420,
          sourceName: 'com.fitbit.FitbitMobile',
        ),
      ];

      expect(await androidUsecase.importNow(), equals(1));

      final activities = await userActivityRepository.getAllUserActivityDBO();
      expect(activities, hasLength(1));
      expect(activities.single.externalId, equals('hc-session-1'));
      expect(activities.single.sourceReportedKcal, closeTo(360, 0.001));
      expect(trackedDayBox.containsKey('2026-05-22'), isTrue);

      // The next run re-reads the overlap and files nothing new.
      ImportWorkoutsUsecase.clock = () => now.add(const Duration(hours: 2));
      expect(await androidUsecase.importNow(), equals(0));
      expect(
        await userActivityRepository.getAllUserActivityDBO(),
        hasLength(1),
      );
    });

    test(
      'a workout whose calories are one all-day record is not filed',
      () async {
        reader.calorieRecords = [
          CalorieRecord(
            start: DateTime(2026, 5, 22),
            end: DateTime(2026, 5, 23),
            kcal: 2400,
            sourceName: 'com.fitbit.FitbitMobile',
          ),
        ];

        expect(await androidUsecase.importNow(), equals(0));
        expect(await userActivityRepository.getAllUserActivityDBO(), isEmpty);
        expect(trackedDayBox.isEmpty, isTrue);
      },
    );

    test('calories that arrive after the session complete the workout on '
        'the next run', () async {
      CalorieRecord quarter(int index) => CalorieRecord(
        start: sessionStart.add(Duration(minutes: 15 * index)),
        end: sessionStart.add(Duration(minutes: 15 * (index + 1))),
        kcal: 100,
        sourceName: 'com.fitbit.FitbitMobile',
      );
      reader.calorieRecords = [quarter(0)];
      expect(await androidUsecase.importIfDue(), equals(1));

      reader.calorieRecords = [for (var i = 0; i < 4; i++) quarter(i)];
      ImportWorkoutsUsecase.clock = () => now.add(const Duration(hours: 1));

      // The home page reloads the diary on anything but zero.
      expect(await androidUsecase.importIfDue(), equals(1));
      final row = (await userActivityRepository.getAllUserActivityDBO()).single;
      expect(row.sourceReportedKcal, closeTo(400, 0.001));
    });

    // #1459: the calorie read used to answer a rate limit with an empty list.
    test('a rate-limited calorie read files nothing, leaves the watermark, '
        'and the run after the back-off imports the workout', () async {
      reader.calorieRecords = [
        CalorieRecord(
          start: sessionStart,
          end: sessionStart.add(const Duration(hours: 1)),
          kcal: 180,
          sourceName: 'com.fitbit.FitbitMobile',
        ),
      ];
      reader.calorieError = PlatformException(
        code: HealthConnectWorkoutReader.rateLimitedCode,
      );

      expect(await androidUsecase.importIfDue(), equals(0));
      expect(await userActivityRepository.getAllUserActivityDBO(), isEmpty);
      expect((await configRepository.getConfig()).healthLastImportAt, isNull);

      reader.calorieError = null;
      ImportWorkoutsUsecase.clock = () =>
          now.add(ImportWorkoutsUsecase.rateLimitBackoff);
      expect(await androidUsecase.importIfDue(), equals(1));
    });

    test('a rate-limited active calorie read is not taken for a workout '
        'without active calories', () async {
      // Falling back to the total here would file 41 kcal instead of 332.
      reader.calorieRecords = [
        CalorieRecord(
          start: sessionStart.add(const Duration(minutes: 25)),
          end: sessionStart.add(const Duration(minutes: 30)),
          kcal: 41,
          sourceName: 'com.fitbit.FitbitMobile',
        ),
      ];
      reader.activeCalorieError = PlatformException(
        code: HealthConnectWorkoutReader.rateLimitedCode,
      );

      expect(await androidUsecase.importIfDue(), equals(0));
      expect(await userActivityRepository.getAllUserActivityDBO(), isEmpty);
      expect((await configRepository.getConfig()).healthLastImportAt, isNull);

      reader.activeCalorieError = null;
      reader.activeCalorieRecords = [
        CalorieRecord(
          start: sessionStart,
          end: sessionStart.add(const Duration(hours: 1)),
          kcal: 332,
          sourceName: 'com.fitbit.FitbitMobile',
        ),
      ];
      ImportWorkoutsUsecase.clock = () =>
          now.add(ImportWorkoutsUsecase.rateLimitBackoff);
      expect(await androidUsecase.importIfDue(), equals(1));
      expect(
        (await userActivityRepository.getAllUserActivityDBO())
            .single
            .sourceReportedKcal,
        closeTo(332, 0.001),
      );
    });

    test('a failed calorie read reaches the user-initiated path', () async {
      reader.calorieError = PlatformException(
        code: 'health_connect_unavailable',
      );

      await expectLater(
        androidUsecase.importNow(),
        throwsA(isA<PlatformException>()),
      );
      expect((await configRepository.getConfig()).healthLastImportAt, isNull);
    });

    test(
      'an empty Health Connect files nothing and covers the window',
      () async {
        reader.sessions = const [];

        expect(await androidUsecase.importNow(), equals(0));
        expect(await userActivityRepository.getAllUserActivityDBO(), isEmpty);
        expect(
          (await configRepository.getConfig()).healthLastImportAt,
          equals(now),
        );
      },
    );
  });
}
