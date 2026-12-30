import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/custom_activity_template_data_source.dart';
import 'package:opennutritracker/core/data/data_source/custom_activity_template_dbo.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/favourite_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/recipe_data_source.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/data_source/user_data_source.dart';
import 'package:opennutritracker/core/data/data_source/weight_log_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/favourite_meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_nutriments_dbo.dart';
import 'package:opennutritracker/core/data/dbo/physical_activity_dbo.dart';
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
import 'package:opennutritracker/core/domain/entity/energy_equation_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/compute_recipe_nutrition_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/save_recipe_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/set_day_boundary_usecase.dart';
import 'package:opennutritracker/core/utils/csv_data_exporter.dart';
import 'package:opennutritracker/core/utils/csv_recipe_importer.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/tracked_day_reconciler.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipes_bloc.dart';
import 'package:opennutritracker/features/settings/domain/export_import_failure.dart';
import 'package:opennutritracker/features/settings/domain/usecase/download_sample_csv_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/download_sample_json_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/export_data_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_data_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_meals_csv_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_meals_json_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_recipes_csv_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_recipes_json_usecase.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/custom_meals_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/export_import_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import '../fixture/physical_activity_entity_fixtures.dart';
import '../helpers/fake_hive_db_provider.dart';
import '../helpers/fake_reload_blocs.dart';
import '../helpers/hive_test_setup.dart';
import '../helpers/picked_file.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.root);
  final String root;

  @override
  Future<String?> getApplicationDocumentsPath() async => root;
}

/// Hands every importer [picked], or a dismissed picker when it is null.
class _FakePicker extends FilePickerPlatform with MockPlatformInterfaceMixin {
  File? picked;

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    final file = picked;
    return file == null ? null : PickedFile('picked', file.uri);
  }
}

/// A full disk, or anything else that makes a write throw.
class _Disk {
  /// How many more writes of each kind succeed; a missing kind never fails.
  final left = <String, int>{};

  void write(String kind) {
    final n = left[kind];
    if (n == null) return;
    if (n == 0) throw FileSystemException('No space left on device', kind);
    left[kind] = n - 1;
  }
}

class _CustomMeals extends CustomMealDataSource {
  _CustomMeals(super.db, this.disk);
  final _Disk disk;

  @override
  Future<void> saveCustomMeal(MealDBO mealDBO, {MealDBO? previous}) {
    disk.write('customMeal');
    return super.saveCustomMeal(mealDBO, previous: previous);
  }

  @override
  Future<void> restoreCustomMeal(MealDBO mealDBO) {
    disk.write('customMeal');
    return super.restoreCustomMeal(mealDBO);
  }
}

class _Recipes extends RecipeDataSource {
  _Recipes(super.db, this.disk);
  final _Disk disk;

  @override
  Future<void> saveRecipe(RecipeDBO recipe) {
    disk.write('recipe');
    return super.saveRecipe(recipe);
  }
}

class _Intakes extends IntakeRepository {
  _Intakes(super.dataSource, this.disk);
  final _Disk disk;

  @override
  Future<void> addIntake(IntakeEntity intakeEntity) async {
    disk.write('intake');
    await super.addIntake(intakeEntity);
  }
}

class _TrackedDays extends TrackedDayRepository {
  _TrackedDays(super.dataSource, this.disk);
  final _Disk disk;

  @override
  Future<void> addAllTrackedDays(List<TrackedDayDBO> trackedDaysDBO) async {
    disk.write('trackedDays');
    await super.addAllTrackedDays(trackedDaysDBO);
  }
}

class _Config extends ConfigRepository {
  _Config(super.dataSource, this.disk);
  final _Disk disk;

