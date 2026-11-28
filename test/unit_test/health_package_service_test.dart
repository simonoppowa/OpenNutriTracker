import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:health/health.dart';
import 'package:opennutritracker/core/data/data_source/health/external_workout.dart';
import 'package:opennutritracker/core/data/data_source/health/health_connect_workout_reader.dart';
import 'package:opennutritracker/core/data/data_source/health/health_package_service.dart';

/// Stands in for the plugin's own entry point so the grant bookkeeping can be
/// exercised without a platform channel.
class _FakeHealth extends Fake implements Health {
  bool authorizationGranted = true;
  bool? workoutPermissions;

  List<HealthDataType>? requestedTypes;
  List<HealthDataType>? recheckedTypes;

  /// Records every read the service asks the plugin for, so a test can assert
  /// that the workout read no longer goes through it on Android.
  final queriedTypes = <List<HealthDataType>>[];
  List<HealthDataPoint> dataPoints = const [];

  @override
  Future<bool> requestAuthorization(
    List<HealthDataType> types, {
    List<HealthDataAccess>? permissions,
  }) async {
    requestedTypes = types;
    return authorizationGranted;
  }

  @override
  Future<bool?> hasPermissions(
    List<HealthDataType> types, {
    List<HealthDataAccess>? permissions,
  }) async {
    recheckedTypes = types;
    return workoutPermissions;
  }

  @override
  Future<List<HealthDataPoint>> getHealthDataFromTypes({
    required List<HealthDataType> types,
    required DateTime startTime,
    required DateTime endTime,
    Map<HealthDataType, HealthDataUnit>? preferredUnits,
    List<RecordingMethod> recordingMethodsToFilter = const [],
  }) async {
    queriedTypes.add(types);
    return dataPoints;
  }
}

/// The Health Connect session read, without a method channel.
class _FakeWorkoutReader extends Fake implements HealthConnectWorkoutReader {
  List<ExternalWorkout> sessions = const [];
  int calls = 0;
  bool permissionsHeld = true;
  Object? permissionsError;
  int permissionChecks = 0;

  @override
  Future<bool> hasWorkoutReadPermissions() async {
    permissionChecks++;
    final error = permissionsError;
    if (error != null) throw error;
    return permissionsHeld;
  }

  @override
  Future<List<ExternalWorkout>> readExerciseSessions({
    required DateTime from,
    required DateTime to,
  }) async {
    calls++;
    return sessions;
  }
}

/// A raw calorie record as Health Connect reports it, TOTAL_CALORIES_BURNED
/// unless [type] says otherwise. The plugin's data classes are plain Dart, so
/// building them here exercises the real attribution code without touching a
/// platform channel.
HealthDataPoint _calories({
  required String source,
  required DateTime start,
  Duration duration = const Duration(minutes: 15),
  required num kcal,
  HealthDataUnit unit = HealthDataUnit.KILOCALORIE,
  HealthDataType type = HealthDataType.TOTAL_CALORIES_BURNED,
}) => HealthDataPoint(
  uuid: '$source-${type.name}-${start.toIso8601String()}',
  value: NumericHealthValue(numericValue: kcal),
  type: type,
  unit: unit,
  dateFrom: start,
  dateTo: start.add(duration),
  sourcePlatform: HealthPlatformType.googleHealthConnect,
  sourceDeviceId: 'device',
  sourceId: 'source',
  sourceName: source,
);

