import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';

import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

// #538: leaving the reminder out on logged days is opt-in and, like the
// reminder itself, one choice for the whole phone.

void main() {
  late Directory dir;

  setUp(() async {
    registerHiveAdaptersOnce();
    dir = await Directory.systemTemp.createTemp('config_reminder_skip');
    Hive.init(dir.path);
  });

  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  test('a config from before the setting keeps the reminder every day; the '
      'choice survives a restart and applies to every profile', () async {
    var shared = await Hive.openBox<ConfigDBO>('shared');
    final first = await Hive.openBox<ConfigDBO>('first');
    final second = await Hive.openBox<ConfigDBO>('second');
    ConfigRepository profile(Box<ConfigDBO> box) => ConfigRepository(
      ConfigDataSource(
        FakeHiveDBProvider(configBox: box, appConfigBox: shared),
      ),
    );
    final old = ConfigDBO.empty()..notificationsEnabled = true;
    expect(old.reminderSkipsLoggedDays, isNull);
    await shared.put('ConfigKey', old);

    final before = await profile(first).getConfig();
    expect(before.notificationsEnabled, isTrue);
    expect(before.reminderSkipsLoggedDays, isFalse);

    await profile(first).setReminderSkipsLoggedDays(true);
    await shared.close();
    shared = await Hive.openBox<ConfigDBO>('shared');

    for (final box in [first, second]) {
      final after = await profile(box).getConfig();
      expect(after.reminderSkipsLoggedDays, isTrue);
      expect(after.notificationsEnabled, isTrue);
    }

    await profile(second).setReminderSkipsLoggedDays(false);
    expect((await profile(first).getConfig()).reminderSkipsLoggedDays, isFalse);
  });
}
