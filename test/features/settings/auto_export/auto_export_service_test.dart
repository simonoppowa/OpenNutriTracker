import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/custom_activity_template_data_source.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/favourite_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/profile_data_source.dart';
import 'package:opennutritracker/core/data/data_source/recipe_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_data_source.dart';
import 'package:opennutritracker/core/data/data_source/weight_log_data_source.dart';
import 'package:opennutritracker/core/data/dbo/body_fat_log_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/custom_tracker_dbo.dart';
import 'package:opennutritracker/core/data/dbo/custom_tracker_event_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_gender_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_pal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_weight_goal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/waist_log_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/custom_activity_template_repository.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/profile_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/data/repository/weight_log_repository.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/delete_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/switch_profile_usecase.dart';
import 'package:opennutritracker/core/utils/secure_app_storage_provider.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/settings/domain/auto_export_service.dart';
import 'package:opennutritracker/features/settings/domain/entity/auto_export_settings_entity.dart';
import 'package:opennutritracker/features/settings/domain/goal_settings_backup.dart';
import 'package:opennutritracker/features/settings/domain/usecase/export_data_usecase.dart';

import '../../../helpers/hive_test_setup.dart';
import 'auto_export_harness.dart';
import 'fake_auto_export_folder.dart';

class _FakeSecureStorage extends Fake implements SecureAppStorageProvider {
  @override
  Future<void> setActiveProfileId(String profileId) async {}
}

