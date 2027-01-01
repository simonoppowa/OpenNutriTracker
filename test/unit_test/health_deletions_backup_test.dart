import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/custom_activity_template_data_source.dart';
import 'package:opennutritracker/core/data/data_source/custom_activity_template_dbo.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/favourite_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/health/external_workout.dart';
import 'package:opennutritracker/core/data/data_source/health/health_service.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/physical_activity_data_source.dart';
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
import 'package:opennutritracker/core/data/dbo/physical_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/recipe_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_dbo.dart';
import 'package:opennutritracker/core/data/dbo/weight_log_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/custom_activity_template_repository.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/data/repository/health_import_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/physical_activity_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/data/repository/weight_log_repository.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_activity_usercase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_physical_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/import_workouts_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/log_user_activity_usecase.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/features/settings/domain/export_import_failure.dart';
import 'package:opennutritracker/features/settings/domain/health_deletions_backup.dart';
import 'package:opennutritracker/features/settings/domain/usecase/export_data_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_data_usecase.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/export_import_bloc.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import '../fixture/user_entity_fixtures.dart';
import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.root);

  final String root;

  @override
  Future<String?> getApplicationDocumentsPath() async => root;
}

/// Same shape as `import_data_usecase_upsert_test.dart`.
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

class _FakeHealthService extends Fake implements HealthService {
  List<ExternalWorkout> workouts = const [];

  /// Holds a read open so a restore can land in the middle of an import.
  Completer<void>? readGate;

  /// Answers like the platform: only what started inside the window.
  @override
  Future<List<ExternalWorkout>> readWorkouts({
    required DateTime from,
    required DateTime to,
  }) async {
    await readGate?.future;
    return [
      for (final w in workouts)
        if (!w.start.isBefore(from) && w.start.isBefore(to)) w,
    ];
  }
}

/// One profile's boxes and the use cases on top of them. A second instance
/// is another profile, or the same user's next device.
class _Profile {
  _Profile._(this.boxes, this.provider, File backup)
    : configBox = provider.configBox,
      activityBox = provider.userActivityBox {
    config = ConfigDataSource(provider);
    activities = UserActivityRepository(UserActivityDataSource(provider));
    final configRepository = ConfigRepository(config);
    final intakes = IntakeRepository(IntakeDataSource(provider));
    final trackedDays = TrackedDayRepository(TrackedDayDataSource(provider));
    final recipes = RecipeRepository(RecipeDataSource(provider));
    final weightLog = WeightLogRepository(WeightLogDataSource(provider));
    final templates = CustomActivityTemplateRepository(
      CustomActivityTemplateDataSource(provider),
    );
    final favourites = FavouriteMealRepository(
      FavouriteMealDataSource(provider),
      CustomMealDataSource(provider),
      RecipeDataSource(provider),
    );
    exporter = ExportDataUsecase(
      activities,
      intakes,
      trackedDays,
      recipes,
      CustomMealDataSource(provider),
      weightLog,
      templates,
      configRepository,
      favourites,
    );
    importer = ImportDataUsecase(
      activities,
      intakes,
      trackedDays,
      recipes,
      weightLog,
      templates,
      configRepository,
      favourites,
      pickFile: () async => _PickedFile('backup.zip', backup.uri),
    );
    final users = UserRepository(UserDataSource(provider));
    healthImport = ImportWorkoutsUsecase(
      HealthImportRepository(health),
      configRepository,
      activities,
      GetPhysicalActivityUsecase(
        PhysicalActivityRepository(PhysicalActivityDataSource()),
      ),
      LogUserActivityUsecase(
        AddUserActivityUsecase(activities),
        AddTrackedDayUsecase(trackedDays),
        GetKcalGoalUsecase(users, configRepository, activities),
        GetMacroGoalUsecase(configRepository),
      ),
      provider,
    );
    deleteActivity = DeleteUserActivityUsecase(activities, configRepository);
  }

  static var _count = 0;