void main() {
  // The session window all tests attribute against.
  final start = DateTime(2026, 8, 13, 18, 0);
  final end = DateTime(2026, 8, 13, 19, 0);

  double? energy({
    String sourceName = 'com.hevy.app',
    required List<HealthDataPoint> calorieRecords,
  }) => HealthPackageService.androidWorkoutEnergyKcal(
    start: start,
    end: end,
    sourceName: sourceName,
    calorieRecords: calorieRecords,
  );

  group('HealthPackageService.androidWorkoutEnergyKcal', () {
    test('sums only the session writer\'s records, not other sources\' '
        'overlapping ones', () {
      // The observed double-count: a gym session whose own app wrote its
      // calories, with a background 15-minute basal+activity stream running
      // through the same window. The workout is worth exactly what its own
      // app said.
      final records = [
        _calories(source: 'com.hevy.app', start: start, kcal: 430.3),
        _calories(source: 'com.fitbit.FitbitMobile', start: start, kcal: 170),
        _calories(
          source: 'com.fitbit.FitbitMobile',
          start: start.add(const Duration(minutes: 15)),
          kcal: 150,
        ),
      ];

      expect(energy(calorieRecords: records), closeTo(430.3, 0.001));
    });

    test('multiple records from the session writer are summed', () {
      final records = [
        _calories(source: 'com.hevy.app', start: start, kcal: 200),
        _calories(
          source: 'com.hevy.app',
          start: start.add(const Duration(minutes: 30)),
          kcal: 100.5,
        ),
      ];

      expect(energy(calorieRecords: records), closeTo(300.5, 0.001));
    });

    test('a record counts by its overlap with the session, prorated', () {
      final records = [
        // Half of it falls before the session: half of its energy counts.
        _calories(
          source: 'com.hevy.app',
          start: start.subtract(const Duration(minutes: 5)),
          duration: const Duration(minutes: 10),
          kcal: 100,
        ),
        // Inside the session: counted in full.
        _calories(source: 'com.hevy.app', start: start, kcal: 197.6),
        // Starts exactly at the session end: the window is half-open.
        _calories(source: 'com.hevy.app', start: end, kcal: 48),
        // Ends exactly at the session start: no overlap.
        _calories(
          source: 'com.hevy.app',
          start: start.subtract(const Duration(minutes: 15)),
          kcal: 60,
        ),
      ];

      expect(energy(calorieRecords: records), closeTo(247.6, 0.001));
    });

    test('a zero-length record counts in full when its instant is in the '
        'session', () {
      final records = [
        _calories(
          source: 'com.hevy.app',
          start: start,
          duration: Duration.zero,
          kcal: 30,
        ),
        _calories(
          source: 'com.hevy.app',
          start: end,
          duration: Duration.zero,
          kcal: 70,
        ),
      ];

      expect(energy(calorieRecords: records), closeTo(30, 0.001));
    });

    // Zepp, from a user's Health Connect: ACTIVE_CALORIES_BURNED records with
    // exactly the sessions' times, and TOTAL_CALORIES_BURNED in chunks that
    // do not line up with them. Reading TOTAL by start time gave the second
    // session nothing and the first a fraction of its energy.
    group('Zepp sessions', () {
      const zepp = 'com.huami.midong';
      DateTime at(int hour, int minute) => DateTime(2026, 11, 27, hour, minute);
      HealthDataPoint record(
        HealthDataType type,
        DateTime from,
        DateTime to,
        num kcal,
      ) => _calories(
        source: zepp,
        start: from,
        duration: to.difference(from),
        kcal: kcal,
        type: type,
      );
      HealthDataPoint total(DateTime from, DateTime to, num kcal) =>
          record(HealthDataType.TOTAL_CALORIES_BURNED, from, to, kcal);
      HealthDataPoint active(DateTime from, DateTime to, num kcal) =>
          record(HealthDataType.ACTIVE_ENERGY_BURNED, from, to, kcal);

      final totals = [
        total(at(14, 40), at(15, 16), 30),
        total(at(15, 28), at(15, 46), 7),
        total(at(16, 15), at(16, 20), 41),
        total(at(17, 2), at(17, 32), 107),
        total(at(17, 43), at(18, 1), 28),
        total(at(18, 13), at(18, 31), 3),
      ];

      double? zeppEnergy(
        DateTime from,
        DateTime to,
        List<HealthDataPoint> records,
      ) => HealthPackageService.androidWorkoutEnergyKcal(
        start: from,
        end: to,
        sourceName: zepp,
        calorieRecords: records,
      );

      test('each session gets its active calories', () {
        final records = [
          ...totals,
          active(at(15, 48), at(16, 47), 332),
          active(at(17, 3), at(17, 29), 93),
        ];

        expect(
          zeppEnergy(at(15, 48), at(16, 47), records),
          closeTo(332, 0.001),
        );
        expect(zeppEnergy(at(17, 3), at(17, 29), records), closeTo(93, 0.001));
      });

      test('without active records the overlapping total is prorated', () {
        expect(
          zeppEnergy(at(17, 3), at(17, 29), totals),
          closeTo(107 * 26 / 30, 0.001),
        );
      });
    });

    test('the session writer\'s total beats another source\'s active '
        'calories', () {
      // A wrist tracker logging active energy all day would otherwise credit
      // a strength session with its own window instead of the writer's total.
      final records = [
        _calories(source: 'com.hevy.app', start: start, kcal: 400),
        _calories(
          source: 'com.fitbit.FitbitMobile',
          start: start,
          kcal: 250,
          type: HealthDataType.ACTIVE_ENERGY_BURNED,
        ),
      ];

      expect(energy(calorieRecords: records), closeTo(400, 0.001));
    });

    test('another source\'s active calories beat another source\'s total',
        () {
      final records = [
        _calories(source: 'com.google.android.apps.fitness', start: start, kcal: 400),
        _calories(
          source: 'com.fitbit.FitbitMobile',
          start: start,
          kcal: 250,
          type: HealthDataType.ACTIVE_ENERGY_BURNED,
        ),
      ];

      expect(energy(calorieRecords: records), closeTo(250, 0.001));
    });

    test('zero active energy falls back to the total', () {
      final records = [
        _calories(source: 'com.hevy.app', start: start, kcal: 400),
        _calories(
          source: 'com.hevy.app',
          start: start,
          kcal: 0,
          type: HealthDataType.ACTIVE_ENERGY_BURNED,
        ),
      ];

      expect(energy(calorieRecords: records), closeTo(400, 0.001));
    });

    test('falls back to the largest single-source sum when the session '
        'writer logged no calories, never the cross-source total', () {
      // Session tracked in one app, calories written by two others: the
      // biggest per-source sum is the best single estimate, and adding the
      // sources together would double-count again.
      final records = [
        _calories(source: 'com.fitbit.FitbitMobile', start: start, kcal: 197.6),
        _calories(
          source: 'com.fitbit.FitbitMobile',
          start: start.add(const Duration(minutes: 15)),
          kcal: 48,
        ),
        _calories(
          source: 'com.google.android.apps.fitness',
          start: start,
          kcal: 120,
        ),
      ];

      expect(energy(calorieRecords: records), closeTo(245.6, 0.001));
    });

    test('no calorie records in the window means no energy', () {
      expect(energy(calorieRecords: const []), isNull);
      expect(
        energy(
          calorieRecords: [
            _calories(
              source: 'com.hevy.app',
              start: end.add(const Duration(hours: 1)),
              kcal: 300,
            ),
          ],
        ),
        isNull,
      );
    });

    test('each record\'s own unit is honoured', () {
      final records = [
        _calories(
          source: 'com.hevy.app',
          start: start,
          kcal: 418400, // joules
          unit: HealthDataUnit.JOULE,
        ),
      ];

      expect(energy(calorieRecords: records), closeTo(100, 0.001));
    });
  });

  group('HealthPackageService.requestPermissions', () {
    late _FakeHealth health;
    late HealthPackageService service;

    setUp(() {
      health = _FakeHealth();
      service = HealthPackageService(health);
    });

    test('a refused request is a refusal, without a second question', () async {
      health.authorizationGranted = false;

      expect(await service.requestPermissions(), isFalse);
      expect(health.recheckedTypes, isNull);
    });

    test('a grant that left the workout rows out is not success', () async {
      // Android's requestAuthorization answers true as soon as *anything* was
      // granted — body fat alone would otherwise switch the feature on with
      // nothing importable behind it.
      health.workoutPermissions = false;

      expect(await service.requestPermissions(), isFalse);
    });

    test('a grant covering the workout rows is success', () async {
      health.workoutPermissions = true;

      expect(await service.requestPermissions(), isTrue);
    });

    test(
      'a platform that will not report read grants is not a refusal',
      () async {
        // iOS never answers hasPermissions for reads.
        health.workoutPermissions = null;

        expect(await service.requestPermissions(), isTrue);
      },
    );

    test('on iOS body fat is asked for, but never re-checked', () async {
      final iosHealth = _FakeHealth()..workoutPermissions = true;
      final iosService = HealthPackageService(
        iosHealth,
        platform: HealthTargetPlatform.ios,
      );

      await iosService.requestPermissions();

      expect(
        iosHealth.requestedTypes,
        contains(HealthDataType.BODY_FAT_PERCENTAGE),
      );
      expect(iosHealth.recheckedTypes, contains(HealthDataType.WORKOUT));
      expect(
        iosHealth.recheckedTypes,
        isNot(contains(HealthDataType.BODY_FAT_PERCENTAGE)),
      );
    });
  });

  // Play's Health Connect permissions policy refused this app READ_BODY_FAT,
  // READ_DISTANCE and READ_STEPS as excessive for the features it offers
  // (enforced 8 Sept 2026). The app may ask for nothing beyond exercise and
  // total and active calories on Android, and these are the tests that say
  // so.
  group('Android asks for no more than the policy allows', () {
    late _FakeHealth health;
    late HealthPackageService service;

    setUp(() {
      health = _FakeHealth()..workoutPermissions = true;
      service = HealthPackageService(
        health,
        workoutReader: _FakeWorkoutReader(),
        platform: HealthTargetPlatform.android,
      );
    });

    test('the permission request covers exercise and calories, and '
        'nothing else', () async {
      await service.requestPermissions();

      expect(health.requestedTypes, [
        HealthDataType.WORKOUT,
        HealthDataType.TOTAL_CALORIES_BURNED,
        HealthDataType.ACTIVE_ENERGY_BURNED,
      ]);
    });

    test('the three refused types are never requested', () async {
      await service.requestPermissions();

      expect(
        health.requestedTypes,
        isNot(
          anyElement(
            isIn([
              HealthDataType.BODY_FAT_PERCENTAGE,
              HealthDataType.DISTANCE_DELTA,
              HealthDataType.STEPS,
            ]),
          ),
        ),
      );
    });

    test('body fat is not read, and answers null rather than throwing',
        () async {
      expect(await service.readLatestBodyFatPercent(), isNull);
      expect(health.queriedTypes, isEmpty);
    });
  });

  group('HealthPackageService.readWorkouts on Android', () {
    late _FakeHealth health;
    late _FakeWorkoutReader reader;
    late HealthPackageService service;

    final from = DateTime(2026, 8, 13);
    final to = DateTime(2026, 8, 14);
    final sessionStart = DateTime(2026, 8, 13, 18, 0);
    final sessionEnd = DateTime(2026, 8, 13, 19, 0);

    setUp(() {
      health = _FakeHealth()..workoutPermissions = true;
      reader = _FakeWorkoutReader();
      service = HealthPackageService(
        health,
        workoutReader: reader,
        platform: HealthTargetPlatform.android,
      );
    });

    test('sessions come from Health Connect directly, never from the '
        'plugin\'s workout read', () async {
      reader.sessions = [
        ExternalWorkout(
          id: 'session-1',
          start: sessionStart,
          end: sessionEnd,
          activityTypeName: 'RUNNING',
          sourceAppName: 'com.hevy.app',
        ),
      ];

      await service.readWorkouts(from: from, to: to);

      expect(reader.calls, 1);
      // The only plugin read left is the calorie one.
      expect(health.queriedTypes, [
        [
          HealthDataType.ACTIVE_ENERGY_BURNED,
          HealthDataType.TOTAL_CALORIES_BURNED,
        ],
      ]);
    });

    test('energy is attributed to the session from the calorie records',
        () async {
      reader.sessions = [
        ExternalWorkout(
          id: 'session-1',
          start: sessionStart,
          end: sessionEnd,
          activityTypeName: 'RUNNING',
          sourceAppName: 'com.hevy.app',
        ),
      ];
      health.dataPoints = [
        _calories(source: 'com.hevy.app', start: sessionStart, kcal: 430.3),
        _calories(
          source: 'com.fitbit.FitbitMobile',
          start: sessionStart,
          kcal: 170,
        ),
      ];

      final workouts = await service.readWorkouts(from: from, to: to);

      expect(workouts, hasLength(1));
      expect(workouts.single.id, 'session-1');
      expect(workouts.single.activityTypeName, 'RUNNING');
      expect(workouts.single.energyBurnedKcal, closeTo(430.3, 0.001));
      expect(workouts.single.sourceAppName, 'com.hevy.app');
    });

    test('no sessions means the calorie records are never read', () async {
      reader.sessions = const [];

      expect(await service.readWorkouts(from: from, to: to), isEmpty);
      expect(health.queriedTypes, isEmpty);
    });

    test('a definite refusal still aborts before any read', () async {
      reader.permissionsHeld = false;

      expect(
        () => service.readWorkouts(from: from, to: to),
        throwsStateError,
      );
      expect(reader.calls, 0);
    });

    // The plugin's hasPermissions runs getGrantedPermissions() in a coroutine
    // with no handler, so a rate-limited Health Connect there ended the
    // process (Sentry OPENNUTRITRACKER-6T). The grant check must not touch it.
    test('the grant check never goes through the plugin', () async {
      health.workoutPermissions = false;

      await service.readWorkouts(from: from, to: to);

      expect(reader.permissionChecks, 1);
      expect(health.recheckedTypes, isNull);
    });

    test('a failing grant check surfaces as an error, not a read', () async {
      reader.permissionsError = PlatformException(
        code: HealthConnectWorkoutReader.rateLimitedCode,
      );

      await expectLater(
        service.readWorkouts(from: from, to: to),
        throwsA(isA<PlatformException>()),
      );
      expect(reader.calls, 0);
    });

    test('requestPermissions re-checks the grants through the same path',
        () async {
      reader.permissionsHeld = false;

      expect(await service.requestPermissions(), isFalse);
      expect(reader.permissionChecks, 1);
      expect(health.recheckedTypes, isNull);
    });
  });
}