  @override
  Future<void> setConfigGoalSettings({
    required double? kcalAdjustment,
    required double? fixedKcalGoal,
    required EnergyEquationEntity? energyEquation,
    required double? carbGoalPct,
    required double? proteinGoalPct,
    required double? fatGoalPct,
    required Map<String, int>? mealKcalSharesPct,
    required int? dailyWaterGoalMl,
    required bool? macroGoalsInGrams,
    required double? carbGoalGrams,
    required double? proteinGoalGrams,
    required double? fatGoalGrams,
    required Map<String, double>? nutrientGoals,
    required Map<int, int>? weekdayKcalTargets,
    required bool? weekdayKcalTargetsPaused,
    required Map<String, int?>? dateKcalTargets,
  }) async {
    disk.write('goalSettings');
    await super.setConfigGoalSettings(
      kcalAdjustment: kcalAdjustment,
      fixedKcalGoal: fixedKcalGoal,
      energyEquation: energyEquation,
      carbGoalPct: carbGoalPct,
      proteinGoalPct: proteinGoalPct,
      fatGoalPct: fatGoalPct,
      mealKcalSharesPct: mealKcalSharesPct,
      dailyWaterGoalMl: dailyWaterGoalMl,
      macroGoalsInGrams: macroGoalsInGrams,
      carbGoalGrams: carbGoalGrams,
      proteinGoalGrams: proteinGoalGrams,
      fatGoalGrams: fatGoalGrams,
      nutrientGoals: nutrientGoals,
      weekdayKcalTargets: weekdayKcalTargets,
      weekdayKcalTargetsPaused: weekdayKcalTargetsPaused,
      dateKcalTargets: dateKcalTargets,
    );
  }
}

class _KcalGoal extends GetKcalGoalUsecase {
  _KcalGoal(super.users, super.config, super.activities, this.disk);
  final _Disk disk;

  @override
  Future<double> getKcalGoal({
    UserEntity? userEntity,
    double? totalKcalActivitiesParam,
    double? kcalUserAdjustment,
    DateTime? day,
    bool applySchedule = true,
  }) {
    disk.write('kcalGoal');
    return super.getKcalGoal(
      userEntity: userEntity,
      totalKcalActivitiesParam: totalKcalActivitiesParam,
      kcalUserAdjustment: kcalUserAdjustment,
      day: day,
      applySchedule: applySchedule,
    );
  }
}

class _Settings extends SettingsBloc {
  _Settings(
    this.reloads,
    super.getConfig,
    super.addConfig,
    super.addTrackedDay,
    super.kcalGoal,
    super.macroGoal,
    super.searchCache,
    super.getTrackedDay,
    super.setDayBoundary,
  );
  final List<String> reloads;

  @override
  void add(SettingsEvent event) => reloads.add('${event.runtimeType}');
}

class _RecipesBloc extends Fake implements RecipesBloc {
  _RecipesBloc(this.reloads);
  final List<String> reloads;

  @override
  void add(RecipesEvent event) => reloads.add('${event.runtimeType}');
}

class _CustomMealsBloc extends Fake implements CustomMealsBloc {
  _CustomMealsBloc(this.reloads);
  final List<String> reloads;

  @override
  void add(CustomMealsEvent event) => reloads.add('${event.runtimeType}');
}

class _ProfileBloc extends Fake implements ProfileBloc {
  _ProfileBloc(this.reloads);
  final List<String> reloads;

  @override
  void add(ProfileEvent event) => reloads.add('${event.runtimeType}');
}

class _UnusedExport extends Fake implements ExportDataUsecase {}

class _UnusedSampleCsv extends Fake implements DownloadSampleCsvUsecase {}

class _UnusedSampleJson extends Fake implements DownloadSampleJsonUsecase {}

class _UnusedSearchCache extends Fake implements RemoteSearchCacheDataSource {}

class _UnusedSetDayBoundary extends Fake implements SetDayBoundaryUsecase {}

/// The screens that keep what they loaded and list entries, recipes or
/// saved meals.
const _entryScreens = [
  'LoadItemsEvent',
  'LoadDiaryYearEvent',
  'RefreshCalendarDayEvent',
  'RefreshTrendsEvent',
  'LoadRecipesEvent',
  'LoadCustomMealsEvent',
];

