import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/dbo/app_theme_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';

import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

/// Writes a config the way a build before #1758 did: without field 69.
class _OldConfigAdapter extends ConfigDBOAdapter {
  @override
  void write(BinaryWriter writer, ConfigDBO obj) => writer
    ..writeByte(5)
    ..writeByte(0)
    ..write(obj.hasAcceptedDisclaimer)
    ..writeByte(1)
    ..write(obj.hasAcceptedPolicy)
    ..writeByte(2)
    ..write(obj.hasAcceptedSendAnonymousData)
    ..writeByte(3)
    ..write(obj.selectedAppTheme)
    ..writeByte(14)
    ..write(obj.showMealMacros);
}

/// #1758: the compact layout is a device-wide display setting, off by default.
void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('compact_layout');
    Hive.init(directory.path);
    registerHiveAdaptersOnce();
  });

  tearDown(() async {
    await Hive.close();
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

  test('is off on a new install', () async {
    final (get, _) = await open();
    expect((await get.getConfig()).compactLayout, isFalse);
  });

  test('is off for a config an older build stored, which keeps its other '
      'settings', () async {
    Hive.registerAdapter<ConfigDBO>(_OldConfigAdapter(), override: true);
    addTearDown(
      () => Hive.registerAdapter<ConfigDBO>(ConfigDBOAdapter(), override: true),
    );
    final box = await Hive.openBox<ConfigDBO>('app');
    await box.put(
      'ConfigKey',
      ConfigDBO(true, true, false, AppThemeDBO.dark, showMealMacros: false),
    );
    await Hive.close();
    Hive.registerAdapter<ConfigDBO>(ConfigDBOAdapter(), override: true);

    final (get, add) = await open();
    final old = await get.getConfig();
    expect(old.compactLayout, isFalse);
    expect(old.showMealMacros, isFalse);

    await add.setConfigCompactLayout(true);
    final changed = await get.getConfig();
    expect(changed.compactLayout, isTrue);
    expect(changed.showMealMacros, isFalse);
  });

  test('survives a restart, on and off', () async {
    for (final value in [true, false]) {
      final (_, add) = await open();
      await add.setConfigCompactLayout(value);
      await Hive.close();

      final (get, _) = await open();
      expect((await get.getConfig()).compactLayout, value);
    }
  });

  test('belongs to the device, not to a profile', () async {
    final (_, addForA) = await open('profile_a');
    await addForA.setConfigCompactLayout(true);

    final (getForB, addForB) = await open('profile_b');
    expect((await getForB.getConfig()).compactLayout, isTrue);
    await addForB.setConfigCompactLayout(false);

    // Profile A's box still holds a copy that says on. It is not asked.
    final (getForA, _) = await open('profile_a');
    expect((await getForA.getConfig()).compactLayout, isFalse);
  });

  test('is kept when another setting is saved', () async {
    final (get, add) = await open();
    await add.setConfigCompactLayout(true);
    await add.setConfigShowMealMacros(false);
    expect((await get.getConfig()).compactLayout, isTrue);
  });
}
