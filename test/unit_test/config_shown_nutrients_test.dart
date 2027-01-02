import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/domain/entity/shown_nutrients.dart';

import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

/// #1312: which nutrients are shown, as stored. One value covers every profile
/// on the device.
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

    expect(old.shownNutrients, isNull);

    final config = await repository(app, await box()).getConfig();
    expect(config.showEnergyAndMacros, isTrue);
    expect(config.shownNutrients, const ShownNutrients());
  });

  // What an install has on disk that switched "Show calories and macros" off
  // before the choice existed: field 64 is false and field 97 is missing.
  test('the old switch at off still hides after the update', () async {
    final app = await box();
    await app.put('ConfigKey', ConfigDBO.empty()..showEnergyAndMacros = false);

    final configs = repository(app, await box());
    for (final config in [
      await configs.getConfig(),
      // Writing something else must not change it either.
      await configs.setConfigShowMealMacros(true).then((_) async {
        return configs.getConfig();
      }),
    ]) {
      expect(config.shownNutrients.toKeys(), ['protein']);
    }
    expect(app.get('ConfigKey')!.shownNutrients, isNull);
  });

  test('a choice is stored, read back and can be undone', () async {
    final app = await box();
    final configs = repository(app, await box());
    const choice = ShownNutrients(
      carbs: false,
      fat: false,
      highlights: {'fiber'},
    );
    await configs.setConfigShownNutrients(choice);
    expect((await configs.getConfig()).shownNutrients, choice);
    // An app version without the choice reads the switch, and then has to
    // hide rather than show.
    expect(app.get('ConfigKey')!.showEnergyAndMacros, isFalse);

    await configs.setConfigShownNutrients(const ShownNutrients());
    expect((await configs.getConfig()).shownNutrients, const ShownNutrients());
    expect(app.get('ConfigKey')!.showEnergyAndMacros, isTrue);
  });

  test('nothing selected stays nothing, also on disk', () async {
    final path = await Directory.systemTemp.createTemp('shown_nutrients');
    addTearDown(() => path.delete(recursive: true));
    var app = await Hive.openBox<ConfigDBO>('shown_disk', path: path.path);
    await repository(app, await box()).setConfigShownNutrients(
      const ShownNutrients(
        energy: false,
        carbs: false,
        fat: false,
        protein: false,
      ),
    );
    await app.close();

    app = await Hive.openBox<ConfigDBO>('shown_disk', path: path.path);
    addTearDown(app.close);
    final config = await repository(app, await box()).getConfig();
    expect(config.shownNutrients.toKeys(), isEmpty);
  });

  test('it holds for a second profile and after a profile reset', () async {
    final app = await box();
    final first = await box();
    const choice = ShownNutrients(energy: false);
    await repository(app, first).setConfigShownNutrients(choice);

    final second = repository(app, await box());
    expect((await second.getConfig()).shownNutrients, choice);

    await first.clear();
    final reset = repository(app, first);
    expect((await reset.getConfig()).shownNutrients, choice);
  });

  test('changing it leaves the goals alone', () async {
    final configs = repository(await box(), await box());
    await configs.setConfigKcalAdjustment(-250);
    final before = await configs.getConfig();

    await configs.setConfigShownNutrients(const ShownNutrients(energy: false));
    final after = await configs.getConfig();
    expect(after.userKcalAdjustment, -250);
    expect(after.userCarbGoalPct, before.userCarbGoalPct);
    expect(after.userFatGoalPct, before.userFatGoalPct);
  });
}
