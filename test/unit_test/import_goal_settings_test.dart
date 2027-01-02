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
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/recipe_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/data_source/user_data_source.dart';
import 'package:opennutritracker/core/data/data_source/weight_log_data_source.dart';
import 'package:opennutritracker/core/data/dbo/app_theme_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/favourite_meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/recipe_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_gender_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_pal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_weight_goal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/weight_log_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/custom_activity_template_repository.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/data/repository/weight_log_repository.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/energy_equation_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/set_day_boundary_usecase.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/calc/tdee_calc.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/settings/domain/export_import_failure.dart';
import 'package:opennutritracker/features/settings/domain/goal_settings_backup.dart';
import 'package:opennutritracker/features/settings/domain/usecase/export_data_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/download_sample_csv_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/download_sample_json_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_data_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_meals_csv_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_meals_json_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_recipes_csv_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_recipes_json_usecase.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/export_import_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';
import '../helpers/meals.dart';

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

class _UnusedSearchCache extends Fake implements RemoteSearchCacheDataSource {}

class _UnusedSetDayBoundary extends Fake implements SetDayBoundaryUsecase {}

class _UnusedImportMealsCsv extends Fake implements ImportMealsCsvUsecase {}

class _UnusedImportRecipesCsv extends Fake implements ImportRecipesCsvUsecase {}

class _UnusedSampleCsv extends Fake implements DownloadSampleCsvUsecase {}

class _UnusedSampleJson extends Fake implements DownloadSampleJsonUsecase {}

class _UnusedImportMealsJson extends Fake implements ImportMealsJsonUsecase {}

class _UnusedImportRecipesJson extends Fake
    implements ImportRecipesJsonUsecase {}

/// A valid `goal_settings.json`, as the exporter writes it.
Map<String, dynamic> _goalsJson() => {
  'version': 1,
  'kcalAdjustment': -300.0,
  'fixedKcalGoal': 1750.0,
  'carbGoalPct': 0.4,
  'proteinGoalPct': 0.3,
  'fatGoalPct': 0.3,
  'mealKcalSharesPct': {
    'breakfast': 25,
    'lunch': 35,
    'dinner': 30,
    'snack': 10,
  },
  'dailyWaterGoalMl': 2600,
  'nutrientGoals': {'iron': 30.0, 'fibre': 40},
  'weekdayKcalTargets': {'1': 2400, '6': 2800},
};

