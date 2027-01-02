import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/domain/entity/active_energy_reading.dart';

import '../helpers/active_energy_harness.dart';
import '../helpers/fake_hive_db_provider.dart';

/// The setting of the goal from active energy (#1756) and the last value
/// read, and on which day they decide the goal.
void main() {
  late ActiveEnergyHarness app;
  final today = DateTime.utc(2026, 10, 14);
  const measured = ActiveEnergyReading.measured(650);
  const noData = ActiveEnergyReading.missing(ActiveEnergyFallback.noData);

  setUp(() async => app = await ActiveEnergyHarness.open());
  tearDown(() => app.close());

  Future<ActiveEnergyReading?> decides(DateTime day) async =>
      (await app.configRepository.getConfig()).activeEnergyFor(day);

  test('is off without a stored value', () async {
    final config = await app.configRepository.getConfig();

    expect(config.activeEnergyGoalEnabled, isFalse);
    expect(config.activeEnergyOfDay, isNull);
    expect(config.activeEnergyFor(today), isNull);
  });

  test('decides the goal of the current day only', () async {
    await app.switchOn(measured);

    expect(await decides(today), measured);
    // As a local label too, and not by the time in it.
    expect(await decides(DateTime(2026, 10, 14)), measured);
    expect(await decides(DateTime.utc(2026, 10, 13)), isNull);
    expect(await decides(DateTime.utc(2026, 10, 15)), isNull);
  });

  test('a value of another day is not today\'s', () async {
    await app.switchOn(measured);
    app.now = DateTime(2026, 10, 15, 0, 5);

    expect(await decides(DateTime.utc(2026, 10, 15)), noData);
    expect(await decides(today), isNull);
  });

  test('"Day starts at" decides which day is the current one', () async {
    await app.config.setConfigDayStartOffset(4, 30);
    app.now = DateTime(2026, 10, 15, 4, 29);
    await app.switchOn(measured);
    expect(await decides(today), measured);

    app.now = DateTime(2026, 10, 15, 4, 30);
    expect(await decides(today), isNull);
    expect(await decides(DateTime.utc(2026, 10, 15)), noData);
  });

  test('a value read for another "Day starts at" covers other hours and is '
      'not used', () async {
    await app.switchOn(measured);
    await app.config.setConfigDayStartOffset(4, 0);

    expect(await decides(today), noData);
  });

  test('a fixed goal or a target for the weekday wins', () async {
    await app.switchOn(measured);

    await app.config.setConfigFixedKcalGoal(2000);
    expect(await decides(today), isNull);
    await app.config.setConfigFixedKcalGoal(null);
    expect(await decides(today), measured);

    await app.config.setConfigWeekdayKcalTargets({DateTime.wednesday: 2100});
    expect(await decides(today), isNull);
    await app.config.setConfigWeekdayKcalTargets({DateTime.thursday: 2100});
    expect(await decides(today), measured);
  });

  test('a fixed goal that is not valid does not win', () async {
    await app.switchOn(measured);
    await app.config.setConfigFixedKcalGoal(-5);

    expect(await decides(today), measured);
  });

  test('every reading survives being stored', () async {
    for (final reading in [
      measured,
      const ActiveEnergyReading.measured(0),
      for (final fallback in ActiveEnergyFallback.values)
        ActiveEnergyReading.missing(fallback),
    ]) {
      await app.storeReading(reading);
      expect(
        (await app.configRepository.getConfig()).activeEnergyOfDay?.reading,
        reading,
      );
    }
  });

  test('a damaged stored value reads as none', () {
    for (final damaged in <Map<String, String>>[
      {},
      {'day': '2026-10-14', 'dayStart': '0'},
      {'day': '2026-10-14', 'dayStart': 'x', 'kcal': '650'},
      {'day': '2026-10-14', 'dayStart': '0', 'kcal': 'much'},
      {'day': '2026-10-14', 'dayStart': '0', 'kcal': 'NaN'},
      {'day': '2026-10-14', 'dayStart': '0', 'fallback': 'tomorrow'},
      {'dayStart': '0', 'kcal': '650'},
    ]) {
      expect(ActiveEnergyOfDay.fromStored(damaged), isNull, reason: '$damaged');
    }
    expect(ActiveEnergyOfDay.fromStored(null), isNull);
  });

  test(
    'belongs to the profile, and a reset profile starts without it',
    () async {
      await app.switchOn(measured);
      final otherProfile = ConfigDataSource(
        FakeHiveDBProvider(
          appConfigBox: app.db.appConfigBox,
          configBox: await Hive.openBox<ConfigDBO>('other_profile_config'),
        ),
      );
      expect((await otherProfile.getConfig()).activeEnergyGoalEnabled, isNull);
      await otherProfile.initializeConfig();
      expect((await otherProfile.getConfig()).activeEnergyGoalEnabled, isNull);
      expect((await otherProfile.getConfig()).activeEnergyOfDay, isNull);

      // Another setting written there does not carry it over either.
      await otherProfile.setConfigDayStartOffset(0, 0);
      expect((await app.config.getConfig()).activeEnergyGoalEnabled, isTrue);
    },
  );
}
