import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Locale;

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/custom_activity_template_data_source.dart';
import 'package:opennutritracker/core/data/data_source/custom_activity_template_dbo.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/favourite_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/hidden_recent_data_source.dart';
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
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/recipe_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_dbo.dart';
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
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/nutrient_goal_keys.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_pal_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_weight_goal_entity.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_weight_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_weight_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/set_day_boundary_usecase.dart';
import 'package:opennutritracker/core/utils/calc/unit_calc.dart';
import 'package:opennutritracker/core/utils/daily_reminder_scheduler.dart';
import 'package:opennutritracker/core/utils/notification_service.dart';
import 'package:opennutritracker/features/onboarding/domain/usecase/restore_backup_usecase.dart';
import 'package:opennutritracker/features/onboarding/presentation/bloc/onboarding_bloc.dart';
import 'package:opennutritracker/features/settings/domain/export_import_failure.dart';
import 'package:opennutritracker/features/settings/domain/usecase/export_data_usecase.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_data_usecase.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/export_import_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import '../../../helpers/fake_hive_db_provider.dart';
import '../../../helpers/hive_test_setup.dart';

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

class _UnusedImportData extends Fake implements ImportDataUsecase {
  @override
  Future<void> applyPendingUserGoalSettings() async {}
}

class _BreakableAddWeightLog extends AddWeightLogUsecase {
  _BreakableAddWeightLog(super._weightLogRepository, super._userRepository);

  bool fails = false;

  @override
  Future<void> addEntry(WeightLogEntity entry) async =>
      fails ? throw StateError('disk is full') : super.addEntry(entry);
}

/// The reminder stays off in these tests, which cancels it.
class _NoNotifications extends NotificationService {
  @override
  Future<void> cancelDailyReminder() async {}
}