/// Restoring a backup after a reset or reinstall must bring the goal
/// settings back along with the diary (#1363).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late PathProviderPlatform originalPathProvider;
  late List<Box<dynamic>> boxes;
  late Box<ConfigDBO> appConfigBox;
  late Box<ConfigDBO> profileConfigBox;
  late Box<IntakeDBO> intakeBox;
  late Box<TrackedDayDBO> trackedDayBox;
  late Box<UserDBO> userBox;
  late FakeHiveDBProvider provider;
  late ConfigDataSource config;
  late ExportDataUsecase exporter;
  late ImportDataUsecase importer;
  late SettingsBloc settingsBloc;
  late ExportImportBloc exportImportBloc;
  late GetKcalGoalUsecase kcalGoal;
  late GetMacroGoalUsecase macroGoal;

  setUpAll(() {
    Hive.init('.');
    registerHiveAdaptersOnce();
  });

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('import_goal_settings_test');
    originalPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    final tag = DateTime.now().microsecondsSinceEpoch;
    Future<Box<T>> open<T>(String name) =>
        Hive.openBox<T>('import_goals_${name}_$tag');
    appConfigBox = await open<ConfigDBO>('app_config');
    profileConfigBox = await open<ConfigDBO>('profile_config');
    intakeBox = await open<IntakeDBO>('intake');
    trackedDayBox = await open<TrackedDayDBO>('tracked');
    final activityBox = await open<UserActivityDBO>('activity');
    final recipeBox = await open<RecipeDBO>('recipe');
    final customMealBox = await open<MealDBO>('custom_meal');
    final weightLogBox = await open<WeightLogDBO>('weight');
    final templateBox = await open<CustomActivityTemplateDBO>('template');
    final favouriteBox = await open<FavouriteMealDBO>('favourite');
    userBox = await open<UserDBO>('user');
    boxes = [
      userBox,
      appConfigBox,
      profileConfigBox,
      intakeBox,
      trackedDayBox,
      activityBox,
      recipeBox,
      customMealBox,
      weightLogBox,
      templateBox,
      favouriteBox,
    ];
    provider = FakeHiveDBProvider(
      appConfigBox: appConfigBox,
      configBox: profileConfigBox,
      intakeBox: intakeBox,
      trackedDayBox: trackedDayBox,
      userActivityBox: activityBox,
      recipeBox: recipeBox,
      customMealBox: customMealBox,
      weightLogBox: weightLogBox,
      customActivityTemplateBox: templateBox,
      favouriteMealBox: favouriteBox,
      userBox: userBox,
    );
    config = ConfigDataSource(provider);
    await config.initializeConfig();

    final activities = UserActivityRepository(UserActivityDataSource(provider));
    final intakes = IntakeRepository(IntakeDataSource(provider));
    final trackedDays = TrackedDayRepository(TrackedDayDataSource(provider));
    final recipes = RecipeRepository(RecipeDataSource(provider));
    final weightLog = WeightLogRepository(WeightLogDataSource(provider));
    final templates = CustomActivityTemplateRepository(
      CustomActivityTemplateDataSource(provider),
    );
    final configRepository = ConfigRepository(config);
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
      pickFile: () async =>
          _PickedFile('backup.zip', File('${tempDir.path}/backup.zip').uri),
    );

    await UserDataSource(provider).saveUserData(
      UserDBO(
        birthday: DateTime(1990, 6, 15),
        heightCM: 175,
        weightKG: 62,
        gender: UserGenderDBO.male,
        goal: UserWeightGoalDBO.maintainWeight,
        pal: UserPALDBO.active,
      ),
    );
    kcalGoal = GetKcalGoalUsecase(
      UserRepository(UserDataSource(provider)),
      configRepository,
      activities,
    );
    macroGoal = GetMacroGoalUsecase(configRepository);
    settingsBloc = SettingsBloc(
      GetConfigUsecase(configRepository),
      AddConfigUsecase(configRepository),
      AddTrackedDayUsecase(trackedDays),
      kcalGoal,
      macroGoal,
      _UnusedSearchCache(),
      GetTrackedDayUsecase(trackedDays),
      _UnusedSetDayBoundary(),
    );
    exportImportBloc = ExportImportBloc(
      exporter,
      importer,
      _UnusedImportMealsCsv(),
      _UnusedImportRecipesCsv(),
      _UnusedSampleCsv(),
      _UnusedSampleJson(),
      _UnusedImportMealsJson(),
      _UnusedImportRecipesJson(),
      settingsBloc,
    );
  });

  tearDown(() async {
    await exportImportBloc.close();
    await settingsBloc.close();
    PathProviderPlatform.instance = originalPathProvider;
    for (final box in boxes) {
      await box.deleteFromDisk();
    }
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  void writeArchive(Archive archive) => File(
    '${tempDir.path}/backup.zip',
  ).writeAsBytesSync(ZipEncoder().encode(archive));

  /// A bundle with empty required entries plus [extra].
  void writeZip(Map<String, String> extra) {
    final archive = Archive();
    final entries = {
      ExportImportBloc.userActivityJsonFileName: '[]',
      ExportImportBloc.userIntakeJsonFileName: '[]',
      ExportImportBloc.trackedDayJsonFileName: '[]',
      ...extra,
    };
    entries.forEach((name, content) {
      final bytes = utf8.encode(content);
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    });
    writeArchive(archive);
  }

  Future<bool> importJson() => importer.importData(
    ExportImportBloc.userActivityJsonFileName,
    ExportImportBloc.userIntakeJsonFileName,
    ExportImportBloc.trackedDayJsonFileName,
    ExportImportBloc.recipeJsonFileName,
    ExportImportBloc.weightLogJsonFileName,
    ExportImportBloc.customActivityTemplateJsonFileName,
    goalSettingsJsonFileName: ExportImportBloc.goalSettingsJsonFileName,
  );

  Future<void> setCustomGoals() async {
    await config.setConfigKcalAdjustment(250);
    await config.setConfigFixedKcalGoal(1900);
    await config.setConfigEnergyEquation('mifflinStJeor');
    await config.setConfigCarbGoalPct(0.5);
    await config.setConfigProteinGoalPct(0.25);
    await config.setConfigFatGoalPct(0.25);
    await config.setConfigMealKcalSharesPct({
      'breakfast': 20,
      'lunch': 40,
      'dinner': 30,
      'snack': 10,
    });
    await config.setConfigDailyWaterGoalMl(3100);
    await config.setConfigUserNutrientGoals({'iron': 30, 'sugars': 0});
    await config.setConfigWeekdayKcalTargets({2: 2100, 7: 1900});
  }

  Future<Map<String, Object?>> goals() async {
    final c = await config.getConfig();
    return {
      'kcalAdjustment': c.userKcalAdjustment,
      'fixedKcalGoal': c.userFixedKcalGoal,
      'energyEquation': c.energyEquation,
      'carbGoalPct': c.userCarbGoalPct,
      'proteinGoalPct': c.userProteinGoalPct,
      'fatGoalPct': c.userFatGoalPct,
      'mealKcalSharesPct': c.mealKcalSharesPct,
      'dailyWaterGoalMl': c.dailyWaterGoalMl,
      'nutrientGoals': c.userNutrientGoals,
      'weekdayKcalTargets': c.weekdayKcalTargets,
    };
  }

  test('the per-meal targets switch is a device-wide view toggle: it is not '
      'in the backup, and a restore leaves it as it is (#1642)', () async {
    await setCustomGoals();
    await config.setConfigShowMealKcalTargets(false);

    final exported = GoalSettingsBackup.fromConfigDBO(await config.getConfig());
    expect(exported.toJson().keys, isNot(contains('showMealKcalTargets')));

    writeZip({
      ExportImportBloc.goalSettingsJsonFileName: jsonEncode(_goalsJson()),
    });
    expect(await importJson(), isTrue);

    final restored = await config.getConfig();
    expect(restored.mealKcalSharesPct!['breakfast'], 25);
    expect(restored.showMealKcalTargets, isFalse);
  });

  test('a JSON export carries the goal settings, and importing it after a '
      'profile reset restores them', () async {
    await setCustomGoals();
    final before = await goals();
    final archive = await exporter.assembleArchive(
      format: ExportFormat.json,
      userActivityJsonFileName: ExportImportBloc.userActivityJsonFileName,
      userIntakeJsonFileName: ExportImportBloc.userIntakeJsonFileName,
      trackedDayJsonFileName: ExportImportBloc.trackedDayJsonFileName,
      recipeJsonFileName: ExportImportBloc.recipeJsonFileName,
      weightLogJsonFileName: ExportImportBloc.weightLogJsonFileName,
      customActivityTemplateJsonFileName:
          ExportImportBloc.customActivityTemplateJsonFileName,
      goalSettingsJsonFileName: ExportImportBloc.goalSettingsJsonFileName,
    );
    expect(
      archive.findFile(ExportImportBloc.goalSettingsJsonFileName),
      isNotNull,
    );
    writeArchive(archive);

    // What Settings -> Reset profile data leaves: the profile's config box
    // emptied, the device-wide one kept.
    await profileConfigBox.clear();
    await config.initializeConfig();
    await config.setConfigAppTheme(AppThemeDBO.dark);
    expect((await goals())['kcalAdjustment'], isNull);

    expect(await importJson(), isTrue);

    expect(await goals(), before);
    expect(
      (await config.getConfig()).selectedAppTheme,
      AppThemeDBO.dark,
      reason: 'device-wide preferences are not in the backup',
    );
  });

  test('a CSV export carries no goal settings', () async {
    await setCustomGoals();
    final archive = await exporter.assembleArchive(
      format: ExportFormat.csv,
      userActivityJsonFileName: ExportImportBloc.userActivityJsonFileName,
      userIntakeJsonFileName: ExportImportBloc.userIntakeJsonFileName,
      trackedDayJsonFileName: ExportImportBloc.trackedDayJsonFileName,
      recipeJsonFileName: ExportImportBloc.recipeJsonFileName,
      weightLogJsonFileName: ExportImportBloc.weightLogJsonFileName,
      customActivityTemplateJsonFileName:
          ExportImportBloc.customActivityTemplateJsonFileName,
      goalSettingsJsonFileName: ExportImportBloc.goalSettingsJsonFileName,
    );

    expect(archive.findFile(ExportImportBloc.goalSettingsJsonFileName), isNull);
  });

  group('extra meals (#1562)', () {
    IntakeDBO logged(String id, {String? extraMeal}) => IntakeDBO(
      id: id,
      unit: 'g',
      amount: 100,
      type: IntakeTypeDBO.snack,
      meal: MealDBO.fromMealEntity(MealEntity.empty()),
      dateTime: DateTime(2026, 12, 24, 10),
      extraMeal: extraMeal,
    );

    Future<Archive> export(ExportFormat format) => exporter.assembleArchive(
      format: format,
      userActivityJsonFileName: ExportImportBloc.userActivityJsonFileName,
      userIntakeJsonFileName: ExportImportBloc.userIntakeJsonFileName,
      trackedDayJsonFileName: ExportImportBloc.trackedDayJsonFileName,
      recipeJsonFileName: ExportImportBloc.recipeJsonFileName,
      weightLogJsonFileName: ExportImportBloc.weightLogJsonFileName,
      customActivityTemplateJsonFileName:
          ExportImportBloc.customActivityTemplateJsonFileName,
      goalSettingsJsonFileName: ExportImportBloc.goalSettingsJsonFileName,
    );

    Map<String, String?> mealById() => {
      for (final intake in intakeBox.values) intake.id: intake.extraMeal,
    };

    test('a JSON backup restores the list and the entries, also those of a '
        'meal that is off the list', () async {
      await config.setConfigMeals(mealsWith(['Second breakfast', 'Supper']));
      await intakeBox.addAll([
        logged('listed', extraMeal: 'Supper'),
        logged('removed', extraMeal: 'Brunch'),
        logged('snack'),
      ]);
      writeArchive(await export(ExportFormat.json));
      await intakeBox.clear();
      await profileConfigBox.clear();
      await config.initializeConfig();

      expect(await importJson(), isTrue);
      expect(await importJson(), isTrue);

      expect(mealById(), {
        'listed': 'Supper',
        'removed': 'Brunch',
        'snack': null,
      });
      expect((await config.getConfig()).extraMeals, [
        'Second breakfast',
        'Supper',
      ]);
    });

    group('order and names', () {
      final usual = mealsWith([]);
      final early = IntakeTypeEntity.extra('Second breakfast');
      final supper = IntakeTypeEntity.extra('Supper');
      final ordered = [usual.first, early, ...usual.skip(1), supper];

      Future<List<IntakeTypeEntity>> meals() async =>
          ConfigEntity.fromConfigDBO(await config.getConfig()).meals;

      Future<void> startFresh() async {
        await intakeBox.clear();
        await profileConfigBox.clear();
        await config.initializeConfig();
      }

      test('a fresh profile gets the order of the backup', () async {
        await config.setConfigMeals(ordered);
        await intakeBox.add(logged('early', extraMeal: 'Second breakfast'));
        writeArchive(await export(ExportFormat.json));
        await startFresh();

        expect(await importJson(), isTrue);
        expect(await importJson(), isTrue);

        expect(await meals(), ordered);
        expect(mealById(), {'early': 'Second breakfast'});
      });

      test('a profile with meals of its own keeps their order and gets the '
          'others in their place', () async {
        await config.setConfigMeals(ordered);
        writeArchive(await export(ExportFormat.json));
        await startFresh();
        final tea = IntakeTypeEntity.extra('Tea');
        await config.setConfigMeals([
          supper,
          ...usual.take(2),
          tea,
          ...usual.skip(2),
        ]);

        expect(await importJson(), isTrue);

        expect(await meals(), [
          supper,
          usual.first,
          early,
          usual[1],
          tea,
          ...usual.skip(2),
        ]);
      });

      test('a CSV backup has no order: the meals on the device stay as they '
          'are', () async {
        await config.setConfigMeals(ordered);
        await intakeBox.add(logged('early', extraMeal: 'Second breakfast'));
        writeArchive(await export(ExportFormat.csv));
        await intakeBox.clear();
        expect(await importer.importDataCsv(), isTrue);
        expect(await meals(), ordered);

        await startFresh();
        expect(await importer.importDataCsv(), isTrue);
        expect(await meals(), usual);
        expect(mealById(), {'early': 'Second breakfast'});
      });

      test('a backup from before a rename brings the old name back, without '
          'a second copy of the entry', () async {
        await config.setConfigMeals(ordered);
        await intakeBox.add(logged('late', extraMeal: 'Supper'));
        writeArchive(await export(ExportFormat.json));
        await config.setConfigMeals(
          [...ordered.take(5), IntakeTypeEntity.extra('Night')],
          renames: {'supper': 'Night'},
        );
        await intakeBox.clear();
        await intakeBox.add(logged('late', extraMeal: 'Night'));

        expect(await importJson(), isTrue);

        expect(mealById(), {'late': 'Supper'});
        expect(intakeBox.length, 1);
        expect((await config.getConfig()).extraMeals, [
          'Second breakfast',
          'Night',
          'Supper',
        ]);
      });

      test('an order that fits other meals is completed', () async {
        writeZip({
          ExportImportBloc.goalSettingsJsonFileName: jsonEncode({
            ..._goalsJson(),
            'extraMeals': ['Supper', 'Second breakfast'],
            'mealOrder': [
              'breakfast',
              'extra:Second  Breakfast',
              'extra:gone',
              'elevenses',
              'dinner',
            ],
          }),
        });

        expect(await importJson(), isTrue);

        expect(await meals(), ordered);
      });

      test('the backup mentions the order only when there is one', () async {
        Future<Map<String, dynamic>> exported() async =>
            jsonDecode(
                  utf8.decode(
                    (await export(ExportFormat.json))
                            .findFile(
                              ExportImportBloc.goalSettingsJsonFileName,
                            )!
                            .content
                        as List<int>,
                  ),
                )
                as Map<String, dynamic>;

        await config.setConfigMeals(mealsWith(['Supper']));
        expect(await exported(), isNot(contains('mealOrder')));

        await config.setConfigMeals(ordered);
        expect((await exported())['mealOrder'], [
          'breakfast',
          'extra:second breakfast',
          'lunch',
          'dinner',
          'snack',
          'extra:supper',
        ]);
      });

      for (final bad in <Object>[
        'lunch',
        [1],
        {'lunch': 1},
      ]) {
        test('an order that is not a list of names ($bad) rejects the zip '
            'before anything changes', () async {
          await config.setConfigMeals(ordered);
          writeZip({
            ExportImportBloc.userIntakeJsonFileName: jsonEncode([
              logged('new').toJson(),
            ]),
            ExportImportBloc.goalSettingsJsonFileName: jsonEncode({
              ..._goalsJson(),
              'extraMeals': ['Tea'],
              'mealOrder': bad,
            }),
          });

          await expectLater(importJson(), throwsA(isA<ExportImportFailure>()));

          expect(intakeBox.isEmpty, isTrue);
          expect(await meals(), ordered);
        });
      }
    });

    test('a CSV backup restores the entries in their meals', () async {
      await config.setConfigMeals(mealsWith(['Supper']));
      await intakeBox.addAll([
        logged('listed', extraMeal: 'Supper'),
        logged('snack'),
      ]);
      writeArchive(await export(ExportFormat.csv));
      await intakeBox.clear();

      expect(await importer.importDataCsv(), isTrue);

      expect(mealById(), {'listed': 'Supper', 'snack': null});
    });

    for (final format in ExportFormat.values) {
      test('a ${format.name} backup that went through an older build leaves '
          'the entries in their meals', () async {
        await intakeBox.addAll([
          logged('supper', extraMeal: 'Supper'),
          logged('snack'),
        ]);
        // An older build reads the rows without the name and exports them so.
        final onOlderBuild = [logged('supper'), logged('snack')];
        final onDevice = intakeBox.values.toList();
        await intakeBox.clear();
        await intakeBox.addAll(onOlderBuild);
        writeArchive(await export(format));
        await intakeBox.clear();
        await intakeBox.addAll([
          for (final intake in onDevice)
            logged(intake.id, extraMeal: intake.extraMeal),
        ]);

        final imported = switch (format) {
          ExportFormat.json => await importJson(),
          ExportFormat.csv => await importer.importDataCsv(),
        };

        expect(imported, isTrue);
        expect(mealById(), {'supper': 'Supper', 'snack': null});
      });
    }

    test('without extra meals the backup does not mention them', () async {
      await intakeBox.add(logged('snack'));
      final archive = await export(ExportFormat.json);

      for (final name in [
        ExportImportBloc.userIntakeJsonFileName,
        ExportImportBloc.goalSettingsJsonFileName,
      ]) {
        final content = archive.findFile(name)!.content as List<int>;
        expect(utf8.decode(content), isNot(contains('extraMeal')));
      }
    });

    test(
      'a restore adds to the list on the device and removes nothing',
      () async {
        await config.setConfigMeals(mealsWith(['Brunch', 'Supper']));
        writeZip({
          ExportImportBloc.goalSettingsJsonFileName: jsonEncode(_goalsJson()),
        });
        expect(await importJson(), isTrue);
        expect((await config.getConfig()).extraMeals, ['Brunch', 'Supper']);

        writeZip({
          ExportImportBloc.goalSettingsJsonFileName: jsonEncode({
            ..._goalsJson(),
            'extraMeals': ['supper', ' ', 'Pre-workout'],
          }),
        });
        expect(await importJson(), isTrue);
        expect((await config.getConfig()).extraMeals, [
          'Brunch',
          'Supper',
          'Pre-workout',
        ]);
      },
    );

    for (final bad in <Object>[
      'Supper',
      [1, 2],
      {'name': 'Supper'},
    ]) {
      test('a list that is not one of names ($bad) rejects the zip before '
          'anything changes', () async {
        await config.setConfigMeals(mealsWith(['Brunch']));
        final before = await goals();
        writeZip({
          ExportImportBloc.userIntakeJsonFileName: jsonEncode([
            logged('new').toJson(),
          ]),
          ExportImportBloc.goalSettingsJsonFileName: jsonEncode({
            ..._goalsJson(),
            'extraMeals': bad,
          }),
        });

        await expectLater(importJson(), throwsA(isA<ExportImportFailure>()));

        expect(intakeBox.isEmpty, isTrue);
        expect(await goals(), before);
        expect((await config.getConfig()).extraMeals, ['Brunch']);
      });
    }
  });

  test('an archive from before #1363, without goal settings, imports as '
      'before and leaves the device goals alone', () async {
    await setCustomGoals();
    final before = await goals();
    writeZip({});

    expect(await importJson(), isTrue);

    expect(await goals(), before);
  });

  test(
    'a null goal in the archive puts that goal back to the default',
    () async {
      await setCustomGoals();
      writeZip({
        ExportImportBloc.goalSettingsJsonFileName: jsonEncode({
          ..._goalsJson(),
          'carbGoalPct': null,
          'proteinGoalPct': null,
          'fatGoalPct': null,
          'dailyWaterGoalMl': null,
        }),
      });

      await importJson();

      final restored = await goals();
      expect(restored['kcalAdjustment'], -300);
      expect(restored['fixedKcalGoal'], 1750);
      expect(restored['carbGoalPct'], isNull);
      expect(restored['proteinGoalPct'], isNull);
      expect(restored['fatGoalPct'], isNull);
      expect(restored['dailyWaterGoalMl'], isNull);
    },
  );

  // #671: a backup written before the fixed goal existed has no key for it.
  // Like any other missing key it restores the default, which is the
  // calculated goal, and the offset it does carry applies again.
  test(
    'goal settings without a fixed goal restore the calculated goal',
    () async {
      await setCustomGoals();
      writeZip({
        ExportImportBloc.goalSettingsJsonFileName: jsonEncode(
          {..._goalsJson()}..remove('fixedKcalGoal'),
        ),
      });

      expect(await importJson(), isTrue);

      final restored = await goals();
      expect(restored['fixedKcalGoal'], isNull);
      expect(restored['kcalAdjustment'], -300);
      expect(
        await kcalGoal.getKcalGoal(),
        isNot(1900),
        reason: 'the fixed goal set before the import no longer applies',
      );
    },
  );

  test('a restored fixed goal is the daily goal', () async {
    // Without the weekday targets: today may be a day that has one.
    writeZip({
      ExportImportBloc.goalSettingsJsonFileName: jsonEncode(
        _goalsJson()..remove('weekdayKcalTargets'),
      ),
    });

    expect(await importJson(), isTrue);

    expect(await kcalGoal.getKcalGoal(), 1750);
  });

  // #1316: the nutrient goals new days start with travel in the file too.
  group('nutrient goals', () {
    Future<Object?> importNutrientGoals(Map<String, dynamic> file) async {
      await setCustomGoals();
      writeZip({ExportImportBloc.goalSettingsJsonFileName: jsonEncode(file)});
      expect(await importJson(), isTrue);
      return (await goals())['nutrientGoals'];
    }

    test('replace the device ones', () async {
      expect(await importNutrientGoals(_goalsJson()), {
        'iron': 30.0,
        'fibre': 40.0,
      });
    });

    test('a null puts them back to the defaults', () async {
      expect(
        await importNutrientGoals({..._goalsJson(), 'nutrientGoals': null}),
        isNull,
      );
    });

    test('a file without them, from a build before #1316, puts them back '
        'to the defaults like any missing key', () async {
      expect(
        await importNutrientGoals(_goalsJson()..remove('nutrientGoals')),
        isNull,
      );
    });

    test(
      'keep a goal of 0 and ignore a nutrient this build does not know',
      () async {
        expect(
          await importNutrientGoals({
            ..._goalsJson(),
            'nutrientGoals': {'sugars': 0, 'zinc': 11},
          }),
          {'sugars': 0.0},
        );
      },
    );

    test('an export carries the stored goals', () async {
      await setCustomGoals();
      expect(
        GoalSettingsBackup.fromConfigDBO(
          await config.getConfig(),
        ).toJson()['nutrientGoals'],
        {'iron': 30.0, 'sugars': 0.0},
      );
    });

    test('cleared goals come back as cleared, not as never saved', () async {
      await setCustomGoals();
      await config.setConfigUserNutrientGoals({});
      final exported = GoalSettingsBackup.fromConfigDBO(
        await config.getConfig(),
      ).toJson();
      expect(exported['nutrientGoals'], isEmpty);

      expect(await importNutrientGoals(exported), isEmpty);
    });

    test('an export of no goals writes null', () async {
      expect(
        GoalSettingsBackup.fromConfigDBO(
          ConfigDBO.empty(),
        ).toJson()['nutrientGoals'],
        isNull,
      );
    });
  });

  test('a backup from before the weekday targets (#749) imports, and puts '
      'them back to the default like any missing goal', () async {
    await setCustomGoals();
    writeZip({
      ExportImportBloc.goalSettingsJsonFileName: jsonEncode(
        _goalsJson()..remove('weekdayKcalTargets'),
      ),
    });

    expect(await importJson(), isTrue);

    final restored = await goals();
    expect(restored['kcalAdjustment'], -300);
    expect(restored['weekdayKcalTargets'], isNull);
  });

  test('goal settings from a newer format are skipped and the rest of the '
      'archive still imports', () async {
    await setCustomGoals();
    final before = await goals();
    writeZip({
      ExportImportBloc.goalSettingsJsonFileName: jsonEncode({
        ..._goalsJson(),
        'version': GoalSettingsBackup.formatVersion + 1,
      }),
    });

    expect(await importJson(), isTrue);

    expect(await goals(), before);
  });

  group('invalid goal settings reject the archive before anything is '
      'written', () {
    Matcher wrongFormat() => throwsA(
      isA<ExportImportFailure>().having(
        (f) => f.reason,
        'reason',
        ExportImportFailureReason.unreadableOrWrongFormat,
      ),
    );

    String snapshot() => jsonEncode({
      'appConfig': appConfigBox.toMap().map(
        (k, v) => MapEntry('$k', v.toJson()),
      ),
      'profileConfig': profileConfigBox.toMap().map(
        (k, v) => MapEntry('$k', v.toJson()),
      ),
      'intakes': intakeBox.values.map((i) => i.toJson()).toList(),
      'trackedDays': trackedDayBox.values.map((d) => d.toJson()).toList(),
    });

    final cases = <String, String>{
      'not JSON': '{"version": 1,',
      'not an object': '[]',
      'no version': jsonEncode({..._goalsJson()}..remove('version')),
      'kcal adjustment is text': jsonEncode({
        ..._goalsJson(),
        'kcalAdjustment': '-300',
      }),
      'kcal adjustment out of range': jsonEncode({
        ..._goalsJson(),
        'kcalAdjustment': 5000,
      }),
      'fixed goal is text': jsonEncode({
        ..._goalsJson(),
        'fixedKcalGoal': '1750',
      }),
      'fixed goal below the range': jsonEncode({
        ..._goalsJson(),
        'fixedKcalGoal': 0,
      }),
      'fixed goal above the range': jsonEncode({
        ..._goalsJson(),
        'fixedKcalGoal': 20000,
      }),
      'macro split given in percent': jsonEncode({
        ..._goalsJson(),
        'carbGoalPct': 40,
        'proteinGoalPct': 30,
        'fatGoalPct': 30,
      }),
      'macro split not adding up': jsonEncode({
        ..._goalsJson(),
        'carbGoalPct': 0.2,
      }),
      'macro split missing one macro': jsonEncode({
        ..._goalsJson(),
        'fatGoalPct': null,
      }),
      'meal shares missing a meal': jsonEncode({
        ..._goalsJson(),
        'mealKcalSharesPct': {'breakfast': 50, 'lunch': 50},
      }),
      'meal shares not adding up': jsonEncode({
        ..._goalsJson(),
        'mealKcalSharesPct': {
          'breakfast': 10,
          'lunch': 10,
          'dinner': 10,
          'snack': 10,
        },
      }),
      'water goal out of range': jsonEncode({
        ..._goalsJson(),
        'dailyWaterGoalMl': 50,
      }),
      'water goal not a whole number': jsonEncode({
        ..._goalsJson(),
        'dailyWaterGoalMl': 2600.5,
      }),
      'gram macro goals out of range (#642)': jsonEncode({
        ..._goalsJson(),
        'macroGoalsInGrams': true,
        'carbGoalGrams': 20,
        'proteinGoalGrams': 120,
        'fatGoalGrams': 5000,
      }),
      'gram mode without gram goals (#642)': jsonEncode({
        ..._goalsJson(),
        'macroGoalsInGrams': true,
      }),
      'nutrient goals not an object': jsonEncode({
        ..._goalsJson(),
        'nutrientGoals': [30],
      }),
      'nutrient goal is text': jsonEncode({
        ..._goalsJson(),
        'nutrientGoals': {'iron': '30'},
      }),
      'nutrient goal negative': jsonEncode({
        ..._goalsJson(),
        'nutrientGoals': {'iron': -1},
      }),
      'weekday targets not an object': jsonEncode({
        ..._goalsJson(),
        'weekdayKcalTargets': [2400],
      }),
      'weekday target for an eighth day': jsonEncode({
        ..._goalsJson(),
        'weekdayKcalTargets': {'8': 2400},
      }),
      'weekday target under a day name': jsonEncode({
        ..._goalsJson(),
        'weekdayKcalTargets': {'monday': 2400},
      }),
      'weekday target out of range': jsonEncode({
        ..._goalsJson(),
        'weekdayKcalTargets': {'1': 2400, '2': 100},
      }),
      'weekday target not a whole number': jsonEncode({
        ..._goalsJson(),
        'weekdayKcalTargets': {'1': 2400.5},
      }),
    };
    final intake = jsonEncode([
      {
        'id': 'meal-a',
        'unit': 'g',
        'amount': 100.0,
        'type': 'breakfast',
        'dateTime': '2026-10-01T08:00:00.000',
        'meal': {
          'name': 'Porridge',
          'mealQuantity': '100',
          'mealUnit': 'g',
          'source': 'custom',
          'nutriments': {
            'energyKcal100': 120.0,
            'carbohydrates100': 20.0,
            'fat100': 2.0,
            'proteins100': 4.0,
            'sugars100': 1.0,
            'saturatedFat100': 0.5,
            'fiber100': 3.0,
          },
        },
      },
    ]);

    test('the same archive with valid goal settings imports, so each case '
        'below fails on its goal settings alone', () async {
      writeZip({
        ExportImportBloc.userIntakeJsonFileName: intake,
        ExportImportBloc.goalSettingsJsonFileName: jsonEncode(_goalsJson()),
      });

      expect(await importJson(), isTrue);
      expect(intakeBox.length, 1);
      expect((await goals())['dailyWaterGoalMl'], 2600);
    });

    cases.forEach((name, content) {
      test(name, () async {
        await setCustomGoals();
        final before = snapshot();
        writeZip({
          ExportImportBloc.userIntakeJsonFileName: intake,
          ExportImportBloc.goalSettingsJsonFileName: content,
        });

        await expectLater(importJson(), wrongFormat());

        expect(snapshot(), before);
      });
    });
  });

  group('GoalSettingsBackup.fromJson', () {
    // A zip's JSON cannot spell NaN, but the parser is the gate either way.
    for (final bad in [double.nan, double.infinity, double.negativeInfinity]) {
      test('rejects a non-finite kcal adjustment ($bad)', () {
        expect(
          () => GoalSettingsBackup.fromJson({
            ..._goalsJson(),
            'kcalAdjustment': bad,
          }),
          throwsFormatException,
        );
      });

      test('rejects a non-finite fixed goal ($bad)', () {
        expect(
          () => GoalSettingsBackup.fromJson({
            ..._goalsJson(),
            'fixedKcalGoal': bad,
          }),
          throwsFormatException,
        );
      });

      test('rejects a non-finite macro ($bad)', () {
        expect(
          () =>
              GoalSettingsBackup.fromJson({..._goalsJson(), 'fatGoalPct': bad}),
          throwsFormatException,
        );
      });
    }
  });

  group("after an import, today's tracked day follows the restored goals, "
      'as Home does', () {
    late DateTime today;

    setUp(() {
      final now = DateTime.now();
      today = DateTime(now.year, now.month, now.day);
    });

    Future<ExportImportState> runImport() {
      final done = exportImportBloc.stream.firstWhere(
        (s) => s is ExportImportSuccess || s is ExportImportError,
      );
      exportImportBloc.add(const ImportDataEvent());
      return done;
    }

    Future<void> expectTodayMatchesHome() async {
      final row = trackedDayBox.get(today.toParsedDay())!;
      final kcal = await kcalGoal.getKcalGoal();
      expect(row.calorieGoal, kcal);
      expect(row.carbsGoal, await macroGoal.getCarbsGoal(kcal));
      expect(row.fatGoal, await macroGoal.getFatsGoal(kcal));
      expect(row.proteinGoal, await macroGoal.getProteinsGoal(kcal));
    }

    TrackedDayDBO staleToday() => TrackedDayDBO(
      day: today,
      calorieGoal: 2744,
      caloriesTracked: 640,
      carbsGoal: 343,
      fatGoal: 91,
      proteinGoal: 137,
    );

    group('nutrient goals', () {
      Future<TrackedDayDBO> importOverIron12(Object? nutrientGoals) async {
        await config.setConfigUserNutrientGoals({'iron': 12, 'fibre': 35});
        await trackedDayBox.put(
          today.toParsedDay(),
          staleToday()
            ..ironGoal = 12
            ..fibreGoal = 35,
        );
        writeZip({
          ExportImportBloc.goalSettingsJsonFileName: jsonEncode({
            ..._goalsJson(),
            'nutrientGoals': nutrientGoals,
          }),
        });
        expect(await runImport(), isA<ExportImportSuccess>());
        return trackedDayBox.get(today.toParsedDay())!;
      }

      test('the restored ones replace those on the row, 0 included', () async {
        final row = await importOverIron12({'iron': 30, 'sugars': 0});

        expect(row.ironGoal, 30);
        expect(row.sugarsGoal, 0);
        expect(row.fibreGoal, isNull);
        expect(row.caloriesTracked, 640);
        await expectTodayMatchesHome();
        expect(await settingsBloc.getNutrientGoalsToEdit(today), {
          'iron': 30,
          'sugars': 0,
        });
      });

      test('cleared ones clear the row', () async {
        final row = await importOverIron12(<String, double>{});

        expect(row.ironGoal, isNull);
        expect(row.fibreGoal, isNull);
        expect(await settingsBloc.getNutrientGoalsToEdit(today), isEmpty);
      });

      test('a backup that never had any leaves the row alone', () async {
        final row = await importOverIron12(null);

        expect(row.ironGoal, 12);
        expect(row.fibreGoal, 35);
      });

      test('before the day boundary they go to the logical day, each to its '
          'own nutrient', () async {
        // 02:00 with days starting at 04:00: today is still the 3rd.
        DayBoundaryCalc.clock = () => DateTime(2026, 11, 4, 2);
        addTearDown(() => DayBoundaryCalc.clock = DateTime.now);
        await config.setConfigDayStartOffset(4, 0);
        final logicalDay = DateTime(2026, 11, 3);
        final calendarDay = DateTime(2026, 11, 4);
        for (final day in [logicalDay, calendarDay]) {
          await trackedDayBox.put(
            day.toParsedDay(),
            staleToday()
              ..day = day
              ..ironGoal = 12,
          );
        }
        // Ten different amounts, so no two can trade places unseen.
        writeZip({
          ExportImportBloc.goalSettingsJsonFileName: jsonEncode({
            ..._goalsJson(),
            'nutrientGoals': {
              'fibre': 1,
              'satFat': 2,
              'sugars': 3,
              'sodium': 4,
              'calcium': 5,
              'iron': 6,
              'potassium': 7,
              'vitaminD': 8,
              'vitaminB12': 9,
              'magnesium': 10,
            },
          }),
        });

        expect(await runImport(), isA<ExportImportSuccess>());

        final row = trackedDayBox.get(logicalDay.toParsedDay())!;
        expect(
          [
            row.fibreGoal,
            row.satFatGoal,
            row.sugarsGoal,
            row.sodiumGoal,
            row.calciumGoal,
            row.ironGoal,
            row.potassiumGoal,
            row.vitaminDGoal,
            row.vitaminB12Goal,
            row.magnesiumGoal,
          ],
          [1, 2, 3, 4, 5, 6, 7, 8, 9, 10],
        );
        expect(row.calorieGoal, await kcalGoal.getKcalGoal());
        final calendarRow = trackedDayBox.get(calendarDay.toParsedDay())!;
        expect(calendarRow.ironGoal, 12);
        expect(calendarRow.fibreGoal, isNull);
        expect(calendarRow.calorieGoal, 2744);
      });

      test('a row for another day keeps its own', () async {
        final yesterday = DateTime(today.year, today.month, today.day - 1);
        await trackedDayBox.put(
          yesterday.toParsedDay(),
          staleToday()
            ..day = yesterday
            ..ironGoal = 9,
        );

        await importOverIron12({'iron': 30});

        expect(trackedDayBox.get(yesterday.toParsedDay())!.ironGoal, 9);
      });
    });

    test('a device row for today is recomputed once the goal settings are '
        'restored', () async {
      await trackedDayBox.put(today.toParsedDay(), staleToday());
      writeZip({
        ExportImportBloc.goalSettingsJsonFileName: jsonEncode(_goalsJson()),
      });

      expect(await runImport(), isA<ExportImportSuccess>());

      expect((await goals())['kcalAdjustment'], -300);
      await expectTodayMatchesHome();
      expect(trackedDayBox.get(today.toParsedDay())!.caloriesTracked, 640);
    });

    test('a row for today carried in the backup, computed for the old '
        'profile, is recomputed for this one', () async {
      writeZip({
        ExportImportBloc.trackedDayJsonFileName: jsonEncode([
          staleToday().toJson(),
        ]),
        ExportImportBloc.goalSettingsJsonFileName: jsonEncode(_goalsJson()),
      });

      expect(await runImport(), isA<ExportImportSuccess>());

      await expectTodayMatchesHome();
      expect(trackedDayBox.get(today.toParsedDay())!.caloriesTracked, 640);
    });

    test('other days keep the goals they were logged with', () async {
      final yesterday = today.subtract(const Duration(days: 1));
      writeZip({
        ExportImportBloc.trackedDayJsonFileName: jsonEncode([
          TrackedDayDBO(
            day: yesterday,
            calorieGoal: 2744,
            caloriesTracked: 640,
          ).toJson(),
        ]),
        ExportImportBloc.goalSettingsJsonFileName: jsonEncode(_goalsJson()),
      });

      expect(await runImport(), isA<ExportImportSuccess>());

      expect(trackedDayBox.get(yesterday.toParsedDay())!.calorieGoal, 2744);
    });

    test(
      'with a 04:00 day boundary, an import at 02:00 refreshes the '
      'previous calendar date and leaves the new one alone (#1394)',
      () async {
        await config.setConfigDayStartOffsetHours(4);
        DayBoundaryCalc.clock = () => DateTime(2026, 3, 10, 2);
        addTearDown(() => DayBoundaryCalc.clock = DateTime.now);
        final logicalDay = DateTime(2026, 3, 9);
        final calendarDay = DateTime(2026, 3, 10);
        await trackedDayBox.put(
          logicalDay.toParsedDay(),
          TrackedDayDBO(
            day: logicalDay,
            calorieGoal: 2744,
            caloriesTracked: 640,
            carbsGoal: 343,
            fatGoal: 91,
            proteinGoal: 137,
          ),
        );
        await trackedDayBox.put(
          calendarDay.toParsedDay(),
          TrackedDayDBO(
            day: calendarDay,
            calorieGoal: 2744,
            caloriesTracked: 0,
          ),
        );
        writeZip({
          ExportImportBloc.goalSettingsJsonFileName: jsonEncode(_goalsJson()),
        });

        expect(await runImport(), isA<ExportImportSuccess>());

        final kcal = await kcalGoal.getKcalGoal();
        final logicalRow = trackedDayBox.get(logicalDay.toParsedDay())!;
        expect(logicalRow.calorieGoal, kcal);
        expect(logicalRow.calorieGoal, isNot(2744));
        expect(logicalRow.proteinGoal, await macroGoal.getProteinsGoal(kcal));
        expect(trackedDayBox.get(calendarDay.toParsedDay())!.calorieGoal, 2744);
      },
    );

    test('a day logged ahead follows the weekday target the backup '
        'restores (#749)', () async {
      final ahead = today.add(const Duration(days: 9));
      final label = DateTime.utc(ahead.year, ahead.month, ahead.day);
      await trackedDayBox.put(
        label.toParsedDay(),
        TrackedDayDBO(day: label, calorieGoal: 2744, caloriesTracked: 640),
      );
      writeZip({
        ExportImportBloc.goalSettingsJsonFileName: jsonEncode({
          ..._goalsJson(),
          'weekdayKcalTargets': {'${label.weekday}': 2350},
        }),
      });

      expect(await runImport(), isA<ExportImportSuccess>());

      final row = trackedDayBox.get(label.toParsedDay())!;
      expect(row.calorieGoal, 2350);
      expect(row.caloriesTracked, 640);
    });

    test("a rejected archive leaves today's row alone", () async {
      await trackedDayBox.put(today.toParsedDay(), staleToday());
      writeZip({ExportImportBloc.goalSettingsJsonFileName: '[]'});

      expect(await runImport(), isA<ExportImportError>());

      expect(trackedDayBox.get(today.toParsedDay())!.calorieGoal, 2744);
    });
  });

  group('energy equation (#1311)', () {
    late DateTime today;
    late DateTime yesterday;

    setUp(() {
      final now = DateTime.now();
      today = DateTime(now.year, now.month, now.day);
      yesterday = DateTime(now.year, now.month, now.day - 1);
    });

    Future<double> todayAfter(EnergyEquationEntity equation) async {
      await settingsBloc.setEnergyEquation(equation);
      await settingsBloc.updateTrackedDay(
        await settingsBloc.getCurrentLogicalDay(),
      );
      return trackedDayBox.get(today.toParsedDay())!.calorieGoal;
    }

    test("switching rewrites today's goal and macros, switching back "
        'restores them, and past days are left alone', () async {
      await trackedDayBox.put(
        yesterday.toParsedDay(),
        TrackedDayDBO(day: yesterday, calorieGoal: 2744, caloriesTracked: 640),
      );
      final user = await UserRepository(UserDataSource(provider)).getUserData();
      final iom = TDEECalc.getTDEEKcalIOM2005(user);
      // 10×62 + 6.25×175 − 5×age + 5, × 1.8 for Active.
      final mifflin = (1718.75 - 5 * user.age) * 1.8;

      expect(await todayAfter(EnergyEquationEntity.iom2005), iom);
      final before = trackedDayBox.get(today.toParsedDay())!.toJson();

      expect(
        await todayAfter(EnergyEquationEntity.mifflinStJeor),
        closeTo(mifflin, 0.001),
      );
      final row = trackedDayBox.get(today.toParsedDay())!;
      expect(row.carbsGoal, closeTo(mifflin * 0.6 / 4, 0.001));

      expect(await todayAfter(EnergyEquationEntity.iom2005), iom);
      expect(trackedDayBox.get(today.toParsedDay())!.toJson(), before);
      expect(trackedDayBox.get(yesterday.toParsedDay())!.calorieGoal, 2744);
    });

    test('a profile calculates with IOM 2005 again after a reset', () async {
      await config.setConfigEnergyEquation('mifflinStJeor');
      await profileConfigBox.clear();
      expect((await config.getConfig()).energyEquation, isNull);
      await config.initializeConfig();
      expect((await config.getConfig()).energyEquation, isNull);
    });

    test('a backup from a build without the setting restores IOM 2005, the '
        'equation its goals were calculated with', () async {
      await config.setConfigEnergyEquation('mifflinStJeor');
      writeZip({
        ExportImportBloc.goalSettingsJsonFileName: jsonEncode(_goalsJson()),
      });

      expect(await importJson(), isTrue);

      final restored = await goals();
      expect(restored['kcalAdjustment'], -300);
      expect(restored['energyEquation'], isNull);
    });

    for (final bad in ['', 'nasem2023', 1, true, <String>[]]) {
      test('an unknown equation ($bad) rejects the archive before anything '
          'is written', () async {
        await setCustomGoals();
        final before = await goals();
        writeZip({
          ExportImportBloc.goalSettingsJsonFileName: jsonEncode({
            ..._goalsJson(),
            'energyEquation': bad,
          }),
        });

        await expectLater(importJson(), throwsA(isA<ExportImportFailure>()));

        expect(await goals(), before);
      });
    }

    test('an unknown stored name is exported as null', () {
      final stored = ConfigDBO.empty()..energyEquation = 'nasem2023';
      final json = GoalSettingsBackup.fromConfigDBO(stored).toJson();
      expect(json['energyEquation'], isNull);
      expect(GoalSettingsBackup.fromJson(json), isNotNull);
    });
  });

  group('GoalSettingsBackup.fromConfigDBO', () {
    test('writes a corrupt stored value as null, so its own export is never '
        'rejected on import', () {
      final stored = ConfigDBO.empty()
        ..userKcalAdjustment = 200
        ..userFixedKcalGoal = 30
        ..userCarbGoalPct = 0.6
        ..userProteinGoalPct = 0.6
        ..userFatGoalPct = 0.6
        ..mealKcalSharesPct = {'breakfast': 100}
        ..dailyWaterGoalMl = 20
        ..weekdayKcalTargets = {0: 2000, 1: 2400, 2: 3};

      final backup = GoalSettingsBackup.fromConfigDBO(stored);
      final reread = GoalSettingsBackup.fromJson(
        jsonDecode(jsonEncode(backup.toJson())),
      );

      expect(reread!.kcalAdjustment, 200);
      expect(reread.fixedKcalGoal, isNull);
      expect(reread.carbGoalPct, isNull);
      expect(reread.proteinGoalPct, isNull);
      expect(reread.fatGoalPct, isNull);
      expect(reread.mealKcalSharesPct, isNull);
      expect(reread.dailyWaterGoalMl, isNull);
      expect(reread.weekdayKcalTargets, {1: 2400});
    });

    test('writes a non-finite stored kcal adjustment or macro as null, so '
        'the backup still encodes', () {
      for (final bad in [double.nan, double.infinity]) {
        final kcalStored = ConfigDBO.empty()..userKcalAdjustment = bad;
        final fixedStored = ConfigDBO.empty()..userFixedKcalGoal = bad;
        final macroStored = ConfigDBO.empty()
          ..userCarbGoalPct = bad
          ..userProteinGoalPct = 0.3
          ..userFatGoalPct = 0.3;

        final kcalBackup = GoalSettingsBackup.fromConfigDBO(kcalStored);
        final macroBackup = GoalSettingsBackup.fromConfigDBO(macroStored);

        final fixedBackup = GoalSettingsBackup.fromConfigDBO(fixedStored);
        expect(kcalBackup.kcalAdjustment, isNull, reason: '$bad');
        expect(fixedBackup.fixedKcalGoal, isNull, reason: '$bad');
        expect(() => jsonEncode(fixedBackup.toJson()), returnsNormally);
        expect(macroBackup.carbGoalPct, isNull, reason: '$bad');
        expect(macroBackup.proteinGoalPct, isNull, reason: '$bad');
        expect(macroBackup.fatGoalPct, isNull, reason: '$bad');
        expect(() => jsonEncode(kcalBackup.toJson()), returnsNormally);
        expect(() => jsonEncode(macroBackup.toJson()), returnsNormally);
      }
    });

    test('carries only the per-profile goals', () {
      final stored = ConfigDBO.empty()
        ..selectedLocale = 'de'
        ..usesKilojoules = true
        ..healthImportEnabled = true;

      expect(GoalSettingsBackup.fromConfigDBO(stored).toJson().keys, {
        'version',
        'kcalAdjustment',
        'fixedKcalGoal',
        'energyEquation',
        'carbGoalPct',
        'proteinGoalPct',
        'fatGoalPct',
        'mealKcalSharesPct',
        'dailyWaterGoalMl',
        'macroGoalsInGrams',
        'carbGoalGrams',
        'proteinGoalGrams',
        'fatGoalGrams',
        'nutrientGoals',
        'weekdayKcalTargets',
      });
    });
  });

  test('gram macro goals travel in a JSON export and are restored after a '
      'profile reset (#642)', () async {
    await setCustomGoals();
    await config.setConfigMacroGoalGrams(20, 120, 140);
    final archive = await exporter.assembleArchive(
      format: ExportFormat.json,
      userActivityJsonFileName: ExportImportBloc.userActivityJsonFileName,
      userIntakeJsonFileName: ExportImportBloc.userIntakeJsonFileName,
      trackedDayJsonFileName: ExportImportBloc.trackedDayJsonFileName,
      recipeJsonFileName: ExportImportBloc.recipeJsonFileName,
      weightLogJsonFileName: ExportImportBloc.weightLogJsonFileName,
      customActivityTemplateJsonFileName:
          ExportImportBloc.customActivityTemplateJsonFileName,
      goalSettingsJsonFileName: ExportImportBloc.goalSettingsJsonFileName,
    );
    writeArchive(archive);
    await profileConfigBox.clear();
    await config.initializeConfig();
    expect(await macroGoal.getCarbsGoal(2000), 300);

    expect(await importJson(), isTrue);

    expect(await macroGoal.getCarbsGoal(2000), 20);
    expect(await macroGoal.getProteinsGoal(2000), 120);
    expect(await macroGoal.getFatsGoal(2000), 140);
    // The split kept beside them comes back too.
    expect((await config.getConfig()).userCarbGoalPct, 0.5);
  });

  test('a backup without gram goals turns them off, like any goal the file '
      'leaves out (#642)', () async {
    await config.setConfigMacroGoalGrams(20, 120, 140);
    writeZip({
      ExportImportBloc.goalSettingsJsonFileName: jsonEncode(_goalsJson()),
    });

    expect(await importJson(), isTrue);

    final restored = await config.getConfig();
    expect(restored.userMacroGoalsInGrams, isNull);
    expect(restored.userCarbGoalGrams, isNull);
    expect(await macroGoal.getCarbsGoal(2000), 2000 * 0.4 / 4);
  });
}
