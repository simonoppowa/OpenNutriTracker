import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/waist_log_data_source.dart';
import 'package:opennutritracker/core/data/data_source/hip_log_data_source.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/custom_activity_template_data_source.dart';
import 'package:opennutritracker/core/data/data_source/custom_activity_template_dbo.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/favourite_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/recipe_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/data_source/weight_log_data_source.dart';
import 'package:opennutritracker/core/data/dbo/waist_log_dbo.dart';
import 'package:opennutritracker/core/data/dbo/hip_log_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/favourite_meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/recipe_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/dbo/weight_log_dbo.dart';
import 'package:opennutritracker/core/data/repository/waist_log_repository.dart';
import 'package:opennutritracker/core/data/repository/hip_log_repository.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/custom_activity_template_repository.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/data/repository/weight_log_repository.dart';
import 'package:opennutritracker/features/settings/domain/export_import_failure.dart';
import 'package:opennutritracker/features/settings/domain/usecase/export_data_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_data_usecase.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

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

const _fileName = 'waist_log.json';
const _hipFileName = 'hip_log.json';

/// The waist and hip logs in a backup (#1629).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late PathProviderPlatform originalPathProvider;
  late Box<WaistLogDBO> waistBox;
  late Box<HipLogDBO> hipBox;
  late Box<WeightLogDBO> weightBox;
  late ExportDataUsecase exporter;
  late ImportDataUsecase importer;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('waist_backup_test');
    originalPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _FakePathProvider(dir.path);
    Hive.init(dir.path);
    registerHiveAdaptersOnce();
    waistBox = await Hive.openBox('waist');
    hipBox = await Hive.openBox('hip');
    weightBox = await Hive.openBox('weight');
    final db = FakeHiveDBProvider(
      configBox: await Hive.openBox<ConfigDBO>('config'),
      intakeBox: await Hive.openBox<IntakeDBO>('intake'),
      trackedDayBox: await Hive.openBox<TrackedDayDBO>('tracked'),
      userActivityBox: await Hive.openBox<UserActivityDBO>('activity'),
      recipeBox: await Hive.openBox<RecipeDBO>('recipe'),
      customMealBox: await Hive.openBox<MealDBO>('custom_meal'),
      weightLogBox: weightBox,
      waistLogBox: waistBox,
      hipLogBox: hipBox,
      customActivityTemplateBox: await Hive.openBox<CustomActivityTemplateDBO>(
        'template',
      ),
      favouriteMealBox: await Hive.openBox<FavouriteMealDBO>('favourite'),
    );
    final config = ConfigDataSource(db);
    await config.initializeConfig();
    final activities = UserActivityRepository(UserActivityDataSource(db));
    final intakes = IntakeRepository(IntakeDataSource(db));
    final trackedDays = TrackedDayRepository(TrackedDayDataSource(db));
    final recipes = RecipeRepository(RecipeDataSource(db));
    final customMeals = CustomMealDataSource(db);
    final weightLog = WeightLogRepository(WeightLogDataSource(db));
    final templates = CustomActivityTemplateRepository(
      CustomActivityTemplateDataSource(db),
    );
    final favourites = FavouriteMealRepository(
      FavouriteMealDataSource(db),
      customMeals,
      RecipeDataSource(db),
    );
    final waistLog = WaistLogRepository(WaistLogDataSource(db));
    final hipLog = HipLogRepository(HipLogDataSource(db));
    exporter = ExportDataUsecase(
      activities,
      intakes,
      trackedDays,
      recipes,
      customMeals,
      weightLog,
      templates,
      ConfigRepository(config),
      favourites,
      waistLogRepository: waistLog,
      hipLogRepository: hipLog,
    );
    importer = ImportDataUsecase(
      activities,
      intakes,
      trackedDays,
      recipes,
      weightLog,
      templates,
      ConfigRepository(config),
      favourites,
      pickFile: () async =>
          _PickedFile('backup.zip', File('${dir.path}/backup.zip').uri),
      waistLogRepository: waistLog,
      hipLogRepository: hipLog,
    );
  });

  tearDown(() async {
    await Hive.close();
    PathProviderPlatform.instance = originalPathProvider;
    dir.deleteSync(recursive: true);
  });

  Future<void> store(Map<String, double> measurements) => waistBox.putAll({
    for (final MapEntry(key: day, value: waistCm) in measurements.entries)
      day: WaistLogDBO(day: day, waistCm: waistCm),
  });

  Map<Object?, double> stored() => {
    for (final key in waistBox.keys) key: waistBox.get(key)!.waistCm,
  };

  Future<Archive> export([ExportFormat format = ExportFormat.json]) =>
      exporter.assembleArchive(
        format: format,
        userActivityJsonFileName: 'user_activity.json',
        userIntakeJsonFileName: 'user_intake.json',
        trackedDayJsonFileName: 'user_tracked_day.json',
        recipeJsonFileName: 'user_recipes.json',
        weightLogJsonFileName: 'weight_log.json',
        customActivityTemplateJsonFileName: 'custom_activity_templates.json',
      );

  void write(Archive archive) => File(
    '${dir.path}/backup.zip',
  ).writeAsBytesSync(ZipEncoder().encode(archive));

  Future<bool> import() => importer.importData(
    'user_activity.json',
    'user_intake.json',
    'user_tracked_day.json',
    'user_recipes.json',
    'weight_log.json',
    'custom_activity_templates.json',
  );

  /// A backup whose files are [names], all empty lists but for [overrides].
  Archive bundle(Map<String, String> overrides) {
    final archive = Archive();
    final files = {
      'user_activity.json': '[]',
      'user_intake.json': '[]',
      'user_tracked_day.json': '[]',
      ...overrides,
    };
    files.forEach((name, content) {
      final bytes = utf8.encode(content);
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    });
    return archive;
  }

  test('a JSON backup restores the measurements after a reset', () async {
    await store({'2026-03-12': 82.5, '2026-04-12': 81});
    write(await export());
    await waistBox.clear();

    expect(await import(), isTrue);
    expect(stored(), {'2026-03-12': 82.5, '2026-04-12': 81.0});

    // Again: nothing doubles.
    expect(await import(), isTrue);
    expect(waistBox, hasLength(2));
  });

  test('an empty log exports an empty list, not a missing file', () async {
    final file = (await export()).findFile(_fileName);
    expect(utf8.decode(file!.content as List<int>), '[]');
  });

  test('a CSV backup leaves the log out, as it does the weight log', () async {
    await store({'2026-03-12': 82.5});
    final archive = await export(ExportFormat.csv);
    expect(archive.files.map((f) => f.name), isNot(contains(_fileName)));
  });

  test('an import replaces the same day and keeps the others', () async {
    await store({'2026-03-12': 90, '2026-05-01': 80});
    write(
      bundle({
        _fileName: jsonEncode([
          {'day': '2026-03-12', 'waistCm': 82.5},
        ]),
      }),
    );

    await import();

    expect(stored(), {'2026-03-12': 82.5, '2026-05-01': 80.0});
  });

  test('a backup from before the log existed leaves it alone', () async {
    await store({'2026-03-12': 82.5});
    write(bundle(const {}));

    expect(await import(), isTrue);
    expect(stored(), {'2026-03-12': 82.5});
  });

  for (final (reason, content) in [
    ('a value that is no waist', '[{"day":"2026-03-12","waistCm":825}]'),
    ('a day that does not exist', '[{"day":"2026-02-31","waistCm":82}]'),
    ('a number too large to hold', '[{"day":"2026-03-12","waistCm":1e400}]'),
    (
      'one bad row among good ones',
      '[{"day":"2026-03-12","waistCm":82},{"day":"2026-03-13"}]',
    ),
    ('something other than a list', '{"day":"2026-03-12","waistCm":82}'),
    ('broken JSON', '[{"day":'),
  ]) {
    test('$reason rejects the whole zip before anything is written', () async {
      await store({'2026-03-12': 90});
      write(
        bundle({
          'weight_log.json':
              '[{"date":"2026-03-12T00:00:00.000","weightKg":70.0}]',
          _fileName: content,
        }),
      );

      await expectLater(
        import(),
        throwsA(
          isA<ExportImportFailure>().having(
            (f) => f.reason,
            'reason',
            ExportImportFailureReason.unreadableOrWrongFormat,
          ),
        ),
      );
      expect(stored(), {'2026-03-12': 90.0});
      expect(weightBox, isEmpty);
    });
  }

  group('the hip log', () {
    Future<void> storeHips(Map<String, double> measurements) => hipBox.putAll({
      for (final MapEntry(key: day, value: hipCm) in measurements.entries)
        day: HipLogDBO(day: day, hipCm: hipCm),
    });

    Map<Object?, double> storedHips() => {
      for (final key in hipBox.keys) key: hipBox.get(key)!.hipCm,
    };

    test('comes back after a reset, beside the waist log', () async {
      await store({'2026-03-12': 82.5});
      await storeHips({'2026-03-12': 98.5, '2026-04-12': 98});
      write(await export());
      await waistBox.clear();
      await hipBox.clear();

      // Twice: nothing doubles.
      for (var i = 0; i < 2; i++) {
        expect(await import(), isTrue);
        expect(storedHips(), {'2026-03-12': 98.5, '2026-04-12': 98.0});
        expect(stored(), {'2026-03-12': 82.5});
      }
    });

    test('exports an empty list when empty, and nothing as CSV', () async {
      final file = (await export()).findFile(_hipFileName);
      expect(utf8.decode(file!.content as List<int>), '[]');
      await storeHips({'2026-03-12': 98.5});
      final csv = await export(ExportFormat.csv);
      expect(csv.files.map((f) => f.name), isNot(contains(_hipFileName)));
    });

    test('an import replaces the same day and keeps the others', () async {
      await storeHips({'2026-03-12': 105, '2026-05-01': 97});
      write(bundle({_hipFileName: '[{"day":"2026-03-12","hipCm":98.5}]'}));
      await import();
      expect(storedHips(), {'2026-03-12': 98.5, '2026-05-01': 97.0});
    });

    test('a backup from before it existed, with a waist log, leaves it '
        'alone', () async {
      await storeHips({'2026-03-12': 98.5});
      write(bundle({_fileName: '[{"day":"2026-03-12","waistCm":82.5}]'}));
      expect(await import(), isTrue);
      expect(storedHips(), {'2026-03-12': 98.5});
      expect(stored(), {'2026-03-12': 82.5});
    });

    for (final (reason, content) in [
      (
        'one bad row among good ones',
        '[{"day":"2026-03-12","hipCm":98},{"day":"2026-03-13","hipCm":985}]',
      ),
      ('something other than a list', '{"day":"2026-03-12","hipCm":98}'),
      ('broken JSON', '[{"day":'),
    ]) {
      test('$reason rejects the whole zip before anything is written', () async {
        await storeHips({'2026-03-12': 105});
        write(
          bundle({
            _fileName: '[{"day":"2026-03-12","waistCm":82.5}]',
            _hipFileName: content,
          }),
        );
        await expectLater(
          import(),
          throwsA(
            isA<ExportImportFailure>().having(
              (f) => f.reason,
              'reason',
              ExportImportFailureReason.unreadableOrWrongFormat,
            ),
          ),
        );
        expect(storedHips(), {'2026-03-12': 105.0});
        expect(waistBox, isEmpty);
      });
    }
  });
}