/// A `user_intake.json` row for a custom food, as the exporter writes it.
///
/// It carries no `dataVersion` on the meal, like every backup written
/// before #775.
Map<String, dynamic> _intakeJson(String id, DateTime at) => {
  'id': id,
  'unit': 'g',
  'amount': 100.0,
  'type': 'breakfast',
  'dateTime': at.toIso8601String(),
  'meal': {
    'code': null,
    'name': 'Porridge $id',
    'brands': null,
    'thumbnailImageUrl': null,
    'mainImageUrl': null,
    'url': null,
    'mealQuantity': '100',
    'mealUnit': 'g',
    'servingQuantity': null,
    'servingUnit': null,
    'servingSize': null,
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
};

/// The body profile someone enters on the new phone. A backup has none.
UserEntity _newPhoneUser({
  UserWeightGoalEntity goal = UserWeightGoalEntity.loseWeight,
  double weightKg = 78,
}) => UserEntity(
  birthday: DateTime(1990, 6, 15),
  heightCM: 180,
  weightKG: weightKg,
  gender: UserGenderEntity.male,
  goal: goal,
  pal: UserPALEntity.active,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late PathProviderPlatform originalPathProvider;
  late List<Box<dynamic>> boxes;
  late Box<ConfigDBO> profileConfigBox;
  late Box<IntakeDBO> intakeBox;
  late Box<TrackedDayDBO> trackedDayBox;
  late Box<WeightLogDBO> weightLogBox;
  late Box<UserDBO> userBox;
  late ConfigDataSource config;
  late ConfigRepository configRepository;
  late UserRepository userRepository;
  late IntakeRepository intakes;
  late TrackedDayRepository trackedDays;
  late RecipeRepository recipes;
  late WeightLogRepository weightLog;
  late UserActivityRepository activities;
  late ExportDataUsecase exporter;
  late SettingsBloc settingsBloc;
  late OnboardingBloc onboardingBloc;
  late _BreakableAddWeightLog addWeightLog;
  late GetKcalGoalUsecase kcalGoal;

  /// What the picker hands back. A test swaps it before restoring.
  late Future<PlatformFile?> Function() pick;
  late int pickCount;
  late RestoreBackupUsecase restore;

  String backupPath() => '${tempDir.path}/backup.zip';

  setUpAll(() {
    Hive.init('.');
    registerHiveAdaptersOnce();
  });

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('restore_backup_test');
    originalPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    final tag = DateTime.now().microsecondsSinceEpoch;
    Future<Box<T>> open<T>(String name) =>
        Hive.openBox<T>('restore_backup_${name}_$tag');
    final appConfigBox = await open<ConfigDBO>('app_config');
    profileConfigBox = await open<ConfigDBO>('profile_config');
    intakeBox = await open<IntakeDBO>('intake');
    trackedDayBox = await open<TrackedDayDBO>('tracked');
    final activityBox = await open<UserActivityDBO>('activity');
    final recipeBox = await open<RecipeDBO>('recipe');
    final customMealBox = await open<MealDBO>('custom_meal');
    weightLogBox = await open<WeightLogDBO>('weight');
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
    final provider = FakeHiveDBProvider(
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
    configRepository = ConfigRepository(config);

    final userDataSource = UserDataSource(provider);
    userRepository = UserRepository(userDataSource);
    activities = UserActivityRepository(UserActivityDataSource(provider));
    intakes = IntakeRepository(IntakeDataSource(provider));
    trackedDays = TrackedDayRepository(TrackedDayDataSource(provider));
    recipes = RecipeRepository(RecipeDataSource(provider));
    weightLog = WeightLogRepository(WeightLogDataSource(provider));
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
      userRepository: userRepository,
    );
    pickCount = 0;
    pick = () async => _PickedFile('backup.zip', File(backupPath()).uri);
    final importer = ImportDataUsecase(
      activities,
      intakes,
      trackedDays,
      recipes,
      weightLog,
      templates,
      configRepository,
      favourites,
      pickFile: () {
        pickCount++;
        return pick();
      },
      userRepository: userRepository,
    );

    kcalGoal = GetKcalGoalUsecase(userRepository, configRepository, activities);
    settingsBloc = SettingsBloc(
      GetConfigUsecase(configRepository),
      AddConfigUsecase(configRepository),
      AddTrackedDayUsecase(trackedDays),
      kcalGoal,
      GetMacroGoalUsecase(configRepository),
      _UnusedSearchCache(),
      GetTrackedDayUsecase(trackedDays),
      _UnusedSetDayBoundary(),
    );
    onboardingBloc = OnboardingBloc(
      AddUserUsecase(userRepository),
      AddConfigUsecase(configRepository),
      GetConfigUsecase(configRepository),
      addWeightLog = _BreakableAddWeightLog(weightLog, userRepository),
      DailyReminderScheduler(configRepository, _NoNotifications()),
      getWeightLogUsecase: GetWeightLogUsecase(weightLog),
    );

    restore = RestoreBackupUsecase(
      importer,
      hasUserData: userDataSource.hasUserData,
      hasDiaryData: () async => RestoreBackupUsecase.holdsDiaryData(provider),
      settingsBloc: () => settingsBloc,
    );
  });

  tearDown(() async {
    await onboardingBloc.close();
    await settingsBloc.close();
    PathProviderPlatform.instance = originalPathProvider;
    for (final box in boxes) {
      await box.deleteFromDisk();
    }
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  void writeArchive(Archive archive) =>
      File(backupPath()).writeAsBytesSync(ZipEncoder().encode(archive));

  /// A zip holding exactly [entries].
  void writeZip(Map<String, String> entries) {
    final archive = Archive();
    entries.forEach((name, content) {
      final bytes = utf8.encode(content);
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    });
    writeArchive(archive);
  }

  Future<void> expectNothingWritten() async {
    expect(intakeBox.isEmpty, isTrue, reason: 'no intake was written');
    expect(trackedDayBox.isEmpty, isTrue, reason: 'no tracked day');
    expect(weightLogBox.isEmpty, isTrue, reason: 'no weight-log point');
    expect(
      (await config.getConfig()).userKcalAdjustment,
      isNull,
      reason: 'the goal settings are untouched',
    );
  }

  /// The old phone: a body profile, today's breakfast and its tracked day,
  /// a month-old weigh-in and a kcal adjustment, exported as JSON. Then
  /// every box is emptied, as on a fresh install.
  Future<void> exportFromOldPhoneThenReinstall() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    await userRepository.updateUserData(
      UserEntity(
        birthday: DateTime(1990, 6, 15),
        heightCM: 180,
        weightKG: 82,
        gender: UserGenderEntity.male,
        goal: UserWeightGoalEntity.loseWeight,
        pal: UserPALEntity.active,
        weeklyWeightGoalKg: -0.25,
        caloriesTaperEnabled: true,
      ),
    );
    await intakes.upsertAllIntakeDBOs([
      IntakeDBO.fromJson(_intakeJson('breakfast-1', today)),
    ]);
    // The goal the old phone stored for today, before the kcal adjustment
    // below: the restore has to replace it.
    await trackedDays.addAllTrackedDays([
      TrackedDayDBO(day: today, calorieGoal: 2900, caloriesTracked: 120),
    ]);
    await weightLog.addAllEntries([
      WeightLogDBO(
        date: today.subtract(const Duration(days: 30)),
        weightKg: 82,
      ),
    ]);
    await config.setConfigKcalAdjustment(-300);

    writeArchive(
      await exporter.assembleArchive(
        format: ExportFormat.json,
        userActivityJsonFileName: ExportImportBloc.userActivityJsonFileName,
        userIntakeJsonFileName: ExportImportBloc.userIntakeJsonFileName,
        trackedDayJsonFileName: ExportImportBloc.trackedDayJsonFileName,
        recipeJsonFileName: ExportImportBloc.recipeJsonFileName,
        weightLogJsonFileName: ExportImportBloc.weightLogJsonFileName,
        customActivityTemplateJsonFileName:
            ExportImportBloc.customActivityTemplateJsonFileName,
        goalSettingsJsonFileName: ExportImportBloc.goalSettingsJsonFileName,
        favouriteJsonFileName: ExportImportBloc.favouriteJsonFileName,
      ),
    );

    for (final box in boxes) {
      await box.clear();
    }
    await config.initializeConfig();
  }

  /// What the screen does when the last body-profile page's Start is
  /// tapped after a restore.
  Future<void> finishOnboarding({
    UserWeightGoalEntity goal = UserWeightGoalEntity.loseWeight,
    double weightKg = 78,
    BodyWeightUnit bodyWeightUnit = BodyWeightUnit.kg,
  }) async {
    await onboardingBloc.saveOnboardingData(
      _newPhoneUser(goal: goal, weightKg: weightKg),
      false,
      false,
      bodyWeightUnit,
      false,
      appTheme: AppThemeEntity.system,
      foodSourceToggles: const {},
      dailyReminderEnabled: false,
      reminderLocale: const Locale('en'),
      useMaterialYou: false,
      accentColor: null,
    );
    await restore.finish();
  }

  test('a backup from the old phone restores during onboarding, and once '
      'the body profile is entered Home reads the restored diary and '
      'goals', () async {
    await exportFromOldPhoneThenReinstall();
    expect(await userRepository.hasUserData(), isFalse);

    final result = await restore.restore();

    expect(result.outcome, RestoreBackupOutcome.restored);
    expect(intakeBox.length, 1);
    expect(
      await userRepository.hasUserData(),
      isFalse,
      reason: 'the backup has no body profile; onboarding still asks',
    );

    await finishOnboarding();

    // What Home loads: today's meals and today's goal.
    final breakfast = await GetIntakeUsecase(
      intakes,
      recipes,
      HiddenRecentDataSource(FakeHiveDBProvider()),
    ).getTodayBreakfastIntake();
    expect(breakfast.map((i) => i.meal.name), ['Porridge breakfast-1']);

    final goal = await kcalGoal.getKcalGoal();
    expect(
      (await config.getConfig()).userKcalAdjustment,
      -300,
      reason: 'the goal settings came back with the diary',
    );
    final now = DateTime.now();
    final todayRow = await GetTrackedDayUsecase(
      trackedDays,
    ).getTrackedDay(DateTime(now.year, now.month, now.day));
    expect(todayRow, isNotNull);
    expect(
      todayRow!.calorieGoal,
      goal,
      reason:
          "today's stored goal is recomputed for the new body profile "
          'and the restored adjustment, not the old phone\'s',
    );
    expect(todayRow.caloriesTracked, 120);

    // The two goal settings that live on the user, who did not exist yet
    // when the backup was read (#1395).
    final user = await userRepository.getUserData();
    expect(user.weeklyWeightGoalKg, -0.25);
    expect(user.caloriesTaperEnabled, isTrue);
    expect(user.weightKG, 78, reason: 'the body profile is the new one');

    // The weight history keeps the old phone's point and gains today's.
    final weights = await GetWeightLogUsecase(weightLog).getAllEntries();
    expect(weights.map((w) => w.weightKg).toList()..sort(), [78, 82]);
  });

  test('a dismissed picker is not an error and writes nothing', () async {
    pick = () async => null;

    final result = await restore.restore();

    expect(result.outcome, RestoreBackupOutcome.cancelled);
    await expectNothingWritten();
  });

  test(
    'a file that is not a zip fails as unreadable and writes nothing',
    () async {
      File(backupPath()).writeAsStringSync('this is not a zip');

      final result = await restore.restore();

      expect(result.outcome, RestoreBackupOutcome.failed);
      expect(
        result.failureReason,
        ExportImportFailureReason.unreadableOrWrongFormat,
      );
      await expectNothingWritten();
    },
  );

  test('a backup with one corrupt entry is rejected before any entry is '
      'written', () async {
    final now = DateTime.now();
    writeZip({
      ExportImportBloc.userActivityJsonFileName: '[]',
      ExportImportBloc.userIntakeJsonFileName: jsonEncode([
        _intakeJson('a', now),
      ]),
      ExportImportBloc.trackedDayJsonFileName: '[{"day": "not a date"',
      ExportImportBloc.weightLogJsonFileName: jsonEncode([
        WeightLogDBO(date: DateTime(2026, 1, 1), weightKg: 80).toJson(),
      ]),
      ExportImportBloc.goalSettingsJsonFileName: jsonEncode({
        'version': 1,
        'kcalAdjustment': -300.0,
      }),
    });

    final result = await restore.restore();

    expect(result.outcome, RestoreBackupOutcome.failed);
    expect(
      result.failureReason,
      ExportImportFailureReason.unreadableOrWrongFormat,
    );
    await expectNothingWritten();
  });

  test(
    'a zip that is not an OpenNutriTracker backup fails as unreadable',
    () async {
      writeZip({'notes.txt': 'hello'});

      final result = await restore.restore();

      expect(result.outcome, RestoreBackupOutcome.failed);
      expect(
        result.failureReason,
        ExportImportFailureReason.unreadableOrWrongFormat,
      );
      await expectNothingWritten();
    },
  );

  test('a backup from an older version, with only the diary files and '
      'meals without a dataVersion, still restores', () async {
    final now = DateTime.now();
    writeZip({
      ExportImportBloc.userActivityJsonFileName: '[]',
      ExportImportBloc.userIntakeJsonFileName: jsonEncode([
        _intakeJson('old', now),
      ]),
      ExportImportBloc.trackedDayJsonFileName: '[]',
    });

    final result = await restore.restore();

    expect(result.outcome, RestoreBackupOutcome.restored);
    expect(intakeBox.length, 1);
    expect(weightLogBox.isEmpty, isTrue);
    expect(
      (await config.getConfig()).userKcalAdjustment,
      isNull,
      reason: 'a backup without goal_settings.json leaves the defaults',
    );
  });

  test('a profile that already has a body profile is refused before the '
      'picker opens, and nothing is written', () async {
    await userRepository.updateUserData(_newPhoneUser());
    writeZip({
      ExportImportBloc.userActivityJsonFileName: '[]',
      ExportImportBloc.userIntakeJsonFileName: jsonEncode([
        _intakeJson('a', DateTime.now()),
      ]),
      ExportImportBloc.trackedDayJsonFileName: '[]',
    });

    final result = await restore.restore();

    expect(result.outcome, RestoreBackupOutcome.profileHasData);
    expect(pickCount, 0);
    expect(intakeBox.isEmpty, isTrue);
  });

  test('a second backup without goal settings drops the pace of the '
      'first', () async {
    await exportFromOldPhoneThenReinstall();
    await restore.restore();
    writeZip({
      ExportImportBloc.userActivityJsonFileName: '[]',
      ExportImportBloc.userIntakeJsonFileName: '[]',
      ExportImportBloc.trackedDayJsonFileName: '[]',
    });
    await restore.restore();

    await finishOnboarding();

    expect((await userRepository.getUserData()).weeklyWeightGoalKg, isNull);
  });

  test('a second restore that is cancelled keeps the pace and taper of the '
      'first', () async {
    await exportFromOldPhoneThenReinstall();
    await restore.restore();
    pick = () async => null;

    expect((await restore.restore()).outcome, RestoreBackupOutcome.cancelled);
    await finishOnboarding();

    final user = await userRepository.getUserData();
    expect(user.weeklyWeightGoalKg, -0.25);
    expect(user.caloriesTaperEnabled, isTrue);
  });

  test('a second file that is rejected keeps the pace and taper of the '
      'first', () async {
    await exportFromOldPhoneThenReinstall();
    await restore.restore();
    File(backupPath()).writeAsStringSync('this is not a zip');

    expect((await restore.restore()).outcome, RestoreBackupOutcome.failed);
    await finishOnboarding();

    final user = await userRepository.getUserData();
    expect(user.weeklyWeightGoalKg, -0.25);
    expect(user.caloriesTaperEnabled, isTrue);
  });

  for (final goal in [
    UserWeightGoalEntity.maintainWeight,
    UserWeightGoalEntity.gainWeight,
  ]) {
    test('a restored losing pace is dropped when ${goal.name} is chosen '
        'during onboarding, and the taper stays', () async {
      await exportFromOldPhoneThenReinstall();
      await restore.restore();

      await finishOnboarding(goal: goal);

      final user = await userRepository.getUserData();
      expect(
        user.weeklyWeightGoalKg,
        isNull,
        reason: 'the goal just chosen decides; a pace would override it',
      );
      expect(user.caloriesTaperEnabled, isTrue);
    });
  }

  test('a restore that onboarding never finished is found again, and is '
      'over once the body profile is saved', () async {
    expect(await restore.hasUnfinishedRestore(), isFalse);
    await exportFromOldPhoneThenReinstall();
    expect(
      await restore.hasUnfinishedRestore(),
      isFalse,
      reason: 'a fresh install holds nothing',
    );

    await restore.restore();
    expect(await restore.hasUnfinishedRestore(), isTrue);

    await finishOnboarding();
    expect(await restore.hasUnfinishedRestore(), isFalse);
  });

  test('the goals go on the day the diary is on, not the calendar date, and '
      'the nutrient goals come along', () async {
    // The day starts at 23:59, so until then the diary is on yesterday.
    await config.setConfigDayStartOffset(23, 59);
    final now = DateTime.now();
    final yesterday = DateTime(now.year, now.month, now.day - 1);
    await trackedDays.addAllTrackedDays([
      TrackedDayDBO(day: yesterday, calorieGoal: 1, caloriesTracked: 120),
    ]);
    await config.setConfigUserNutrientGoals({NutrientGoalKeys.fibre: 31});

    await finishOnboarding();

    final row = await GetTrackedDayUsecase(
      trackedDays,
    ).getTrackedDay(yesterday);
    expect(row!.calorieGoal, await kcalGoal.getKcalGoal());
    expect(row.nutrientGoals[NutrientGoalKeys.fibre], 31);
  });

  group('a restored weigh-in of today', () {
    late DateTime today;

    setUp(() {
      final now = DateTime.now();
      today = DateTime(now.year, now.month, now.day);
    });

    /// Restores a backup holding only [weighIns], as the exporter writes them.
    Future<void> restoreWeighIns(List<WeightLogDBO> weighIns) async {
      writeZip({
        ExportImportBloc.userActivityJsonFileName: '[]',
        ExportImportBloc.userIntakeJsonFileName: '[]',
        ExportImportBloc.trackedDayJsonFileName: '[]',
        ExportImportBloc.weightLogJsonFileName: jsonEncode([
          for (final weighIn in weighIns) weighIn.toJson(),
        ]),
      });
      expect((await restore.restore()).outcome, RestoreBackupOutcome.restored);
    }

    WeightLogDBO weighIn(DateTime date, double kg, [String? note]) =>
        WeightLogDBO.fromWeightLogEntity(
          WeightLogEntity(date: date, weightKg: kg, note: note),
        );

    /// Everything stored for a weigh-in, by the day it is filed under.
    Map<dynamic, Object> stored() => {
      for (final MapEntry(:key, value: row) in weightLogBox.toMap().entries)
        key: (row.date, row.loggedUtcOffsetMinutes, row.weightKg, row.note),
    };

    Future<double?> profileWeight() async =>
        (await userRepository.getUserData()).weightKG;

    // What a user in each unit types to repeat the weight the app showed for
    // the entry. In pounds and stones that is not the same number of kg.
    final sameWeight = [
      (unit: BodyWeightUnit.kg, storedKg: 78.4, typedKg: 78.4),
      (unit: BodyWeightUnit.kg, storedKg: 78.43, typedKg: 78.4),
      (unit: BodyWeightUnit.lb, storedKg: 70.3, typedKg: UnitCalc.lbsToKg(155)),
      (
        unit: BodyWeightUnit.st,
        storedKg: 70.3,
        typedKg: UnitCalc.stLbToKg(11, 1),
      ),
      // 13.99 lb over: shown as the next full stone.
      (
        unit: BodyWeightUnit.st,
        storedKg: 63.49,
        typedKg: UnitCalc.stLbToKg(10, 0),
      ),
    ];
    for (final (:unit, :storedKg, :typedKg) in sameWeight) {
      for (final note in ['after a run', null]) {
        test('stays as it is when $storedKg kg is typed again in '
            '${unit.name}, note: $note', () async {
          // A time of day, which no screen writes but a backup may hold.
          await restoreWeighIns([
            weighIn(today.add(const Duration(minutes: 7)), storedKg, note),
          ]);
          final before = stored();

          await finishOnboarding(weightKg: typedKg, bodyWeightUnit: unit);

          expect(stored(), before);
          expect(await profileWeight(), storedKg);
        });
      }
    }

    final otherWeight = [
      (unit: BodyWeightUnit.kg, typedKg: 70.4),
      (unit: BodyWeightUnit.lb, typedKg: UnitCalc.lbsToKg(155.1)),
      (unit: BodyWeightUnit.st, typedKg: UnitCalc.stLbToKg(11, 1.1)),
    ];
    for (final (:unit, :typedKg) in otherWeight) {
      for (final note in ['after a run', null]) {
        test('takes a slightly higher weight typed in ${unit.name} and '
            'keeps its note: $note', () async {
          await restoreWeighIns([weighIn(today, 70.3, note)]);

          await finishOnboarding(weightKg: typedKg, bodyWeightUnit: unit);

          expect(await weightLog.getAllEntries(), [
            WeightLogEntity(date: today, weightKg: typedKg, note: note),
          ]);
          expect(await profileWeight(), typedKg);
        });
      }
    }

    test("gives today's goal the weight the log shows", () async {
      await exportFromOldPhoneThenReinstall();
      await restore.restore();
      await weightLog.addAllEntries([weighIn(today, 95, 'after a run')]);

      await finishOnboarding(weightKg: 95);

      final row = await trackedDays.getTrackedDay(today);
      expect(row!.calorieGoal, await kcalGoal.getKcalGoal());
      expect(await profileWeight(), 95);
    });

    test('leaves the weigh-ins of earlier days alone', () async {
      final yesterday = DateTime(today.year, today.month, today.day - 1);
      await restoreWeighIns([
        weighIn(yesterday.subtract(const Duration(days: 30)), 82, 'start'),
        weighIn(yesterday, 78.4, 'after a run'),
      ]);
      final before = stored();

      await finishOnboarding(weightKg: 78.4);

      expect(
        await weightLog.getEntry(today),
        WeightLogEntity(date: today, weightKg: 78.4),
        reason: 'the weight typed today is a reading of today',
      );
      await weightLog.deleteEntry(today);
      expect(stored(), before);
    });

    test('is not needed: without a restore the typed weight is the first '
        'reading', () async {
      await finishOnboarding(weightKg: 78.4);

      expect(await weightLog.getAllEntries(), [
        WeightLogEntity(date: today, weightKg: 78.4),
      ]);
    });

    test('keeps its note when the restore was interrupted and onboarding '
        'is finished after a restart', () async {
      // Stopped after the weight log and before the rest: only the rows are
      // there, and a new process knows nothing of the restore.
      await weightLog.addAllEntries([weighIn(today, 78.4, 'after a run')]);
      expect(await restore.hasUnfinishedRestore(), isTrue);

      await finishOnboarding(weightKg: 78.4);

      expect((await weightLog.getEntry(today))!.note, 'after a run');
    });

    test('keeps its note when the save fails and is tried again', () async {
      await restoreWeighIns([weighIn(today, 78.4, 'after a run')]);
      final before = stored();

      addWeightLog.fails = true;
      await expectLater(finishOnboarding(weightKg: 79), throwsStateError);
      expect(stored(), before);

      addWeightLog.fails = false;
      await finishOnboarding(weightKg: 79);
      expect(await weightLog.getAllEntries(), [
        WeightLogEntity(date: today, weightKg: 79, note: 'after a run'),
      ]);
    });

    test('keeps its note when it is restored a second time', () async {
      await restoreWeighIns([weighIn(today, 78.4, 'after a run')]);
      await restoreWeighIns([weighIn(today, 78.4, 'after a run')]);

      await finishOnboarding(weightKg: 79);

      expect(await weightLog.getAllEntries(), [
        WeightLogEntity(date: today, weightKg: 79, note: 'after a run'),
      ]);
    });
  });

  test('finish swallows a failure: the data is already there', () async {
    final failing = RestoreBackupUsecase(
      _UnusedImportData(),
      hasUserData: () async => false,
      hasDiaryData: () async => false,
      settingsBloc: () => throw StateError('no settings'),
    );

    await failing.finish();
  });
}
