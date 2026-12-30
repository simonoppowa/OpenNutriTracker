import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:health/health.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/custom_activity_template_data_source.dart';
import 'package:opennutritracker/core/data/data_source/custom_activity_template_dbo.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/favourite_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/health/health_package_service.dart';
import 'package:opennutritracker/core/data/data_source/health/health_weight_store.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/recipe_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/data_source/user_data_source.dart';
import 'package:opennutritracker/core/data/data_source/weight_log_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/favourite_meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/recipe_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_dbo.dart';
import 'package:opennutritracker/core/data/dbo/weight_log_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/custom_activity_template_repository.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/data/repository/health_weight_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/data/repository/weight_log_repository.dart';
import 'package:opennutritracker/core/domain/entity/health_weight_record.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_weight_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_weight_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/export_weights_to_health_usecase.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_data_usecase.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import '../fixture/user_entity_fixtures.dart';
import '../helpers/fake_health_plugin.dart';
import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

/// Two profiles, each with its own config, weight log and user. Switching
/// goes through the real switch lock, which is what stamps rely on.
class _TwoProfiles extends FakeHiveDBProvider {
  final Map<String, Box<ConfigDBO>> configs;
  final Map<String, Box<WeightLogDBO>> logs;
  final Map<String, Box<UserDBO>> users;

  _TwoProfiles({
    required this.configs,
    required this.logs,
    required this.users,
    required super.appConfigBox,
  }) : super(activeProfileId: 'a');

  @override
  Box<ConfigDBO> get configBox => configs[activeProfileId]!;
  @override
  Box<WeightLogDBO> get weightLogBox => logs[activeProfileId]!;
  @override
  Box<UserDBO> get userBox => users[activeProfileId]!;

  Future<void> switchTo(String id) =>
      withProfileSwitchLock(() async => activeProfileId = id);
}

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.root);

  final String root;

  @override
  Future<String?> getApplicationDocumentsPath() async => root;
}

final class _PickedFile extends PlatformFile {
  _PickedFile(this.name, this.uri);

  @override
  final String name;

  @override
  final Uri uri;

  @override
  Never get xFile => throw UnimplementedError();

  @override
  int? lengthSync() => null;

  @override
  Future<int> length() => File(path!).length();

  @override
  Future<Uint8List> readAsBytes() => File(path!).readAsBytes();

  @override
  Stream<Uint8List> readAsByteStream() => File(path!).openRead().cast();
}

