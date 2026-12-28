import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:health/health.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/health/health_package_service.dart';
import 'package:opennutritracker/core/data/data_source/health/health_service.dart';
import 'package:opennutritracker/core/data/data_source/physical_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/data_source/user_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/health_import_repository.dart';
import 'package:opennutritracker/core/data/repository/physical_activity_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/workout_import_report.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_activity_usercase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_physical_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/import_workouts_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/log_user_activity_usecase.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';

import '../fixture/user_entity_fixtures.dart';
import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

const _samsungHealth = 'com.sec.android.app.shealth';

/// The records in a faked Health Connect. Sessions and calories are answered
/// through the app's own channel, each filtered by the window that was asked
/// for, so the whole read path runs for real.
class _FakeHealthConnect extends Fake implements Health {
  final sessions = <Map<String, Object?>>[];
  final calories = <Map<String, Object?>>[];
  final activeCalories = <Map<String, Object?>>[];

  bool granted = true;
  PlatformException? readError;

  /// Holds the session reads open, one gate per read.
  final readGates = <Completer<void>>[];
  final windows = <(DateTime, DateTime)>[];

  void addSession(
    String id,
    DateTime start, {
    Duration duration = const Duration(minutes: 40),
  }) => sessions.add({
    'uuid': id,
    'activityTypeName': 'RUNNING',
    'startMillis': start.millisecondsSinceEpoch,
    'endMillis': start.add(duration).millisecondsSinceEpoch,
    'sourceName': _samsungHealth,
  });

  void addCalories(
    DateTime start,
    double kcal, {
    Duration duration = const Duration(minutes: 40),
    bool active = false,
  }) => (active ? activeCalories : calories).add({
    'startMillis': start.millisecondsSinceEpoch,
    'endMillis': start.add(duration).millisecondsSinceEpoch,
    'kcal': kcal,
    'sourceName': _samsungHealth,
  });

  /// A session and a total calories record over the same time. Samsung
  /// documents that it writes these two types for an exercise, not how their
  /// times relate; that part is an assumption.
  void addWorkout(String id, DateTime start, {double kcal = 300}) {
    addSession(id, start);
    addCalories(start, kcal);
  }

  static List<Map<String, Object?>> _startingIn(
    List<Map<String, Object?>> records,
    int from,
    int to,
  ) => [
    for (final record in records)
      if (record['startMillis'] as int >= from &&
          (record['startMillis'] as int) < to)
        record,
  ];

  Future<Object?> answer(MethodCall call) async {
    if (call.method == 'hasWorkoutReadPermissions') return granted;
    final from = call.arguments['fromMillis'] as int;
    final to = call.arguments['toMillis'] as int;
    if (call.method == 'readExerciseSessions') {
      windows.add((
        DateTime.fromMillisecondsSinceEpoch(from),
        DateTime.fromMillisecondsSinceEpoch(to),
      ));
      if (readGates.length >= windows.length) {
        await readGates[windows.length - 1].future;
      }
      final error = readError;
      if (error != null) throw error;
      return _startingIn(sessions, from, to);
    }
    if (call.method == 'readTotalCaloriesBurned') {
      return _startingIn(calories, from, to);
    }
    if (call.method == 'readActiveCaloriesBurned') {
      return _startingIn(activeCalories, from, to);
    }
    throw MissingPluginException(call.method);
  }
}

