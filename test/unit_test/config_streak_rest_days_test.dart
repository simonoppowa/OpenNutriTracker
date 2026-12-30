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

/// Writes a config the way a build before #533 did: without field 88.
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

/// #533: each profile switches the rest days of its own streak on.
void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('streak_rest_days');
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
    expect((await get.getConfig()).streakRestDays, isFalse);
  });

  test('is off for a config an older build stored, which keeps its other '
      'settings', () async {
    Hive.registerAdapter<ConfigDBO>(_OldConfigAdapter(), override: true);
    addTearDown(
      () => Hive.registerAdapter<ConfigDBO>(ConfigDBOAdapter(), override: true),
    );
    for (final name in ['app', 'profile_a']) {
      final box = await Hive.openBox<ConfigDBO>(name);
      await box.put(
        'ConfigKey',
        ConfigDBO(true, true, false, AppThemeDBO.dark, showMealMacros: false),
      );
    }
    await Hive.close();
    Hive.registerAdapter<ConfigDBO>(ConfigDBOAdapter(), override: true);

    final (get, _) = await open();
    final old = await get.getConfig();
    expect(old.streakRestDays, isFalse);
    expect(old.showMealMacros, isFalse);
  });

  test('survives a restart and other settings, on and off', () async {
    for (final value in [true, false]) {
      final (_, add) = await open();
      await add.setConfigStreakRestDays(value);
      await add.setConfigShowMealMacros(value);
      await Hive.close();

      final (get, _) = await open();
      expect((await get.getConfig()).streakRestDays, value);
    }
  });

  test('belongs to one profile and not to the others', () async {
    final (_, addForA) = await open('profile_a');
    await addForA.setConfigStreakRestDays(true);

    final (getForB, addForB) = await open('profile_b');
    expect((await getForB.getConfig()).streakRestDays, isFalse);
    await addForB.setConfigStreakRestDays(false);

    final (getForA, _) = await open('profile_a');
    expect((await getForA.getConfig()).streakRestDays, isTrue);
  });
}
