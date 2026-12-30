import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:health/health.dart';
import 'package:opennutritracker/core/data/data_source/health/health_active_energy_reader.dart';
import 'package:opennutritracker/core/data/data_source/health/health_package_service.dart';
import 'package:opennutritracker/core/domain/entity/active_energy_reading.dart';

typedef _Query = ({
  DateTime from,
  DateTime to,
  List<HealthDataType> types,
  int interval,
});

/// The merged-total query of the plugin. A type or method the reader must
/// not touch throws, as [Fake] does.
class _FakeHealth extends Fake implements Health {
  final queries = <_Query>[];
  final requested = <(HealthDataType, HealthDataAccess)>[];
  bool requestAnswer = true;
  Object? error;

  /// What each query answers, by its start.
  Map<DateTime, List<HealthDataPoint>> answers = {};

  @override
  Future<bool> requestAuthorization(
    List<HealthDataType> types, {
    List<HealthDataAccess>? permissions,
  }) async {
    if (error case final error?) throw error;
    for (var i = 0; i < types.length; i++) {
      requested.add((types[i], permissions![i]));
    }
    return requestAnswer;
  }

  @override
  Future<List<HealthDataPoint>> getHealthIntervalDataFromTypes({
    required DateTime startDate,
    required DateTime endDate,
    required List<HealthDataType> types,
    required int interval,
    List<RecordingMethod> recordingMethodsToFilter = const [],
  }) async {
    queries.add((
      from: startDate,
      to: endDate,
      types: types,
      interval: interval,
    ));
    if (error case final error?) throw error;
    return answers[startDate] ?? const [];
  }
}

HealthDataPoint _total(DateTime from, HealthValue value) => HealthDataPoint(
  uuid: '',
  value: value,
  type: HealthDataType.ACTIVE_ENERGY_BURNED,
  unit: HealthDataUnit.KILOCALORIE,
  dateFrom: from,
  dateTo: from.add(const Duration(hours: 1)),
  sourcePlatform: HealthPlatformType.appleHealth,
  sourceDeviceId: '',
  sourceId: '',
  sourceName: '',
);

HealthDataPoint _kcal(DateTime from, num kcal) =>
    _total(from, NumericHealthValue(numericValue: kcal));

void main() {
  final from = DateTime(2026, 10, 5, 4);
  final to = DateTime(2026, 10, 5, 18, 30);
  final weekBefore = from.subtract(const Duration(days: 7));

  late _FakeHealth health;
  late HealthActiveEnergyReader reader;

  setUp(() {
    health = _FakeHealth();
    reader = HealthActiveEnergyReader(
      health,
      platform: HealthTargetPlatform.ios,
    );
  });

  test('asks once for the merged total of exactly the window', () async {
    health.answers = {
      from: [_kcal(from, 432.5)],
    };

    expect(
      await reader.read(from: from, to: to),
      const ActiveEnergyReading.measured(432.5),
    );
    final query = health.queries.single;
    expect((query.from, query.to), (from, to));
    expect(query.types, [HealthDataType.ACTIVE_ENERGY_BURNED]);
    expect(query.interval, 14 * 3600 + 30 * 60);
  });

  test('never cuts a part of a second off the window', () async {
    await reader.read(
      from: from,
      to: from.add(const Duration(seconds: 90, milliseconds: 1)),
    );
    expect(health.queries.first.interval, 91);
  });

  test('ignores a bucket that begins where the window ends', () async {
    health.answers = {
      from: [_kcal(to, 99), _kcal(from, 432.5)],
    };
    expect(
      await reader.read(from: from, to: to),
      const ActiveEnergyReading.measured(432.5),
    );

    health.answers = {
      from: [_kcal(to, 99)],
    };
    expect(
      await reader.read(from: from, to: to),
      const ActiveEnergyReading.missing(ActiveEnergyFallback.noData),
    );
  });

  test('does not ask for permission when it reads', () async {
    await reader.read(from: from, to: to);
    expect(health.requested, isEmpty);
  });

  test('asks to read active energy and for nothing else', () async {
    expect(await reader.requestPermission(), isTrue);
    expect(health.requested, [
      (HealthDataType.ACTIVE_ENERGY_BURNED, HealthDataAccess.READ),
    ]);
  });

  test('a request that fails is not a grant', () async {
    health.requestAnswer = false;
    expect(await reader.requestPermission(), isFalse);
    health.error = PlatformException(code: 'REQUEST_AUTH_ERROR');
    expect(await reader.requestPermission(), isFalse);
  });

  group('nothing recorded today', () {
    test('is 0 so far when the week before has energy', () async {
      health.answers = {
        weekBefore: [_kcal(weekBefore, 3100)],
      };
      expect(
        await reader.read(from: from, to: to),
        const ActiveEnergyReading.measured(0),
      );
      expect(health.queries.last.to, from);
      expect(health.queries.last.interval, 7 * 24 * 3600);
    });

    // Permission refused or taken away, no watch, nothing recorded: iOS
    // answers all of them alike.
    test('is no data when the week before is empty too', () async {
      expect(
        await reader.read(from: from, to: to),
        const ActiveEnergyReading.missing(ActiveEnergyFallback.noData),
      );
      expect(health.queries, hasLength(2));
    });
  });

  test('a refused read is a failure, not a day without energy', () async {
    health.error = PlatformException(code: 'STATISTICS_ERROR');
    expect(
      await reader.read(from: from, to: to),
      const ActiveEnergyReading.missing(ActiveEnergyFallback.readFailed),
    );
  });

  test('an answer that is not a number is a failure', () async {
    health.answers = {
      from: [
        _total(
          from,
          WorkoutHealthValue(
            workoutActivityType: HealthWorkoutActivityType.RUNNING,
          ),
        ),
      ],
    };
    expect(
      await reader.read(from: from, to: to),
      const ActiveEnergyReading.missing(ActiveEnergyFallback.readFailed),
    );
  });

  // The plugin hands the length to HealthKit, which does not take a query
  // without one.
  test('an empty or reversed window never reaches the plugin', () async {
    for (final end in [from, from.subtract(const Duration(hours: 1))]) {
      expect(
        await reader.read(from: from, to: end),
        const ActiveEnergyReading.missing(ActiveEnergyFallback.noData),
      );
    }
    expect(health.queries, isEmpty);
  });

  test('Android and desktop never reach the plugin', () async {
    for (final platform in [
      HealthTargetPlatform.android,
      HealthTargetPlatform.unsupported,
    ]) {
      final reader = HealthActiveEnergyReader(health, platform: platform);
      expect(reader.isSupported, isFalse);
      expect(await reader.requestPermission(), isFalse);
      expect(
        await reader.read(from: from, to: to),
        const ActiveEnergyReading.missing(ActiveEnergyFallback.unavailable),
      );
    }
    expect(health.queries, isEmpty);
    expect(health.requested, isEmpty);
  });
}
