import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/dbo/app_theme_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/energy_equation_entity.dart';

import '../helpers/fake_hive_db_provider.dart';

/// Writes a config the way a build without the energy equation did (#1311):
/// the record has no field 63 at all, rather than a null in it.
class _ConfigAdapterBefore1311 extends TypeAdapter<ConfigDBO> {
  @override
  final int typeId = ConfigDBOAdapter().typeId;

  @override
  ConfigDBO read(BinaryReader reader) => throw UnimplementedError();

  @override
  void write(BinaryWriter writer, ConfigDBO obj) {
    writer
      ..writeByte(5)
      ..writeByte(0)
      ..write(obj.hasAcceptedDisclaimer)
      ..writeByte(1)
      ..write(obj.hasAcceptedPolicy)
      ..writeByte(2)
      ..write(obj.hasAcceptedSendAnonymousData)
      ..writeByte(3)
      ..write(obj.selectedAppTheme)
      ..writeByte(24)
      ..write(obj.dailyWaterGoalMl);
  }
}

/// The energy equation in real config boxes, read back from disk.
void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('ont_energy_equation_');
    Hive
      ..init(dir.path)
      ..registerAdapter(ConfigDBOAdapter(), override: true)
      ..registerAdapter(AppThemeDBOAdapter(), override: true);
  });

  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  Future<ConfigDataSource> open(String profile) async => ConfigDataSource(
    FakeHiveDBProvider(
      configBox: await Hive.openBox<ConfigDBO>(profile),
      appConfigBox: await Hive.openBox<ConfigDBO>('app'),
    ),
  );

  Future<EnergyEquationEntity> equationOf(ConfigDataSource source) async =>
      ConfigEntity.fromConfigDBO(await source.getConfig()).energyEquation;

  test('the choice is still there after the app is closed', () async {
    final before = await open('a');
    await before.initializeConfig();
    await before.setConfigEnergyEquation(
      EnergyEquationEntity.mifflinStJeor.key,
    );
    await Hive.close();

    expect(
      await equationOf(await open('a')),
      EnergyEquationEntity.mifflinStJeor,
    );
  });

  test('a config stored before the setting opens with IOM 2005 and its other '
      'values, and takes a choice', () async {
    Hive.registerAdapter(_ConfigAdapterBefore1311(), override: true);
    final old = await Hive.openBox<ConfigDBO>('a');
    await old.put(
      'ConfigKey',
      ConfigDBO(true, true, false, AppThemeDBO.dark, dailyWaterGoalMl: 2500),
    );
    await Hive.close();
    Hive.registerAdapter(ConfigDBOAdapter(), override: true);

    final source = await open('a');
    await source.initializeConfig();
    expect(await equationOf(source), EnergyEquationEntity.iom2005);
    expect((await source.getConfig()).dailyWaterGoalMl, 2500);

    await source.setConfigEnergyEquation(
      EnergyEquationEntity.mifflinStJeor.key,
    );
    await Hive.close();
    final reopened = await open('a');
    expect(await equationOf(reopened), EnergyEquationEntity.mifflinStJeor);
    expect((await reopened.getConfig()).dailyWaterGoalMl, 2500);
  });

  test('one profile\'s choice does not reach another profile', () async {
    final a = await open('a');
    await a.initializeConfig();
    await a.setConfigEnergyEquation(EnergyEquationEntity.mifflinStJeor.key);

    final b = await open('b');
    await b.initializeConfig();

    expect(await equationOf(b), EnergyEquationEntity.iom2005);
    expect(await equationOf(a), EnergyEquationEntity.mifflinStJeor);
  });
}