Future<void> _until(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 20));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) fail('timed out');
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(registerHiveAdaptersOnce);

  late AutoExportHarness h;
  late AutoExportTestDb db;
  late FakeAutoExportFolder folder;

  Future<void> setUpWith({bool secondProfile = false}) async {
    db = await AutoExportTestDb.open(secondProfile: secondProfile);
    folder = FakeAutoExportFolder()..nextPick = 'sync';
    h = AutoExportHarness(db, folder);
  }

  setUp(setUpWith);
  tearDown(() async {
    h.service.dispose();
    await Hive.close();
  });

  AutoExportSettingsEntity stored() {
    final config = ConfigDataSource(db).getConfigNow();
    return AutoExportSettingsEntity.fromStored(
      config.autoExportFolder,
      config.autoExportState,
    );
  }

  Future<void> leaveApp() async {
    for (final state in [
      AppLifecycleState.resumed,
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
    ]) {
      binding.handleAppLifecycleStateChanged(state);
    }
    await pumpEventQueue();
    await _until(() => !h.service.isExporting);
  }

  void returnToApp() {
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  }

  test('is off by default and does nothing on a change', () async {
    h.service.start();
    await db.logWeight(70);
    await leaveApp();
    expect(h.service.settings.isEnabled, isFalse);
    expect(h.assembled, 0);
    expect(folder.steps, isEmpty);
  });

  test('a cancelled picker leaves it off', () async {
    h.service.start();
    folder.nextPick = null;
    await h.service.chooseFolder();
    expect(stored().isEnabled, isFalse);
    expect(h.assembled, 0);
  });

  test('choosing a folder exports at once', () async {
    await db.logWeight(70);
    h.service.start();
    await h.service.chooseFolder();
    expect(h.exported('sync'), {
      'profile': 'a',
      'weights': [70.0],
    });
    final settings = stored();
    expect(settings.lastSuccess, isNotNull);
    expect(settings.lastError, isNull);
    expect(settings.pending, isFalse);
    expect(
      settings.fileName,
      matches(r'^opennutritracker-export-[0-9a-f]{8}\.zip$'),
    );
    expect(folder.folders['sync']!.keys, [settings.fileName]);
  });

  test('a burst of changes is one export after the quiet period', () async {
    h.service = h.newService(quietPeriod: const Duration(milliseconds: 300));
    h.service.start();
    await h.service.chooseFolder();
    final before = h.assembled;
    for (var kg = 70; kg < 80; kg++) {
      await db.logWeight(kg.toDouble());
    }
    await _until(() => h.service.settings.pending);
    expect(h.assembled, before);
    await _until(() => !h.service.settings.pending);
    expect(h.assembled, before + 1);
    expect(h.exported('sync')!['weights'], hasLength(10));
  });

  test('leaving the app exports a waiting change, and only then', () async {
    h.service.start();
    await h.service.chooseFolder();
    final before = h.assembled;

    await leaveApp();
    expect(h.assembled, before, reason: 'nothing changed');

    returnToApp();
    await db.logWeight(71);
    await pumpEventQueue();
    expect(h.assembled, before, reason: 'the quiet period is not over');
    await leaveApp();
    expect(h.exported('sync')!['weights'], [71.0]);
  });

  test('its own bookkeeping is not a change, but a new goal is', () async {
    h.service.start();
    await h.service.chooseFolder();
    await pumpEventQueue();
    expect(h.service.settings.pending, isFalse);

    await ConfigDataSource(db).setConfigDailyWaterGoalMl(2500);
    await pumpEventQueue();
    expect(h.service.settings.pending, isTrue);
  });

  test('what a nutrition export to the health app stores is not a change: '
      'it is never in the file (#103)', () async {
    h.service.start();
    await h.service.chooseFolder();
    await pumpEventQueue();
    final before = h.assembled;

    final config = ConfigDataSource(db);
    await config.setConfigHealthExportEnabled(true);
    await config.setConfigHealthExportedDay('2026-05-23', 'a/hash@1-2');
    await config.setConfigHealthExportedDays({'2026-05-22': 'a/hash@0-1'});
    await config.setConfigHealthLastExportAt(DateTime(2026, 5, 23));
    await pumpEventQueue();

    expect(h.service.settings.pending, isFalse);
    await leaveApp();
    expect(h.assembled, before);
  });

  test('a new weekly weight goal is a change: it is in the goal settings '
      'of the export (#1395)', () async {
    h.service.start();
    await h.service.chooseFolder();
    await pumpEventQueue();
    expect(h.service.settings.pending, isFalse);

    await db.userBox.put(
      'UserKey',
      UserDBO(
        birthday: DateTime(1990),
        heightCM: 180,
        weightKG: 80,
        gender: UserGenderDBO.male,
        goal: UserWeightGoalDBO.loseWeight,
        pal: UserPALDBO.active,
        weeklyWeightGoalKg: -0.5,
      ),
    );
    await pumpEventQueue();
    expect(h.service.settings.pending, isTrue);
  });

  test('a profile without body data is exported with its goals and extra '
      'meals (#1754)', () async {
    final config = ConfigRepository(ConfigDataSource(db));
    final export = ExportDataUsecase(
      UserActivityRepository(UserActivityDataSource(db)),
      IntakeRepository(IntakeDataSource(db)),
      TrackedDayRepository(TrackedDayDataSource(db)),
      RecipeRepository(RecipeDataSource(db)),
      CustomMealDataSource(db),
      WeightLogRepository(WeightLogDataSource(db)),
      CustomActivityTemplateRepository(CustomActivityTemplateDataSource(db)),
      config,
      FavouriteMealRepository(
        FavouriteMealDataSource(db),
        CustomMealDataSource(db),
        RecipeDataSource(db),
      ),
      userRepository: UserRepository(UserDataSource(db)),
    );
    final service = AutoExportService(
      db,
      ConfigDataSource(db),
      ProfileRepository(ProfileDataSource(db)),
      folder,
      () => export.assembleArchive(
        format: ExportFormat.json,
        userActivityJsonFileName: 'activity.json',
        userIntakeJsonFileName: 'intake.json',
        trackedDayJsonFileName: 'day.json',
        recipeJsonFileName: 'recipe.json',
        weightLogJsonFileName: 'weight.json',
        customActivityTemplateJsonFileName: 'template.json',
      ),
      quietPeriod: const Duration(hours: 1),
    );
    addTearDown(service.dispose);
    service.start();
    await service.chooseFolder();
    expect(stored().lastError, isNull);
    expect(stored().pending, isFalse);

    // What the end of onboarding stores for someone who knows their targets.
    await config.setConfigFixedKcalGoal(1900);
    await db.userBox.put(
      'UserKey',
      UserDBO.fromUserEntity(UserEntity.withoutBodyData()),
    );
    await ConfigDataSource(db).setConfigExtraMeals(['Supper']);
    await pumpEventQueue();
    expect(stored().pending, isTrue);
    await service.exportNow();

    expect(stored().lastError, isNull);
    final files = ZipDecoder().decodeBytes(
      folder.folders['sync']!.values.single,
    );
    Object? read(String name) =>
        jsonDecode(utf8.decode(files.findFile(name)!.readBytes()!));
    final goals = read('goal_settings.json') as Map<String, dynamic>;
    expect(goals['fixedKcalGoal'], 1900);
    expect(goals['extraMeals'], ['Supper']);
    expect(read('weight.json'), isEmpty);
  });

  group('a change to what only newer exports carry counts too:', () {
    final day = DateTime(2026, 10, 4, 8);
    final changes = <String, Future<void> Function()>{
      'waist': () => db.waistLogBox.put(
        '2026-10-04',
        WaistLogDBO(day: '2026-10-04', waistCm: 82.5),
      ),
      'body fat': () => db.bodyFatLogBox.put(
        '2026-10-04',
        BodyFatLogDBO(day: '2026-10-04', percent: 22.5),
      ),
      'a custom tracker': () => db.customTrackerBox.put(
        't',
        CustomTrackerDBO(id: 't', name: 'Tea', icon: 'cup', createdAt: day),
      ),
      'an entry of a custom tracker': () => db.customTrackerEventBox.put(
        'e',
        CustomTrackerEventDBO.at(day, id: 'e', trackerId: 't'),
      ),
    };
    for (final MapEntry(key: what, value: change) in changes.entries) {
      test(what, () async {
        h.service.start();
        await h.service.chooseFolder();
        expect(stored().pending, isFalse);

        await change();
        await pumpEventQueue();
        expect(stored().pending, isTrue);
      });
    }
  });

  test('the same content is not written again, unless asked', () async {
    h.service.start();
    await h.service.chooseFolder();
    await db.logWeight(70);
    await db.weightLogBox.clear();
    await pumpEventQueue();
    folder.steps.clear();
    await leaveApp();
    expect(h.service.settings.pending, isFalse);
    expect(folder.steps, isEmpty);

    folder.folders['sync']!.clear();
    await h.service.exportNow();
    expect(folder.folders['sync'], hasLength(1));
  });

  test('a change while the outcome is stored stays pending', () async {
    h.service.start();
    await h.service.chooseFolder();
    await db.logWeight(71);
    await _until(() => stored().pending);
    h.onStateStored = () async {
      if (stored().pending) return;
      h.onStateStored = null;
      await db.logWeight(72);
      await pumpEventQueue();
    };
    await leaveApp();
    expect(h.exported('sync')!['weights'], [71.0]);
    await _until(() => stored().pending);
    await leaveApp();
    expect(h.exported('sync')!['weights'], [71.0, 72.0]);
    expect(stored().pending, isFalse);
  });

  test('a change while the export runs stays pending', () async {
    h.service.start();
    await h.service.chooseFolder();
    folder.onCreate = () async {
      folder.onCreate = null;
      await db.logWeight(72);
      await pumpEventQueue();
    };
    await db.logWeight(71);
    await pumpEventQueue();
    await leaveApp();
    expect(h.exported('sync')!['weights'], [71.0]);
    expect(stored().pending, isTrue);
  });

  test(
    'an app killed before the export catches up on its next start',
    () async {
      h.service.start();
      await h.service.chooseFolder();
      await db.logWeight(71);
      await _until(() => stored().pending);
      h.service.dispose();

      h.service = h.newService(quietPeriod: Duration.zero);
      h.service.start();
      await _until(() => !stored().pending);
      expect(h.exported('sync')!['weights'], [71.0]);
    },
  );

  test('killed during Export now, it is repaired on the next start', () async {
    h.service.start();
    await h.service.chooseFolder();
    // list, create, and the current file moved aside.
    folder.stepsUntilKilled = 3;
    await h.service.exportNow();
    h.service.dispose();
    folder.stepsUntilKilled = null;
    expect(folder.folders['sync']!.keys, everyElement(isNot(endsWith('zip'))));

    h.service = h.newService(quietPeriod: Duration.zero)..start();
    await _until(() => !stored().pending);
    expect(folder.folders['sync']!.keys, [stored().fileName]);
  });

  test('a start with nothing pending does no work', () async {
    h.service.start();
    await h.service.chooseFolder();
    final before = h.assembled;
    h.service.dispose();
    h.service = h.newService(quietPeriod: Duration.zero)..start();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(h.assembled, before);
  });

  group('a failure', () {
    test('keeps the last file and success, says why, and is retried', () async {
      h.service.start();
      await h.service.chooseFolder();
      final success = stored().lastSuccess;

      folder.failures['create'] = AutoExportError.storageFull;
      await db.logWeight(71);
      await pumpEventQueue();
      await leaveApp();
      expect(h.exported('sync')!['weights'], isEmpty);
      expect(stored().lastError, AutoExportError.storageFull);
      expect(stored().lastSuccess, success);
      expect(stored().pending, isTrue);

      folder.failures.clear();
      await leaveApp();
      expect(h.exported('sync')!['weights'], [71.0]);
      expect(stored().lastError, isNull);
    });

    test('names a deleted folder and withdrawn access', () async {
      h.service.start();
      await h.service.chooseFolder();
      folder.folders.remove('sync');
      await h.service.exportNow();
      expect(stored().lastError, AutoExportError.folderMissing);

      folder.failures['list'] = AutoExportError.accessLost;
      await h.service.exportNow();
      expect(stored().lastError, AutoExportError.accessLost);
      expect(stored().isEnabled, isTrue, reason: 'the user decides');
    });

    test('is not forgotten when the change is undone', () async {
      h.service.start();
      await h.service.chooseFolder();
      final files = folder.folders.remove('sync')!;
      await db.logWeight(71);
      await pumpEventQueue();
      await leaveApp();
      await db.weightLogBox.clear();
      await pumpEventQueue();
      final before = h.assembled;
      await leaveApp();
      expect(stored().lastError, AutoExportError.folderMissing);
      expect(h.assembled, before, reason: 'the folder is asked first');

      folder.folders['sync'] = files;
      await leaveApp();
      expect(stored().lastError, isNull);
    });

    test('to build the export does not touch the file', () async {
      h.service.start();
      await h.service.chooseFolder();
      folder.steps.clear();
      h.assembleError = StateError('a value that is no JSON');
      await h.service.exportNow();
      expect(stored().lastError, AutoExportError.exportFailed);
      expect(folder.steps, isEmpty);
    });
  });

  group('turning it off', () {
    test('keeps the file, gives up the folder, and stops', () async {
      h.service.start();
      await h.service.chooseFolder();
      final name = stored().fileName;
      await h.service.turnOff();
      expect(stored().isEnabled, isFalse);
      await _until(() => folder.released.isNotEmpty);
      expect(folder.released, ['sync']);
      expect(folder.folders['sync'], hasLength(1));

      final before = h.assembled;
      await db.logWeight(71);
      await leaveApp();
      expect(h.assembled, before);

      await h.service.chooseFolder();
      expect(stored().fileName, name);
      expect(folder.folders['sync'], hasLength(1));
    });

    test('while an export is being built writes nothing any more', () async {
      h.service.start();
      await h.service.chooseFolder();
      await db.logWeight(71);
      await pumpEventQueue();
      folder.steps.clear();
      final export = h.service.exportNow();
      await h.service.turnOff();
      await export;
      expect(folder.steps, isEmpty);
      expect(stored().isEnabled, isFalse);
      expect(stored().lastSuccess, isNull);
    });
  });

  for (final action in ['turning it off', 'choosing another folder']) {
    test('$action while the file is replaced lets that finish', () async {
      h.service.start();
      await h.service.chooseFolder();
      await db.logWeight(71);
      await pumpEventQueue();
      final name = stored().fileName;
      Future<void>? meanwhile;
      folder.onCreate = () async {
        folder.onCreate = null;
        folder.nextPick = 'other';
        meanwhile = action == 'turning it off'
            ? h.service.turnOff()
            : h.service.chooseFolder();
        await pumpEventQueue();
      };
      await h.service.exportNow();
      await meanwhile;
      await _until(() => folder.released.isNotEmpty);
      expect(folder.folders['sync']!.keys, [name]);
      expect(h.exported('sync')!['weights'], [71.0]);
    });
  }

  test('another folder: the old file stays, the old access goes', () async {
    h.service.start();
    await h.service.chooseFolder();
    folder.nextPick = 'other';
    await h.service.chooseFolder();
    expect(folder.folders['sync'], hasLength(1));
    expect(folder.folders['other'], hasLength(1));
    await _until(() => folder.released.isNotEmpty);
    expect(folder.released, ['sync']);
  });

  group('with two profiles', () {
    late SwitchProfileUsecase switcher;

    setUp(() async {
      h.service.dispose();
      await Hive.close();
      await setUpWith(secondProfile: true);
      switcher = SwitchProfileUsecase(
        db,
        _FakeSecureStorage(),
        ConfigDataSource(db),
        beforeSwitch: () => h.service.beforeProfileSwitch(),
      );
    });

    test('the other one starts off, and its data stays out', () async {
      h.service.start();
      await h.service.chooseFolder();
      await switcher.switchProfile(testProfile('b'));
      expect(h.service.settings, const AutoExportSettingsEntity());
      await db.logWeight(99);
      await leaveApp();
      expect(h.exported('sync'), {'profile': 'a', 'weights': isEmpty});
    });

    test('a switch exports the waiting change of the outgoing one', () async {
      h.service.start();
      await h.service.chooseFolder();
      await db.logWeight(71);
      await pumpEventQueue();
      await switcher.switchProfile(testProfile('b'));
      expect(h.exported('sync'), {
        'profile': 'a',
        'weights': [71.0],
      });
    });

    test('a switch during the write records nothing on the new one', () async {
      h.service.start();
      await h.service.chooseFolder();
      await db.logWeight(71);
      await pumpEventQueue();
      folder.onCreate = () async {
        folder.onCreate = null;
        await withProfileSwitchLock(() => db.switchProfile('b', 'b'));
      };
      await h.service.exportNow();
      expect(h.exported('sync')!['profile'], 'a');
      expect(stored(), const AutoExportSettingsEntity());
      db.activeProfileId = 'a';
      expect(stored().pending, isTrue, reason: 'exported again next time');
      expect(stored().contentId, isNull, reason: 'the file is unknown now');
    });

    test('both can export into one folder, each to its own file', () async {
      h.service.start();
      await h.service.chooseFolder();
      final first = stored().fileName!;
      await switcher.switchProfile(testProfile('b'));
      await h.service.chooseFolder();
      final second = stored().fileName!;
      expect(folder.folders['sync']!.keys, unorderedEquals([first, second]));

      // The access is shared too, so it stays until the last one leaves.
      await h.service.turnOff();
      expect(folder.released, isEmpty);
      await h.service.forgetProfile(testProfile('a'));
      await _until(() => folder.released.isNotEmpty);
      expect(folder.released, ['sync']);
      expect(folder.folders['sync'], hasLength(2));
    });

    test('deleting the active one switches it off, the file stays', () async {
      final profiles = ProfileRepository(ProfileDataSource(db));
      final delete = DeleteProfileUsecase(
        profiles,
        db,
        switcher,
        stopAutoExport: h.service.forgetProfile,
      );
      h.service.start();
      await h.service.chooseFolder();
      final before = h.assembled;
      await db.logWeight(71);
      await pumpEventQueue();
      await delete.deleteProfile(testProfile('a'));
      expect(db.deleted, ['a']);
      await _until(() => folder.released.isNotEmpty);
      expect(folder.released, ['sync']);
      expect(folder.folders['sync'], hasLength(1));
      expect(h.assembled, before, reason: 'no last export on the way out');
    });

    test('changes after a switch are exported too', () async {
      // The switch notifies from inside the tracked-day lock; a listener
      // born there would fail on the lock later.
      h.service = h.newService(quietPeriod: const Duration(milliseconds: 20));
      h.service.start();
      await switcher.switchProfile(testProfile('b'));
      await h.service.chooseFolder();
      await switcher.switchProfile(testProfile('a'));
      await switcher.switchProfile(testProfile('b'));
      await db.logWeight(88);
      await _until(() => h.exported('sync')!['weights'].toString() == '[88.0]');
      await _until(() => !stored().pending);
    });
  });

  test('stored values that do not parse read as absent', () {
    final settings = AutoExportSettingsEntity.fromStored('', {
      'lastSuccess': 'yesterday',
      'error': 'from_a_newer_build',
      'pending': '?',
    });
    expect(settings.isEnabled, isFalse);
    expect(settings.lastSuccess, isNull);
    expect(settings.lastError, AutoExportError.writeFailed);
    expect(settings.pending, isFalse);
    expect(
      AutoExportSettingsEntity.fromStored(null, null),
      const AutoExportSettingsEntity(),
    );
  });

  test('neither the folder nor its state is in the backup', () async {
    h.service.start();
    await h.service.chooseFolder();
    final config = ConfigDataSource(db).getConfigNow();
    expect(config.autoExportFolder, 'sync');
    final backup = GoalSettingsBackup.fromConfigDBO(config).toJson();
    expect(backup.toString(), isNot(contains('sync')));
  });

  test('the zip carries the archive unchanged', () async {
    final archive = Archive()
      ..addFile(ArchiveFile.string('a.json', '[1]'))
      ..addFile(ArchiveFile('empty.json', 0, const []));
    final packed = await packAutoExport(archive, null);
    final read = ZipDecoder().decodeBytes(packed.zip!);
    expect(read.files.map((f) => f.name), ['a.json', 'empty.json']);
    expect(read.files.first.readBytes(), '[1]'.codeUnits);
    expect((await packAutoExport(archive, packed.contentId)).zip, isNull);
  });

  test('a config from before the fields reads as off', () {
    final json = ConfigDBO.empty().toJson()
      ..remove('autoExportFolder')
      ..remove('autoExportState');
    final config = ConfigDBO.fromJson(json);
    expect(
      AutoExportSettingsEntity.fromStored(
        config.autoExportFolder,
        config.autoExportState,
      ).isEnabled,
      isFalse,
    );
  });
}