  static Future<_Profile> open(Box<ConfigDBO> appConfigBox, File backup) async {
    final tag = '${DateTime.now().microsecondsSinceEpoch}_${_count++}';
    final boxes = <Box<dynamic>>[];
    Future<Box<T>> open<T>(String name) async {
      final box = await Hive.openBox<T>('health_deletions_${name}_$tag');
      boxes.add(box);
      return box;
    }

    final profile = _Profile._(
      boxes,
      FakeHiveDBProvider(
        activeProfileId: tag,
        appConfigBox: appConfigBox,
        configBox: await open<ConfigDBO>('config'),
        intakeBox: await open<IntakeDBO>('intake'),
        trackedDayBox: await open<TrackedDayDBO>('tracked'),
        userActivityBox: await open<UserActivityDBO>('activity'),
        recipeBox: await open<RecipeDBO>('recipe'),
        customMealBox: await open<MealDBO>('custom_meal'),
        weightLogBox: await open<WeightLogDBO>('weight'),
        customActivityTemplateBox: await open<CustomActivityTemplateDBO>(
          'template',
        ),
        favouriteMealBox: await open<FavouriteMealDBO>('favourite'),
        userBox: await open<UserDBO>('user'),
      ),
      backup,
    );
    await profile.start();
    return profile;
  }

  final List<Box<dynamic>> boxes;
  final FakeHiveDBProvider provider;
  final Box<ConfigDBO> configBox;
  final Box<UserActivityDBO> activityBox;
  final health = _FakeHealthService();
  late final ConfigDataSource config;
  late final UserActivityRepository activities;
  late final ExportDataUsecase exporter;
  late final ImportDataUsecase importer;
  late final ImportWorkoutsUsecase healthImport;
  late final DeleteUserActivityUsecase deleteActivity;

  /// What a first start or the start after a reset sets up.
  Future<void> start() async {
    await config.initializeConfig();
    await UserRepository(UserDataSource(provider)).updateUserData(
      UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight,
    );
  }

  Future<void> reset() async {
    for (final box in boxes) {
      await box.clear();
    }
    await start();
  }

  Future<Archive> assemble({
    ExportFormat format = ExportFormat.json,
    bool withHealthImports = true,
  }) => exporter.assembleArchive(
    format: format,
    withHealthImports: withHealthImports,
    userActivityJsonFileName: ExportImportBloc.userActivityJsonFileName,
    userIntakeJsonFileName: ExportImportBloc.userIntakeJsonFileName,
    trackedDayJsonFileName: ExportImportBloc.trackedDayJsonFileName,
    recipeJsonFileName: ExportImportBloc.recipeJsonFileName,
    weightLogJsonFileName: ExportImportBloc.weightLogJsonFileName,
    customActivityTemplateJsonFileName:
        ExportImportBloc.customActivityTemplateJsonFileName,
  );

  Future<bool> importJson() => importer.importData(
    ExportImportBloc.userActivityJsonFileName,
    ExportImportBloc.userIntakeJsonFileName,
    ExportImportBloc.trackedDayJsonFileName,
    ExportImportBloc.recipeJsonFileName,
    ExportImportBloc.weightLogJsonFileName,
    ExportImportBloc.customActivityTemplateJsonFileName,
  );

  Future<void> deleteWorkout(String externalId) async {
    final entry = (await activities.getRecentUserActivity()).singleWhere(
      (a) => a.externalId == externalId,
    );
    await deleteActivity.deleteUserActivity(entry);
  }

  List<String?> get workoutIds =>
      [for (final a in activityBox.values) a.externalId]..sort();

  Future<Map<String, DateTime>> deletions() async =>
      (await config.getConfig()).healthDeletedWorkouts ?? {};
}

final _running = PhysicalActivityDBO(
  '12150',
  'running',
  'running, general',
  8.0,
  const <String>[],
  PhysicalActivityTypeDBO.running,
);

