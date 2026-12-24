import 'dart:async';
import 'dart:io' show sleep;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:health/health.dart';
import 'package:opennutritracker/core/data/data_source/health/external_workout.dart';
import 'package:opennutritracker/core/data/data_source/health/health_connect_workout_reader.dart';
import 'package:opennutritracker/core/data/data_source/health/health_export_records.dart';
import 'package:opennutritracker/core/data/data_source/health/health_package_service.dart';
import 'package:opennutritracker/core/data/data_source/health/health_service.dart';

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

  /// Every write and delete, as the plugin would receive it.
  final invocations = <Invocation>[];
  bool writes = true;

  bool unansweredPermissions = false;

  /// Answers a delete or a write in place of [writes], if it answers at all.
  Future<bool> Function(Invocation call)? respond;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    invocations.add(invocation);
    return respond?.call(invocation) ?? Future<bool>.value(writes);
  }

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
    if (unansweredPermissions) await Completer<void>().future;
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

  bool exportWritesHeld = true;
  int exportChecks = 0;

  @override
  Future<bool> hasExportWritePermissions() async {
    exportChecks++;
    return exportWritesHeld;
  }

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

/// A raw TOTAL_CALORIES_BURNED record as Health Connect reports it. The
/// plugin's data classes are plain Dart, so building them here exercises the
/// real attribution code without touching a platform channel.
HealthDataPoint _calories({
  required String source,
  required DateTime start,
  Duration duration = const Duration(minutes: 15),
  required num kcal,
  HealthDataUnit unit = HealthDataUnit.KILOCALORIE,
}) => HealthDataPoint(
  uuid: '$source-${start.toIso8601String()}',
  value: NumericHealthValue(numericValue: kcal),
  type: HealthDataType.TOTAL_CALORIES_BURNED,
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

    test('a record is in the window only when it starts there', () {
      final records = [
        // Starts a second early: overlaps the session but Health Connect's
        // startTime-based between() would not have counted it either.
        _calories(
          source: 'com.hevy.app',
          start: start.subtract(const Duration(seconds: 1)),
          kcal: 98,
        ),
        // Starts exactly at the session start: counted.
        _calories(source: 'com.hevy.app', start: start, kcal: 197.6),
        // Starts exactly at the session end: the window is half-open.
        _calories(source: 'com.hevy.app', start: end, kcal: 48),
      ];

      expect(energy(calorieRecords: records), closeTo(197.6, 0.001));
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
  // total calories on Android, and these are the tests that say so.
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
        [HealthDataType.TOTAL_CALORIES_BURNED],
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

  group('HealthPackageService nutrition export', () {
    late _FakeHealth health;
    final from = DateTime(2026, 5, 23);
    final to = DateTime(2026, 5, 24);
    final meal = ExportedMeal(
      slot: ExportedMealSlot.lunch,
      time: DateTime(2026, 5, 23, 12, 30),
      name: 'Oats',
      energyKcal: 380,
      carbsGram: 60,
      proteinGram: 13,
      fatGram: 7,
      sodiumGram: 0.006,
    );
    final water = ExportedWater(
      time: DateTime(2026, 5, 23, 9),
      millilitres: 250,
    );

    HealthPackageService serviceOn(HealthTargetPlatform platform) =>
        HealthPackageService(
          health,
          workoutReader: _FakeWorkoutReader(),
          platform: platform,
        );

    List<Map<Symbol, dynamic>> callsTo(Symbol member) => [
      for (final call in health.invocations)
        if (call.memberName == member) call.namedArguments,
    ];

    setUp(() => health = _FakeHealth());

    test('write access is asked for, and re-checked only on iOS', () async {
      expect(
        await serviceOn(HealthTargetPlatform.ios).requestExportPermissions(),
        isTrue,
      );
      // Per nutrient on iOS, never the plugin's 39-type nutrition umbrella.
      expect(health.requestedTypes, isNot(contains(HealthDataType.NUTRITION)));
      expect(
        health.requestedTypes,
        containsAll([
          HealthDataType.DIETARY_ENERGY_CONSUMED,
          HealthDataType.DIETARY_SODIUM,
          HealthDataType.WATER,
        ]),
      );
      expect(health.recheckedTypes, health.requestedTypes);

      health.recheckedTypes = null;
      expect(
        await serviceOn(
          HealthTargetPlatform.android,
        ).requestExportPermissions(),
        isTrue,
      );
      expect(health.requestedTypes, [
        HealthDataType.NUTRITION,
        HealthDataType.WATER,
      ]);
      expect(health.recheckedTypes, isNull);
    });

    test('on Android a grant missing nutrition or hydration is a refusal, '
        'checked without the plugin', () async {
      final reader = _FakeWorkoutReader()..exportWritesHeld = false;
      final service = HealthPackageService(
        health,
        workoutReader: reader,
        platform: HealthTargetPlatform.android,
      );
      // Health Connect answers "was anything granted", so one of the two
      // ticked still reads as granted here.
      expect(await service.requestExportPermissions(), isFalse);
      expect(reader.exportChecks, 1);
      expect(health.recheckedTypes, isNull);

      reader.exportWritesHeld = true;
      expect(await service.requestExportPermissions(), isTrue);
    });

    test('the grants can be checked without asking the user', () async {
      final reader = _FakeWorkoutReader()..exportWritesHeld = false;
      final android = HealthPackageService(
        health,
        workoutReader: reader,
        platform: HealthTargetPlatform.android,
      );
      expect(await android.hasExportPermissions(), isFalse);
      expect(health.recheckedTypes, isNull);

      health.workoutPermissions = false;
      final ios = serviceOn(HealthTargetPlatform.ios);
      expect(await ios.hasExportPermissions(), isFalse);
      expect(health.recheckedTypes, contains(HealthDataType.WATER));
      health.workoutPermissions = true;
      expect(await ios.hasExportPermissions(), isTrue);

      expect(health.requestedTypes, isNull);
    });

    group('clearing for good', () {
      Iterable<Object?> deletedTypes() =>
          callsTo(#delete).map((call) => call[#type]);

      for (final throws in [false, true]) {
        test('a type that ${throws ? 'throws' : 'is refused'} does not keep '
            'the others from going', () async {
          health.respond = (call) async {
            if (call.namedArguments[#type] == HealthDataType.NUTRITION) {
              if (throws) throw Exception('no access');
              return false;
            }
            return true;
          };
          await expectLater(
            serviceOn(
              HealthTargetPlatform.android,
            ).clearExported(from: from, to: to),
            throwsStateError,
          );
          expect(deletedTypes(), [
            HealthDataType.NUTRITION,
            HealthDataType.WATER,
          ]);
        });
      }

      test(
        'every type an export writes goes, and nothing is written',
        () async {
          await serviceOn(
            HealthTargetPlatform.ios,
          ).clearExported(from: from, to: to);
          await serviceOn(HealthTargetPlatform.ios).requestExportPermissions();
          expect(deletedTypes(), containsAll(health.requestedTypes!));
          expect(deletedTypes(), contains(HealthDataType.NUTRITION));
          expect(
            callsTo(#delete).every((call) => call[#startTime] == from),
            isTrue,
          );
          expect(callsTo(#writeMeal), isEmpty);
        },
      );
    });

    group('a store that does not answer', () {
      setUp(
        () => HealthPackageService.patience = const Duration(milliseconds: 60),
      );
      tearDown(
        () => HealthPackageService.patience = const Duration(minutes: 2),
      );

      test('is given up on, with nothing more asked of it', () async {
        final answer = Completer<bool>();
        health.respond = (_) => answer.future;
        final service = serviceOn(HealthTargetPlatform.android);

        for (final call in [
          () => service.clearExported(from: from, to: to),
          () => service.replaceExportedDay(
            from: from,
            to: to,
            meals: [meal],
            water: [water],
          ),
        ]) {
          health.invocations.clear();
          await expectLater(call(), throwsA(isA<HealthStoreSilentException>()));
          expect(health.invocations, hasLength(1));
        }
      });

      for (final fails in [false, true]) {
        test(
          'says when the call ends after all, ${fails ? 'even in an error' : 'if it does'}',
          () async {
            final answer = Completer<bool>();
            health.respond = (_) => answer.future;
            final silence =
                await serviceOn(HealthTargetPlatform.android)
                        .clearExported(from: from, to: to)
                        .then<Object?>((_) => null, onError: (Object e) => e)
                    as HealthStoreSilentException;
            var ended = false;
            final outstanding = silence.outstanding.then((_) => ended = true);
            await pumpEventQueue();
            expect(ended, isFalse);

            fails ? answer.completeError('late') : answer.complete(true);
            await outstanding;
            expect(ended, isTrue);
          },
        );
      }

      test('is not given up on for an answer that comes in time', () async {
        health.respond = (_) =>
            Future.delayed(const Duration(milliseconds: 20), () => true);
        await serviceOn(
          HealthTargetPlatform.android,
        ).clearExported(from: from, to: to);
        expect(callsTo(#delete), hasLength(2));
      });

      test('says whether it was asked to write', () async {
        final service = serviceOn(HealthTargetPlatform.android);
        for (final silentCall in [#delete, #writeMeal, #writeHealthData]) {
          health.respond = (call) => call.memberName == silentCall
              ? Completer<bool>().future
              : Future.value(true);
          await expectLater(
            service.replaceExportedDay(
              from: from,
              to: to,
              meals: [meal],
              water: [water],
            ),
            throwsA(
              isA<HealthStoreSilentException>().having(
                (silence) => silence.mayWrite,
                'mayWrite',
                silentCall != #delete,
              ),
            ),
          );
        }
      });

      test('is not taken for silent because the app was suspended', () async {
        health.respond = (_) =>
            Future.delayed(const Duration(milliseconds: 100), () => true);
        final cleared = serviceOn(
          HealthTargetPlatform.android,
        ).clearExported(from: from, to: to);
        // Nothing runs until both the answer and the patience are overdue.
        sleep(const Duration(milliseconds: 200));
        health.respond = null;
        await cleared;
      });

      test('is given up on when asked for the grants', () async {
        health.unansweredPermissions = true;
        await expectLater(
          serviceOn(HealthTargetPlatform.ios).hasExportPermissions(),
          throwsA(isA<HealthStoreSilentException>()),
        );
      });
    });

    test('on iOS a day is cleared per sample type, then rewritten', () async {
      await serviceOn(
        HealthTargetPlatform.ios,
      ).replaceExportedDay(from: from, to: to, meals: [meal], water: [water]);

      final deletes = callsTo(#delete);
      expect(
        deletes.map((call) => call[#type]),
        containsAll([
          HealthDataType.NUTRITION,
          HealthDataType.WATER,
          HealthDataType.DIETARY_ENERGY_CONSUMED,
          HealthDataType.DIETARY_SODIUM,
        ]),
      );
      expect(
        deletes.every(
          (call) => call[#startTime] == from && call[#endTime] == to,
        ),
        isTrue,
      );
      final written = callsTo(#writeMeal).single;
      expect(written[#mealType], MealType.LUNCH);
      expect(written[#name], 'Oats');
      expect(written[#caloriesConsumed], 380);
      expect(written[#sodium], 0.006);
      final poured = callsTo(#writeHealthData).single;
      expect(poured[#type], HealthDataType.WATER);
      expect(poured[#unit], HealthDataUnit.LITER);
      expect(poured[#value], 0.25);
      // Point samples: HealthKit takes an interval that ends when it starts.
      expect(written[#endTime], written[#startTime]);
      expect(poured[#endTime], poured[#startTime]);
    });

    test('on iOS a meal with no known nutrient is left out', () async {
      // A HealthKit meal is a correlation over its nutrient samples; Health
      // Connect takes a record with only a name.
      final unknown = ExportedMeal(
        slot: ExportedMealSlot.lunch,
        time: from,
        name: 'Mystery',
      );
      await serviceOn(
        HealthTargetPlatform.ios,
      ).replaceExportedDay(from: from, to: to, meals: [unknown], water: []);
      expect(callsTo(#writeMeal), isEmpty);

      await serviceOn(
        HealthTargetPlatform.android,
      ).replaceExportedDay(from: from, to: to, meals: [unknown], water: []);
      expect(callsTo(#writeMeal).single[#caloriesConsumed], isNull);
    });

    test('on Android a write spans a second', () async {
      // Health Connect refuses an interval that ends when it starts.
      await serviceOn(
        HealthTargetPlatform.android,
      ).replaceExportedDay(from: from, to: to, meals: [meal], water: [water]);

      for (final call in [
        ...callsTo(#writeMeal),
        ...callsTo(#writeHealthData),
      ]) {
        expect(
          call[#endTime],
          call[#startTime].add(const Duration(seconds: 1)),
        );
      }
    });

    test('on Android only the two record types are cleared', () async {
      await serviceOn(HealthTargetPlatform.android).replaceExportedDay(
        from: from,
        to: to,
        meals: const [],
        water: const [],
      );

      expect(callsTo(#delete).map((call) => call[#type]), [
        HealthDataType.NUTRITION,
        HealthDataType.WATER,
      ]);
    });

    test('a refused write surfaces as an error', () async {
      health.writes = false;

      await expectLater(
        serviceOn(HealthTargetPlatform.android).replaceExportedDay(
          from: from,
          to: to,
          meals: [meal],
          water: const [],
        ),
        throwsStateError,
      );
    });
  });
}
