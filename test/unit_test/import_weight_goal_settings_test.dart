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
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/utils/calc/calorie_goal_calc.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/settings/domain/export_import_failure.dart';
import 'package:opennutritracker/features/settings/domain/usecase/download_sample_csv_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/download_sample_json_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/export_data_usecase.dart';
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

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.root);

  final String root;

  @override
  Future<String?> getApplicationDocumentsPath() async => root;
}

/// Same shape as `import_goal_settings_test.dart`.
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

class _UnusedImportMealsCsv extends Fake implements ImportMealsCsvUsecase {}

class _UnusedImportRecipesCsv extends Fake implements ImportRecipesCsvUsecase {}

class _UnusedSampleCsv extends Fake implements DownloadSampleCsvUsecase {}

class _UnusedSampleJson extends Fake implements DownloadSampleJsonUsecase {}

class _UnusedImportMealsJson extends Fake implements ImportMealsJsonUsecase {}

class _UnusedImportRecipesJson extends Fake
    implements ImportRecipesJsonUsecase {}

class _UnusedAddUser extends Fake implements AddUserUsecase {}

class _UnusedAddTrackedDay extends Fake implements AddTrackedDayUsecase {}

/// Today's goals are covered by `import_goal_settings_test.dart`.
class _SettingsBloc extends Fake implements SettingsBloc {
  @override
  Future<DateTime> getCurrentLogicalDay() async => DateTime(2026, 10, 1);

  @override
  Future<void> updateTrackedDay(DateTime day) async {}

  @override
  Future<void> applyUserNutrientGoals(DateTime day) async {}

  @override
  Future<Map<int, int>> getWeekdayKcalTargets() async => const {};

  @override
  Future<void> updateDaysWithWeekdayTargets(Map<int, int> previous) async {}
}

/// The profile as onboarding saves it. It asks for the goal and the target
/// weight, but never for the weekly pace or the taper. The target is 3 kg
/// away, inside the range where the taper changes the goal.
UserDBO _onboardedUser({double? weeklyWeightGoalKg, bool taper = false}) =>
    UserDBO(
      birthday: DateTime(1990, 6, 15),
      heightCM: 175,
      weightKG: 80,
      gender: UserGenderDBO.male,
      goal: UserWeightGoalDBO.loseWeight,
      pal: UserPALDBO.active,
      targetWeightKg: 77,
      weeklyWeightGoalKg: weeklyWeightGoalKg,
      caloriesTaperEnabled: taper,
    );

/// A `goal_settings.json` from a build before #1395.
const _oldGoals = <String, dynamic>{
  'version': 1,
  'kcalAdjustment': -300.0,
  'carbGoalPct': null,
  'proteinGoalPct': null,
  'fatGoalPct': null,
  'mealKcalSharesPct': null,
  'dailyWaterGoalMl': 2600,
};