/// Deleting an imported workout has to survive a backup and restore (#1422).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late File backup;
  late PathProviderPlatform originalPathProvider;
  late Box<ConfigDBO> appConfigBox;
  late _Profile profile;

  final now = DateTime.now();
  // Whole seconds: Hive keeps milliseconds only.
  DateTime ago(Duration d) {
    final t = now.subtract(d);
    return DateTime(t.year, t.month, t.day, t.hour, t.minute, t.second);
  }

  final yesterday = ago(const Duration(days: 1));
  final lastWeek = ago(const Duration(days: 7));

  ExternalWorkout workout(String id, DateTime start) => ExternalWorkout(
    id: id,
    start: start,
    end: start.add(const Duration(minutes: 30)),
    activityTypeName: 'RUNNING',
    energyBurnedKcal: 300,
    sourceAppName: 'Fake Watch',
  );

  void writeArchive(Archive archive) =>
      backup.writeAsBytesSync(ZipEncoder().encode(archive));

  /// The three required files, empty, plus [files].
  void writeZip(Map<String, String> files) {
    final archive = Archive();
    for (final MapEntry(key: name, value: content) in {
      ExportImportBloc.userActivityJsonFileName: '[]',
      ExportImportBloc.userIntakeJsonFileName: '[]',
      ExportImportBloc.trackedDayJsonFileName: '[]',
      ...files,
    }.entries) {
      final bytes = utf8.encode(content);
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    }
    writeArchive(archive);
  }

  void writeDeletions(Map<String, DateTime> deletions) => writeZip({
    HealthDeletionsBackup.jsonFileName: jsonEncode({
      'version': 1,
      'deletions': {
        for (final e in deletions.entries)
          e.key: e.value.toUtc().toIso8601String(),
      },
    }),
  });

  Map<String, dynamic>? deletionsIn(Archive archive) {
    final file = archive.findFile(HealthDeletionsBackup.jsonFileName);
    if (file == null) return null;
    return jsonDecode(utf8.decode(file.content as List<int>))
        as Map<String, dynamic>;
  }

  setUpAll(() {
    Hive.init('.');
    registerHiveAdaptersOnce();
  });

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('health_deletions_test');
    backup = File('${tempDir.path}/backup.zip');
    originalPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    appConfigBox = await Hive.openBox<ConfigDBO>(
      'health_deletions_app_${DateTime.now().microsecondsSinceEpoch}',
    );
    profile = await _Profile.open(appConfigBox, backup);
  });

  tearDown(() async {
    PathProviderPlatform.instance = originalPathProvider;
    await Hive.deleteFromDisk();
    tempDir.deleteSync(recursive: true);
  });

  test('a workout deleted before the backup stays deleted when the health '
      'import runs again after a reset and restore', () async {
    profile.health.workouts = [
      workout('kept', lastWeek),
      workout('deleted', yesterday),
    ];
    await profile.config.setConfigHealthImportEnabled(true);
    expect(await profile.healthImport.importNow(), 2);
    await profile.deleteWorkout('deleted');
    writeArchive(await profile.assemble());

    await profile.reset();
    expect(await profile.deletions(), isEmpty);
    expect(await profile.importJson(), isTrue);

    expect(
      (await profile.config.getConfig()).healthImportEnabled ?? false,
      isFalse,
      reason: 'the switch needs the system permission and stays out',
    );
    await profile.config.setConfigHealthImportEnabled(true);
    expect(await profile.healthImport.importNow(), 0);
    expect(profile.workoutIds, ['kept']);
  });

  group('without health imports, as sent to a server (#585)', () {
    Future<List<dynamic>> rows(String name, {bool withHealth = false}) async {
      final archive = await profile.assemble(withHealthImports: withHealth);
      return jsonDecode(utf8.decode(archive.findFile(name)!.content))
          as List<dynamic>;
    }

    Future<Map<String, dynamic>> day({bool withHealth = false}) async =>
        (await rows(
              ExportImportBloc.trackedDayJsonFileName,
              withHealth: withHealth,
            )).single
            as Map<String, dynamic>;

    final noon = DateTime(yesterday.year, yesterday.month, yesterday.day, 12);

    test('holds no workout, no copy of one, no deletion and no record '
        'id', () async {
      profile.health.workouts = [workout('record-1', noon)];
      await profile.config.setConfigHealthImportEnabled(true);
      await profile.healthImport.importNow();
      await profile.config.addConfigHealthDeletedWorkout('record-2', noon);
      expect(deletionsIn(await profile.assemble()), isNotNull);
      final imported = profile.activityBox.values.single;
      await profile.activityBox.addAll([
        UserActivityDBO(
          'copy',
          30,
          imported.burnedKcal,
          noon,
          _running,
          sourceReportedKcal: imported.sourceReportedKcal,
        ),
        UserActivityDBO('typed', 30, 300, noon, _running),
      ]);

      final archive = await profile.assemble(withHealthImports: false);
      final text = archive.files
          .map((f) => utf8.decode(f.content as List<int>))
          .join();
      expect(text, isNot(contains('record-')));
      expect(deletionsIn(archive), isNull);
      final sent = await rows(ExportImportBloc.userActivityJsonFileName);
      expect(sent.map((a) => (a as Map)['id']), ['typed']);
      expect(
        await rows(ExportImportBloc.userActivityJsonFileName, withHealth: true),
        hasLength(3),
      );
    });

    test('takes the energy of the workouts out of the goals of their day, '
        'and importing them again after a restore puts it back', () async {
      profile.health.workouts = [workout('record-1', noon)];
      await profile.config.setConfigHealthImportEnabled(true);
      await profile.healthImport.importNow();
      final full = await day(withHealth: true);
      final sent = await day();
      final kcal = profile.activityBox.values.single.burnedKcal;
      expect(kcal, greaterThan(0));
      expect(sent['calorieGoal'], closeTo(full['calorieGoal'] - kcal, 0.01));
      for (final macro in ['carbsGoal', 'fatGoal', 'proteinGoal']) {
        expect(
          sent[macro] / sent['calorieGoal'],
          closeTo(full[macro] / full['calorieGoal'], 0.0001),
          reason: macro,
        );
      }

      writeArchive(await profile.assemble(withHealthImports: false));
      await profile.reset();
      expect(await profile.importJson(), isTrue);
      expect(profile.workoutIds, isEmpty);
      await profile.config.setConfigHealthImportEnabled(true);
      expect(await profile.healthImport.importNow(), 1);
      final restored = await day(withHealth: true);
      expect(restored['calorieGoal'], closeTo(full['calorieGoal'], 0.01));
      expect(restored['carbsGoal'], closeTo(full['carbsGoal'], 0.01));
    });

    test('leaves goals in grams, days without a goal and days without a '
        'workout as they are', () async {
      final box = profile.provider.trackedDayBox;
      TrackedDayDBO row(DateTime day, double goal, {bool grams = false}) =>
          TrackedDayDBO(
            day: day,
            calorieGoal: goal,
            caloriesTracked: 500,
            carbsGoal: goal == 0 ? null : 200,
            macroGoalsInGrams: grams,
          );
      final days = [
        for (final ago in [1, 2, 3])
          DateTime(noon.year, noon.month, noon.day - ago),
      ];
      await box.put(days[0].toParsedDay(), row(days[0], 2300, grams: true));
      await box.put(days[1].toParsedDay(), row(days[1], 0));
      await box.put(days[2].toParsedDay(), row(days[2], 2000));
      await profile.activityBox.addAll([
        for (final day in days.take(2))
          UserActivityDBO(
            'w${day.day}',
            30,
            300,
            day.add(const Duration(hours: 12)),
            _running,
            externalId: 'w${day.day}',
          ),
      ]);

      final sent = {
        for (final row in await rows(ExportImportBloc.trackedDayJsonFileName))
          DateTime.parse((row as Map)['day'] as String).toParsedDay(): (
            row['calorieGoal'],
            row['carbsGoal'],
          ),
      };
      expect(sent, {
        days[0].toParsedDay(): (2000.0, 200.0),
        days[1].toParsedDay(): (0.0, null),
        days[2].toParsedDay(): (2000.0, 200.0),
      });
    });
  });

  group('export', () {
    test('writes each deletion under its key, as a UTC instant', () async {
      await profile.config.addConfigHealthDeletedWorkout('a', yesterday);

      expect(deletionsIn(await profile.assemble()), {
        'version': 1,
        'deletions': {'a': yesterday.toUtc().toIso8601String()},
      });
    });

    test('has no file when nothing was deleted, and none in a CSV '
        'bundle', () async {
      expect(deletionsIn(await profile.assemble()), isNull);

      await profile.config.addConfigHealthDeletedWorkout('a', yesterday);
      expect(
        deletionsIn(await profile.assemble(format: ExportFormat.csv)),
        isNull,
      );
    });

    test('leaves out what no import can ask about any more', () async {
      await profile.config.addConfigHealthDeletedWorkout(
        'inside',
        ago(const Duration(days: 30, hours: 23)),
      );
      await profile.config.addConfigHealthDeletedWorkout(
        'outside',
        ago(const Duration(days: 31, hours: 1)),
      );

      expect(deletionsIn(await profile.assemble())!['deletions'], {
        'inside': isA<String>(),
      });
    });

    test(
      'keeps older ones while an old watermark still reaches them',
      () async {
        final old = ago(const Duration(days: 60));
        await profile.config.addConfigHealthDeletedWorkout('old', old);
        await profile.config.setConfigHealthLastImportAt(
          ago(const Duration(days: 60)),
        );

        expect(
          (deletionsIn(await profile.assemble())!['deletions'] as Map).keys,
          ['old'],
        );
      },
    );

    test('carries an undated id from before #768', () async {
      final stored = await profile.config.getConfig();
      stored.healthDeletedExternalIds = ['legacy'];
      await profile.config.addConfig(stored);
      writeArchive(await profile.assemble());

      await profile.reset();
      await profile.importJson();

      expect((await profile.deletions()).keys, ['legacy']);
    });

    test('never writes a file its own import refuses', () async {
      await profile.config.mergeConfigHealthDeletedWorkouts({
        ' ': yesterday,
        'x' * (HealthDeletionsBackup.maxKeyLength + 1): yesterday,
        for (var i = 0; i < HealthDeletionsBackup.maxDeletions; i++)
          'older-$i': lastWeek,
        'newest': yesterday,
      });
      writeArchive(await profile.assemble());

      await profile.reset();
      expect(await profile.importJson(), isTrue);

      final restored = await profile.deletions();
      expect(restored, hasLength(HealthDeletionsBackup.maxDeletions));
      expect(restored['newest'], yesterday);
    });
  });

  group('import merges', () {
    test('and keeps a deletion only this device has', () async {
      await profile.config.addConfigHealthDeletedWorkout('device', lastWeek);
      writeDeletions({'backup': yesterday});

      await profile.importJson();

      expect(await profile.deletions(), {
        'device': lastWeek,
        'backup': yesterday,
      });
    });

    test('and keeps the later date for a key both have', () async {
      await profile.config.addConfigHealthDeletedWorkout('a', lastWeek);
      await profile.config.addConfigHealthDeletedWorkout('b', yesterday);
      writeDeletions({'a': yesterday, 'b': lastWeek});

      await profile.importJson();
      await profile.importJson();

      expect(await profile.deletions(), {'a': yesterday, 'b': yesterday});
    });

    test('and keeps an undated id this device still has', () async {
      final stored = await profile.config.getConfig();
      stored.healthDeletedExternalIds = ['legacy'];
      await profile.config.addConfig(stored);
      writeDeletions({'backup': yesterday});

      await profile.importJson();

      expect((await profile.deletions()).keys, {'legacy', 'backup'});
    });

    test('and skips records older than the look-back window, without '
        'dropping the ones the device holds', () async {
      final old = ago(const Duration(days: 40));
      await profile.config.addConfigHealthDeletedWorkout('device', old);
      writeDeletions({'backup-old': old, 'backup': yesterday});

      await profile.importJson();

      expect(await profile.deletions(), {'device': old, 'backup': yesterday});
    });

    test('without touching a workout that is in the diary', () async {
      profile.health.workouts = [workout('a', yesterday)];
      await profile.config.setConfigHealthImportEnabled(true);
      await profile.healthImport.importNow();
      writeDeletions({'a': yesterday});

      await profile.importJson();

      expect(profile.workoutIds, ['a']);
    });

    test('and a workout in the backup comes back once although this device '
        'had deleted it, with the deletion kept', () async {
      profile.health.workouts = [workout('a', yesterday)];
      await profile.config.setConfigHealthImportEnabled(true);
      await profile.healthImport.importNow();
      writeArchive(await profile.assemble());
      await profile.deleteWorkout('a');

      await profile.importJson();
      expect(profile.workoutIds, ['a']);
      expect(await profile.deletions(), {'a': yesterday});

      expect(await profile.healthImport.importNow(), 0);
      expect(profile.workoutIds, ['a']);

      // Deleting it once more is final again.
      await profile.deleteWorkout('a');
      expect(await profile.healthImport.importNow(), 0);
      expect(profile.workoutIds, isEmpty);
    });

    test('into the active profile only', () async {
      final other = await _Profile.open(appConfigBox, backup);
      await other.config.addConfigHealthDeletedWorkout('other', lastWeek);
      await profile.config.addConfigHealthDeletedWorkout('mine', yesterday);
      final archive = await profile.assemble();
      expect((deletionsIn(archive)!['deletions'] as Map).keys, ['mine']);
      writeArchive(archive);

      final third = await _Profile.open(appConfigBox, backup);
      await third.importJson();

      expect(await third.deletions(), {'mine': yesterday});
      expect(await other.deletions(), {'other': lastWeek});
    });

    test('keys of any shape, such as the weight days of #1296', () async {
      final key = 'weight-day:2026-12-20@${yesterday.millisecondsSinceEpoch}';
      await profile.config.addConfigHealthDeletedWorkout(key, yesterday);
      writeArchive(await profile.assemble());

      await profile.reset();
      await profile.importJson();

      expect(await profile.deletions(), {key: yesterday});
    });
  });

  test('a restore that lands while the health import is reading still keeps '
      'the deleted workout out', () async {
    profile.health.workouts = [
      workout('deleted', lastWeek),
      workout('new', yesterday),
    ];
    await profile.config.setConfigHealthImportEnabled(true);
    writeDeletions({'deleted': lastWeek});

    final gate = profile.health.readGate = Completer<void>();
    final running = profile.healthImport.importNow();
    await profile.importJson();
    gate.complete();

    expect(await running, 1);
    expect(profile.workoutIds, ['new']);
  });

  test('a date far in the future is capped, so the record can still be '
      'pruned', () async {
    writeDeletions({'a': DateTime.utc(9999, 12, 31)});

    await profile.importJson();

    final at = (await profile.deletions())['a']!;
    expect(at.isBefore(now.add(const Duration(days: 3))), isTrue);
    expect(at.isAfter(now.add(const Duration(days: 1))), isTrue);
  });

  test('a backup without the file imports as before', () async {
    await profile.config.addConfigHealthDeletedWorkout('device', yesterday);
    writeZip({});

    expect(await profile.importJson(), isTrue);

    expect(await profile.deletions(), {'device': yesterday});
  });

  test('a newer format is skipped and unknown fields are ignored', () async {
    writeZip({
      HealthDeletionsBackup.jsonFileName: jsonEncode({
        'version': HealthDeletionsBackup.formatVersion + 1,
        'deletions': 'something else',
      }),
    });
    expect(await profile.importJson(), isTrue);
    expect(await profile.deletions(), isEmpty);

    writeZip({
      HealthDeletionsBackup.jsonFileName: jsonEncode({
        'version': 1,
        'deletions': {'a': yesterday.toUtc().toIso8601String()},
        'note': [1, 2],
      }),
    });
    expect(await profile.importJson(), isTrue);
    expect(await profile.deletions(), {'a': yesterday});
  });

  group('a damaged file rejects the backup before anything is written', () {
    String deletions(Object? value) =>
        jsonEncode({'version': 1, 'deletions': value});
    final at = yesterday.toUtc().toIso8601String();
    final cases = <String, String>{
      'empty': '',
      'cut off': '{"version": 1, "deletions": {"a": "20',
      'a list': '[]',
      'no version': jsonEncode({
        'deletions': {'a': at},
      }),
      'version 0': jsonEncode({'version': 0, 'deletions': {}}),
      'a text version': jsonEncode({'version': '1', 'deletions': {}}),
      'no deletions': jsonEncode({'version': 1}),
      'null deletions': deletions(null),
      'deletions as a list': deletions(['a']),
      'a number as date': deletions({'ok': at, 'a': 1766600000000}),
      'a null date': deletions({'a': null}),
      'text that is no date': deletions({'a': 'yesterday'}),
      'a date that does not exist': deletions({'a': '2026-02-30T08:00:00Z'}),
      'an object as date': deletions({
        'a': {'at': at},
      }),
      'a blank key': deletions({' ': at}),
      'an oversized key': deletions({
        'x' * (HealthDeletionsBackup.maxKeyLength + 1): at,
      }),
      'too many records': deletions({
        for (var i = 0; i <= HealthDeletionsBackup.maxDeletions; i++) '$i': at,
      }),
    };
    for (final MapEntry(key: name, value: content) in cases.entries) {
      test(name, () async {
        await profile.config.addConfigHealthDeletedWorkout('device', lastWeek);
        profile.health.workouts = [workout('in-backup', yesterday)];
        await profile.config.setConfigHealthImportEnabled(true);
        await profile.healthImport.importNow();
        final activitiesJson = utf8.decode(
          (await profile.assemble())
                  .findFile(ExportImportBloc.userActivityJsonFileName)!
                  .content
              as List<int>,
        );
        await profile.activityBox.clear();
        writeZip({
          ExportImportBloc.userActivityJsonFileName: activitiesJson,
          HealthDeletionsBackup.jsonFileName: content,
        });

        await expectLater(
          profile.importJson(),
          throwsA(
            isA<ExportImportFailure>().having(
              (f) => f.reason,
              'reason',
              ExportImportFailureReason.unreadableOrWrongFormat,
            ),
          ),
        );

        expect(profile.workoutIds, isEmpty);
        expect(await profile.deletions(), {'device': lastWeek});
      });
    }
  });

  test('a write that fails halfway still leaves the deletions '
      'recorded', () async {
    await profile.config.addConfigHealthDeletedWorkout('a', yesterday);
    writeArchive(await profile.assemble());
    await profile.reset();
    await profile.activityBox.close();

    await expectLater(profile.importJson(), throwsA(anything));

    expect(await profile.deletions(), {'a': yesterday});
  });
}
