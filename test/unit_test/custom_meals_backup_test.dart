import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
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
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/favourite_meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/recipe_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/dbo/weight_log_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/custom_activity_template_repository.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/data/repository/weight_log_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/settings/domain/custom_meal_backup.dart';
import 'package:opennutritracker/features/settings/domain/export_import_failure.dart';
import 'package:opennutritracker/features/settings/domain/usecase/export_data_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_data_usecase.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/export_import_bloc.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';
import '../helpers/picked_file.dart';

/// The saved custom meals travel in the JSON backup (#1752): without them a
/// restore on another device lost every meal that had not been logged.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late PathProviderPlatform originalPathProvider;
  late _Device oldPhone;
  late _Device newPhone;

  setUpAll(() {
    Hive.init('.');
    registerHiveAdaptersOnce();
  });

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('ont_custom_meals_backup_');
    originalPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    oldPhone = await _Device.open('old');
    newPhone = await _Device.open('new');
  });

  tearDown(() async {
    PathProviderPlatform.instance = originalPathProvider;
    await oldPhone.wipe();
    await newPhone.wipe();
    tempDir.deleteSync(recursive: true);
  });

  final zip = 'backup.zip';

  Future<Archive> export(ExportFormat format) async {
    final archive = await oldPhone.exporter.assembleArchive(
      format: format,
      userActivityJsonFileName: ExportImportBloc.userActivityJsonFileName,
      userIntakeJsonFileName: ExportImportBloc.userIntakeJsonFileName,
      trackedDayJsonFileName: ExportImportBloc.trackedDayJsonFileName,
      recipeJsonFileName: ExportImportBloc.recipeJsonFileName,
      weightLogJsonFileName: ExportImportBloc.weightLogJsonFileName,
      customActivityTemplateJsonFileName:
          ExportImportBloc.customActivityTemplateJsonFileName,
    );
    File('${tempDir.path}/$zip').writeAsBytesSync(ZipEncoder().encode(archive));
    return archive;
  }

  void writeZip(Map<String, String> extra) {
    final archive = Archive();
    for (final MapEntry(key: name, value: content) in {
      ExportImportBloc.userActivityJsonFileName: '[]',
      ExportImportBloc.userIntakeJsonFileName: '[]',
      ExportImportBloc.trackedDayJsonFileName: '[]',
      ...extra,
    }.entries) {
      final bytes = utf8.encode(content);
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    }
    File('${tempDir.path}/$zip').writeAsBytesSync(ZipEncoder().encode(archive));
  }

  Future<bool> import({bool withLibrary = true}) => newPhone
      .importer(File('${tempDir.path}/$zip'), withLibrary: withLibrary)
      .importData(
        ExportImportBloc.userActivityJsonFileName,
        ExportImportBloc.userIntakeJsonFileName,
        ExportImportBloc.trackedDayJsonFileName,
        ExportImportBloc.recipeJsonFileName,
        ExportImportBloc.weightLogJsonFileName,
        ExportImportBloc.customActivityTemplateJsonFileName,
      );

  test('a meal that was saved but never logged comes back, once, however '
      'often the zip is imported', () async {
    await oldPhone.library.saveCustomMeal(_meal('uuid-1', 'Linseneintopf'));
    await oldPhone.library.saveCustomMeal(_meal(null, 'Käsebrot', kcal: 260));
    await export(ExportFormat.json);

    expect(await import(), isTrue);
    expect(await import(), isTrue);

    final restored = newPhone.library.getAllCustomMeals();
    expect(restored.map((m) => (m.code, m.name)), [
      ('uuid-1', 'Linseneintopf'),
      (null, 'Käsebrot'),
    ]);
    expect(restored.last.nutriments.energyKcal100, 260);
    expect(restored.map((m) => m.source).toSet(), {MealSourceDBO.custom});
  });

  test('an imported meal replaces the saved one it matches, and the others '
      'stay', () async {
    await oldPhone.library.saveCustomMeal(
      _meal('uuid-1', 'Linseneintopf', kcal: 90),
    );
    await newPhone.library.saveCustomMeal(_meal('uuid-1', 'Linsen', kcal: 10));
    await newPhone.library.saveCustomMeal(_meal('uuid-2', 'Obstsalat'));
    await export(ExportFormat.json);

    await import();

    final restored = newPhone.library.getAllCustomMeals();
    expect(restored.map((m) => m.name), ['Linseneintopf', 'Obstsalat']);
    expect(restored.first.nutriments.energyKcal100, 90);
  });

  test(
    'a meal with the same name but its own code stays its own meal',
    () async {
      // The CSV and JSON meal importers save meals without a code.
      await oldPhone.meals.addAll([
        _meal('uuid-1', 'Apfel'),
        _meal(null, 'Apfel', kcal: 52),
      ]);
      await newPhone.library.saveCustomMeal(_meal('uuid-9', 'Apfel', kcal: 9));
      await export(ExportFormat.json);

      await import();
      await import();

      expect(
        newPhone.library.getAllCustomMeals().map(
          (m) => (m.code, m.nutriments.energyKcal100),
        ),
        [('uuid-9', 9), ('uuid-1', 100), (null, 52)],
      );
    },
  );

  test('a meal stored with values that are no number does not break the '
      'backup', () async {
    // A base quantity of 0 stored these before #1259.
    await oldPhone.meals.add(
      _meal('uuid-1', 'Linsen', kcal: double.nan, serving: double.infinity),
    );
    await oldPhone.library.saveCustomMeal(_meal('uuid-2', 'Obstsalat'));

    await export(ExportFormat.json);
    await import();

    final restored = newPhone.library.getAllCustomMeals();
    expect(restored.map((m) => m.name), ['Linsen', 'Obstsalat']);
    expect(restored.first.nutriments.energyKcal100, isNull);
    expect(restored.first.servingQuantity, isNull);
  });

  test('saved meals with nowhere to go fail the import before anything is '
      'written, rather than vanish', () async {
    await oldPhone.library.saveCustomMeal(_meal('uuid-1', 'Linseneintopf'));
    await oldPhone.weights.addAllEntries([
      WeightLogDBO(date: DateTime.utc(2026, 12, 1), weightKg: 70),
    ]);
    await export(ExportFormat.json);

    await expectLater(import(withLibrary: false), throwsStateError);
    expect(await newPhone.weights.getAllEntriesDBO(), isEmpty);
  });

  test('no saved meals export an empty list', () async {
    final archive = await export(ExportFormat.json);

    final entry = archive.findFile(CustomMealBackup.jsonFileName);
    expect(utf8.decode(entry!.content as List<int>), '[]');
    expect(await import(), isTrue);
    expect(newPhone.library.getAllCustomMeals(), isEmpty);
  });

  test('a zip from before the file existed imports, and leaves the saved '
      'meals alone', () async {
    await newPhone.library.saveCustomMeal(_meal('uuid-2', 'Obstsalat'));
    writeZip({});

    expect(await import(), isTrue);

    expect(newPhone.library.getAllCustomMeals().single.name, 'Obstsalat');
  });

  test('a file that does not parse rejects the zip before anything is '
      'written', () async {
    await newPhone.library.saveCustomMeal(_meal('uuid-1', 'Linsen'));
    final good = _meal('uuid-1', 'Linseneintopf').toJson();
    for (final content in [
      'not json',
      '{}',
      jsonEncode([good, <String, dynamic>{}]),
      jsonEncode([good, 'Linsen']),
    ]) {
      writeZip({CustomMealBackup.jsonFileName: content});

      await expectLater(
        import(),
        throwsA(
          isA<ExportImportFailure>().having(
            (f) => f.reason,
            'reason',
            ExportImportFailureReason.unreadableOrWrongFormat,
          ),
        ),
        reason: content,
      );
      expect(newPhone.library.getAllCustomMeals().single.name, 'Linsen');
    }
  });

  test('a CSV export has no saved meals', () async {
    await oldPhone.library.saveCustomMeal(_meal('uuid-1', 'Linseneintopf'));

    final archive = await export(ExportFormat.csv);

    expect(archive.findFile(CustomMealBackup.jsonFileName), isNull);
  });
}

