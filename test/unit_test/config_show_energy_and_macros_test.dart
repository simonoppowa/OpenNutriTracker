import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';

import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

/// #1312: the setting is on unless stored as off, and one value covers every
/// profile on the device.
void main() {
  setUpAll(registerHiveAdaptersOnce);

  var tag = 0;
  Future<Box<ConfigDBO>> box() =>
      Hive.openBox<ConfigDBO>('show_energy_${tag++}', bytes: Uint8List(0));

  ConfigRepository repository(Box<ConfigDBO> app, Box<ConfigDBO> profile) =>
      ConfigRepository(
        ConfigDataSource(
          FakeHiveDBProvider(appConfigBox: app, configBox: profile),
        ),
      );

  test('a config stored before the setting existed reads as shown', () async {
    final app = await box();
    final old = ConfigDBO.empty();
    expect(old.showEnergyAndMacros, isNull);
    await app.put('ConfigKey', old);

    final config = await repository(app, await box()).getConfig();
    expect(config.showEnergyAndMacros, isTrue);
  });

  test('off is stored, and on again shows everything', () async {
    final configs = repository(await box(), await box());
    await configs.setConfigShowEnergyAndMacros(false);
    expect((await configs.getConfig()).showEnergyAndMacros, isFalse);

    await configs.setConfigShowEnergyAndMacros(true);
    expect((await configs.getConfig()).showEnergyAndMacros, isTrue);
  });

  test('it holds for a second profile and after a profile reset', () async {
    final app = await box();
    final first = await box();
    await repository(app, first).setConfigShowEnergyAndMacros(false);

    final second = repository(app, await box());
    expect((await second.getConfig()).showEnergyAndMacros, isFalse);

    await first.clear();
    final reset = repository(app, first);
    expect((await reset.getConfig()).showEnergyAndMacros, isFalse);
  });

  test('changing it leaves the goals alone', () async {
    final configs = repository(await box(), await box());
    await configs.setConfigKcalAdjustment(-250);
    final before = await configs.getConfig();

    await configs.setConfigShowEnergyAndMacros(false);
    final after = await configs.getConfig();
    expect(after.userKcalAdjustment, -250);
    expect(after.userCarbGoalPct, before.userCarbGoalPct);
    expect(after.userFatGoalPct, before.userFatGoalPct);
  });
}
