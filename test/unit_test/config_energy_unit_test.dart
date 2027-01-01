import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/dbo/app_theme_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';

import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

/// Writes a config the way a build before #1716 did: the kJ switch and the
/// fixed goal, but no field 79.
class _OldConfigAdapter extends ConfigDBOAdapter {
  @override
  void write(BinaryWriter writer, ConfigDBO obj) => writer
    ..writeByte(6)
    ..writeByte(0)
    ..write(obj.hasAcceptedDisclaimer)
    ..writeByte(1)
    ..write(obj.hasAcceptedPolicy)
    ..writeByte(2)
    ..write(obj.hasAcceptedSendAnonymousData)
    ..writeByte(3)
    ..write(obj.selectedAppTheme)
    ..writeByte(16)
    ..write(obj.usesKilojoules)
    ..writeByte(43)
    ..write(obj.userFixedKcalGoal);
}

/// #1716: the energy unit is a device-wide setting with three values. It used
/// to be a switch between kcal and kJ, which older builds still read.
void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('energy_unit');
    Hive.init(directory.path);
    registerHiveAdaptersOnce();
  });

  tearDown(() async {
    await Hive.close();
    Hive.registerAdapter<ConfigDBO>(ConfigDBOAdapter(), override: true);
    await directory.delete(recursive: true);
  });

  /// The config as the app sees it with the profile in [profileBox] active.
  Future<(GetConfigUsecase, AddConfigUsecase)> open([
    String profileBox = 'profile_a',
  ]) async {
    final source = ConfigDataSource(
      FakeHiveDBProvider(
        appConfigBox: await Hive.openBox<ConfigDBO>('app'),
        configBox: await Hive.openBox<ConfigDBO>(profileBox),
      ),
    );
    await source.initializeConfig();
    final repository = ConfigRepository(source);
    return (GetConfigUsecase(repository), AddConfigUsecase(repository));
  }

  test('is kcal on a new install', () async {
    final (get, _) = await open();
    expect((await get.getConfig()).energyUnit, EnergyUnit.kcal);
  });

  for (final (usesKilojoules, unit) in [
    (true, EnergyUnit.kJ),
    (false, EnergyUnit.kcal),
    (null, EnergyUnit.kcal),
  ]) {
    test('a config an older build stored with kJ: $usesKilojoules reads as '
        '${unit.name}, and its fixed goal is kept', () async {
      Hive.registerAdapter<ConfigDBO>(_OldConfigAdapter(), override: true);
      final old = ConfigDBO(
        true,
        true,
        false,
        AppThemeDBO.dark,
        usesKilojoules: usesKilojoules,
        userFixedKcalGoal: 2100,
      );
      await (await Hive.openBox<ConfigDBO>('app')).put('ConfigKey', old);
      await (await Hive.openBox<ConfigDBO>(
        'profile_a',
      )).put('ConfigKey', ConfigDBO.fromJson(old.toJson()));
      await Hive.close();
      Hive.registerAdapter<ConfigDBO>(ConfigDBOAdapter(), override: true);

      final (get, add) = await open();
      final read = await get.getConfig();
      expect(read.energyUnit, unit);
      expect(read.userFixedKcalGoal, 2100);

      // Saving something else does not change it.
      await add.setConfigShowMealMacros(false);
      expect((await get.getConfig()).energyUnit, unit);

      await add.setConfigEnergyUnit(EnergyUnit.wh);
      final changed = await get.getConfig();
      expect(changed.energyUnit, EnergyUnit.wh);
      expect(changed.userFixedKcalGoal, 2100);
    });
  }

  test('survives a restart, and older builds read kJ or kcal', () async {
    for (final unit in EnergyUnit.values.reversed) {
      final (_, add) = await open();
      await add.setConfigEnergyUnit(unit);
      await Hive.close();

      final (get, _) = await open();
      expect((await get.getConfig()).energyUnit, unit);
      for (final box in ['app', 'profile_a']) {
        expect(
          Hive.box<ConfigDBO>(box).get('ConfigKey')!.usesKilojoules,
          unit == EnergyUnit.kJ,
          reason: '$box, ${unit.name}',
        );
      }
    }
  });

  test('an older build that changes the unit after a downgrade is '
      'followed', () async {
    final (_, add) = await open();
    await add.setConfigEnergyUnit(EnergyUnit.wh);
    // It knows no field 79, so it drops it from the record it writes.
    Hive.registerAdapter<ConfigDBO>(_OldConfigAdapter(), override: true);
    final box = Hive.box<ConfigDBO>('app');
    await box.put(
      'ConfigKey',
      ConfigDBO.fromJson(box.get('ConfigKey')!.toJson())
        ..usesKilojoules = true,
    );
    await Hive.close();
    Hive.registerAdapter<ConfigDBO>(ConfigDBOAdapter(), override: true);

    final (get, _) = await open();
    expect((await get.getConfig()).energyUnit, EnergyUnit.kJ);
  });

  test('belongs to the device, not to a profile', () async {
    final (_, addForA) = await open('profile_a');
    await addForA.setConfigEnergyUnit(EnergyUnit.wh);

    final (getForB, addForB) = await open('profile_b');
    expect((await getForB.getConfig()).energyUnit, EnergyUnit.wh);
    await addForB.setConfigEnergyUnit(EnergyUnit.kcal);

    // Profile A's box still holds a copy that says Wh. It is not asked.
    final (getForA, _) = await open('profile_a');
    expect((await getForA.getConfig()).energyUnit, EnergyUnit.kcal);

    // Nor does a profile that was reset, whose box is empty, change it.
    await addForA.setConfigEnergyUnit(EnergyUnit.wh);
    final source = ConfigDataSource(
      FakeHiveDBProvider(
        appConfigBox: Hive.box<ConfigDBO>('app'),
        configBox: await Hive.openBox<ConfigDBO>('profile_c'),
      ),
    );
    expect((await source.getConfig()).energyUnitIndex, EnergyUnit.wh.index);
  });

  test('a config without the unit in JSON reads, and so does an unknown '
      'one', () {
    final json = ConfigDBO.empty().toJson()
      ..remove('energyUnitIndex')
      ..['usesKilojoules'] = true;
    final old = ConfigDBO.fromJson(json);
    expect(
      EnergyUnit.fromStored(
        old.energyUnitIndex,
        usesKilojoules: old.usesKilojoules,
      ),
      EnergyUnit.kJ,
    );
    for (final index in [-1, 3, 99]) {
      expect(
        EnergyUnit.fromStored(index, usesKilojoules: true),
        EnergyUnit.kJ,
      );
      expect(
        EnergyUnit.fromStored(index, usesKilojoules: null),
        EnergyUnit.kcal,
      );
    }
  });

  test('the stored order of the units does not change', () {
    expect(EnergyUnit.values, [
      EnergyUnit.kcal,
      EnergyUnit.kJ,
      EnergyUnit.wh,
    ]);
  });

  test('1 kWh is 3600 kJ, and every unit converts back', () {
    expect(EnergyUnit.wh.toKcal(1000), closeTo(3600 / 4.184, 1e-9));
    expect(EnergyUnit.wh.fromKcal(1000), closeTo(1162.222, 0.001));
    for (final unit in EnergyUnit.values) {
      expect(unit.toKcal(unit.fromKcal(2345.6)), closeTo(2345.6, 1e-9));
    }
  });
}