MealDBO _meal(
  String? code,
  String name, {
  double kcal = 100,
  double? serving,
}) => MealDBO.fromMealEntity(
  MealEntity(
    code: code,
    name: name,
    url: null,
    mealQuantity: '100',
    mealUnit: 'g',
    servingQuantity: serving,
    servingUnit: 'g',
    servingSize: '',
    nutriments: MealNutrimentsEntity(
      energyKcal100: kcal,
      carbohydrates100: null,
      fat100: null,
      proteins100: null,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
    ),
    source: MealSourceEntity.custom,
  ),
);

/// One install: its boxes, and the export and import over them.
class _Device {
  _Device._(this._boxes, this._db);

  final List<Box<dynamic>> _boxes;
  final FakeHiveDBProvider _db;

  late final library = CustomMealDataSource(_db);
  Box<MealDBO> get meals => _db.customMealBox;

  static Future<_Device> open(String name) async {
    final tag = '${name}_${DateTime.now().microsecondsSinceEpoch}';
    final config = await Hive.openBox<ConfigDBO>('backup_config_$tag');
    final intakes = await Hive.openBox<IntakeDBO>('backup_intakes_$tag');
    final activities = await Hive.openBox<UserActivityDBO>(
      'backup_activities_$tag',
    );
    final days = await Hive.openBox<TrackedDayDBO>('backup_days_$tag');
    final meals = await Hive.openBox<MealDBO>('backup_meals_$tag');
    final recipes = await Hive.openBox<RecipeDBO>('backup_recipes_$tag');
    final weights = await Hive.openBox<WeightLogDBO>('backup_weights_$tag');
    final templates = await Hive.openBox<CustomActivityTemplateDBO>(
      'backup_templates_$tag',
    );
    final favourites = await Hive.openBox<FavouriteMealDBO>(
      'backup_favourites_$tag',
    );
    final db = FakeHiveDBProvider(
      configBox: config,
      intakeBox: intakes,
      userActivityBox: activities,
      trackedDayBox: days,
      customMealBox: meals,
      recipeBox: recipes,
      weightLogBox: weights,
      customActivityTemplateBox: templates,
      favouriteMealBox: favourites,
    );
    await ConfigDataSource(db).initializeConfig();
    return _Device._([
      config,
      intakes,
      activities,
      days,
      meals,
      recipes,
      weights,
      templates,
      favourites,
    ], db);
  }