/// The weekly pace and the calorie taper are stored on the user, not in the
/// config, but change the kcal goal like the settings in the backup do. A
/// restore must bring them back too (#1395).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late PathProviderPlatform originalPathProvider;
  late List<Box<dynamic>> boxes;
  late Box<UserDBO> userBox;
  late Box<ConfigDBO> profileConfigBox;
  late Box<IntakeDBO> intakeBox;
  late ConfigDataSource config;
  late UserDataSource users;
  late ExportDataUsecase exporter;
  late ImportDataUsecase importer;
  late GetKcalGoalUsecase kcalGoal;
  late ProfileBloc profileBloc;
  late ExportImportBloc exportImportBloc;

  /// Runs while the picker is open.
  late Future<void> Function() whilePicking;

  setUpAll(() {
    Hive.init('.');
    registerHiveAdaptersOnce();
  });

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('import_weight_goals_test');
    originalPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    whilePicking = () async {};
    boxes = [];
    final tag = DateTime.now().microsecondsSinceEpoch;
    Future<Box<T>> open<T>(String name) async {
      final box = await Hive.openBox<T>('import_weight_goals_${name}_$tag');
      boxes.add(box);
      return box;
    }

    userBox = await open<UserDBO>('user');
    profileConfigBox = await open<ConfigDBO>('profile_config');
    intakeBox = await open<IntakeDBO>('intake');
    final provider = FakeHiveDBProvider(
      userBox: userBox,
      configBox: profileConfigBox,
      intakeBox: intakeBox,
      appConfigBox: await open<ConfigDBO>('app_config'),
      trackedDayBox: await open<TrackedDayDBO>('tracked'),
      userActivityBox: await open<UserActivityDBO>('activity'),
      recipeBox: await open<RecipeDBO>('recipe'),
      customMealBox: await open<MealDBO>('custom_meal'),
      weightLogBox: await open<WeightLogDBO>('weight'),
      customActivityTemplateBox: await open<CustomActivityTemplateDBO>(
        'template',
      ),
      favouriteMealBox: await open<FavouriteMealDBO>('favourite'),
    );
    config = ConfigDataSource(provider);
    await config.initializeConfig();
    users = UserDataSource(provider);

    final activities = UserActivityRepository(UserActivityDataSource(provider));
    final intakes = IntakeRepository(IntakeDataSource(provider));
    final trackedDays = TrackedDayRepository(TrackedDayDataSource(provider));
    final recipes = RecipeRepository(RecipeDataSource(provider));
    final weightLog = WeightLogRepository(WeightLogDataSource(provider));
    final templates = CustomActivityTemplateRepository(
      CustomActivityTemplateDataSource(provider),
    );
    final configRepository = ConfigRepository(config);
    final userRepository = UserRepository(users);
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
      userRepository: userRepository,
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
      userRepository: userRepository,
      pickFile: () async {
        await whilePicking();
        return _PickedFile(
          'backup.zip',
          File('${tempDir.path}/backup.zip').uri,
        );
      },
    );
    kcalGoal = GetKcalGoalUsecase(userRepository, configRepository, activities);
    profileBloc = ProfileBloc(
      GetUserUsecase(userRepository),
      _UnusedAddUser(),
      _UnusedAddTrackedDay(),
      GetConfigUsecase(configRepository),
      kcalGoal,
      GetMacroGoalUsecase(configRepository),
    );
    locator.registerSingleton<ProfileBloc>(profileBloc);
    exportImportBloc = ExportImportBloc(
      exporter,
      importer,
      _UnusedImportMealsCsv(),
      _UnusedImportRecipesCsv(),
      _UnusedSampleCsv(),
      _UnusedSampleJson(),
      _UnusedImportMealsJson(),
      _UnusedImportRecipesJson(),
      _SettingsBloc(),
    );
  });

  tearDown(() async {
    await exportImportBloc.close();
    await profileBloc.close();
    await locator.reset();
    PathProviderPlatform.instance = originalPathProvider;
    for (final box in boxes) {
      await box.deleteFromDisk();
    }
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  void writeArchive(Archive archive) => File(
    '${tempDir.path}/backup.zip',
  ).writeAsBytesSync(ZipEncoder().encode(archive));

  /// A bundle with one intake and [goalSettings] as its goal settings.
  void writeZip(String goalSettings) {
    final archive = Archive();
    final entries = {
      ExportImportBloc.userActivityJsonFileName: '[]',
      ExportImportBloc.userIntakeJsonFileName: _intake,
      ExportImportBloc.trackedDayJsonFileName: '[]',
      ExportImportBloc.goalSettingsJsonFileName: goalSettings,
    };
    entries.forEach((name, content) {
      final bytes = utf8.encode(content);
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    });
    writeArchive(archive);
  }

  Future<Archive> export() => exporter.assembleArchive(
    format: ExportFormat.json,
    userActivityJsonFileName: ExportImportBloc.userActivityJsonFileName,
    userIntakeJsonFileName: ExportImportBloc.userIntakeJsonFileName,
    trackedDayJsonFileName: ExportImportBloc.trackedDayJsonFileName,
    recipeJsonFileName: ExportImportBloc.recipeJsonFileName,
    weightLogJsonFileName: ExportImportBloc.weightLogJsonFileName,
    customActivityTemplateJsonFileName:
        ExportImportBloc.customActivityTemplateJsonFileName,
  );

  Map<String, dynamic> goalSettingsIn(Archive archive) =>
      jsonDecode(
            utf8.decode(
              archive
                      .findFile(ExportImportBloc.goalSettingsJsonFileName)!
                      .content
                  as List<int>,
            ),
          )
          as Map<String, dynamic>;

  Future<bool> importJson() => importer.importData(
    ExportImportBloc.userActivityJsonFileName,
    ExportImportBloc.userIntakeJsonFileName,
    ExportImportBloc.trackedDayJsonFileName,
    ExportImportBloc.recipeJsonFileName,
    ExportImportBloc.weightLogJsonFileName,
    ExportImportBloc.customActivityTemplateJsonFileName,
  );

  /// Settings → Reset profile data, then onboarding with the same body data.
  Future<void> resetAndOnboard() async {
    await userBox.clear();
    await profileConfigBox.clear();
    await config.initializeConfig();
    await users.saveUserData(_onboardedUser());
  }

  test('restoring a backup after a reset gives the kcal goal from before '
      'the reset', () async {
    await users.saveUserData(
      _onboardedUser(weeklyWeightGoalKg: -0.75, taper: true),
    );
    await config.setConfigKcalAdjustment(-100);
    final before = await kcalGoal.getKcalGoal();
    writeArchive(await export());

    await resetAndOnboard();
    expect(await kcalGoal.getKcalGoal(), isNot(before));

    expect(await importJson(), isTrue);

    final user = await users.getUserData();
    expect(user.weeklyWeightGoalKg, -0.75);
    expect(user.caloriesTaperEnabled, isTrue);
    expect(await kcalGoal.getKcalGoal(), before);
  });

  test('restoring changes only the pace and the taper of the user', () async {
    await users.saveUserData(
      _onboardedUser()
        ..weightKG = 91
        ..targetWeightKg = 70
        ..goal = UserWeightGoalDBO.gainWeight,
    );
    writeZip(
      jsonEncode({
        ..._oldGoals,
        'weeklyWeightGoalKg': 0.5,
        'caloriesTaperEnabled': true,
      }),
    );

    await importJson();

    final user = await users.getUserData();
    expect(user.weeklyWeightGoalKg, 0.5);
    expect(user.caloriesTaperEnabled, isTrue);
    expect(user.weightKG, 91);
    expect(user.targetWeightKg, 70);
    expect(user.goal, UserWeightGoalDBO.gainWeight);
    expect(user.birthday, DateTime(1990, 6, 15));
    expect(user.heightCM, 175);
    expect(user.gender, UserGenderDBO.male);
    expect(user.pal, UserPALDBO.active);
  });

  test('a backup of a profile without a pace or taper clears both', () async {
    await users.saveUserData(_onboardedUser());
    final archive = await export();
    expect(goalSettingsIn(archive), containsPair('weeklyWeightGoalKg', null));
    expect(
      goalSettingsIn(archive),
      containsPair('caloriesTaperEnabled', false),
    );
    writeArchive(archive);
    await users.saveUserData(
      _onboardedUser(weeklyWeightGoalKg: 1, taper: true),
    );

    expect(await importJson(), isTrue);

    final user = await users.getUserData();
    expect(user.weeklyWeightGoalKg, isNull);
    expect(user.caloriesTaperEnabled, isFalse);
  });

  test('a null taper restores the default, off', () async {
    await users.saveUserData(_onboardedUser(taper: true));
    writeZip(jsonEncode({..._oldGoals, 'caloriesTaperEnabled': null}));

    expect(await importJson(), isTrue);

    expect((await users.getUserData()).caloriesTaperEnabled, isFalse);
  });

  test('a backup from before the two keys existed leaves the pace and the '
      'taper on the device alone', () async {
    await users.saveUserData(
      _onboardedUser(weeklyWeightGoalKg: -0.5, taper: true),
    );
    writeZip(jsonEncode(_oldGoals));

    expect(await importJson(), isTrue);

    final user = await users.getUserData();
    expect(user.weeklyWeightGoalKg, -0.5);
    expect(user.caloriesTaperEnabled, isTrue);
    expect((await config.getConfig()).userKcalAdjustment, -300);
  });

  test('each of the two keys is restored on its own', () async {
    await users.saveUserData(
      _onboardedUser(weeklyWeightGoalKg: -0.5, taper: true),
    );
    writeZip(jsonEncode({..._oldGoals, 'weeklyWeightGoalKg': -1}));
    await importJson();
    expect((await users.getUserData()).weeklyWeightGoalKg, -1);
    expect((await users.getUserData()).caloriesTaperEnabled, isTrue);

    writeZip(jsonEncode({..._oldGoals, 'caloriesTaperEnabled': false}));
    await importJson();
    expect((await users.getUserData()).weeklyWeightGoalKg, -1);
    expect((await users.getUserData()).caloriesTaperEnabled, isFalse);
  });

  group('a value the app could not have stored rejects the archive before '
      'anything is written', () {
    final cases = <String, Map<String, Object?>>{
      'pace just above the range': {'weeklyWeightGoalKg': 1.01},
      'pace just below the range': {'weeklyWeightGoalKg': -1.01},
      'pace as text': {'weeklyWeightGoalKg': '-0.5'},
      'pace as a boolean': {'weeklyWeightGoalKg': true},
      'taper as text': {'caloriesTaperEnabled': 'true'},
      'taper as a number': {'caloriesTaperEnabled': 1},
    };
    cases.forEach((name, bad) {
      test(name, () async {
        await users.saveUserData(
          _onboardedUser(weeklyWeightGoalKg: -0.25, taper: true),
        );
        writeZip(jsonEncode({..._oldGoals, ...bad}));

        await expectLater(
          importJson(),
          throwsA(
            isA<ExportImportFailure>().having(
              (f) => f.reason,
              'reason',
              ExportImportFailureReason.unreadableOrWrongFormat,
            ),
          ),
        );

        final user = await users.getUserData();
        expect(user.weeklyWeightGoalKg, -0.25);
        expect(user.caloriesTaperEnabled, isTrue);
        expect((await config.getConfig()).userKcalAdjustment, isNull);
        expect(intakeBox, isEmpty);
      });
    });

    for (final edge in [-1.0, 1.0]) {
      test('while $edge, the end of the range, imports', () async {
        await users.saveUserData(_onboardedUser());
        writeZip(jsonEncode({..._oldGoals, 'weeklyWeightGoalKg': edge}));

        expect(await importJson(), isTrue);

        expect((await users.getUserData()).weeklyWeightGoalKg, edge);
      });
    }
  });

  // The nutrient goals (#1316) are in the same file but live in the config,
  // and a missing key means something else for them.
  group('together with nutrient goals', () {
    Future<Map<String, double>?> nutrientGoals() async =>
        (await config.getConfig()).userNutrientGoals;

    /// The device before the import, with goals of both kinds.
    Future<void> setDeviceGoals() async {
      await users.saveUserData(
        _onboardedUser(weeklyWeightGoalKg: -0.25, taper: true),
      );
      await config.setConfigUserNutrientGoals({'iron': 12});
    }

    test('an export and import after a reset restores both', () async {
      await users.saveUserData(
        _onboardedUser(weeklyWeightGoalKg: -0.75, taper: true),
      );
      await config.setConfigUserNutrientGoals({'iron': 30, 'sugars': 0});
      final archive = await export();
      expect(goalSettingsIn(archive).keys, {
        ..._oldGoals.keys,
        'energyEquation',
        // The gram macro goals (#642), written as null without gram goals.
        'macroGoalsInGrams',
        'carbGoalGrams',
        'proteinGoalGrams',
        'fatGoalGrams',
        'fixedKcalGoal',
        'weeklyWeightGoalKg',
        'caloriesTaperEnabled',
        'nutrientGoals',
        'weekdayKcalTargets',
      });
      writeArchive(archive);
      await resetAndOnboard();
      expect(await nutrientGoals(), isNull);

      expect(await importJson(), isTrue);

      final user = await users.getUserData();
      expect(user.weeklyWeightGoalKg, -0.75);
      expect(user.caloriesTaperEnabled, isTrue);
      expect(await nutrientGoals(), {'iron': 30.0, 'sugars': 0.0});
    });

    test('a file with only the nutrient goals keeps the pace and the '
        'taper', () async {
      await setDeviceGoals();
      writeZip(
        jsonEncode({
          ..._oldGoals,
          'nutrientGoals': {'iron': 30},
        }),
      );

      expect(await importJson(), isTrue);

      final user = await users.getUserData();
      expect(user.weeklyWeightGoalKg, -0.25);
      expect(user.caloriesTaperEnabled, isTrue);
      expect(await nutrientGoals(), {'iron': 30.0});
    });

    test('a file with neither keeps the pace and the taper, and puts the '
        'nutrient goals back to the defaults', () async {
      await setDeviceGoals();
      writeZip(jsonEncode(_oldGoals));

      expect(await importJson(), isTrue);

      final user = await users.getUserData();
      expect(user.weeklyWeightGoalKg, -0.25);
      expect(user.caloriesTaperEnabled, isTrue);
      expect(await nutrientGoals(), isNull);
    });

    final badValues = <String, Map<String, Object?>>{
      'nutrient goal': {
        'weeklyWeightGoalKg': -0.5,
        'nutrientGoals': {'iron': -1},
      },
      'pace': {
        'weeklyWeightGoalKg': 1.5,
        'nutrientGoals': {'iron': 30},
      },
    };
    badValues.forEach((name, goals) {
      test('a bad $name changes neither', () async {
        await setDeviceGoals();
        writeZip(
          jsonEncode({..._oldGoals, 'caloriesTaperEnabled': false, ...goals}),
        );

        await expectLater(importJson(), throwsA(isA<ExportImportFailure>()));

        final user = await users.getUserData();
        expect(user.weeklyWeightGoalKg, -0.25);
        expect(user.caloriesTaperEnabled, isTrue);
        expect(await nutrientGoals(), {'iron': 12.0});
      });
    });
  });

  test('without a user yet, the rest of the backup is restored and no user '
      'is made up', () async {
    writeZip(
      jsonEncode({
        ..._oldGoals,
        'weeklyWeightGoalKg': -0.5,
        'caloriesTaperEnabled': true,
      }),
    );

    expect(await importJson(), isTrue);

    expect(await users.hasUserData(), isFalse);
    expect(intakeBox, hasLength(1));
    expect((await config.getConfig()).userKcalAdjustment, -300);
  });

  test('an export without a user leaves the two keys out, so importing it '
      'does not clear them elsewhere', () async {
    final archive = await export();
    final goals = goalSettingsIn(archive);
    expect(goals, isNot(contains('weeklyWeightGoalKg')));
    expect(goals, isNot(contains('caloriesTaperEnabled')));
    writeArchive(archive);
    await users.saveUserData(
      _onboardedUser(weeklyWeightGoalKg: -0.5, taper: true),
    );

    expect(await importJson(), isTrue);

    final user = await users.getUserData();
    expect(user.weeklyWeightGoalKg, -0.5);
    expect(user.caloriesTaperEnabled, isTrue);
  });

  test('a corrupt stored pace is exported as none, so the backup still '
      'imports', () async {
    for (final bad in [double.nan, double.infinity, 4.0]) {
      await users.saveUserData(_onboardedUser(weeklyWeightGoalKg: bad));

      final archive = await export();

      expect(
        goalSettingsIn(archive),
        containsPair('weeklyWeightGoalKg', null),
        reason: '$bad',
      );
      writeArchive(archive);
      expect(await importJson(), isTrue, reason: '$bad');
    }
  });

  test('a profile switch while the picker is open leaves the other '
      "profile's pace and taper alone", () async {
    await users.saveUserData(_onboardedUser());
    writeZip(
      jsonEncode({
        ..._oldGoals,
        'weeklyWeightGoalKg': -0.5,
        'caloriesTaperEnabled': true,
      }),
    );
    whilePicking = () => withProfileSwitchLock(() async {});

    expect(await importJson(), isFalse);

    final user = await users.getUserData();
    expect(user.weeklyWeightGoalKg, isNull);
    expect(user.caloriesTaperEnabled, isFalse);
  });

  // The Profile page writes the whole user it loaded back on every edit, so
  // one loaded before the import would undo the restored pace and taper.
  // No dialog is open in these tests: it can be dismissed mid-import.
  group('the Profile page gets the restored user', () {
    Future<ProfileLoadedState> loadProfile(void Function() trigger) async {
      final loaded = profileBloc.stream
          .firstWhere((state) => state is ProfileLoadedState)
          .timeout(const Duration(seconds: 5));
      trigger();
      return await loaded as ProfileLoadedState;
    }

    Future<void> importsThenReloads(TypeMatcher<Object> endState) async {
      await users.saveUserData(_onboardedUser());
      final before = await loadProfile(
        () => profileBloc.add(LoadProfileEvent()),
      );
      expect(before.userEntity.weeklyWeightGoalKg, isNull);

      final ended = exportImportBloc.stream.firstWhere(
        (state) => state is! ExportImportLoadingState,
      );
      final after = await loadProfile(
        () => exportImportBloc.add(ImportDataEvent()),
      );

      expect(await ended, endState);
      expect(after.userEntity.weeklyWeightGoalKg, -0.5);
      expect(after.userEntity.caloriesTaperEnabled, isTrue);
    }

    final goals = jsonEncode({
      ..._oldGoals,
      'weeklyWeightGoalKg': -0.5,
      'caloriesTaperEnabled': true,
    });

    test('after an import', () async {
      writeZip(goals);

      await importsThenReloads(isA<ExportImportSuccess>());
    });

    test('after an import that failed once the goals were written', () async {
      writeZip(goals);
      final zip = File('${tempDir.path}/backup.zip');
      writeArchive(
        ZipDecoder().decodeBytes(zip.readAsBytesSync())
          ..addFile(ArchiveFile('recipe_images/x.webp', 3, [1, 2, 3])),
      );
      // A folder where the photo belongs makes writing it fail.
      Directory(
        '${tempDir.path}/recipe_images/x.webp',
      ).createSync(recursive: true);

      await importsThenReloads(isA<ExportImportError>());
    });
  });

  test('importing the same backup twice changes nothing more', () async {
    await users.saveUserData(_onboardedUser());
    writeZip(
      jsonEncode({
        ..._oldGoals,
        'weeklyWeightGoalKg': -0.5,
        'caloriesTaperEnabled': true,
      }),
    );
    await importJson();
    final once = await kcalGoal.getKcalGoal();

    await importJson();

    expect(await kcalGoal.getKcalGoal(), once);
    expect((await users.getUserData()).weeklyWeightGoalKg, -0.5);
    expect(userBox, hasLength(1));
  });

  group('a profile without body data (#1754)', () {
    UserDBO withoutBodyData() =>
        UserDBO.fromUserEntity(UserEntity.withoutBodyData());

    Future<void> expectNoBodyData() async {
      final user = await users.getUserData();
      expect([
        user.birthday,
        user.heightCM,
        user.weightKG,
        user.gender,
        user.goal,
        user.pal,
        user.targetWeightKg,
      ], everyElement(isNull));
    }

    test('is stored and read back without any', () async {
      await users.saveUserData(withoutBodyData());
      final name = userBox.name;
      await userBox.close();
      userBox = await Hive.openBox<UserDBO>(name);
      boxes[0] = userBox;

      final user = UserEntity.fromUserDBO(userBox.values.single);
      expect(user.age, isNull);
      expect(user.weightKG, isNull);
      expect(CalorieGoalCalc.canCalculateGoal(user), isFalse);
    });

    test('has its fixed goal as the daily goal', () async {
      await users.saveUserData(withoutBodyData());
      await config.setConfigFixedKcalGoal(1900);
      expect(await kcalGoal.getKcalGoal(), 1900);
    });

    test('keeps the fixed goal when body data is added, until the user goes '
        'back to the calculated one', () async {
      await users.saveUserData(withoutBodyData());
      await config.setConfigFixedKcalGoal(1900);

      await users.saveUserData(_onboardedUser());
      expect(await kcalGoal.getKcalGoal(), 1900);

      await config.setConfigFixedKcalGoal(null);
      final user = UserEntity.fromUserDBO(await users.getUserData());
      expect(
        await kcalGoal.getKcalGoal(),
        CalorieGoalCalc.getTotalKcalGoal(user, 0),
      );
      expect(await kcalGoal.getKcalGoal(), greaterThan(1000));
    });

    test('keeps its fixed goal when the backup has none', () async {
      await users.saveUserData(withoutBodyData());
      await config.setConfigFixedKcalGoal(1900);
      writeZip(jsonEncode({..._oldGoals, 'fixedKcalGoal': null}));

      expect(await importJson(), isTrue);

      expect(await kcalGoal.getKcalGoal(), 1900);
      expect((await config.getConfig()).userKcalAdjustment, -300);
      await expectNoBodyData();
    });

    test('takes the fixed goal of a backup that has one', () async {
      await users.saveUserData(withoutBodyData());
      await config.setConfigFixedKcalGoal(1900);
      writeZip(jsonEncode({..._oldGoals, 'fixedKcalGoal': 2200.0}));

      expect(await importJson(), isTrue);

      expect(await kcalGoal.getKcalGoal(), 2200);
      await expectNoBodyData();
    });

    test('a half-filled one keeps its fixed goal too', () async {
      await users.saveUserData(withoutBodyData()..weightKG = 80);
      await config.setConfigFixedKcalGoal(1900);
      writeZip(jsonEncode(_oldGoals));

      expect(await importJson(), isTrue);

      expect(await kcalGoal.getKcalGoal(), 1900);
    });

    test('a complete profile still goes back to the calculated goal', () async {
      await users.saveUserData(_onboardedUser());
      await config.setConfigFixedKcalGoal(1900);
      writeZip(jsonEncode(_oldGoals));

      expect(await importJson(), isTrue);

      expect((await config.getConfig()).userFixedKcalGoal, isNull);
    });

    test('its backup brings the goal to a complete profile and leaves the body '
        'data there', () async {
      await users.saveUserData(withoutBodyData());
      await config.setConfigFixedKcalGoal(1900);
      await config.setConfigMacroGoalGrams(150, 120, 60);
      writeArchive(await export());

      await resetAndOnboard();
      expect(await importJson(), isTrue);

      expect(await kcalGoal.getKcalGoal(), 1900);
      expect((await config.getConfig()).userProteinGoalGrams, 120);
      final user = await users.getUserData();
      expect(user.weightKG, 80);
      expect(user.heightCM, 175);
      expect(user.birthday, DateTime(1990, 6, 15));
    });

    // 2026-10-05 is a Monday.
    final monday = DateTime.utc(2026, 10, 5);
    final tuesday = DateTime.utc(2026, 10, 6);

    for (final equation in EnergyEquationEntity.values) {
      test('its backup brings back the fixed goal, the weekday targets and '
          '${equation.name}, and no body data', () async {
        await users.saveUserData(withoutBodyData());
        await config.setConfigFixedKcalGoal(1900);
        await config.setConfigEnergyEquation(equation.key);
        await config.setConfigWeekdayKcalTargets({1: 2400});
        await config.setConfigExtraMeals(['Supper']);
        writeArchive(await export());

        await config.setConfigExtraMeals([]);
        await config.setConfigFixedKcalGoal(2000);
        await config.setConfigEnergyEquation(null);
        await config.setConfigWeekdayKcalTargets({2: 1700});
        expect(await importJson(), isTrue);

        final stored = await config.getConfig();
        expect(stored.userFixedKcalGoal, 1900);
        expect(stored.energyEquation, equation.key);
        expect(stored.weekdayKcalTargets, {1: 2400});
        expect(stored.extraMeals, ['Supper']);
        expect(await kcalGoal.getKcalGoal(day: monday), 2400);
        expect(await kcalGoal.getKcalGoal(day: tuesday), 1900);
        await expectNoBodyData();
      });

      test('a complete profile\'s backup with ${equation.name} and weekday '
          'targets leaves the fixed goal on the other days', () async {
        await users.saveUserData(_onboardedUser());
        await config.setConfigEnergyEquation(equation.key);
        await config.setConfigWeekdayKcalTargets({1: 2400});
        writeArchive(await export());

        await userBox.clear();
        await users.saveUserData(withoutBodyData());
        await config.setConfigFixedKcalGoal(1900);
        await config.setConfigEnergyEquation(null);
        await config.setConfigWeekdayKcalTargets({});
        expect(await importJson(), isTrue);

        expect((await config.getConfig()).energyEquation, equation.key);
        expect(await kcalGoal.getKcalGoal(day: monday), 2400);
        expect(await kcalGoal.getKcalGoal(day: tuesday), 1900);
        final user = UserEntity.fromUserDBO(await users.getUserData());
        expect(CalorieGoalCalc.canCalculateGoal(user), isFalse);
      });
    }
  });
}

final _intake = jsonEncode([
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