void main() {
  const channel = MethodChannel('com.opennutritracker/health_connect');
  final now = DateTime(2026, 5, 23, 12);
  final today = DateTime(2026, 5, 23, 7);

  late _FakeHealthConnect healthConnect;
  late FakeHiveDBProvider provider;
  late ConfigRepository configRepository;
  late UserActivityRepository userActivityRepository;
  late ImportWorkoutsUsecase usecase;
  late DeleteUserActivityUsecase deleteUsecase;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    registerHiveAdaptersOnce();
  });

  setUp(() async {
    Hive.init('.');
    provider = FakeHiveDBProvider(
      activeProfileId: 'profile-a',
      configBox: await Hive.openBox<ConfigDBO>('import_report_config'),
      userActivityBox: await Hive.openBox<UserActivityDBO>(
        'import_report_activity',
      ),
      trackedDayBox: await Hive.openBox<TrackedDayDBO>('import_report_day'),
      userBox: await Hive.openBox<UserDBO>('import_report_user'),
    );
    final configDataSource = ConfigDataSource(provider);
    await configDataSource.initializeConfig();
    configRepository = ConfigRepository(configDataSource);
    userActivityRepository = UserActivityRepository(
      UserActivityDataSource(provider),
    );
    final userRepository = UserRepository(UserDataSource(provider));
    await userRepository.updateUserData(
      UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight,
    );

    healthConnect = _FakeHealthConnect();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, healthConnect.answer);
    usecase = ImportWorkoutsUsecase(
      HealthImportRepository(
        HealthPackageService(
          healthConnect,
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
        AddTrackedDayUsecase(
          TrackedDayRepository(TrackedDayDataSource(provider)),
        ),
        GetKcalGoalUsecase(
          userRepository,
          configRepository,
          userActivityRepository,
        ),
        GetMacroGoalUsecase(configRepository),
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
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    ImportWorkoutsUsecase.clock = DateTime.now;
    await Hive.deleteFromDisk();
  });

  Future<List<String?>> importedIds() async => [
    for (final row in await userActivityRepository.getAllUserActivityDBO())
      row.externalId,
  ];

  Future<void> deleteImported(String id) async {
    final row = (await userActivityRepository.getAllUserActivityDBO())
        .singleWhere((row) => row.externalId == id);
    await deleteUsecase.deleteUserActivity(
      UserActivityEntity.fromUserActivityDBO(row),
    );
  }

  Matcher isReport({
    bool completed = true,
    int imported = 0,
    int alreadyImported = 0,
    int deletedEarlier = 0,
    int withoutEnergy = 0,
    int withoutDuration = 0,
    int energyUpdated = 0,
  }) => isA<WorkoutImportReport>()
      .having((r) => r.completed, 'completed', completed)
      .having((r) => r.imported, 'imported', imported)
      .having((r) => r.alreadyImported, 'alreadyImported', alreadyImported)
      .having((r) => r.deletedEarlier, 'deletedEarlier', deletedEarlier)
      .having((r) => r.withoutEnergy, 'withoutEnergy', withoutEnergy)
      .having((r) => r.withoutDuration, 'withoutDuration', withoutDuration)
      .having((r) => r.energyUpdated, 'energyUpdated', energyUpdated);

  group('syncNow accounts for every workout', () {
    test('nothing in Health Connect', () async {
      final report = await usecase.syncNow();

      expect(report, isReport());
      expect(report.found, 0);
      expect(report.from, now.subtract(const Duration(days: 30)));
    });

    test('a session with a calorie record is imported', () async {
      healthConnect.addWorkout('run', today);

      expect(await usecase.syncNow(), isReport(imported: 1));
      expect(await importedIds(), ['run']);
    });

    test(
      'a session without any calorie record is left out, not guessed at',
      () async {
        healthConnect.addSession('run', today);

        expect(await usecase.syncNow(), isReport(withoutEnergy: 1));
        expect(await importedIds(), isEmpty);
      },
    );

    // Zepp writes active calories with a session's exact times, and totals
    // that do not line up with it.
    test('a session with only active calories is imported', () async {
      healthConnect.addSession('run', today);
      healthConnect.addCalories(today, 300, active: true);

      expect(await usecase.syncNow(), isReport(imported: 1));
      expect(await importedIds(), ['run']);
    });

    test('a calorie record of zero is no calories either', () async {
      healthConnect.addWorkout('run', today, kcal: 0);

      expect(await usecase.syncNow(), isReport(withoutEnergy: 1));
    });

    test('a session without a duration', () async {
      healthConnect.addSession('instant', today, duration: Duration.zero);

      expect(await usecase.syncNow(), isReport(withoutDuration: 1));
    });

    test('a workout already imported', () async {
      healthConnect.addWorkout('run', today);
      await usecase.syncNow();

      expect(await usecase.syncNow(), isReport(alreadyImported: 1));
      expect(await importedIds(), ['run']);
    });

    test('an imported workout whose calories are gone is still already '
        'imported', () async {
      healthConnect.addWorkout('run', today);
      await usecase.syncNow();
      healthConnect.calories.clear();

      expect(await usecase.syncNow(), isReport(alreadyImported: 1));
    });

    test('an imported workout whose calories changed is updated, and still '
        'counts once', () async {
      healthConnect.addWorkout('run', today, kcal: 40);
      await usecase.syncNow();
      healthConnect.calories.clear();
      healthConnect.addCalories(today, 300);

      final report = await usecase.syncNow();

      expect(report, isReport(alreadyImported: 1, energyUpdated: 1));
      expect(report.found, 1);
      final row = (await userActivityRepository.getAllUserActivityDBO()).single;
      expect(row.sourceReportedKcal, closeTo(300, 0.001));
    });

    test('a workout deleted from the diary', () async {
      healthConnect.addWorkout('run', today);
      await usecase.syncNow();
      await deleteImported('run');

      expect(await usecase.syncNow(), isReport(deletedEarlier: 1));
      expect(await importedIds(), isEmpty);
    });

    test('a workout deleted while the import reads', () async {
      healthConnect.addWorkout('run', today);
      await usecase.syncNow();
      healthConnect.readGates.addAll([Completer(), Completer()]);

      final sync = usecase.syncNow();
      await pumpEventQueue();
      expect(healthConnect.windows, hasLength(2));
      await deleteImported('run');
      healthConnect.readGates.last.complete();

      expect(await sync, isReport(deletedEarlier: 1));
      expect(await importedIds(), isEmpty);
    });

    test('a deletion restored while the import writes', () async {
      healthConnect.addWorkout('kept', DateTime(2026, 5, 20, 7));
      healthConnect.addWorkout('restored', today);
      healthConnect.addWorkout('later', DateTime(2026, 5, 23, 9));

      // A restore that lands after the run read the deletions on file, so
      // only the check before each write can see it (#1422).
      final lockHeld = Completer<void>();
      final held = withTrackedDayLock(() => lockHeld.future);
      final sync = usecase.syncNow();
      await pumpEventQueue();
      await configRepository.mergeConfigHealthDeletedWorkouts({
        'restored': today,
      });
      lockHeld.complete();
      await held;

      final report = await sync;
      expect(report, isReport(imported: 2, deletedEarlier: 1));
      expect(report.found, healthConnect.sessions.length);
      expect(await importedIds(), unorderedEquals(['kept', 'later']));
    });

    test('a mix adds up to what was found', () async {
      healthConnect.addWorkout('kept', DateTime(2026, 5, 20, 7));
      healthConnect.addWorkout('deleted', DateTime(2026, 5, 21, 7));
      await usecase.syncNow();
      await deleteImported('deleted');
      healthConnect.addWorkout('new', today);
      healthConnect.addSession('no-calories', DateTime(2026, 5, 22, 7));
      healthConnect.addSession(
        'instant',
        DateTime(2026, 5, 22, 9),
        duration: Duration.zero,
      );

      final report = await usecase.syncNow();

      expect(
        report,
        isReport(
          imported: 1,
          alreadyImported: 1,
          deletedEarlier: 1,
          withoutEnergy: 1,
          withoutDuration: 1,
        ),
      );
      expect(report.found, healthConnect.sessions.length);
    });
  });

  group('syncNow reads the whole backfill window', () {
    test(
      'a workout that reached Health Connect days late is imported',
      () async {
        // Import was switched on before the fitness app shared anything, so the
        // first run found nothing and moved the watermark to now.
        expect(await usecase.importNow(), 0);
        final later = now.add(const Duration(hours: 1));
        ImportWorkoutsUsecase.clock = () => later;
        healthConnect.addWorkout('late', DateTime(2026, 5, 18, 7));

        // The background window starts a day before the watermark.
        expect(await usecase.importNow(), 0);

        expect(await usecase.syncNow(), isReport(imported: 1));
        expect(await importedIds(), ['late']);
      },
    );

    test('an old workout already imported or deleted stays as it is', () async {
      healthConnect.addWorkout('kept', DateTime(2026, 4, 25, 7));
      healthConnect.addWorkout('deleted', DateTime(2026, 4, 26, 7));
      await usecase.syncNow();
      await deleteImported('deleted');
      // Prunes the deletions no later window can need.
      await usecase.importNow();

      expect(
        await usecase.syncNow(),
        isReport(alreadyImported: 1, deletedEarlier: 1),
      );
      expect(await importedIds(), ['kept']);
    });

    test('never further back than 30 days without an older import', () async {
      await usecase.syncNow();
      await usecase.syncNow();

      final start = now.subtract(const Duration(days: 30));
      expect(healthConnect.windows, [(start, now), (start, now)]);
    });

    test('an import longer ago than that extends the window', () async {
      final lastImport = now.subtract(const Duration(days: 50));
      await configRepository.setConfigHealthLastImportAt(lastImport);

      await usecase.syncNow();

      expect(
        healthConnect.windows.single.$1,
        lastImport.subtract(ImportWorkoutsUsecase.overlapTolerance),
      );
    });
  });

  group('syncNow never reports a run that did not finish as done', () {
    test('import switched off', () async {
      await configRepository.setConfigHealthImportEnabled(false);

      expect(await usecase.syncNow(), isReport(completed: false));
      expect(healthConnect.windows, isEmpty);
    });

    test('a missing grant', () async {
      healthConnect.granted = false;

      await expectLater(
        usecase.syncNow(),
        throwsA(isA<HealthAccessDeniedError>()),
      );
      expect((await configRepository.getConfig()).healthLastImportAt, isNull);
    });

    test('a read that fails', () async {
      healthConnect.readError = PlatformException(
        code: 'health_connect_unavailable',
      );

      await expectLater(usecase.syncNow(), throwsA(isA<PlatformException>()));
      expect((await configRepository.getConfig()).healthLastImportAt, isNull);
    });

    test('a profile switch during the read', () async {
      healthConnect.addWorkout('run', today);
      healthConnect.readGates.add(Completer<void>());

      final sync = usecase.syncNow();
      await pumpEventQueue();
      provider.activeProfileId = 'profile-b';
      healthConnect.readGates.single.complete();

      expect(await sync, isReport(completed: false));
      expect(await importedIds(), isEmpty);
    });
  });

  group('syncNow next to another run', () {
    test('waits for a background run, then reads the whole window', () async {
      await usecase.importNow();
      healthConnect.addWorkout('late', DateTime(2026, 5, 18, 7));
      healthConnect.addWorkout('run', today);
      healthConnect.readGates.addAll([
        Completer<void>()..complete(),
        Completer<void>(),
      ]);

      final background = usecase.importNow();
      final sync = usecase.syncNow();
      await pumpEventQueue();
      expect(healthConnect.windows, hasLength(2));
      healthConnect.readGates.last.complete();

      expect(await background, 1);
      expect(await sync, isReport(imported: 1, alreadyImported: 1));
      expect(await importedIds(), unorderedEquals(['late', 'run']));
    });

    test('makes its own attempt when the background run fails', () async {
      healthConnect.addWorkout('run', today);
      healthConnect.readGates.add(Completer<void>());
      healthConnect.readError = PlatformException(code: 'gone');

      final background = usecase.importIfDue();
      await pumpEventQueue();
      final sync = usecase.syncNow();
      healthConnect.readGates.single.complete();
      expect(await background, 0);
      healthConnect.readError = null;

      expect(await sync, isReport(imported: 1));
    });

    test('starts nothing for a profile switched to while it waited', () async {
      healthConnect.addWorkout('run', today);
      healthConnect.readGates.add(Completer<void>());

      final background = usecase.importNow();
      final sync = usecase.syncNow();
      await pumpEventQueue();
      provider.activeProfileId = 'profile-b';
      healthConnect.readGates.single.complete();

      expect(await background, 0);
      expect(await sync, isReport(completed: false));
      expect(healthConnect.windows, hasLength(1));
      expect(await importedIds(), isEmpty);
    });

    test('a second sync and a background run join the first', () async {
      healthConnect.addWorkout('run', today);
      healthConnect.readGates.add(Completer<void>());

      final first = usecase.syncNow();
      final second = usecase.syncNow();
      final background = usecase.importIfDue();
      healthConnect.readGates.single.complete();

      expect(await first, isReport(imported: 1));
      expect(await second, isReport(imported: 1));
      expect(await background, 1);
      expect(healthConnect.windows, hasLength(1));
      expect(await importedIds(), ['run']);
    });
  });
}