/// A full restore can also replace the goal settings and the user.
const _allScreens = [..._entryScreens, 'LoadSettingsEvent', 'LoadProfileEvent'];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late PathProviderPlatform originalPathProvider;
  late FilePickerPlatform? originalPicker;
  late _FakePicker picker;
  late _Disk disk;
  late List<Box<dynamic>> boxes;
  late Box<IntakeDBO> intakeBox;
  late Box<TrackedDayDBO> trackedDayBox;
  late Box<UserActivityDBO> activityBox;
  late Box<MealDBO> customMealBox;
  late Box<RecipeDBO> recipeBox;
  late FakeHiveDBProvider db;
  late ConfigDataSource config;

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final noon = DateTime(now.year, now.month, now.day, 12);

  setUpAll(() {
    Hive.init('.');
    registerHiveAdaptersOnce();
  });

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('import_stopped_test');
    originalPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    try {
      originalPicker = FilePickerPlatform.instance;
    } catch (_) {
      originalPicker = null;
    }
    FilePickerPlatform.instance = picker = _FakePicker();
    disk = _Disk();

    final tag = DateTime.now().microsecondsSinceEpoch;
    boxes = [];
    Future<Box<T>> open<T>(String name) async {
      final box = await Hive.openBox<T>('import_stopped_${name}_$tag');
      boxes.add(box);
      return box;
    }

    db = FakeHiveDBProvider(
      appConfigBox: await open<ConfigDBO>('app_config'),
      configBox: await open<ConfigDBO>('profile_config'),
      intakeBox: intakeBox = await open<IntakeDBO>('intake'),
      trackedDayBox: trackedDayBox = await open<TrackedDayDBO>('tracked'),
      userActivityBox: activityBox = await open<UserActivityDBO>('activity'),
      userBox: await open<UserDBO>('user'),
      recipeBox: recipeBox = await open<RecipeDBO>('recipe'),
      customMealBox: customMealBox = await open<MealDBO>('custom_meal'),
      weightLogBox: await open<WeightLogDBO>('weight'),
      customActivityTemplateBox: await open<CustomActivityTemplateDBO>(
        'template',
      ),
      favouriteMealBox: await open<FavouriteMealDBO>('favourite'),
    );
    config = ConfigDataSource(db);
    await config.initializeConfig();
    await config.setConfigTrackedDaysOffsetMinutes(0);
    await UserDataSource(db).saveUserData(
      UserDBO(
        birthday: DateTime(1990, 6, 15),
        heightCM: 175,
        weightKG: 62,
        gender: UserGenderDBO.male,
        goal: UserWeightGoalDBO.maintainWeight,
        pal: UserPALDBO.active,
      ),
    );
  });

  tearDown(() async {
    await locator.reset();
    PathProviderPlatform.instance = originalPathProvider;
    if (originalPicker case final original?) {
      FilePickerPlatform.instance = original;
    }
    for (final box in boxes) {
      await box.deleteFromDisk();
    }
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  /// The bloc as the locator builds it, over the boxes above. Nothing
  /// listens to it as a dialog would, so whatever reloads the screens here
  /// also does so once the dialog is closed.
  (ExportImportBloc, List<String>) openBloc() {
    final log = <String>[];
    final configRepository = _Config(config, disk);
    final activities = UserActivityRepository(UserActivityDataSource(db));
    final intakes = _Intakes(IntakeDataSource(db), disk);
    final trackedDays = _TrackedDays(TrackedDayDataSource(db), disk);
    final customMeals = _CustomMeals(db, disk);
    final recipeSource = _Recipes(db, disk);
    final recipes = RecipeRepository(recipeSource);
    final users = UserRepository(UserDataSource(db));
    final kcalGoal = _KcalGoal(users, configRepository, activities, disk);
    final macroGoal = GetMacroGoalUsecase(configRepository);
    final saveRecipe = SaveRecipeUseCase(
      recipes,
      ComputeRecipeNutritionUseCase(),
    );
    final settings = _Settings(
      log,
      GetConfigUsecase(configRepository),
      AddConfigUsecase(configRepository),
      AddTrackedDayUsecase(trackedDays),
      kcalGoal,
      macroGoal,
      _UnusedSearchCache(),
      GetTrackedDayUsecase(trackedDays),
      _UnusedSetDayBoundary(),
    );
    ReloadRecorder(log)
      ..register()
      ..registerHome();
    locator
      ..registerSingleton<RecipesBloc>(_RecipesBloc(log))
      ..registerSingleton<CustomMealsBloc>(_CustomMealsBloc(log))
      ..registerSingleton<ProfileBloc>(_ProfileBloc(log))
      ..registerSingleton<SettingsBloc>(settings);

    final bloc = ExportImportBloc(
      _UnusedExport(),
      ImportDataUsecase(
        activities,
        intakes,
        trackedDays,
        recipes,
        WeightLogRepository(WeightLogDataSource(db)),
        CustomActivityTemplateRepository(CustomActivityTemplateDataSource(db)),
        configRepository,
        FavouriteMealRepository(
          FavouriteMealDataSource(db),
          customMeals,
          recipeSource,
        ),
        userRepository: users,
        customMealDataSource: customMeals,
        restoreTrackedDays:
            (
              write, {
              required importedDayKeys,
              required importedActivities,
              required keyedByOffsetMinutes,
            }) => restoreTrackedDays(
              db,
              config,
              write: write,
              importedDayKeys: importedDayKeys,
              importedActivities: importedActivities,
              keyedByOffsetMinutes: keyedByOffsetMinutes,
            ),
      ),
      ImportMealsCsvUsecase(customMeals),
      ImportRecipesCsvUsecase(saveRecipe),
      _UnusedSampleCsv(),
      _UnusedSampleJson(),
      ImportMealsJsonUsecase(
        AddIntakeUsecase(intakes),
        AddTrackedDayUsecase(trackedDays),
        kcalGoal,
        macroGoal,
        customMeals,
        GetConfigUsecase(configRepository),
      ),
      ImportRecipesJsonUsecase(saveRecipe),
      settings,
    );
    addTearDown(bloc.close);
    addTearDown(settings.close);
    return (bloc, log);
  }

  /// Runs [event] to its end state, and hands back the reloads it caused.
  Future<(ExportImportState, List<String>)> run(ExportImportEvent event) async {
    final (bloc, log) = openBloc();
    final ended = bloc.stream
        .firstWhere((state) => state is! ExportImportLoadingState)
        .timeout(const Duration(seconds: 5));
    bloc.add(event);
    final state = await ended;
    // Whatever the handler still does after its last state.
    await pumpEventQueue();
    return (state, log);
  }

  void pick(String content) =>
      picker.picked = File('${tempDir.path}/picked')
        ..writeAsStringSync(content);

  IntakeDBO porridge({DateTime? at}) => IntakeDBO(
    id: 'porridge',
    unit: 'g',
    amount: 200,
    type: IntakeTypeDBO.breakfast,
    dateTime: at ?? noon,
    meal: MealDBO(
      code: null,
      name: 'Porridge',
      brands: null,
      thumbnailImageUrl: null,
      mainImageUrl: null,
      url: null,
      mealQuantity: '100',
      mealUnit: 'g',
      servingQuantity: null,
      servingUnit: 'g',
      servingSize: null,
      source: MealSourceDBO.custom,
      nutriments: MealNutrimentsDBO(
        energyKcal100: 120,
        carbohydrates100: 20,
        fat100: 2,
        proteins100: 4,
        sugars100: 1,
        saturatedFat100: 0.5,
        fiber100: 3,
      ),
    ),
  );

  UserActivityDBO ride({DateTime? at}) => UserActivityDBO(
    'ride',
    30,
    150,
    at ?? noon,
    PhysicalActivityDBO.fromPhysicalActivityEntity(
      PhysicalActivityFixtures.moderateBicycling,
    ),
  );

  TrackedDayDBO row({double tracked = 0, double goal = 2000, DateTime? on}) =>
      TrackedDayDBO(
        day: on ?? today,
        calorieGoal: goal,
        caloriesTracked: tracked,
        carbsGoal: 250,
        carbsTracked: 0,
        fatGoal: 70,
        fatTracked: 0,
        proteinGoal: 100,
        proteinTracked: 0,
      );

  /// Picks a backup with one entry, one activity and their day's row: today,
  /// or the day of [at].
  void pickBackup(
    ExportFormat format, {
    List<ArchiveFile> more = const [],
    DateTime? at,
  }) {
    final on = at == null ? today : DateTime(at.year, at.month, at.day);
    final days = [row(tracked: 240, goal: 2150, on: on)];
    final entries = format == ExportFormat.json
        ? {
            'user_activity.json': jsonEncode([ride(at: at)]),
            'user_intake.json': jsonEncode([porridge(at: at)]),
            'user_tracked_day.json': jsonEncode(days),
          }
        : {
            'user_activity.csv': CsvDataExporter.userActivitiesToCsv([
              ride(at: at),
            ]),
            'user_intake.csv': CsvDataExporter.intakesToCsv([porridge(at: at)]),
            'user_tracked_day.csv': CsvDataExporter.trackedDaysToCsv(days),
          };
    final archive = Archive();
    entries.forEach((name, content) {
      final bytes = utf8.encode(content);
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    });
    more.forEach(archive.addFile);
    picker.picked = File('${tempDir.path}/picked')
      ..writeAsBytesSync(ZipEncoder().encode(archive));
  }

  /// Home adds up today's entries, the Diary reads today's row.
  void expectHomeAndDiaryAgree() {
    final listed = intakeBox.values.map(IntakeEntity.fromIntakeDBO);
    final stored = trackedDayBox.get(today.toParsedDay());
    expect(stored, isNotNull, reason: 'the Diary has no row for today');
    expect(
      stored!.caloriesTracked,
      listed.fold<double>(0, (sum, i) => sum + i.totalKcal),
    );
    expect(
      stored.carbsTracked,
      listed.fold<double>(0, (sum, i) => sum + i.totalCarbsGram),
    );
  }

  const mealsCsv =
      'name,kcal_per_100g,carbs_per_100g,fat_per_100g,protein_per_100g\n'
      'Apple,52,14,0.2,0.3\n'
      'Pear,57,15,0.1,0.4\n';
  final mealsJson = jsonEncode([
    {'name': 'Apple', 'kcal': 95, 'protein': 0.5, 'carbs': 25, 'fat': 0.3},
    {'name': 'Pear', 'kcal': 101, 'protein': 0.6, 'carbs': 27, 'fat': 0.2},
  ]);
  final recipesCsv =
      '${CsvRecipeImporter.sampleCsv()}'
      'Toast,,1,,,Bread,,100,g,250,48,3,8,,,\n';
  final recipesJson = jsonEncode([
    for (final name in ['Cake', 'Toast'])
      {
        'name': name,
        'ingredients': [
          {
            'name': 'Flour',
            'amount': 200,
            'unit': 'g',
            'kcalPer100': 340,
            'carbsPer100': 70,
            'proteinPer100': 10,
            'fatPer100': 1,
          },
        ],
      },
  ]);

  final foodImports =
      <
        String,
        ({
          ExportImportEvent event,
          String file,
          String failing,
          Box<dynamic> Function() box,
        })
      >{
        'meals CSV': (
          event: ImportMealsCsvEvent(),
          file: mealsCsv,
          failing: 'customMeal',
          box: () => customMealBox,
        ),
        'meals JSON': (
          event: ImportMealsJsonEvent(),
          file: mealsJson,
          failing: 'intake',
          box: () => intakeBox,
        ),
        'recipes CSV': (
          event: ImportRecipesCsvEvent(),
          file: recipesCsv,
          failing: 'recipe',
          box: () => recipeBox,
        ),
        'recipes JSON': (
          event: ImportRecipesJsonEvent(),
          file: recipesJson,
          failing: 'recipe',
          box: () => recipeBox,
        ),
      };

  const incomplete = ExportImportError(
    ExportImportFailureReason.importIncomplete,
  );

  for (final MapEntry(key: name, value: import) in foodImports.entries) {
    group(name, () {
      test('that fails after the first item reloads the screens and says it '
          'may have imported some', () async {
        pick(import.file);
        disk.left[import.failing] = 1;

        final (state, reloads) = await run(import.event);

        expect(import.box(), hasLength(1), reason: 'one item was stored');
        expect(reloads, unorderedEquals(_entryScreens));
        expect(state, incomplete);
      });

      test('that succeeds reloads each screen once', () async {
        pick(import.file);

        final (state, reloads) = await run(import.event);

        expect(import.box(), hasLength(2));
        expect(state, isNot(isA<ExportImportError>()));
        expect(reloads, unorderedEquals(_entryScreens));
      });

      test('with a dismissed picker reloads nothing', () async {
        final (state, reloads) = await run(import.event);

        expect(state, ExportImportInitial());
        expect(reloads, isEmpty);
      });

      test('of a file that cannot be read keeps its own message and reloads '
          'nothing', () async {
        picker.picked = File('${tempDir.path}/gone');

        final (state, reloads) = await run(import.event);

        expect(state, isNot(incomplete));
        expect(state, isNot(isA<ExportImportInitial>()));
        expect(import.box(), isEmpty);
        expect(reloads, isEmpty);
      });
    });
  }

  test('a meals JSON import that failed counts the entry it stored', () async {
    pick(mealsJson);
    disk.left['intake'] = 1;

    await run(ImportMealsJsonEvent());

    expect(intakeBox, hasLength(1));
    expectHomeAndDiaryAgree();
  });

  test('a meals JSON import that cannot create the day stores no entry the '
      'day does not count', () async {
    pick(mealsJson);
    disk.left['kcalGoal'] = 0;

    final (state, _) = await run(ImportMealsJsonEvent());

    expect(state, incomplete);
    expect(intakeBox, isEmpty);
    expect(trackedDayBox, isEmpty);
    expect(customMealBox, isEmpty);
  });

  for (final format in ExportFormat.values) {
    group('full restore as ${format.name}', () {
      test('that fails once the entries are stored reloads every screen, and '
          'the Diary counts what Home lists', () async {
        await trackedDayBox.put(today.toParsedDay(), row());
        pickBackup(format);
        disk.left['trackedDays'] = 0;

        final (state, reloads) = await run(ImportDataEvent(format: format));

        expect(intakeBox, hasLength(1));
        expect(activityBox, hasLength(1));
        expect(state, incomplete);
        expect(reloads, unorderedEquals(_allScreens));
        expectHomeAndDiaryAgree();
      });

      test('that failed can be run again without counting anything '
          'twice', () async {
        await trackedDayBox.put(today.toParsedDay(), row());
        pickBackup(format);
        disk.left['trackedDays'] = 0;
        await run(ImportDataEvent(format: format));
        await locator.reset();
        disk.left.clear();

        final (state, _) = await run(ImportDataEvent(format: format));

        expect(state, isA<ExportImportSuccess>());
        expect(intakeBox, hasLength(1));
        expect(activityBox, hasLength(1));
        expectHomeAndDiaryAgree();
      });

      test('that failed credits a stored activity to its past day once, '
          'also when it is run again', () async {
        final past = DateTime(2026, 6, 10, 12);
        final day = DateTime(2026, 6, 10);
        TrackedDayDBO stored() => trackedDayBox.get(day.toParsedDay())!;
        await trackedDayBox.put(day.toParsedDay(), row(on: day));
        pickBackup(format, at: past);
        disk.left['trackedDays'] = 0;

        await run(ImportDataEvent(format: format));

        expect(stored().calorieGoal, 2150);
        expect(stored().caloriesTracked, 240);

        await locator.reset();
        disk.left.clear();
        await run(ImportDataEvent(format: format));

        expect(stored().calorieGoal, 2150);
        expect(stored().caloriesTracked, 240);
      });

      test('that succeeds reloads each screen once', () async {
        pickBackup(format);

        final (state, reloads) = await run(ImportDataEvent(format: format));

        expect(state, isA<ExportImportSuccess>());
        expect(reloads, unorderedEquals(_allScreens));
        expectHomeAndDiaryAgree();
      });

      test('with a dismissed picker reloads nothing', () async {
        final (state, reloads) = await run(ImportDataEvent(format: format));

        expect(state, ExportImportInitial());
        expect(reloads, isEmpty);
      });

      test('of a file that is no backup reloads nothing', () async {
        pick('name,kcal\nApple,52\n');

        final (state, reloads) = await run(ImportDataEvent(format: format));

        expect(
          state,
          const ExportImportError(
            ExportImportFailureReason.unreadableOrWrongFormat,
          ),
        );
        expect(reloads, isEmpty);
      });
    });
  }

  test('a restore that cannot write the goal settings credits a stored '
      'activity to its day once, also when it is run again', () async {
    final day = DateTime(2026, 6, 10);
    TrackedDayDBO stored() => trackedDayBox.get(day.toParsedDay())!;
    await trackedDayBox.put(day.toParsedDay(), row(on: day));
    final goals = utf8.encode(jsonEncode({'version': 1, 'kcalAdjustment': 0}));
    pickBackup(
      ExportFormat.json,
      at: DateTime(2026, 6, 10, 12),
      more: [ArchiveFile('goal_settings.json', goals.length, goals)],
    );
    disk.left['goalSettings'] = 0;

    final (state, _) = await run(const ImportDataEvent());

    expect(state, incomplete);
    expect(stored().calorieGoal, 2150);
    expect(stored().caloriesTracked, 240);

    await locator.reset();
    disk.left.clear();
    await run(const ImportDataEvent());

    expect(stored().calorieGoal, 2150);
    expect(stored().caloriesTracked, 240);
  });

  test('a restore that fails after it wrote the goal settings brings '
      "today's row in line with them, as Home shows them", () async {
    final goals = utf8.encode(
      jsonEncode({
        'version': 1,
        'kcalAdjustment': 250.0,
        'carbGoalPct': 0.5,
        'proteinGoalPct': 0.25,
        'fatGoalPct': 0.25,
        'mealKcalSharesPct': {
          'breakfast': 20,
          'lunch': 40,
          'dinner': 30,
          'snack': 10,
        },
        'dailyWaterGoalMl': 3100,
        'nutrientGoals': {'iron': 30},
      }),
    );
    pickBackup(
      ExportFormat.json,
      more: [
        ArchiveFile('goal_settings.json', goals.length, goals),
        ArchiveFile('recipe_images/x.webp', 3, [1, 2, 3]),
      ],
    );
    // A folder where the photo belongs makes writing it fail.
    Directory(
      '${tempDir.path}/recipe_images/x.webp',
    ).createSync(recursive: true);

    final (state, reloads) = await run(const ImportDataEvent());

    expect(state, incomplete);
    expect(reloads, unorderedEquals(_allScreens));
    final configRepository = ConfigRepository(config);
    final kcal = await GetKcalGoalUsecase(
      UserRepository(UserDataSource(db)),
      configRepository,
      UserActivityRepository(UserActivityDataSource(db)),
    ).getKcalGoal();
    expect(trackedDayBox.get(today.toParsedDay())!.calorieGoal, kcal);
    expectHomeAndDiaryAgree();
  });
}