  Future<void> wipe() async {
    for (final box in _boxes) {
      await box.deleteFromDisk();
    }
  }

  late final _activities = UserActivityRepository(UserActivityDataSource(_db));
  late final _intakes = IntakeRepository(IntakeDataSource(_db));
  late final _days = TrackedDayRepository(TrackedDayDataSource(_db));
  late final _recipes = RecipeRepository(RecipeDataSource(_db));
  late final weights = WeightLogRepository(WeightLogDataSource(_db));
  late final _templates = CustomActivityTemplateRepository(
    CustomActivityTemplateDataSource(_db),
  );
  late final _config = ConfigRepository(ConfigDataSource(_db));
  late final _favourites = FavouriteMealRepository(
    FavouriteMealDataSource(_db),
    library,
    RecipeDataSource(_db),
  );

  late final exporter = ExportDataUsecase(
    _activities,
    _intakes,
    _days,
    _recipes,
    library,
    weights,
    _templates,
    _config,
    _favourites,
  );

  ImportDataUsecase importer(File zip, {bool withLibrary = true}) =>
      ImportDataUsecase(
        _activities,
        _intakes,
        _days,
        _recipes,
        weights,
        _templates,
        _config,
        _favourites,
        pickFile: () async => PickedFile('backup.zip', zip.uri),
        customMealDataSource: withLibrary ? library : null,
      );
}

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.root);

  final String root;

  @override
  Future<String?> getApplicationDocumentsPath() async => root;
}
