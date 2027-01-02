import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/data_source/health/health_active_energy_reader.dart';
import 'package:opennutritracker/core/domain/entity/active_energy_reading.dart';
import 'package:opennutritracker/core/domain/usecase/refresh_active_energy_usecase.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';

import '../helpers/active_energy_harness.dart';
import '../helpers/dst.dart';

class _FakeReader extends Fake implements HealthActiveEnergyReader {
  ActiveEnergyReading reading = const ActiveEnergyReading.measured(650);
  bool sheetWorks = true;
  bool supported = true;
  int permissionRequests = 0;
  final reads = <({DateTime from, DateTime to})>[];

  /// When set, each read waits for it.
  Completer<void>? gate;

  /// Runs while a read is under way.
  Future<void> Function()? duringRead;

  @override
  bool get isSupported => supported;

  @override
  Future<bool> requestPermission() async {
    if (!supported) return false;
    permissionRequests++;
    return sheetWorks;
  }

  @override
  Future<ActiveEnergyReading> read({
    required DateTime from,
    required DateTime to,
  }) async {
    reads.add((from: from, to: to));
    final answer = reading;
    await duringRead?.call();
    await gate?.future;
    return answer;
  }
}

/// Reading Apple Health for the goal from active energy (#1756), and
/// switching that on and off.
void main() {
  late ActiveEnergyHarness app;
  late _FakeReader reader;
  late RefreshActiveEnergyUsecase usecase;
  final today = DateTime.utc(2026, 10, 14);
  const noData = ActiveEnergyReading.missing(ActiveEnergyFallback.noData);
  const readFailed = ActiveEnergyReading.missing(
    ActiveEnergyFallback.readFailed,
  );

  setUp(() async {
    app = await ActiveEnergyHarness.open();
    reader = _FakeReader();
    usecase = RefreshActiveEnergyUsecase(
      reader,
      app.configRepository,
      app.refreshTodayGoals,
      app.getTrackedDay,
    );
  });
  tearDown(() => app.close());

  Future<ActiveEnergyReading?> stored() async =>
      (await app.configRepository.getConfig()).activeEnergyOfDay?.reading;
  Future<bool> isOn() async =>
      (await app.configRepository.getConfig()).activeEnergyGoalEnabled;

  test('reads nothing while the switch is off', () async {
    expect(await usecase.refresh(), isFalse);
    expect(reader.reads, isEmpty);
    expect(reader.permissionRequests, 0);
  });

  test('stores the value of today and brings today\'s row up to it', () async {
    final row = await app.addRow(today);
    await app.switchOn(noData);

    expect(await usecase.refresh(), isTrue);

    expect(reader.reads.single, (
      from: DateTime(2026, 10, 14),
      to: DateTime(2026, 10, 15),
    ));
    expect(await stored(), const ActiveEnergyReading.measured(650));
    expect(row.calorieGoal, kcal(1930));
    expect(row.goalFromActiveEnergy, isTrue);
    expect(reader.permissionRequests, 0);
  });

  test('creates no row', () async {
    await app.switchOn(noData);

    expect(await usecase.refresh(), isTrue);
    expect(app.days.isEmpty, isTrue);
  });

  test('says that nothing changed when the value is the same, so that '
      'nobody loads again', () async {
    await app.addRow(today);
    await app.switchOn(noData);
    await usecase.refresh();

    expect(await usecase.refresh(), isFalse);
  });

  test('brings a row up to date that was left behind', () async {
    final row = await app.addRow(today);
    await app.switchOn(const ActiveEnergyReading.measured(650));
    expect(row.calorieGoal, kcal(2359));

    expect(await usecase.refresh(), isTrue);
    expect(row.calorieGoal, kcal(1930));
  });

  test('reads the day that "Day starts at" gives', () async {
    await app.config.setConfigDayStartOffset(4, 30);
    app.now = DateTime(2026, 10, 15, 2);
    await app.switchOn(noData);

    await usecase.refresh();

    expect(reader.reads.single, (
      from: DateTime(2026, 10, 14, 4, 30),
      to: DateTime(2026, 10, 15, 4, 30),
    ));
  });

  test('reads the 25 hours of a day on which the clocks go back', () async {
    app.now = DateTime(2026, 10, 25, 15);
    await app.switchOn(noData);

    await usecase.refresh();

    final read = reader.reads.single;
    expect(read.to.difference(read.from), const Duration(hours: 25));
  }, skip: skipUnlessDayHas(DateTime(2026, 10, 25), 25, 'fall-back'));

  test('reads the 23 hours of a day on which the clocks go forward', () async {
    app.now = DateTime(2026, 3, 29, 15);
    await app.switchOn(noData);

    await usecase.refresh();

    final read = reader.reads.single;
    expect(read.to.difference(read.from), const Duration(hours: 23));
  }, skip: skipUnlessDayHas(DateTime(2026, 3, 29), 23, 'spring-forward'));

  group('without a usable value', () {
    test('permission taken away later brings the goal by activity level '
        'back, activities included', () async {
      await app.switchOn();
      final row = await app.addRow(today);
      await app.logActivity.logActivity(app.ride(app.now), day: today);
      expect(row.calorieGoal, kcal(1930));

      reader.reading = noData;
      expect(await usecase.refresh(), isTrue);

      expect(row.calorieGoal, kcal(2659));
      expect(row.goalFromActiveEnergy, isNull);
      // And from here the activity counts again.
      await app.addTrackedDay.reduceDayCalorieGoal(today, 300);
      expect(row.calorieGoal, kcal(2359));
    });

    test('an implausible value is stored as such and not used', () async {
      await app.switchOn(noData);
      reader.reading = const ActiveEnergyReading.measured(25000);

      await usecase.refresh();

      expect(
        await stored(),
        const ActiveEnergyReading.missing(ActiveEnergyFallback.implausible),
      );
      expect(await app.kcalGoal.getKcalGoal(), kcal(2359));
    });

    test('a failed read keeps the value read earlier today', () async {
      await app.switchOn();
      await app.addRow(today);
      reader.reading = readFailed;

      expect(await usecase.refresh(), isFalse);
      expect(await stored(), const ActiveEnergyReading.measured(650));
    });

    test('a failed read does not keep a value of another day', () async {
      await app.switchOn();
      app.now = DateTime(2026, 10, 15, 8);
      reader.reading = readFailed;

      await usecase.refresh();

      expect(await stored(), readFailed);
      expect(await app.kcalGoal.getKcalGoal(), kcal(2359));
    });

    test('a read that never answers counts as failed, and the next one '
        'reads again', () async {
      await app.switchOn(noData);
      reader.gate = Completer();
      final usecase = RefreshActiveEnergyUsecase(
        reader,
        app.configRepository,
        app.refreshTodayGoals,
        app.getTrackedDay,
        timeLimit: const Duration(milliseconds: 20),
      );

      await usecase.refresh();
      expect(await stored(), readFailed);

      reader.gate = null;
      await usecase.refresh();
      expect(await stored(), const ActiveEnergyReading.measured(650));
    });
  });

  group('a new day while the app is open', () {
    test('leaves the day before with the goal it ended on', () async {
      await app.switchOn();
      final row = await app.addRow(today);

      app.now = DateTime(2026, 10, 15, 7);
      reader.reading = const ActiveEnergyReading.measured(900);
      final nextRow = await app.addRow(DateTime.utc(2026, 10, 15));
      expect(nextRow.calorieGoal, kcal(2359));
      await usecase.refresh();

      expect(row.calorieGoal, kcal(1930));
      expect(row.goalFromActiveEnergy, isTrue);
      expect(nextRow.calorieGoal, kcal(2180));
      expect(nextRow.goalFromActiveEnergy, isTrue);
    });

    test('a read that began before it is not taken for the new day', () async {
      await app.switchOn(noData);
      reader.duringRead = () async => app.now = DateTime(2026, 10, 15, 0, 1);

      expect(await usecase.refresh(), isFalse);
      expect(await stored(), noData);
    });

    test('a read of the new day does not wait for the old one', () async {
      await app.switchOn(noData);
      final gate = reader.gate = Completer();
      final old = usecase.refresh();
      await pumpEventQueue();

      app.now = DateTime(2026, 10, 15, 0, 1);
      reader
        ..gate = null
        ..reading = const ActiveEnergyReading.measured(5);
      expect(await usecase.refresh(), isTrue);
      gate.complete();
      expect(await old, isFalse);

      expect(await stored(), const ActiveEnergyReading.measured(5));
    });
  });

  test('two refreshes at once read once', () async {
    await app.switchOn(noData);
    final gate = reader.gate = Completer();
    final both = [usecase.refresh(), usecase.refresh()];
    await pumpEventQueue();
    gate.complete();
    await Future.wait(both);

    expect(reader.reads, hasLength(1));
  });

  test('a slow read that ends after a profile switch writes '
      'nothing', () async {
    final row = await app.addRow(today);
    await app.switchOn(noData);
    reader.duringRead = () =>
        withProfileSwitchLock(() async => app.db.activeProfileId = 'another');

    expect(await usecase.refresh(), isFalse);
    expect(await stored(), noData);
    expect(row.calorieGoal, kcal(2359));
  });

  test('a slow read that ends after the switch was turned off writes '
      'nothing', () async {
    final row = await app.addRow(today);
    await app.switchOn(noData);
    reader.duringRead = usecase.turnOff;

    expect(await usecase.refresh(), isFalse);
    expect(await isOn(), isFalse);
    expect(await stored(), isNull);
    expect(row.goalFromActiveEnergy, isNull);
  });

  test('"Day starts at" moved during a read: the value covers other hours '
      'and is dropped', () async {
    await app.switchOn(noData);
    reader.duringRead = () => app.config.setConfigDayStartOffset(2, 0);

    expect(await usecase.refresh(), isFalse);
    expect(await stored(), noData);
  });

  test('never throws', () async {
    await app.addRow(today);
    await app.switchOn(noData);
    // The goal cannot be worked out without a user.
    await app.db.userBox.clear();

    expect(await usecase.refresh(), isFalse);
  });

  group('turning it on', () {
    test('asks for the permission, reads, and sets today\'s goal', () async {
      final row = await app.addRow(today);

      expect(await usecase.turnOn(), isTrue);

      expect(reader.permissionRequests, 1);
      expect(await stored(), const ActiveEnergyReading.measured(650));
      expect(await isOn(), isTrue);
      expect(row.calorieGoal, kcal(1930));
    });

    test('a refused permission leaves it on and the goal as it was', () async {
      // iOS does not say that it was refused, it answers with nothing.
      final row = await app.addRow(today);
      reader.reading = noData;

      expect(await usecase.turnOn(), isTrue);

      expect(await stored(), noData);
      expect(await isOn(), isTrue);
      expect(row.calorieGoal, kcal(2359));
      expect(row.goalFromActiveEnergy, isNull);
    });

    test('stays off when the permission sheet could not be shown', () async {
      reader.sheetWorks = false;

      expect(await usecase.turnOn(), isFalse);

      expect(await isOn(), isFalse);
      expect(reader.reads, isEmpty);
    });

    test('a profile opened while the sheet was up is left alone', () async {
      final switching = _SwitchingReader(app);
      final usecase = RefreshActiveEnergyUsecase(
        switching,
        app.configRepository,
        app.refreshTodayGoals,
        app.getTrackedDay,
      );

      expect(await usecase.turnOn(), isFalse);
      expect(await isOn(), isFalse);
    });
  });

  test('reads nothing while a fixed goal or a weekday target '
      'decides', () async {
    await app.switchOn(noData);
    await app.config.setConfigFixedKcalGoal(2000);
    expect(await usecase.refresh(), isFalse);

    await app.config.setConfigFixedKcalGoal(null);
    await app.config.setConfigWeekdayKcalTargets({today.weekday: 2100});
    expect(await usecase.refresh(), isFalse);

    expect(reader.reads, isEmpty);
  });

  test('turning it off gives today the goal by activity level again and '
      'leaves past days alone', () async {
    final row = await app.addRow(today);
    await usecase.turnOn();
    await app.logActivity.logActivity(app.ride(app.now), day: today);
    app.now = DateTime(2026, 10, 15, 9);
    final nextRow = await app.addRow(DateTime.utc(2026, 10, 15));
    await usecase.refresh();
    expect(nextRow.calorieGoal, kcal(1930));

    await usecase.turnOff();

    expect(await isOn(), isFalse);
    expect(await stored(), isNull);
    expect(nextRow.calorieGoal, kcal(2359));
    expect(nextRow.goalFromActiveEnergy, isNull);
    expect(row.calorieGoal, kcal(1930));
    expect(row.goalFromActiveEnergy, isTrue);
  });

  test('off and on again during a day ends at the measured goal', () async {
    final row = await app.addRow(today);
    await usecase.turnOn();
    await usecase.turnOff();
    await app.logActivity.logActivity(app.ride(app.now), day: today);
    expect(row.calorieGoal, kcal(2659));

    await usecase.turnOn();

    expect(row.calorieGoal, kcal(1930));
    expect(row.goalFromActiveEnergy, isTrue);
  });

  test('is not there on other platforms', () async {
    reader.supported = false;

    expect(usecase.isSupported, isFalse);
    expect(await usecase.turnOn(), isFalse);
    await app.switchOn(noData);
    expect(await usecase.refresh(), isFalse);
    expect(reader.permissionRequests, 0);
    expect(reader.reads, isEmpty);
  });
}

class _SwitchingReader extends _FakeReader {
  _SwitchingReader(this._app);

  final ActiveEnergyHarness _app;

  @override
  Future<bool> requestPermission() => withProfileSwitchLock(() async {
    _app.db.activeProfileId = 'another';
    return true;
  });
}
