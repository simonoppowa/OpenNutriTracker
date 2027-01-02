import 'dart:async';
import 'dart:io' show sleep;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:health/health.dart';
import 'package:opennutritracker/core/data/data_source/health/calorie_record.dart';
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

  /// The types whose own HealthKit switch is off.
  final deniedTypes = <HealthDataType>{};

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
    if (types.any(deniedTypes.contains)) return false;
    return workoutPermissions;
  }

  @override
  Future<List<HealthDataPoint>> getHealthDataFromTypes({
    required List<HealthDataType> types,
    required DateTime startTime,
    required DateTime endTime,
    Map<HealthDataType, HealthDataUnit>? preferredUnits,
    List<RecordingMethod> recordingMethodsToFilter = const [],
    int? limit,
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

  List<CalorieRecord> calorieRecords = const [];
  Object? calorieError;
  int calorieCalls = 0;
  DateTime? calorieFrom;
  DateTime? calorieTo;

  @override
  Future<List<CalorieRecord>> readTotalCaloriesBurned({
    required DateTime from,
    required DateTime to,
  }) async {
    calorieCalls++;
    calorieFrom = from;
    calorieTo = to;
    final error = calorieError;
    if (error != null) throw error;
    return calorieRecords;
  }

  bool activeCaloriesHeld = false;

  @override
  Future<bool> hasActiveCaloriesPermission() async => activeCaloriesHeld;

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

/// A calorie record as the app's channel reports it.
CalorieRecord _calories({
  required String source,
  required DateTime start,
  Duration duration = const Duration(minutes: 15),
  required double kcal,
}) => CalorieRecord(
  start: start,
  end: start.add(duration),
  kcal: kcal,
  sourceName: source,
);

void main() {
  // The session window all tests attribute against.
  final start = DateTime(2026, 8, 13, 18, 0);
  final end = DateTime(2026, 8, 13, 19, 0);

  double? energy({
    String sourceName = 'com.hevy.app',
    required List<CalorieRecord> calorieRecords,
    List<CalorieRecord> active = const [],
  }) => HealthPackageService.androidWorkoutEnergyKcal(
    start: start,
    end: end,
    sourceName: sourceName,
    totalRecords: calorieRecords,
    activeRecords: active,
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

    // #948: a record that does not START inside the session used to count
    // for nothing, so a 15-minute bucket that began before a short session
    // left a real workout with no energy, and the import skipped it without
    // a word.
    test('a record that started before the session counts for the part '
        'inside it', () {
      final records = [
        _calories(
          source: 'com.hevy.app',
          start: start.subtract(const Duration(minutes: 5)),
          kcal: 60,
        ),
      ];

      // Ten of its fifteen minutes fall inside the session.
      expect(energy(calorieRecords: records), closeTo(40, 0.001));
    });

    test('a record running past the session end counts only up to the end', () {
      final records = [
        _calories(
          source: 'com.hevy.app',
          start: end.subtract(const Duration(minutes: 5)),
          kcal: 30,
        ),
      ];

      expect(energy(calorieRecords: records), closeTo(10, 0.001));
    });

    test('a record that only touches the session boundary counts for '
        'nothing', () {
      final records = [
        _calories(
          source: 'com.hevy.app',
          start: start.subtract(const Duration(minutes: 15)),
          kcal: 98,
        ),
        // The window is half-open: a record starting at the end is outside.
        _calories(source: 'com.hevy.app', start: end, kcal: 48),
        _calories(source: 'com.hevy.app', start: start, kcal: 197.6),
      ];

      expect(energy(calorieRecords: records), closeTo(197.6, 0.001));
    });

    test('a zero-length record counts in full when it lies in the session', () {
      final records = [
        _calories(
          source: 'com.hevy.app',
          start: start.add(const Duration(minutes: 10)),
          duration: Duration.zero,
          kcal: 25,
        ),
        _calories(
          source: 'com.hevy.app',
          start: end,
          duration: Duration.zero,
          kcal: 99,
        ),
      ];

      expect(energy(calorieRecords: records), closeTo(25, 0.001));
    });

    test('a record with no energy does not stand in for the writer\'s own', () {
      // The session writer logged a zero; the other source's real figure is
      // the better estimate, same as when the writer logged nothing.
      final records = [
        _calories(source: 'com.hevy.app', start: start, kcal: 0),
        _calories(source: 'com.fitbit.FitbitMobile', start: start, kcal: 80),
      ];

      expect(energy(calorieRecords: records), closeTo(80, 0.001));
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

    group('the session writer\'s records that cover little of it', () {
      // Its previous activity ran a minute into this session, for which it
      // wrote no energy at all.
      final previous = _calories(
        source: 'com.hevy.app',
        start: start.subtract(const Duration(minutes: 30)),
        duration: const Duration(minutes: 31),
        kcal: 310,
      );
      CalorieRecord other(double kcal) => _calories(
        source: 'com.strava',
        start: start,
        duration: const Duration(hours: 1),
        kcal: kcal,
      );

      test('do not beat another app\'s record of the workout', () {
        expect(
          energy(calorieRecords: [previous, other(450)]),
          closeTo(450, 0.001),
        );
      });

      test('nor when they hold active calories too', () {
        final previousActive = _calories(
          source: 'com.hevy.app',
          start: start.subtract(const Duration(minutes: 30)),
          duration: const Duration(minutes: 31),
          kcal: 290,
        );

        expect(
          energy(
            calorieRecords: [previous, other(450)],
            active: [previousActive],
          ),
          closeTo(450, 0.001),
        );
      });

      test('win when the writer\'s total does cover the session', () {
        // Its active calories have synced for the first 25 minutes only.
        final total = _calories(
          source: 'com.hevy.app',
          start: start,
          duration: const Duration(hours: 1),
          kcal: 70,
        );
        final active = _calories(
          source: 'com.hevy.app',
          start: start,
          duration: const Duration(minutes: 25),
          kcal: 200,
        );

        expect(
          energy(calorieRecords: [total, other(450)], active: [active]),
          closeTo(200, 0.001),
        );
      });

      test('still win over a smaller figure', () {
        // The first 20 minutes have synced; the other app only has an idle
        // hour.
        final synced = _calories(
          source: 'com.hevy.app',
          start: start,
          duration: const Duration(minutes: 20),
          kcal: 150,
        );

        expect(
          energy(calorieRecords: [synced, other(70)]),
          closeTo(150, 0.001),
        );
      });

      test('give way only up to half of the session', () {
        for (final (minutes, expected) in [(30, 450.0), (31, 310.0)]) {
          final own = _calories(
            source: 'com.hevy.app',
            start: start,
            duration: Duration(minutes: minutes),
            kcal: 10.0 * minutes,
          );

          expect(
            energy(calorieRecords: [own, other(450)]),
            closeTo(expected, 0.001),
            reason: '$minutes min',
          );
        }
      });

      test('do not give way when they have no duration', () {
        final point = _calories(
          source: 'com.hevy.app',
          start: start,
          duration: Duration.zero,
          kcal: 300,
        );

        expect(
          energy(calorieRecords: [point, other(450)]),
          closeTo(300, 0.001),
        );
      });
    });

    // Zepp, from a user's Health Connect: ACTIVE_CALORIES_BURNED records with
    // exactly the sessions' times, and TOTAL_CALORIES_BURNED in chunks that
    // do not line up with them. Reading TOTAL by start time gave the second
    // session nothing and the first a fraction of its energy.
    group('Zepp sessions', () {
      const zepp = 'com.huami.midong';
      DateTime at(int hour, int minute) => DateTime(2026, 11, 27, hour, minute);
      CalorieRecord record(DateTime from, DateTime to, double kcal) =>
          CalorieRecord(start: from, end: to, kcal: kcal, sourceName: zepp);

      final totals = [
        record(at(14, 40), at(15, 16), 30),
        record(at(15, 28), at(15, 46), 7),
        record(at(16, 15), at(16, 20), 41),
        record(at(17, 2), at(17, 32), 107),
        record(at(17, 43), at(18, 1), 28),
        record(at(18, 13), at(18, 31), 3),
      ];

      double? zeppEnergy(
        DateTime from,
        DateTime to, {
        List<CalorieRecord> active = const [],
      }) => HealthPackageService.androidWorkoutEnergyKcal(
        start: from,
        end: to,
        sourceName: zepp,
        totalRecords: totals,
        activeRecords: active,
      );

      test('each session gets its active calories', () {
        final active = [
          record(at(15, 48), at(16, 47), 332),
          record(at(17, 3), at(17, 29), 93),
        ];

        expect(
          zeppEnergy(at(15, 48), at(16, 47), active: active),
          closeTo(332, 0.001),
        );
        expect(
          zeppEnergy(at(17, 3), at(17, 29), active: active),
          closeTo(93, 0.001),
        );
      });

      test('without active records the overlapping total is prorated', () {
        expect(
          zeppEnergy(at(17, 3), at(17, 29)),
          closeTo(107 * 26 / 30, 0.001),
        );
      });
    });

    test('the session writer\'s total beats another source\'s active '
        'calories', () {
      // A wrist tracker logging active energy all day would otherwise credit
      // a strength session with its own window instead of the writer's total.
      expect(
        energy(
          calorieRecords: [
            _calories(
              source: 'com.hevy.app',
              start: start,
              duration: const Duration(hours: 1),
              kcal: 400,
            ),
          ],
          active: [
            _calories(
              source: 'com.fitbit.FitbitMobile',
              start: start,
              kcal: 250,
            ),
          ],
        ),
        closeTo(400, 0.001),
      );
    });

    test('another source\'s active calories do not beat a larger total', () {
      expect(
        energy(
          calorieRecords: [
            _calories(
              source: 'com.google.android.apps.fitness',
              start: start,
              duration: const Duration(hours: 1),
              kcal: 400,
            ),
          ],
          active: [
            _calories(
              source: 'com.fitbit.FitbitMobile',
              start: start,
              duration: const Duration(hours: 1),
              kcal: 250,
            ),
          ],
        ),
        closeTo(400, 0.001),
      );
    });

    group('active calories that cover little of the session', () {
      final total = _calories(
        source: 'com.hevy.app',
        start: start,
        duration: const Duration(hours: 1),
        kcal: 400,
      );

      CalorieRecord active(
        Duration covered, {
        String source = 'com.hevy.app',
        double kcal = 300,
      }) => _calories(
        source: source,
        start: start,
        duration: covered,
        kcal: kcal,
      );

      test('do not replace the writer\'s total', () {
        // The neighbouring activity's record reaches one minute into this one.
        final neighbour = CalorieRecord(
          start: start.subtract(const Duration(hours: 1)),
          end: start.add(const Duration(minutes: 1)),
          kcal: 300,
          sourceName: 'com.hevy.app',
        );

        expect(
          energy(calorieRecords: [total], active: [neighbour]),
          closeTo(400, 0.001),
        );
      });

      test('a day\'s active calories do not replace it either', () {
        final daily = CalorieRecord(
          start: DateTime(2026, 8, 13),
          end: DateTime(2026, 8, 14),
          kcal: 600,
          sourceName: 'com.hevy.app',
        );

        expect(
          energy(calorieRecords: [total], active: [daily]),
          closeTo(400, 0.001),
        );
        expect(energy(calorieRecords: const [], active: [daily]), isNull);
      });

      test('nor do they when they cover just over half of it', () {
        // 34 of 60 minutes synced so far: the total is the whole workout.
        for (final minutes in [30, 34, 45, 53]) {
          expect(
            energy(
              calorieRecords: [total],
              active: [active(Duration(minutes: minutes), kcal: 6.0 * minutes)],
            ),
            closeTo(400, 0.001),
            reason: '$minutes min',
          );
        }
      });

      test('active calories a minute short of the session do replace it', () {
        expect(
          energy(
            calorieRecords: [total],
            active: [active(const Duration(minutes: 59), kcal: 330)],
          ),
          closeTo(330, 0.001),
        );
      });

      test('overlapping records do not add up to coverage', () {
        expect(
          energy(
            calorieRecords: [total],
            active: [
              active(const Duration(minutes: 20)),
              active(const Duration(minutes: 20)),
            ],
          ),
          closeTo(400, 0.001),
        );
      });

      test('do not displace another app\'s total', () {
        expect(
          energy(
            sourceName: 'com.nike',
            calorieRecords: [total],
            active: [
              active(const Duration(minutes: 5), source: 'com.fitbit', kcal: 9),
            ],
          ),
          closeTo(400, 0.001),
        );
        expect(
          energy(
            calorieRecords: [
              CalorieRecord(
                start: start,
                end: end,
                kcal: 450,
                sourceName: 'com.strava',
              ),
            ],
            active: [active(const Duration(minutes: 5), kcal: 9)],
          ),
          closeTo(450, 0.001),
        );
      });

      test('do not displace a smaller total either', () {
        // Five minutes of the watch's previous run, against a quiet hour.
        expect(
          energy(
            sourceName: 'com.nike',
            calorieRecords: [
              _calories(
                source: 'com.phone',
                start: start,
                duration: const Duration(hours: 1),
                kcal: 50,
              ),
            ],
            active: [
              active(const Duration(minutes: 5), source: 'com.watch', kcal: 60),
            ],
          ),
          closeTo(50, 0.001),
        );
      });

      test('still count when nothing else does', () {
        expect(
          energy(
            calorieRecords: const [],
            active: [active(const Duration(minutes: 5), kcal: 9)],
          ),
          closeTo(9, 0.001),
        );
      });

      test('a single point of energy says nothing about coverage', () {
        final point = active(Duration.zero, kcal: 280);

        expect(
          energy(calorieRecords: [total], active: [point]),
          closeTo(400, 0.001),
        );
        expect(
          energy(calorieRecords: const [], active: [point]),
          closeTo(280, 0.001),
        );
      });

      test('but it is still the writer\'s own, before another app\'s '
          'total', () {
        final point = active(Duration.zero, kcal: 400);
        final phone = _calories(
          source: 'com.google.android.apps.fitness',
          start: start,
          duration: const Duration(hours: 1),
          kcal: 40,
        );

        expect(
          energy(calorieRecords: [phone], active: [point]),
          closeTo(400, 0.001),
        );
      });
    });

    group('active calories far below the total', () {
      // A phone counting steps all day next to the watch's workout: 6 kcal in
      // the hour cannot be what a 450 kcal workout burned.
      CalorieRecord hourOf(String source, double kcal) => _calories(
        source: source,
        start: start,
        duration: const Duration(hours: 1),
        kcal: kcal,
      );

      test('do not stand in for another app\'s total', () {
        expect(
          energy(
            sourceName: 'com.nike',
            calorieRecords: [hourOf('com.watch', 450)],
            active: [hourOf('com.phone', 6)],
          ),
          closeTo(450, 0.001),
        );
      });

      test('do not stand in for the same app\'s total', () {
        expect(
          energy(
            calorieRecords: [hourOf('com.hevy.app', 450)],
            active: [hourOf('com.hevy.app', 6)],
          ),
          closeTo(450, 0.001),
        );
        expect(
          energy(
            sourceName: 'com.nike',
            calorieRecords: [hourOf('com.watch', 450)],
            active: [hourOf('com.watch', 6), hourOf('com.phone', 9)],
          ),
          closeTo(450, 0.001),
        );
      });

      test('are used when the rest is no more than resting energy', () {
        for (final (total, active, expected) in [
          (450.0, 380.0, 380.0),
          // Two kilocalories a minute is the most a body burns at rest.
          (450.0, 330.0, 330.0),
          (450.0, 329.0, 450.0),
          // Yoga: most of an hour's total is resting energy.
          (110.0, 40.0, 40.0),
          // The total is a chunk that missed most of the workout.
          (80.0, 380.0, 380.0),
        ]) {
          expect(
            energy(
              calorieRecords: [hourOf('com.hevy.app', total)],
              active: [hourOf('com.hevy.app', active)],
            ),
            closeTo(expected, 0.001),
            reason: '$active of $total',
          );
        }
      });

      test('and active calories above the total are, whatever they cover', () {
        // The app's total is only its resting stream: it missed the workout.
        final resting = hourOf('com.hevy.app', 70);
        for (final covered in [Duration.zero, const Duration(minutes: 40)]) {
          final workout = _calories(
            source: 'com.hevy.app',
            start: start,
            duration: covered,
            kcal: 400,
          );
          expect(
            energy(calorieRecords: [resting], active: [workout]),
            closeTo(400, 0.001),
            reason: '$covered',
          );
        }
      });

      test('the app is chosen before the kind of calories', () {
        // The watch has the larger total and its own active figure. The
        // phone's active calories belong to neither.
        expect(
          energy(
            sourceName: 'com.nike',
            calorieRecords: [hourOf('com.watch', 450), hourOf('com.phone', 90)],
            active: [hourOf('com.watch', 370), hourOf('com.phone', 20)],
          ),
          closeTo(370, 0.001),
        );
        // Apps compare by their totals: resting energy left out of one must
        // not hand the workout to the other.
        expect(
          energy(
            sourceName: 'com.nike',
            calorieRecords: [
              hourOf('com.watch', 450),
              hourOf('com.phone', 400),
            ],
            active: [hourOf('com.watch', 340)],
          ),
          closeTo(340, 0.001),
        );
        // An app with active calories only competes with them.
        expect(
          energy(
            sourceName: 'com.nike',
            calorieRecords: [hourOf('com.phone', 90)],
            active: [hourOf('com.watch', 370)],
          ),
          closeTo(370, 0.001),
        );
      });
    });

    test('zero active energy falls back to the total', () {
      expect(
        energy(
          calorieRecords: [
            _calories(source: 'com.hevy.app', start: start, kcal: 400),
          ],
          active: [_calories(source: 'com.hevy.app', start: start, kcal: 0)],
        ),
        closeTo(400, 0.001),
      );
    });

    test('overlapping records from one source count the time once', () {
      // The writer kept a 15-minute stream next to the session's own record.
      // Both describe the same hour, so adding them credits it twice.
      final records = [
        for (var i = 0; i < 4; i++)
          _calories(
            source: 'com.hevy.app',
            start: start.add(Duration(minutes: 15 * i)),
            kcal: 25,
          ),
        _calories(
          source: 'com.hevy.app',
          start: start,
          duration: const Duration(hours: 1),
          kcal: 400,
        ),
      ];

      expect(energy(calorieRecords: records), closeTo(400, 0.001));
      expect(
        energy(calorieRecords: records.reversed.toList()),
        closeTo(400, 0.001),
      );
    });

    test('a record fills only the time a better record leaves open', () {
      final records = [
        // Covers the first 40 minutes.
        _calories(
          source: 'com.hevy.app',
          start: start,
          duration: const Duration(minutes: 40),
          kcal: 300,
        ),
        // 30 to 60 minutes in: only its last 20 minutes are new.
        _calories(
          source: 'com.hevy.app',
          start: start.add(const Duration(minutes: 30)),
          duration: const Duration(minutes: 30),
          kcal: 150,
        ),
      ];

      expect(energy(calorieRecords: records), closeTo(400, 0.001));
    });

    test('the same record written twice counts once', () {
      final record = _calories(
        source: 'com.hevy.app',
        start: start,
        duration: const Duration(hours: 1),
        kcal: 400,
      );

      expect(energy(calorieRecords: [record, record]), closeTo(400, 0.001));
    });

    // One app that keeps hourly or 15-minute records next to the workout's
    // own. Which of them counts must not hang on a second's difference.
    group('the workout\'s own record next to background ones', () {
      final from = DateTime(2026, 8, 13, 17, 10);
      final to = DateTime(2026, 8, 13, 17, 40);

      CalorieRecord record(DateTime start, DateTime end, double kcal) =>
          CalorieRecord(
            start: start,
            end: end,
            kcal: kcal,
            sourceName: 'com.hevy.app',
          );

      double? session(
        List<CalorieRecord> records, {
        DateTime? start,
        DateTime? end,
      }) {
        final kcal = HealthPackageService.androidWorkoutEnergyKcal(
          start: start ?? from,
          end: end ?? to,
          sourceName: 'com.hevy.app',
          totalRecords: records,
        );
        // The order Health Connect returns them in decides nothing.
        expect(
          HealthPackageService.androidWorkoutEnergyKcal(
            start: start ?? from,
            end: end ?? to,
            sourceName: 'com.hevy.app',
            totalRecords: records.reversed.toList(),
          ),
          closeTo(kcal ?? 0, 0.001),
        );
        return kcal;
      }

      final hourly = record(
        DateTime(2026, 8, 13, 17),
        DateTime(2026, 8, 13, 18),
        80,
      );
      final quarters = [
        for (var i = 0; i < 4; i++)
          record(
            DateTime(2026, 8, 13, 17, 15 * i),
            DateTime(2026, 8, 13, 17, 15 * i + 15),
            20,
          ),
      ];

      test('a record that matches the session wins over an hourly one', () {
        expect(session([hourly, record(from, to, 400)]), closeTo(400, 0.001));
      });

      test('a record that starts a second late still wins', () {
        final late = record(from.add(const Duration(seconds: 1)), to, 400);

        expect(session([hourly, late]), closeTo(400, 0.1));
        expect(session([...quarters, late]), closeTo(400, 0.1));
        expect(session([hourly, ...quarters, late]), closeTo(400, 0.1));
      });

      test('a record shifted by a few minutes still wins', () {
        for (final minutes in [-4, -1, 1, 4]) {
          final shift = Duration(minutes: minutes);
          final kcal = session([
            hourly,
            ...quarters,
            record(from.add(shift), to.add(shift), 400),
          ]);
          // Its own share, and a background record for the open minutes.
          final own = 400 * (30 - minutes.abs()) / 30;
          expect(kcal, inInclusiveRange(own, own + 6), reason: '$minutes min');
        }
      });

      test('a workout written in parts is not lost to an hourly record', () {
        // Each part matches the session less well than the hour does.
        final parts = [
          for (var i = 0; i < 3; i++)
            record(
              from.add(Duration(minutes: 10 * i)),
              from.add(Duration(minutes: 10 * i + 10)),
              133,
            ),
        ];

        expect(session([hourly, ...parts]), closeTo(399, 0.001));
        expect(session([hourly, ...quarters, ...parts]), closeTo(399, 0.001));
      });

      test('parts that overlap by a second all count', () {
        final parts = [
          record(from, from.add(const Duration(minutes: 15, seconds: 1)), 200),
          record(from.add(const Duration(minutes: 15)), to, 200),
        ];

        expect(session([hourly, ...parts]), closeTo(400, 0.5));
        expect(session([hourly, ...quarters, ...parts]), closeTo(400, 0.5));
      });

      test('a record shifted too far to be inside still beats an hourly one '
          'that matches the session less well', () {
        const shift = Duration(minutes: 8);

        expect(
          session([hourly, record(from.add(shift), to.add(shift), 400)]),
          closeTo(400 * 22 / 30 + 80 * 8 / 60, 0.001),
        );
      });

      test('time left open goes to the workout\'s other part, not to a '
          'background record', () {
        final parts = [
          record(from, from.add(const Duration(minutes: 18)), 240),
          record(from.add(const Duration(minutes: 15)), to, 200),
        ];

        expect(
          session([record(from, to, 40), ...parts]),
          closeTo(240 + 200 * 12 / 15, 0.001),
        );
      });

      test('an hour-long session keeps its own record next to an hourly one '
          'with the same bounds', () {
        final start = DateTime(2026, 8, 13, 17);
        final end = DateTime(2026, 8, 13, 18);
        final late = record(start.add(const Duration(seconds: 1)), end, 600);

        expect(
          session([hourly, late], start: start, end: end),
          closeTo(600, 0.1),
        );
        expect(
          session([hourly, record(start, end, 600)], start: start, end: end),
          closeTo(600, 0.001),
        );
      });

      test('an hourly record that holds another workout does not raise a '
          'walk', () {
        // 500 kcal in the hour, most of them from a run before the walk.
        final hour = record(hourly.start, hourly.end, 500);
        final walk = record(from.add(const Duration(seconds: 1)), to, 90);

        expect(session([hour, walk]), closeTo(90, 0.5));
      });

      test('one description of the session counts, never the best parts of '
          'two', () {
        // Half-minute-by-half-minute records that swing around the same 400.
        final swinging = [
          for (var i = 0; i < 30; i++)
            record(
              from.add(Duration(minutes: i)),
              from.add(Duration(minutes: i + 1)),
              i.isEven ? 20 : 400 / 15 - 20,
            ),
        ];

        expect(
          session([record(from, to, 400), ...swinging]),
          closeTo(400, 0.001),
        );
      });
    });

    group('a record far longer than the session', () {
      CalorieRecord daily({
        String source = 'com.hevy.app',
        double kcal = 2400,
      }) => CalorieRecord(
        start: DateTime(2026, 8, 13),
        end: DateTime(2026, 8, 14),
        kcal: kcal,
        sourceName: source,
      );

      double? over(
        Duration session, {
        required DateTime from,
        required List<CalorieRecord> records,
      }) => HealthPackageService.androidWorkoutEnergyKcal(
        start: from,
        end: from.add(session),
        sourceName: 'com.hevy.app',
        totalRecords: records,
      );

      test('gives the workout nothing on its own', () {
        // Its slice is mostly resting energy, which the calorie goal already
        // counts, and it would be the same for a run and for stretching.
        expect(energy(calorieRecords: [daily()]), isNull);
      });

      test('does not add to the writer\'s own workout record', () {
        final records = [
          daily(),
          _calories(
            source: 'com.hevy.app',
            start: start,
            duration: const Duration(hours: 1),
            kcal: 400,
          ),
        ];

        expect(energy(calorieRecords: records), closeTo(400, 0.001));
      });

      test('does not displace another app\'s workout record', () {
        final records = [
          daily(),
          _calories(
            source: 'com.strava',
            start: start,
            duration: const Duration(hours: 1),
            kcal: 450,
          ),
        ];

        expect(energy(calorieRecords: records), closeTo(450, 0.001));
      });

      test('is still ignored when the workout takes half the day', () {
        // 13 hours: a day is less than twice that, but still 11 hours of
        // something else.
        const session = Duration(hours: 13);
        final from = DateTime(2026, 8, 13, 6);
        final own = _calories(
          source: 'com.strava',
          start: from,
          duration: session,
          kcal: 5000,
        );

        expect(over(session, from: from, records: [daily()]), isNull);
        expect(
          over(session, from: from, records: [daily(), own]),
          closeTo(5000, 0.001),
        );
      });

      test('today\'s running total is ignored like a full day', () {
        // Written at 09:10 for the day so far, after a 04:00 to 09:00 ride.
        final from = DateTime(2026, 8, 13, 4);
        final soFar = CalorieRecord(
          start: DateTime(2026, 8, 13),
          end: DateTime(2026, 8, 13, 9, 10),
          kcal: 2600,
          sourceName: 'com.hevy.app',
        );

        expect(
          over(const Duration(hours: 5), from: from, records: [soFar]),
          isNull,
        );
      });

      test('a long workout keeps its own record', () {
        for (final hours in [2, 6, 13, 24]) {
          final from = DateTime(2026, 8, 13, 5);
          final session = Duration(hours: hours);
          final record = _calories(
            source: 'com.hevy.app',
            // A few minutes of slack either side, as Zepp writes them.
            start: from.subtract(const Duration(minutes: 1)),
            duration: session + const Duration(minutes: 2),
            kcal: 600.0 * hours,
          );

          expect(
            over(session, from: from, records: [record]),
            closeTo(
              600.0 * hours * session.inMinutes / (session.inMinutes + 2),
              0.001,
            ),
            reason: '$hours h',
          );
        }
      });

      test('a day is ignored even next to a workout that nearly fills it', () {
        final from = DateTime(2026, 8, 13, 1);

        expect(
          over(const Duration(hours: 21), from: from, records: [daily()]),
          isNull,
        );
      });

      test('today\'s total so far is ignored after an early workout', () {
        // 03:00 to 08:00, with the day's total written as it ended.
        final from = DateTime(2026, 8, 13, 3);
        final soFar = CalorieRecord(
          start: DateTime(2026, 8, 13),
          end: DateTime(2026, 8, 13, 8),
          kcal: 700,
          sourceName: 'com.hevy.app',
        );

        expect(
          over(const Duration(hours: 5), from: from, records: [soFar]),
          isNull,
        );
      });

      test('a record up to an hour counts whatever the session\'s length, a '
          'longer one does not', () {
        final from = DateTime(2026, 8, 13, 18, 20);
        CalorieRecord lasting(Duration length) => CalorieRecord(
          start: DateTime(2026, 8, 13, 18),
          end: DateTime(2026, 8, 13, 18).add(length),
          kcal: 4.0 * length.inMinutes,
          sourceName: 'com.hevy.app',
        );

        for (final (length, kcal) in [
          (const Duration(minutes: 60), 40.0),
          (const Duration(minutes: 61), null),
          (const Duration(minutes: 120), null),
        ]) {
          expect(
            over(
              const Duration(minutes: 10),
              from: from,
              records: [lasting(length)],
            ),
            kcal == null ? isNull : closeTo(kcal, 0.001),
            reason: '$length',
          );
        }
      });

      test('an hourly bucket still counts for a short workout', () {
        final from = DateTime(2026, 8, 13, 18, 20);
        final bucket = CalorieRecord(
          start: DateTime(2026, 8, 13, 18),
          end: DateTime(2026, 8, 13, 19),
          kcal: 240,
          sourceName: 'com.hevy.app',
        );

        expect(
          over(const Duration(minutes: 10), from: from, records: [bucket]),
          closeTo(40, 0.001),
        );
      });

      test('the Zepp chunks around a session still count', () {
        // Real data from #1693: a 30-minute record around 26 minutes.
        final from = DateTime(2026, 11, 27, 17, 3);
        final records = [
          CalorieRecord(
            start: DateTime(2026, 11, 27, 16, 15),
            end: DateTime(2026, 11, 27, 16, 20),
            kcal: 41,
            sourceName: 'com.hevy.app',
          ),
          CalorieRecord(
            start: DateTime(2026, 11, 27, 17, 2),
            end: DateTime(2026, 11, 27, 17, 32),
            kcal: 107,
            sourceName: 'com.hevy.app',
          ),
        ];

        expect(
          over(const Duration(minutes: 26), from: from, records: records),
          closeTo(107 * 26 / 30, 0.001),
        );
      });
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

    test('active calories are optional: missing them is reported, not '
        'refused', () async {
      final reader = _FakeWorkoutReader();
      service = HealthPackageService(
        health,
        workoutReader: reader,
        platform: HealthTargetPlatform.android,
      );

      expect(await service.requestPermissions(), isTrue);
      expect(await service.isActiveCaloriesGrantMissing(), isTrue);

      reader.activeCaloriesHeld = true;
      expect(await service.isActiveCaloriesGrantMissing(), isFalse);
    });

    test('iOS never misses the active calories grant', () async {
      final ios = HealthPackageService(
        health,
        workoutReader: _FakeWorkoutReader(),
        platform: HealthTargetPlatform.ios,
      );

      expect(await ios.isActiveCaloriesGrantMissing(), isFalse);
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
      // The calorie read left the plugin too (#1459): nothing on Android
      // reads through it any more.
      expect(reader.calorieCalls, 1);
      expect(health.queriedTypes, isEmpty);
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
      reader.calorieRecords = [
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
      expect(reader.calorieCalls, 0);
      expect(health.queriedTypes, isEmpty);
    });

    // #948, the shape the first reporter described: Health Connect holds the
    // day's total calories as one record, which starts at midnight, before
    // the session and before the import window.
    test('a workout whose only energy is an all-day record has none of its '
        'own', () async {
      reader.sessions = [
        ExternalWorkout(
          id: 'session-1',
          start: sessionStart,
          end: sessionEnd,
          activityTypeName: 'FLEXIBILITY',
          sourceAppName: 'com.fitbit.FitbitMobile',
        ),
      ];
      reader.calorieRecords = [
        _calories(
          source: 'com.fitbit.FitbitMobile',
          start: DateTime(2026, 8, 13),
          duration: const Duration(days: 1),
          kcal: 2400,
        ),
      ];

      final workouts = await service.readWorkouts(
        // The window a run four hours after a midnight import would read.
        from: DateTime(2026, 8, 12, 4),
        to: DateTime(2026, 8, 14, 4),
      );

      expect(workouts.single.energyBurnedKcal, isNull);
    });

    test(
      'the calorie read reaches a day either side of the sessions',
      () async {
        // Whatever Health Connect's filter does with a record that only
        // overlaps the window, a record that started on the session's day or
        // ends on the next one is inside this one.
        reader.sessions = [
          ExternalWorkout(
            id: 'late',
            start: DateTime(2026, 8, 13, 22),
            end: DateTime(2026, 8, 13, 23),
            activityTypeName: 'RUNNING',
          ),
          ExternalWorkout(
            id: 'early',
            start: DateTime(2026, 8, 12, 6),
            end: DateTime(2026, 8, 12, 7),
            activityTypeName: 'RUNNING',
          ),
        ];

        await service.readWorkouts(from: from, to: to);

        expect(reader.calorieFrom, DateTime(2026, 8, 11, 6));
        expect(reader.calorieTo, DateTime(2026, 8, 14, 23));
      },
    );

    // #1459: a calorie read that Health Connect refuses must fail the whole
    // read. Answering with the sessions and no energy would have the import
    // skip every one of them and move its watermark past them for good.
    test('a rate-limited calorie read fails the read instead of returning '
        'workouts without energy', () async {
      reader.sessions = [
        ExternalWorkout(
          id: 'session-1',
          start: sessionStart,
          end: sessionEnd,
          activityTypeName: 'RUNNING',
        ),
      ];
      reader.calorieError = PlatformException(
        code: HealthConnectWorkoutReader.rateLimitedCode,
      );

      await expectLater(
        service.readWorkouts(from: from, to: to),
        throwsA(
          isA<PlatformException>().having(
            HealthConnectWorkoutReader.isRateLimited,
            'isRateLimited',
            isTrue,
          ),
        ),
      );
    });

    test('a calorie read that finds nothing leaves the workout without '
        'energy', () async {
      reader.sessions = [
        ExternalWorkout(
          id: 'session-1',
          start: sessionStart,
          end: sessionEnd,
          activityTypeName: 'RUNNING',
        ),
      ];

      final workouts = await service.readWorkouts(from: from, to: to);

      expect(workouts.single.energyBurnedKcal, isNull);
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
    final weight = ExportedWeight(
      time: DateTime(2026, 5, 23, 7, 15),
      kilograms: 80.4,
    );

    const iosNutrientTypes = {
      ExportedNutrient.monounsaturatedFat:
          HealthDataType.DIETARY_FAT_MONOUNSATURATED,
      ExportedNutrient.polyunsaturatedFat:
          HealthDataType.DIETARY_FAT_POLYUNSATURATED,
      ExportedNutrient.cholesterol: HealthDataType.DIETARY_CHOLESTEROL,
      ExportedNutrient.potassium: HealthDataType.DIETARY_POTASSIUM,
      ExportedNutrient.magnesium: HealthDataType.DIETARY_MAGNESIUM,
      ExportedNutrient.calcium: HealthDataType.DIETARY_CALCIUM,
      ExportedNutrient.iron: HealthDataType.DIETARY_IRON,
      ExportedNutrient.zinc: HealthDataType.DIETARY_ZINC,
      ExportedNutrient.phosphorus: HealthDataType.DIETARY_PHOSPHORUS,
      ExportedNutrient.vitaminA: HealthDataType.DIETARY_VITAMIN_A,
      ExportedNutrient.vitaminC: HealthDataType.DIETARY_VITAMIN_C,
      ExportedNutrient.vitaminD: HealthDataType.DIETARY_VITAMIN_D,
      ExportedNutrient.vitaminB6: HealthDataType.DIETARY_VITAMIN_B6,
      ExportedNutrient.vitaminB12: HealthDataType.DIETARY_VITAMIN_B12,
      ExportedNutrient.niacin: HealthDataType.DIETARY_NIACIN,
    };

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
          HealthDataType.WEIGHT,
        ]),
      );
      // The further nutrients are asked for, but not needed.
      expect(
        health.requestedTypes!.toSet().difference(
          health.recheckedTypes!.toSet(),
        ),
        iosNutrientTypes.values.toSet(),
      );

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
        HealthDataType.WEIGHT,
      ]);
      expect(health.recheckedTypes, isNull);
    });

    test('on Android a grant missing one of the three is a refusal, '
        'checked without the plugin', () async {
      final reader = _FakeWorkoutReader()..exportWritesHeld = false;
      final service = HealthPackageService(
        health,
        workoutReader: reader,
        platform: HealthTargetPlatform.android,
      );
      // Health Connect answers "was anything granted", so one of the three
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

    group('the further nutrients', () {
      test(
        'on Android all may be written, and the store is not asked',
        () async {
          health.workoutPermissions = false;
          expect(
            await serviceOn(HealthTargetPlatform.android).writableNutrients(),
            ExportedNutrient.values.toSet(),
          );
          expect(health.recheckedTypes, isNull);
        },
      );

      test('on iOS all but trans fat, which HealthKit does not have', () async {
        health.workoutPermissions = true;
        expect(
          await serviceOn(HealthTargetPlatform.ios).writableNutrients(),
          iosNutrientTypes.keys.toSet(),
        );
        expect(
          ExportedNutrient.values.toSet().difference(
            iosNutrientTypes.keys.toSet(),
          ),
          {ExportedNutrient.transFat},
        );
      });

      for (final MapEntry(key: nutrient, value: type)
          in iosNutrientTypes.entries) {
        test(
          'on iOS ${nutrient.name} switched off costs only itself',
          () async {
            health
              ..workoutPermissions = true
              ..deniedTypes.add(type);
            final ios = serviceOn(HealthTargetPlatform.ios);

            expect(await ios.requestExportPermissions(), isTrue);
            expect(await ios.hasExportPermissions(), isTrue);
            expect(
              await ios.writableNutrients(),
              iosNutrientTypes.keys.toSet()..remove(nutrient),
            );
          },
        );
      }

      test('each is written under its own name', () async {
        // A figure of its own for each, so that no two can be swapped.
        await serviceOn(HealthTargetPlatform.android).replaceExportedDay(
          from: from,
          to: to,
          meals: [
            ExportedMeal(
              slot: ExportedMealSlot.lunch,
              time: from,
              nutrients: {
                for (final nutrient in ExportedNutrient.values)
                  nutrient: nutrient.index + 1,
              },
            ),
          ],
          water: const [],
          weights: const [],
        );

        final written = callsTo(#writeMeal).single;
        for (final (argument, nutrient) in [
          (#fatMonounsaturated, ExportedNutrient.monounsaturatedFat),
          (#fatPolyunsaturated, ExportedNutrient.polyunsaturatedFat),
          (#fatTransMonoenoic, ExportedNutrient.transFat),
          (#cholesterol, ExportedNutrient.cholesterol),
          (#potassium, ExportedNutrient.potassium),
          (#magnesium, ExportedNutrient.magnesium),
          (#calcium, ExportedNutrient.calcium),
          (#iron, ExportedNutrient.iron),
          (#zinc, ExportedNutrient.zinc),
          (#phosphorus, ExportedNutrient.phosphorus),
          (#vitaminA, ExportedNutrient.vitaminA),
          (#vitaminC, ExportedNutrient.vitaminC),
          (#vitaminD, ExportedNutrient.vitaminD),
          (#b6Pyridoxine, ExportedNutrient.vitaminB6),
          (#b12Cobalamin, ExportedNutrient.vitaminB12),
          (#b3Niacin, ExportedNutrient.niacin),
        ]) {
          expect(written[argument], nutrient.index + 1, reason: nutrient.name);
        }
      });

      test('on iOS a meal that gives nothing else is written', () async {
        await serviceOn(HealthTargetPlatform.ios).replaceExportedDay(
          from: from,
          to: to,
          meals: [
            ExportedMeal(
              slot: ExportedMealSlot.lunch,
              time: from,
              nutrients: const {ExportedNutrient.iron: 0.01},
            ),
          ],
          water: const [],
          weights: const [],
        );
        expect(callsTo(#writeMeal), hasLength(1));
      });

      for (final allowed in [false, true]) {
        test(
          'on iOS one that cannot be cleared '
          '${allowed ? 'stops the day when it is allowed' : 'does not stop the day when it is not allowed'}',
          () async {
            health
              ..workoutPermissions = true
              ..respond = (call) async =>
                  call.namedArguments[#type] != HealthDataType.DIETARY_IRON;
            if (!allowed) health.deniedTypes.add(HealthDataType.DIETARY_IRON);

            final replaced = serviceOn(HealthTargetPlatform.ios)
                .replaceExportedDay(
                  from: from,
                  to: to,
                  meals: [meal],
                  water: const [],
                  weights: const [],
                );

            await (allowed
                ? expectLater(replaced, throwsStateError)
                : expectLater(replaced, completes));
            expect(callsTo(#writeMeal), hasLength(allowed ? 0 : 1));
          },
        );
      }

      test('on iOS one that was not allowed any more is reported when it '
          'cannot be cleared for good', () async {
        health
          ..workoutPermissions = true
          ..deniedTypes.add(HealthDataType.DIETARY_IRON)
          ..respond = (call) async =>
              call.namedArguments[#type] != HealthDataType.DIETARY_IRON;
        await expectLater(
          serviceOn(HealthTargetPlatform.ios).clearExported(from: from, to: to),
          throwsStateError,
        );
      });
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
            HealthDataType.WEIGHT,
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
            weights: [weight],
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
        expect(callsTo(#delete), hasLength(3));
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
              weights: [weight],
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
      ).replaceExportedDay(
        from: from,
        to: to,
        meals: [meal],
        water: [water],
        weights: [],
      );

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
      ).replaceExportedDay(
        from: from,
        to: to,
        meals: [unknown],
        water: [],
        weights: [],
      );
      expect(callsTo(#writeMeal), isEmpty);

      await serviceOn(
        HealthTargetPlatform.android,
      ).replaceExportedDay(
        from: from,
        to: to,
        meals: [unknown],
        water: [],
        weights: [],
      );
      expect(callsTo(#writeMeal).single[#caloriesConsumed], isNull);
    });

    test('on Android a write spans a second', () async {
      // Health Connect refuses an interval that ends when it starts.
      await serviceOn(
        HealthTargetPlatform.android,
      ).replaceExportedDay(
        from: from,
        to: to,
        meals: [meal],
        water: [water],
        weights: [],
      );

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

    test('on Android only the three record types are cleared', () async {
      await serviceOn(HealthTargetPlatform.android).replaceExportedDay(
        from: from,
        to: to,
        meals: const [],
        water: const [],
        weights: const [],
      );

      expect(callsTo(#delete).map((call) => call[#type]), [
        HealthDataType.NUTRITION,
        HealthDataType.WATER,
        HealthDataType.WEIGHT,
      ]);
    });

    for (final platform in [
      HealthTargetPlatform.ios,
      HealthTargetPlatform.android,
    ]) {
      test('a weight is written in kilograms at its own time on '
          '${platform.name}, after the day was cleared', () async {
        await serviceOn(platform).replaceExportedDay(
          from: from,
          to: to,
          meals: const [],
          water: const [],
          weights: [weight],
        );

        expect(
          callsTo(#delete).map((call) => call[#type]),
          contains(HealthDataType.WEIGHT),
        );
        final written = callsTo(#writeHealthData).single;
        expect(written[#type], HealthDataType.WEIGHT);
        expect(written[#unit], HealthDataUnit.KILOGRAM);
        expect(written[#value], 80.4);
        expect(written[#startTime], weight.time);
        // A moment, not an interval.
        expect(written[#endTime], isNull);
        expect(written[#recordingMethod], RecordingMethod.manual);
        expect(health.invocations.last.memberName, #writeHealthData);
      });
    }

    test('a refused weight surfaces as an error', () async {
      health.writes = false;

      await expectLater(
        serviceOn(HealthTargetPlatform.android).replaceExportedDay(
          from: from,
          to: to,
          meals: const [],
          water: const [],
          weights: [weight],
        ),
        throwsStateError,
      );
    });

    test('a refused write surfaces as an error', () async {
      health.writes = false;

      await expectLater(
        serviceOn(HealthTargetPlatform.android).replaceExportedDay(
          from: from,
          to: to,
          meals: [meal],
          water: const [],
          weights: const [],
        ),
        throwsStateError,
      );
    });
  });
}
