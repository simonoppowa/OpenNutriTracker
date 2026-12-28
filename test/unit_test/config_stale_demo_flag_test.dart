import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/dbo/app_theme_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/profile_dbo.dart';
import 'package:opennutritracker/core/utils/config_initializer.dart';
import 'package:opennutritracker/core/utils/demo/demo_profile_name.dart';

import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

const _configKey = 'ConfigKey';

/// Reaches the other profiles' config boxes the way the real provider does:
/// opened for the one call and closed after it.
class _ProfilesProvider extends FakeHiveDBProvider {
  _ProfilesProvider({
    required super.activeProfileId,
    required super.configBox,
    required super.appConfigBox,
    required super.profileBox,
  });

  final unreadableSuffixes = <String>{};
  int scopedOpens = 0;

  @override
  Future<Box<E>> openScopedBox<E>(String baseName, String boxSuffix) async {
    scopedOpens++;
    if (unreadableSuffixes.contains(boxSuffix)) {
      throw HiveError('unreadable');
    }
    return Hive.openBox<E>('${baseName}_$boxSuffix');
  }
}

/// Builds before the demo flag moved into each profile's own box read it from
/// the shared app box, and copied it into the active profile's box with every
/// settings write. These tests start from the boxes such a build leaves.
void main() {
  late Directory dir;
  late Box<ConfigDBO> appBox;
  late Box<ProfileDBO> profiles;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    registerHiveAdaptersOnce();
  });

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('stale_demo_flag');
    Hive.init(dir.path);
    appBox = await Hive.openBox<ConfigDBO>('AppConfigBox');
    profiles = await Hive.openBox<ProfileDBO>('ProfileBox');
  });

  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  Future<Box<ConfigDBO>> openConfig(String id) =>
      Hive.openBox<ConfigDBO>('ConfigBox_$id');

  /// Registers profile [id] with [flag] in its own box.
  Future<void> addProfile(String id, {String name = '', bool? flag}) async {
    await profiles.put(
      id,
      ProfileDBO(id: id, name: name, createdAt: DateTime(2026), boxSuffix: id),
    );
    final box = await openConfig(id);
    await box.put(_configKey, ConfigDBO.empty()..isDemoData = flag);
    await box.close();
  }

  Future<void> setAppFlag(bool? flag) =>
      appBox.put(_configKey, ConfigDBO.empty()..isDemoData = flag);

  Future<_ProfilesProvider> activate(String id) async => _ProfilesProvider(
    activeProfileId: id,
    configBox: await openConfig(id),
    appConfigBox: appBox,
    profileBox: profiles,
  );

  /// The flag profile [id] reads after the app has started on it.
  Future<bool?> flagAfterStart(String id) async {
    final source = ConfigDataSource(await activate(id));
    await ensureConfigInitialized(source);
    return (await source.getConfig()).isDemoData;
  }

  test('a real profile that got a copy of the flag is not a demo', () async {
    // The user tried the demo on a second profile, changed a setting back on
    // their own one, then set the second profile up for real.
    await addProfile('mine', name: 'Sam', flag: true);
    await addProfile('second', name: 'Kim', flag: false);
    await setAppFlag(false);

    expect(await flagAfterStart('mine'), isFalse);
  });

  test('it is cleaned while another profile is active too', () async {
    await addProfile('mine', name: 'Sam', flag: true);
    await addProfile('second', name: 'Kim', flag: false);
    await setAppFlag(false);

    await flagAfterStart('second');

    expect(Hive.isBoxOpen('ConfigBox_mine'), isFalse);
    expect(await flagAfterStart('mine'), isFalse);
  });

  test(
    'the seeded profile keeps its flag, whatever the app box says',
    () async {
      for (final appFlag in [true, false]) {
        await addProfile('demo', name: demoProfileName, flag: true);
        await addProfile('mine', name: 'Sam', flag: true);
        await setAppFlag(appFlag);

        expect(await flagAfterStart('mine'), isFalse, reason: 'app: $appFlag');
        expect(await flagAfterStart('demo'), isTrue, reason: 'app: $appFlag');
        await Hive.box<ConfigDBO>('ConfigBox_mine').close();
        await Hive.box<ConfigDBO>('ConfigBox_demo').close();
      }
    },
  );

  test('it runs once: a demo profile renamed later keeps its flag', () async {
    await addProfile('demo', name: demoProfileName, flag: true);
    await setAppFlag(true);
    expect(await flagAfterStart('demo'), isTrue);

    profiles.get('demo')!.name = 'Renamed';
    await profiles.get('demo')!.save();

    expect(await flagAfterStart('demo'), isTrue);
  });

  test('this build never puts the flag in the app box', () async {
    await addProfile('demo', name: 'Renamed');
    final provider = await activate('demo');
    final source = ConfigDataSource(provider);
    await ensureConfigInitialized(source);
    await source.setIsDemoData(true);
    await source.setConfigAppTheme(AppThemeDBO.dark);

    expect(appBox.get(_configKey)!.isDemoData, isNull);
    await ensureConfigInitialized(source);
    expect((await source.getConfig()).isDemoData, isTrue);
    expect(provider.scopedOpens, 0);
  });

  test('other settings survive the cleanup', () async {
    await addProfile('mine', name: 'Sam');
    final box = await openConfig('mine');
    await box.put(
      _configKey,
      ConfigDBO.empty()
        ..isDemoData = true
        ..userKcalAdjustment = -250
        ..dailyWaterGoalMl = 2500,
    );
    await appBox.put(
      _configKey,
      ConfigDBO.empty()
        ..isDemoData = false
        ..selectedAppTheme = AppThemeDBO.dark
        ..hasLeftTip = true,
    );
    final source = ConfigDataSource(await activate('mine'));

    await ensureConfigInitialized(source);

    final config = await source.getConfig();
    expect(config.isDemoData, isFalse);
    expect(config.userKcalAdjustment, -250);
    expect(config.dailyWaterGoalMl, 2500);
    expect(config.selectedAppTheme, AppThemeDBO.dark);
    expect(config.hasLeftTip, isTrue);
  });

  test("another profile's unreadable box does not stop the start", () async {
    await addProfile('broken', name: 'Kim', flag: true);
    await addProfile('mine', name: 'Sam', flag: true);
    await setAppFlag(false);
    final provider = await activate('mine')
      ..unreadableSuffixes.add('broken');
    final source = ConfigDataSource(provider);

    await ensureConfigInitialized(source);

    expect((await source.getConfig()).isDemoData, isFalse);
  });

  test('a profile without a config of its own stays without one', () async {
    await addProfile('mine', name: 'Sam', flag: false);
    await addProfile('empty');
    await (await openConfig('empty')).clear();
    await Hive.box<ConfigDBO>('ConfigBox_empty').close();
    await setAppFlag(true);

    expect(await flagAfterStart('mine'), isFalse);

    expect((await openConfig('empty')).isEmpty, isTrue);
  });

  test('an install from before the app box keeps its demo flag', () async {
    await addProfile('demo', name: 'Renamed', flag: true);

    expect(await flagAfterStart('demo'), isTrue);
    expect(appBox.get(_configKey)!.isDemoData, isNull);
  });
}