void main() {
  late Directory tempDir;
  late _TwoProfiles profiles;
  late FakeHealthPlugin health;
  late HealthWeightRepository repository;
  late WeightLogRepository log;
  late ExportWeightsToHealthUsecase export;
  late AddWeightLogUsecase add;
  late DeleteWeightLogUsecase delete;

  /// A second later at each look, as no two weights are typed in at once.
  late DateTime clock;
  DateTime tick() => clock = clock.add(const Duration(seconds: 1));

  final today = DateTime(2026, 10, 14);
  DateTime daysAgo(int days) => DateTime(2026, 10, 14 - days);

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    registerHiveAdaptersOnce();
  });

  ExportWeightsToHealthUsecase newExport() => ExportWeightsToHealthUsecase(
    HealthPackageWeightStore(
      health: health,
      platform: HealthTargetPlatform.ios,
    ),
    repository,
    log,
    clock: tick,
  );

  setUp(() async {
    clock = DateTime(2026, 10, 14, 18, 30);
    tempDir = await Directory.systemTemp.createTemp('health_weight_export');
    Hive.init(tempDir.path);
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    profiles = _TwoProfiles(
      appConfigBox: await Hive.openBox<ConfigDBO>('app'),
      configs: {
        for (final id in ['a', 'b'])
          id: await Hive.openBox<ConfigDBO>('config_$id'),
      },
      logs: {
        for (final id in ['a', 'b'])
          id: await Hive.openBox<WeightLogDBO>('log_$id'),
      },
      users: {
        for (final id in ['a', 'b'])
          id: await Hive.openBox<UserDBO>('user_$id'),
      },
    );
    final config = ConfigDataSource(profiles);
    final users = UserRepository(UserDataSource(profiles));
    for (final id in ['b', 'a']) {
      profiles.activeProfileId = id;
      await config.initializeConfig();
      await users.updateUserData(
        UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight,
      );
    }
    health = FakeHealthPlugin();
    repository = HealthWeightRepository(config);
    log = WeightLogRepository(WeightLogDataSource(profiles));
    export = newExport();
    add = AddWeightLogUsecase(log, users, exportToHealth: export);
    delete = DeleteWeightLogUsecase(log, users, exportToHealth: export);
  });

  tearDown(() async {
    await export.writePending();
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  /// Saves a weight and waits until the export has dealt with it.
  Future<void> save(DateTime day, double weightKg) async {
    await add.addEntry(WeightLogEntity(date: day, weightKg: weightKg));
    await export.writePending();
  }

  Future<void> remove(DateTime day) async {
    await delete.deleteEntry((await log.getEntry(day))!);
    await export.writePending();
  }

  int pending() => repository.records.values.where((r) => r.isPending).length;

  group('off', () {
    test('is the default, and nothing reaches the health store', () async {
      expect(repository.isExportEnabled, isFalse);

      await save(today, 80);
      await remove(today);

      expect(health.calls, 0);
      expect(health.requested, isEmpty);
      expect(repository.records, isEmpty);
    });

    test(
      'switched off again, nothing is written, changed or removed',
      () async {
        await export.enable();
        await save(daysAgo(1), 80);
        await export.disable();
        final calls = health.calls;

        await save(daysAgo(1), 81);
        await save(today, 82);
        await remove(daysAgo(1));

        expect(health.calls, calls);
        expect(health.weights, [80]);
      },
    );

    test('a day written before is found again, not written twice', () async {
      await export.enable();
      await save(daysAgo(1), 80);
      await export.disable();
      await export.enable();

      await save(daysAgo(1), 81);

      expect(health.weights, [81]);
    });

    test('a change left waiting follows the log while off', () async {
      await export.enable();
      health.permitted = false;
      await save(daysAgo(1), 80);
      await save(daysAgo(2), 70);
      await export.disable();
      await save(daysAgo(1), 81);
      await remove(daysAgo(2));

      await export.enable();
      await export.writePending();

      expect(health.weights, [81]);
      expect(pending(), 0);
    });
  });

  group('switching on', () {
    test('asks for writing weight and nothing else', () async {
      expect(await export.enable(), isTrue);

      expect(health.requested, [
        (HealthDataType.WEIGHT, HealthDataAccess.WRITE),
      ]);
    });

    test('does not write the weights already logged', () async {
      await save(daysAgo(3), 83);
      await save(daysAgo(2), 82);

      await export.enable();
      await export.writePending();
      await save(today, 80);

      expect(health.weights, [80]);
    });

    test('deleting a weight from before touches nothing', () async {
      await save(daysAgo(3), 83);
      await export.enable();

      await remove(daysAgo(3));

      expect(health.calls, 0);
    });

    test('stays off when permission is refused', () async {
      health.grantsRequest = false;

      expect(await export.enable(), isFalse);

      expect(repository.isExportEnabled, isFalse);
    });

    test('stays off when there is no health store', () async {
      health.available = false;

      expect(await export.enable(), isFalse);

      expect(health.requested, isEmpty);
      expect(repository.isExportEnabled, isFalse);
    });
  });

  group('on', () {
    setUp(() async => export.enable());

    test('a new weight of today is written once, as of now', () async {
      await save(today, 80.4);

      expect(health.records, [
        (time: DateTime(2026, 10, 14, 18, 30, 1), weightKg: 80.4),
      ]);
      expect(health.methods, {RecordingMethod.manual});
      expect(pending(), 0);
    });

    test('a change that fails later is undone here too', () async {
      await save(daysAgo(1), 80);

      for (final day in [daysAgo(1), daysAgo(2)]) {
        await expectLater(
          add.putBackOnFailure(day, () async {
            await save(day, 90);
            throw StateError('the profile could not be saved');
          }),
          throwsStateError,
        );
      }
      await export.writePending();

      expect((await log.getEntry(daysAgo(1)))?.weightKg, 80);
      expect(await log.getEntry(daysAgo(2)), isNull);
      expect(health.weights, [80]);
      expect(pending(), 0);
    });

    test('a weight for a past day is written on that day, at noon', () async {
      await save(daysAgo(5), 79);

      final time = health.records.single.time;
      expect(time.toParsedDay(), daysAgo(5).toParsedDay());
      expect((time.hour, time.minute), (12, 0));
    });

    test('no record is ever in the future', () async {
      clock = DateTime(2026, 10, 14, 0, 30);
      await save(DateTime(2026, 10, 15), 80);

      expect(health.records.single.time.isAfter(clock), isFalse);
    });

    test('an edited weight replaces its record', () async {
      await save(daysAgo(5), 79);
      final time = health.records.single.time;

      await save(daysAgo(5), 78.5);

      expect(health.records, [(time: time, weightKg: 78.5)]);
    });

    test('two weights on one day leave the last one', () async {
      await save(today, 80);
      await save(today, 80.6);

      expect(health.weights, [80.6]);
    });

    test('a deleted weight is removed, and only that one', () async {
      await save(daysAgo(1), 79);
      await save(today, 80);

      await remove(today);

      expect(health.weights, [79]);
      expect(repository.records.keys, [daysAgo(1).toParsedDay()]);
    });

    test('a day deleted and logged again has one record', () async {
      await save(today, 80);
      await remove(today);
      await save(today, 81);

      expect(health.weights, [81]);
    });

    test(
      'a weight logged by another app at the day is not in the way',
      () async {
        // Own records only are ever removed; the plugin call is limited to the
        // record's own few milliseconds.
        final other = (
          time: daysAgo(1).add(const Duration(hours: 7)),
          weightKg: 90.0,
        );
        health.records.add(other);
        await save(daysAgo(1), 80);
        await remove(daysAgo(1));

        expect(health.records, [other]);
      },
    );

    test('the stored kilograms are written whatever unit is shown', () async {
      const enteredLb = 176.0;
      const storedKg = enteredLb * 0.45359237;
      await ConfigDataSource(profiles).setConfigBodyWeightUnitIndex(1);

      await save(today, storedKg);

      expect(health.weights, [(await log.getEntry(today))!.weightKg]);
      expect(health.weights, [storedKg]);
      expect(health.units, {HealthDataUnit.KILOGRAM});
    });
  });

  group('failures', () {
    setUp(() async => export.enable());

    test('a refused write keeps the weight and is tried again', () async {
      health.refuses = true;
      await save(daysAgo(1), 79);
      await save(today, 80);
      expect((await log.getEntry(today))!.weightKg, 80);
      expect(health.records, isEmpty);
      expect(pending(), 2);

      health.refuses = false;
      await export.writePending();

      expect(health.weights, unorderedEquals([79, 80]));
      expect(pending(), 0);
    });

    test('a write whose answer was lost leaves no duplicate', () async {
      health.losesAnswers = true;
      await save(today, 80);
      await export.writePending();
      expect(health.weights, [80]);
      expect(pending(), 1);

      health.losesAnswers = false;
      await export.writePending();

      expect(health.weights, [80]);
      expect(pending(), 0);
    });

    test('a waiting write survives a restart of the app', () async {
      health.losesAnswers = true;
      await save(today, 80);
      expect(pending(), 1);

      health.losesAnswers = false;
      await newExport().writePending();

      expect(health.weights, [80]);
      expect(pending(), 0);
    });

    test('a refused removal is tried again', () async {
      await save(today, 80);
      health.refuses = true;
      await remove(today);
      expect(health.weights, [80]);

      health.refuses = false;
      await export.writePending();

      expect(health.records, isEmpty);
      expect(repository.records, isEmpty);
    });

    test('a weight never written and deleted again leaves nothing', () async {
      health.refuses = true;
      await save(today, 80);
      await remove(today);

      health.refuses = false;
      await export.writePending();

      expect(health.records, isEmpty);
      expect(repository.records, isEmpty);
    });

    test('permission withdrawn: weights wait and are written later', () async {
      health.permitted = false;
      await save(today, 80);

      expect(health.calls, 0);
      var status = await export.getStatus();
      expect(status.isEnabled, isTrue);
      expect(status.isPermitted, isFalse);
      expect(status.pendingCount, 1);

      health.permitted = true;
      await export.writePending();

      expect(health.weights, [80]);
      status = await export.getStatus();
      expect(status.isPermitted, isTrue);
      expect(status.pendingCount, 0);
    });

    // A restored backup changes the log without telling the export.
    test('a weight that waited is written as the log has it by then', () async {
      health.permitted = false;
      await save(today, 80);
      await save(daysAgo(1), 81);
      await log.addEntry(WeightLogEntity(date: today, weightKg: 78));
      await log.deleteEntry(daysAgo(1));

      health.permitted = true;
      await export.writePending();

      expect(health.weights, [78]);
      expect(pending(), 0);
    });

    test('health store gone: the weight is logged and waits', () async {
      health.available = false;
      await save(today, 80);

      expect((await log.getEntry(today))!.weightKg, 80);
      expect(health.calls, 0);
      expect((await export.getStatus()).isAvailable, isFalse);
      expect(pending(), 1);
    });

    test('a weight changed while it is being written ends up right', () async {
      health.duringNextWrite = () =>
          add.addEntry(WeightLogEntity(date: today, weightKg: 81));
      await save(today, 80);

      expect(health.weights, [81]);
      expect(pending(), 0);
    });

    test('a weight deleted while it is being written is gone', () async {
      health.duringNextWrite = () async =>
          delete.deleteEntry((await log.getEntry(today))!);
      await save(today, 80);

      expect(health.records, isEmpty);
      expect(repository.records, isEmpty);
    });

    test('switched off during a write, the rest is not written', () async {
      health.permitted = false;
      await save(daysAgo(1), 79);
      await save(today, 80);
      health.permitted = true;

      health.duringNextWrite = export.disable;
      await export.writePending();

      expect(health.weights, [79]);
      expect(pending(), 1);
    });

    test('data deleted during a write does not come back', () async {
      health.duringNextWrite = () async {
        await profiles.configBox.clear();
        await profiles.weightLogBox.clear();
      };
      await save(today, 80);

      expect(profiles.configBox.isEmpty, isTrue);
    });
  });

  group('several profiles', () {
    test('only the one that switched it on writes', () async {
      await export.enable();
      await profiles.switchTo('b');
      expect(repository.isExportEnabled, isFalse);
      await save(today, 60);
      expect(health.records, isEmpty);

      await profiles.switchTo('a');
      await save(today, 80);

      expect(health.weights, [80]);
    });

    test('a switch during a write mixes nothing up', () async {
      await export.enable();
      await profiles.switchTo('b');
      await export.enable();
      health.permitted = false;
      await save(today, 60);
      await profiles.switchTo('a');
      await save(daysAgo(1), 79);
      await save(today, 80);
      health.permitted = true;

      health.duringNextWrite = () => profiles.switchTo('b');
      await export.writePending();

      // A's first weight went out, and nothing after the switch.
      expect(health.weights, [79]);
      expect(repository.records.keys, [today.toParsedDay()]);
      expect(repository.records.values.single.weightToWrite, 60);

      await export.writePending();
      expect(health.weights, unorderedEquals([79, 60]));

      await profiles.switchTo('a');
      expect(pending(), 2);
      await export.writePending();
      expect(health.weights, unorderedEquals([79, 80, 60]));
      expect(pending(), 0);
    });

    test(
      'a switch during a write leaves a profile that has it off alone',
      () async {
        await profiles.switchTo('b');
        await export.enable();
        health.permitted = false;
        await save(today, 60);
        await export.disable();
        await profiles.switchTo('a');
        await export.enable();
        health.permitted = false;
        await save(daysAgo(1), 79);
        await save(today, 80);
        health.permitted = true;

        health.duringNextWrite = () => profiles.switchTo('b');
        await export.writePending();
        await export.writePending();

        expect(health.weights, [79]);
        expect(pending(), 1);
      },
    );

    test('a switch while a weight is saved notes it for neither', () async {
      await export.enable();
      final startedOn = ProfileStamp.now();
      await profiles.switchTo('b');
      await export.enable();

      await export.weightSaved(
        WeightLogEntity(date: today, weightKg: 80),
        startedOn: startedOn,
      );

      expect(repository.records, isEmpty);
    });

    test(
      'a switch behind the permission sheet turns it on for neither',
      () async {
        final asking = export.enable();
        await profiles.switchTo('b');

        expect(await asking, isFalse);
        expect(repository.isExportEnabled, isFalse);
        await profiles.switchTo('a');
        expect(repository.isExportEnabled, isFalse);
      },
    );
  });

  group('restoring a backup', () {
    Future<void> restore(List<Map<String, dynamic>> weightLog) async {
      final archive = Archive();
      for (final MapEntry(key: name, value: content) in {
        'activity.json': '[]',
        'intake.json': '[]',
        'days.json': '[]',
        'weights.json': jsonEncode(weightLog),
      }.entries) {
        final bytes = utf8.encode(content);
        archive.addFile(ArchiveFile(name, bytes.length, bytes));
      }
      final zip = File('${tempDir.path}/backup.zip')
        ..writeAsBytesSync(ZipEncoder().encode(archive));
      final provider = FakeHiveDBProvider(
        configBox: profiles.configBox,
        appConfigBox: profiles.appConfigBox,
        weightLogBox: profiles.weightLogBox,
        intakeBox: await Hive.openBox<IntakeDBO>('intake'),
        userActivityBox: await Hive.openBox<UserActivityDBO>('activity'),
        trackedDayBox: await Hive.openBox<TrackedDayDBO>('days'),
        recipeBox: await Hive.openBox<RecipeDBO>('recipes'),
        customMealBox: await Hive.openBox<MealDBO>('meals'),
        customActivityTemplateBox:
            await Hive.openBox<CustomActivityTemplateDBO>('templates'),
        favouriteMealBox: await Hive.openBox<FavouriteMealDBO>('favourites'),
      );
      final intakes = IntakeRepository(IntakeDataSource(provider));
      final recipes = RecipeRepository(RecipeDataSource(provider));
      final imported =
          await ImportDataUsecase(
            UserActivityRepository(UserActivityDataSource(provider)),
            intakes,
            TrackedDayRepository(TrackedDayDataSource(provider)),
            recipes,
            WeightLogRepository(WeightLogDataSource(provider)),
            CustomActivityTemplateRepository(
              CustomActivityTemplateDataSource(provider),
            ),
            ConfigRepository(ConfigDataSource(provider)),
            FavouriteMealRepository(
              FavouriteMealDataSource(provider),
              CustomMealDataSource(provider),
              RecipeDataSource(provider),
            ),
            pickFile: () async => _PickedFile('backup.zip', zip.uri),
          ).importData(
            'activity.json',
            'intake.json',
            'days.json',
            'recipes.json',
            'weights.json',
            'templates.json',
          );
      expect(imported, isTrue);
    }

    test('writes nothing, neither known days nor others', () async {
      await export.enable();
      await save(daysAgo(1), 79);
      await save(today, 80);
      final backup = [
        for (final entry in await log.getAllEntriesDBO()) entry.toJson(),
        WeightLogDBO(date: daysAgo(40), weightKg: 90).toJson(),
      ];
      final calls = health.calls;

      await restore(backup);
      await export.writePending();

      expect((await log.getEntry(daysAgo(40)))!.weightKg, 90);
      expect(health.calls, calls);
      expect(health.weights, [79, 80]);
    });

    test('an edit after it still finds the record', () async {
      await export.enable();
      await save(daysAgo(1), 79);
      await restore([
        for (final entry in await log.getAllEntriesDBO()) entry.toJson(),
      ]);

      await save(daysAgo(1), 78);

      expect(health.weights, [78]);
    });
  });

  group('the stored record', () {
    final time = DateTime(2026, 12, 27, 7, 30, 12, 345);

    test('reads back as it was written', () {
      for (final record in [
        HealthWeightRecord.settled(time),
        HealthWeightRecord.write(time, 80.1 + 0.2),
        HealthWeightRecord.delete(time),
      ]) {
        expect(HealthWeightRecord.decode(record.encode()), record);
      }
    });

    test('has this exact text', () {
      final ms = time.millisecondsSinceEpoch;
      expect(HealthWeightRecord.settled(time).encode(), '$ms');
      expect(HealthWeightRecord.write(time, 80.5).encode(), '$ms write 80.5');
      expect(HealthWeightRecord.delete(time).encode(), '$ms delete');
    });

    test('is ignored when it is damaged', () {
      for (final text in [
        '',
        'x',
        '1 write',
        '1 write x',
        '1 other',
        '1 2 3 4',
      ]) {
        expect(HealthWeightRecord.decode(text), isNull, reason: '"$text"');
      }
    });
  });
}
