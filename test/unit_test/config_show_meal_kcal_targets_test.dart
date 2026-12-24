import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/dbo/app_theme_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';

import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

/// Writes a config the way a build without the switch does: no field 55.
/// With [field49], also a map in the slot another open change uses for one.
class _OtherBuildAdapter extends TypeAdapter<ConfigDBO> {
  const _OtherBuildAdapter({this.field49});

  final Map<String, bool>? field49;

  @override
  int get typeId => 13;

  @override
  ConfigDBO read(BinaryReader reader) => throw UnimplementedError();

  @override
  void write(BinaryWriter writer, ConfigDBO obj) {
    writer
      ..writeByte(field49 == null ? 5 : 6)
      ..writeByte(0)
      ..write(obj.hasAcceptedDisclaimer)
      ..writeByte(1)
      ..write(obj.hasAcceptedPolicy)
      ..writeByte(2)
      ..write(obj.hasAcceptedSendAnonymousData)
      ..writeByte(3)
      ..write(obj.selectedAppTheme)
      ..writeByte(17)
      ..write(obj.mealKcalSharesPct);
    if (field49 != null) {
      writer
        ..writeByte(49)
        ..write(field49);
    }
  }
}

/// #1642: the switch that hides the per-meal energy targets.
void main() {
  late Box<ConfigDBO> appBox;
  late Box<ConfigDBO> profileBox;
  late Box<ConfigDBO> otherProfileBox;
  late ConfigDataSource configs;

  setUp(() async {
    Hive.init('.');
    registerHiveAdaptersOnce();
    final tag = DateTime.now().microsecondsSinceEpoch;
    appBox = await Hive.openBox<ConfigDBO>('meal_targets_app_$tag');
    profileBox = await Hive.openBox<ConfigDBO>('meal_targets_p1_$tag');
    otherProfileBox = await Hive.openBox<ConfigDBO>('meal_targets_p2_$tag');
    configs = ConfigDataSource(
      FakeHiveDBProvider(appConfigBox: appBox, configBox: profileBox),
    );
    await configs.initializeConfig();
  });

  tearDown(() async => Hive.deleteFromDisk());

  Future<ConfigEntity> read(ConfigDataSource source) async =>
      ConfigEntity.fromConfigDBO(await source.getConfig());

  /// A config written to disk by [adapter] and read back by this build.
  Future<ConfigDBO> storedBy(_OtherBuildAdapter adapter) async {
    final name = 'meal_targets_old_${DateTime.now().microsecondsSinceEpoch}';
    Hive.registerAdapter<ConfigDBO>(adapter, override: true);
    addTearDown(
      () => Hive.registerAdapter<ConfigDBO>(ConfigDBOAdapter(), override: true),
    );
    final old = await Hive.openBox<ConfigDBO>(name);
    await old.put(
      'ConfigKey',
      ConfigDBO(true, true, false, AppThemeDBO.dark)
        ..mealKcalSharesPct = {
          'breakfast': 25,
          'lunch': 35,
          'dinner': 30,
          'snack': 10,
        },
    );
    await old.close();
    Hive.registerAdapter<ConfigDBO>(ConfigDBOAdapter(), override: true);

    final reopened = await Hive.openBox<ConfigDBO>(name);
    return reopened.get('ConfigKey')!;
  }

  for (final (build, adapter) in [
    ('from before the field existed', _OtherBuildAdapter()),
    (
      'by a build that keeps a map in field 49',
      _OtherBuildAdapter(field49: {'weight': false}),
    ),
  ]) {
    test('a config stored $build shows the targets', () async {
      final stored = await storedBy(adapter);
      expect(stored.showMealKcalTargets, isNull);

      final config = ConfigEntity.fromConfigDBO(stored);
      expect(config.showMealKcalTargets, isTrue);
      expect(
        config.targetKcalForMeal(ConfigEntity.mealKeyBreakfast, 2000),
        500,
      );
    });
  }

  for (final shown in [true, false]) {
    test('a stored $shown is still $shown after closing and reopening the '
        'box', () async {
      final name = 'meal_targets_rt_${DateTime.now().microsecondsSinceEpoch}';
      final box = await Hive.openBox<ConfigDBO>(name);
      await box.put(
        'ConfigKey',
        ConfigDBO.empty()..showMealKcalTargets = shown,
      );
      await box.close();

      final reopened = await Hive.openBox<ConfigDBO>(name);
      expect(reopened.get('ConfigKey')!.showMealKcalTargets, shown);
    });
  }

  test('off survives a restart, hides every target and keeps the '
      'shares', () async {
    const shares = {'breakfast': 40, 'lunch': 60, 'dinner': 0, 'snack': 0};
    await configs.setConfigMealKcalSharesPct(shares);
    await configs.setConfigShowMealKcalTargets(false);

    final boxName = appBox.name;
    await appBox.close();
    appBox = await Hive.openBox<ConfigDBO>(boxName);
    configs = ConfigDataSource(
      FakeHiveDBProvider(appConfigBox: appBox, configBox: profileBox),
    );

    final off = await read(configs);
    expect(off.showMealKcalTargets, isFalse);
    expect(off.mealKcalSharesPct, shares);
    for (final meal in shares.keys) {
      expect(off.targetKcalForMeal(meal, 2000), 0, reason: meal);
    }

    await configs.setConfigShowMealKcalTargets(true);
    final on = await read(configs);
    expect(on.targetKcalForMeal(ConfigEntity.mealKeyBreakfast, 2000), 800);
    expect(on.targetKcalForMeal(ConfigEntity.mealKeyLunch, 2000), 1200);
    // A 0 % share has no target either way.
    expect(on.targetKcalForMeal(ConfigEntity.mealKeyDinner, 2000), 0);
  });

  test('it applies to every profile on the device, like the other view '
      'toggles', () async {
    await configs.setConfigShowMealKcalTargets(false);

    final other = ConfigDataSource(
      FakeHiveDBProvider(appConfigBox: appBox, configBox: otherProfileBox),
    );

    expect((await read(other)).showMealKcalTargets, isFalse);
  });

  test('two configs that differ only in the switch are not equal', () {
    final on = ConfigEntity.fromConfigDBO(ConfigDBO.empty());
    final off = ConfigEntity.fromConfigDBO(
      ConfigDBO.empty()..showMealKcalTargets = false,
    );

    expect(on, isNot(off));
  });
}
