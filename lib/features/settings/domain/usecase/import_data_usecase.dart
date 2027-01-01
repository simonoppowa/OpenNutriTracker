import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:opennutritracker/core/domain/entity/user_weight_goal_entity.dart';
import 'package:opennutritracker/core/data/data_source/custom_activity_template_dbo.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/body_fat_log_dbo.dart';
import 'package:opennutritracker/core/data/dbo/custom_tracker_dbo.dart';
import 'package:opennutritracker/core/data/dbo/custom_tracker_event_dbo.dart';
import 'package:opennutritracker/core/data/dbo/favourite_meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/recipe_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/dbo/waist_log_dbo.dart';
import 'package:opennutritracker/core/data/dbo/hip_log_dbo.dart';
import 'package:opennutritracker/core/data/dbo/weight_log_dbo.dart';
import 'package:opennutritracker/core/data/repository/body_fat_log_repository.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/custom_activity_template_repository.dart';
import 'package:opennutritracker/core/data/repository/custom_tracker_repository.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/data/repository/waist_log_repository.dart';
import 'package:opennutritracker/core/data/repository/hip_log_repository.dart';
import 'package:opennutritracker/core/data/repository/weight_log_repository.dart';
import 'package:opennutritracker/core/utils/csv_data_exporter.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/json_import_unit_repair.dart';
import 'package:opennutritracker/core/utils/off_micronutrient_repair.dart';
import 'package:opennutritracker/core/utils/strict_import_values.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/core/utils/user_image_storage.dart';
import 'package:opennutritracker/features/settings/domain/custom_meal_backup.dart';
import 'package:opennutritracker/features/settings/domain/export_import_failure.dart';
import 'package:opennutritracker/features/settings/domain/goal_settings_backup.dart';
import 'package:opennutritracker/features/settings/domain/health_deletions_backup.dart';
import 'package:opennutritracker/features/settings/domain/tracked_day_boundary_record.dart';

/// Opens the system file picker for a single file of any type and resolves
/// to the pick, or to null when the user dismissed the picker.
typedef PickImportFile = Future<PlatformFile?> Function();

Future<PlatformFile?> _pickAnyFile() => FilePicker.pickFile(type: FileType.any);

/// Runs an import's [write] of entries and rows, then moves the rows it
/// wrote, keyed [importedDayKeys], from the boundary the archive recorded
/// (null: none recorded) onto the configured one, with the credit of the
/// archive's [importedActivities] — `restoreTrackedDays` (#1317).
typedef RestoreTrackedDays =
    Future<void> Function(
      Future<void> Function() write, {
      required Set<String> importedDayKeys,
      required List<UserActivityDBO> importedActivities,
      required int? keyedByOffsetMinutes,
    });

class ImportDataUsecase {
  final UserActivityRepository _userActivityRepository;
  final IntakeRepository _intakeRepository;
  final TrackedDayRepository _trackedDayRepository;
  final RecipeRepository _recipeRepository;
  final WeightLogRepository _weightLogRepository;
  final CustomActivityTemplateRepository _customActivityTemplateRepository;
  final ConfigRepository _configRepository;
  final FavouriteMealRepository _favouriteMealRepository;

  /// Null only in tests that do not look at the user's goal settings.
  final UserRepository? _userRepository;

  /// Seam for tests: `FilePicker.pickFile` is static and needs a platform
  /// channel, so the picker outcomes (#1103: cancel, a pick without a
  /// path, a pick of the wrong file) can only be driven from here.
  final PickImportFile _pickFile;

  /// Null only in tests that do not look at the body fat log.
  final BodyFatLogRepository? _bodyFatLogRepository;

  /// Null only in tests that do not look at the rows' keys.
  final RestoreTrackedDays? _restoreTrackedDays;

  /// Null only in tests whose zips hold no saved custom meals: importing one
  /// that does throws, rather than losing them.
  final CustomMealDataSource? _customMealDataSource;

  /// Null only in tests whose zips hold no waist measurements: importing one
  /// that does throws, rather than losing them.
  final WaistLogRepository? _waistLogRepository;

  /// Null only in tests whose zips hold no hip measurements: importing one
  /// that does throws, rather than losing them.
  final HipLogRepository? _hipLogRepository;

  /// Null only in tests whose zips hold no custom trackers, as above.
  final CustomTrackerRepository? _customTrackerRepository;

  /// The goal settings of the last import that had no user to go to, for
  /// [applyPendingUserGoalSettings].
  GoalSettingsBackup? _pendingUserGoals;

  ImportDataUsecase(
    this._userActivityRepository,
    this._intakeRepository,
    this._trackedDayRepository,
    this._recipeRepository,
    this._weightLogRepository,
    this._customActivityTemplateRepository,
    this._configRepository,
    this._favouriteMealRepository, {
    UserRepository? userRepository,
    PickImportFile pickFile = _pickAnyFile,
    RestoreTrackedDays? restoreTrackedDays,
    CustomMealDataSource? customMealDataSource,
    WaistLogRepository? waistLogRepository,
    HipLogRepository? hipLogRepository,
    BodyFatLogRepository? bodyFatLogRepository,
    CustomTrackerRepository? customTrackerRepository,
  }) : _userRepository = userRepository,
       _pickFile = pickFile,
       _restoreTrackedDays = restoreTrackedDays,
       _customMealDataSource = customMealDataSource,
       _waistLogRepository = waistLogRepository,
       _hipLogRepository = hipLogRepository,
       _bodyFatLogRepository = bodyFatLogRepository,
       _customTrackerRepository = customTrackerRepository;

  /// Imports user activity, intake, tracked day, and (optionally) recipe,
  /// custom meal, weight log, body fat log, waist log, hip log, Custom activity
  /// template, goal settings, favourites and custom tracker data from a zip
  /// file containing JSON files. Every file but the activity, intake and
  /// tracked day ones is treated as optional so zips exported by older
  /// versions still import.
  ///
  /// Returns true when the import completed. Throws an
  /// [ExportImportFailure] whose reason says what went wrong — including
  /// [ExportImportFailureReason.cancelled] when the user dismissed the
  /// picker, which callers should treat as "nothing happened" rather than
  /// as an error.
  ///
  /// [filePath] is a file that is already chosen (#621); without it the
  /// user picks one.
  Future<bool> importData(
    String userActivityJsonFileName,
    String userIntakeJsonFileName,
    String trackedDayJsonFileName,
    String recipeJsonFileName,
    String weightLogJsonFileName,
    String customActivityTemplateJsonFileName, {
    String goalSettingsJsonFileName = 'goal_settings.json',
    String favouriteJsonFileName = 'user_favourites.json',
    String? filePath,
  }) async {
    final startedOn = ProfileStamp.now();
    final archive = await _decodeArchive(filePath ?? await _pickPath());

    // Decode every entry before writing anything (#1357): the upserts
    // below replace and delete rows on the device, so an archive with a
    // missing or malformed entry must be rejected while it has touched
    // nothing.
    final userActivityDBOs = _decodeJsonList(
      _requireEntry(archive, userActivityJsonFileName),
      UserActivityDBO.fromJson,
    );

    // A bundle written by a build before #775 carries its Open Food Facts
    // micronutrients in raw grams and no `dataVersion` on the meal; scale
    // those rows on the way in, the same way the startup pass does for rows
    // already on disk (#1152). A bundle from a repaired build carries the
    // stamp and passes through unchanged.
    final intakeDBOs =
        _decodeJsonList(
              _requireEntry(archive, userIntakeJsonFileName),
              IntakeDBO.fromJson,
            )
            .map(OffMicronutrientRepair.repairIntake)
            .map(JsonImportUnitRepair.repairIntake)
            .toList();

    final trackedDayDBOs = _decodeJsonList(
      _requireEntry(archive, trackedDayJsonFileName),
      TrackedDayDBO.fromJson,
    );

    // Recipes, the weight log and Custom activity templates (#70
    // follow-up) are optional so zips from older versions still import.
    // Ingredient snapshots get the same Open Food Facts repair as intakes.
    final recipeFile = archive.findFile(recipeJsonFileName);
    final recipeDBOs = recipeFile == null
        ? null
        : _decodeJsonList(
            recipeFile,
            RecipeDBO.fromJson,
          ).map(OffMicronutrientRepair.repairRecipe).toList();

    // The saved custom meals (#1752), absent from zips written before they
    // were exported.
    final customMealFile = archive.findFile(CustomMealBackup.jsonFileName);
    final customMealDBOs = customMealFile == null
        ? null
        : _decodeJsonList(customMealFile, MealDBO.fromJson)
              .map(OffMicronutrientRepair.repairMeal)
              .map(JsonImportUnitRepair.repairMeal)
              .toList();
    final customMealDataSource = _customMealDataSource;
    if (customMealDataSource == null && (customMealDBOs ?? []).isNotEmpty) {
      throw StateError('No library to import the saved custom meals into');
    }

    final weightLogFile = archive.findFile(weightLogJsonFileName);
    final weightLogDBOs = weightLogFile == null
        ? null
        : _decodeJsonList(weightLogFile, WeightLogDBO.fromJson);

    // The waist log (#1629), absent from zips written before it existed.
    final waistLogFile = archive.findFile(WaistLogRepository.backupFileName);
    final waistLogDBOs = waistLogFile == null
        ? null
        : _decodeJsonList(waistLogFile, WaistLogDBO.fromJson);
    final waistLogRepository = _waistLogRepository;
    if (waistLogRepository == null && (waistLogDBOs ?? []).isNotEmpty) {
      throw StateError('No log to import the waist measurements into');
    }

    // The hip log (#1629), absent from zips written before it existed.
    final hipLogFile = archive.findFile(HipLogRepository.backupFileName);
    final hipLogDBOs = hipLogFile == null
        ? null
        : _decodeJsonList(hipLogFile, HipLogDBO.fromJson);
    final hipLogRepository = _hipLogRepository;
    if (hipLogRepository == null && (hipLogDBOs ?? []).isNotEmpty) {
      throw StateError('No log to import the hip measurements into');
    }

    // The body fat log (#1287), absent from zips written before it existed.
    final bodyFatLogFile = archive.findFile(
      BodyFatLogRepository.backupFileName,
    );
    final bodyFatLogDBOs = bodyFatLogFile == null
        ? null
        : _decodeJsonList(bodyFatLogFile, BodyFatLogDBO.fromJson);

    final templateFile = archive.findFile(customActivityTemplateJsonFileName);
    final templateDBOs = templateFile == null
        ? null
        : _decodeJsonList(templateFile, CustomActivityTemplateDBO.fromJson);

    // Favourites (#1307), absent from zips written before the list existed.
    // Their meal snapshots are always stamped with the current
    // `dataVersion`, so they need no Open Food Facts repair.
    final favouriteFile = archive.findFile(favouriteJsonFileName);
    final favouriteDBOs = favouriteFile == null
        ? null
        : _decodeJsonList(
            favouriteFile,
            FavouriteMealDBO.fromJson,
          ).map(JsonImportUnitRepair.repairFavourite).toList();

    // The custom trackers (#1304), absent from zips written before them. The
    // two files are checked against each other too.
    final trackerFile = archive.findFile(
      CustomTrackerRepository.trackersFileName,
    );
    final trackerDBOs = trackerFile == null
        ? const <CustomTrackerDBO>[]
        : _decodeJsonList(trackerFile, CustomTrackerDBO.fromJson);
    final trackerEventFile = archive.findFile(
      CustomTrackerRepository.eventsFileName,
    );
    final trackerEventDBOs = trackerEventFile == null
        ? const <CustomTrackerEventDBO>[]
        : _decodeJsonList(trackerEventFile, CustomTrackerEventDBO.fromJson);
    ExportImportFailure.guardSync(
      ExportImportFailureReason.unreadableOrWrongFormat,
      'The custom tracker files do not match',
      () => CustomTrackerRepository.checkBackup(trackerDBOs, trackerEventDBOs),
    );
    final customTrackerRepository = _customTrackerRepository;
    if (customTrackerRepository == null && trackerDBOs.isNotEmpty) {
      throw StateError('Nowhere to import the custom trackers into');
    }

    // The profile's goal settings (#1363), absent from zips written before
    // they were exported. Checked here with everything else, so a bad
    // value rejects the zip before any of the writes below.
    final goalSettingsFile = archive.findFile(goalSettingsJsonFileName);
    final goalSettings = goalSettingsFile == null
        ? null
        : ExportImportFailure.guardSync(
            ExportImportFailureReason.unreadableOrWrongFormat,
            'Could not parse ${goalSettingsFile.name}',
            () => GoalSettingsBackup.fromJson(
              _decodeFinite(utf8.decode(goalSettingsFile.content as List<int>)),
            ),
          );

    // The health records deleted before the backup (#1422), absent from
    // zips written before they were exported or without any deletion.
    final healthDeletions = _decodeOptional(
      archive.findFile(HealthDeletionsBackup.jsonFileName),
      HealthDeletionsBackup.fromJson,
    );

    final keyedBy = _decodeOptional(
      archive.findFile(TrackedDayBoundaryRecord.jsonFileName),
      TrackedDayBoundaryRecord.fromJson,
    );

    final imported = await storeImportOnProfile(() async {
      // Only now, with the archive read and checked: a pick that is
      // cancelled or a file that is rejected keeps what an earlier import
      // left waiting for the user (#1355).
      _pendingUserGoals = null;
      if (healthDeletions != null) {
        // First, so a write that fails further down cannot leave a restored
        // diary whose deleted workouts the health import would bring back.
        // They only steer that import: a workout already in the diary, or
        // restored by this archive, stays.
        await _configRepository.mergeConfigHealthDeletedWorkouts(
          HealthDeletionsBackup.forImportWindow(
            healthDeletions,
            now: DateTime.now(),
            lastImportAt:
                (await _configRepository.getConfigDBO()).healthLastImportAt,
          ),
        );
      }
      await _writeEntriesAndRows(
        userActivityDBOs,
        intakeDBOs,
        trackedDayDBOs,
        keyedBy,
        goalSettings: goalSettings,
      );
      if (recipeDBOs != null) {
        await _recipeRepository.addAllRecipeDBOs(recipeDBOs);
      }
      for (final meal in customMealDBOs ?? const <MealDBO>[]) {
        await customMealDataSource?.restoreCustomMeal(meal);
      }
      if (weightLogDBOs != null) {
        await _weightLogRepository.addAllEntries(weightLogDBOs);
      }
      if (waistLogDBOs != null) {
        await waistLogRepository?.addAllEntriesDBO(waistLogDBOs);
      }
      if (hipLogDBOs != null) {
        await hipLogRepository?.addAllEntriesDBO(hipLogDBOs);
      }
      if (bodyFatLogDBOs != null) {
        await _bodyFatLogRepository?.addAllEntriesDBO(bodyFatLogDBOs);
      }
      if (templateDBOs != null) {
        await _customActivityTemplateRepository.upsertAllTemplateDBOs(
          templateDBOs,
        );
      }
      if (favouriteDBOs != null) {
        // Upsert by identity while retaining favourites not in this backup.
        await _favouriteMealRepository.addAllFavouriteDBOs(favouriteDBOs);
      }
      await customTrackerRepository?.restoreBackup(
        trackerDBOs,
        trackerEventDBOs,
      );

      final recipeDir = await UserImageStorage.ensureDirectory(
        UserImageKind.recipe,
      );
      final mealDir = await UserImageStorage.ensureDirectory(
        UserImageKind.meal,
      );
      for (final entry in archive.files) {
        if (!entry.isFile) continue;
        final sanitized = UserImageStorage.sanitizeRelative(entry.name);
        if (sanitized == null) continue;
        final parts = sanitized.split('/');
        final targetDir = parts[0] == UserImageKind.recipe.subdir
            ? recipeDir
            : mealDir;
        final destPath = '${targetDir.path}/${parts[1]}';
        final destFile = File(destPath);
        await destFile.writeAsBytes(entry.content as List<int>, flush: true);
      }

      return true;
    }, startedOn: startedOn);
    return imported ?? false;
  }

  /// Symmetric CSV counterpart to [importData]. Reads a zip produced by
  /// `ExportDataUsecase.exportData(format: ExportFormat.csv)` and feeds
  /// each CSV through the matching `parse...FromCsv` helper on
  /// [CsvDataExporter]. Recipes, custom meals, photos, the weight,
  /// waist and hip logs and Custom activity templates are intentionally not
  /// handled here — CSV export omits them by design (nested or binary shapes
  /// don't flatten cleanly), so a CSV-only round trip does not restore them. A
  /// user who needs them in their backup should choose the JSON format instead.
  Future<bool> importDataCsv({
    String userActivityCsvFileName = 'user_activity.csv',
    String userIntakeCsvFileName = 'user_intake.csv',
    String trackedDayCsvFileName = 'user_tracked_day.csv',
    String? filePath,
  }) async {
    final startedOn = ProfileStamp.now();
    final archive = await _decodeArchive(filePath ?? await _pickPath());

    // Decode all three before writing any, as in [importData] (#1357).
    final activityDBOs = _decodeCsv(
      _requireEntry(archive, userActivityCsvFileName),
      CsvDataExporter.parseUserActivitiesFromCsv,
    );
    // Same pre-#775 scaling as the JSON leg: a CSV without the
    // `meal_data_version` column came from a build that wrote raw grams.
    final intakeDBOs =
        _decodeCsv(
              _requireEntry(archive, userIntakeCsvFileName),
              CsvDataExporter.parseIntakesFromCsv,
            )
            .map(OffMicronutrientRepair.repairIntake)
            .map(JsonImportUnitRepair.repairIntake)
            .toList();
    final trackedDayDBOs = _decodeCsv(
      _requireEntry(archive, trackedDayCsvFileName),
      CsvDataExporter.parseTrackedDaysFromCsv,
    );

    final keyedBy = _decodeOptional(
      archive.findFile(TrackedDayBoundaryRecord.csvFileName),
      TrackedDayBoundaryRecord.fromCsv,
    );

    final imported = await storeImportOnProfile(
      () => _writeEntriesAndRows(
        activityDBOs,
        intakeDBOs,
        trackedDayDBOs,
        keyedBy,
      ).then((_) => true),
      startedOn: startedOn,
    );
    return imported ?? false;
  }

  /// Writes the weekly weight-goal pace and the calorie taper to the active
  /// profile's user (#1395). One the backup does not carry stays as it is.
  ///
  /// Without a user there is nothing to write them to, and the body data a
  /// user needs is not in the backup, so both wait for
  /// [applyPendingUserGoalSettings].
  ///
  /// With [matchGoal], a pace that heads the other way from the user's goal
  /// is left out: that goal was chosen after the backup was read.
  Future<void> _restoreUserGoalSettings(
    GoalSettingsBackup goals, {
    bool matchGoal = false,
  }) async {
    final users = _userRepository;
    final pace = goals.weeklyWeightGoal;
    final taper = goals.caloriesTaperEnabled;
    if (users == null || (pace == null && taper == null)) return;
    if (!await users.hasUserData()) {
      _pendingUserGoals = goals;
      return;
    }

    final user = await users.getUserData();
    if (pace != null &&
        (!matchGoal || _paceFitsGoal(pace.kgPerWeek, user.goal))) {
      user.weeklyWeightGoalKg = pace.kgPerWeek;
    }
    if (taper != null) user.caloriesTaperEnabled = taper;
    await users.updateUserData(user);
  }

  /// Writes the weekly pace and the taper of an import that ran before
  /// onboarding had saved the user (#1355). Does nothing after any other.
  ///
  /// The pace overrides the goal in the calorie goal, so one that heads the
  /// other way from the goal just chosen in onboarding is dropped rather
  /// than undoing that choice; the user can set a new one in Profile.
  Future<void> applyPendingUserGoalSettings() async {
    final goals = _pendingUserGoals;
    _pendingUserGoals = null;
    if (goals != null) await _restoreUserGoalSettings(goals, matchGoal: true);
  }

  /// Whether a weekly pace of [kgPerWeek] heads where [goal] does. Clearing
  /// the pace (null) always fits.
  static bool _paceFitsGoal(double? kgPerWeek, UserWeightGoalEntity goal) {
    if (kgPerWeek == null) return true;
    return switch (goal) {
      UserWeightGoalEntity.loseWeight => kgPerWeek < 0,
      UserWeightGoalEntity.gainWeight => kgPerWeek > 0,
      UserWeightGoalEntity.maintainWeight => kgPerWeek == 0,
    };
  }

  /// Writes the entries and the rows, then moves the rows from the
  /// boundary the archive recorded, [keyedBy], onto the configured one
  /// (#1317). Under the tracked-day lock, so no writer adds an entry to a
  /// row between the import writing it and the move.
  ///
  /// The [goalSettings] go in before the move: a row it has to create starts
  /// from one with the same weekday target (#749), and the archive's rows
  /// were stored under the archive's targets.
  Future<void> _writeEntriesAndRows(
    List<UserActivityDBO> activities,
    List<IntakeDBO> intakes,
    List<TrackedDayDBO> trackedDays,
    int? keyedBy, {
    GoalSettingsBackup? goalSettings,
  }) => withTrackedDayLock(() async {
    Future<void> write() async {
      await _userActivityRepository.upsertAllUserActivityDBOs(activities);
      await _intakeRepository.upsertAllIntakeDBOs(intakes);
      if (goalSettings != null) {
        await _configRepository.setConfigGoalSettings(
          kcalAdjustment: goalSettings.kcalAdjustment,
          fixedKcalGoal: goalSettings.fixedKcalGoal,
          energyEquation: goalSettings.energyEquation,
          carbGoalPct: goalSettings.carbGoalPct,
          proteinGoalPct: goalSettings.proteinGoalPct,
          fatGoalPct: goalSettings.fatGoalPct,
          mealKcalSharesPct: goalSettings.mealKcalSharesPct,
          dailyWaterGoalMl: goalSettings.dailyWaterGoalMl,
          macroGoalsInGrams: goalSettings.macroGoalsInGrams,
          carbGoalGrams: goalSettings.carbGoalGrams,
          proteinGoalGrams: goalSettings.proteinGoalGrams,
          fatGoalGrams: goalSettings.fatGoalGrams,
          nutrientGoals: goalSettings.nutrientGoals,
          weekdayKcalTargets: goalSettings.weekdayKcalTargets,
        );
        await _restoreUserGoalSettings(goalSettings);
        if (goalSettings.extraMeals.isNotEmpty) {
          await _configRepository.addConfigExtraMeals(goalSettings.extraMeals);
        }
      }
      // Last: a restore that fails takes the archive's rows for not stored.
      await _trackedDayRepository.addAllTrackedDays(trackedDays);
    }

    final restore = _restoreTrackedDays;
    if (restore == null) return write();
    await restore(
      write,
      importedDayKeys: {for (final day in trackedDays) day.day.toParsedDay()},
      importedActivities: activities,
      keyedByOffsetMinutes: keyedBy,
    );
  });

  /// What [parse] reads from [entry], or null when the archive has no such
  /// entry. An entry [parse] refuses rejects the archive, like any other
  /// unreadable one.
  T? _decodeOptional<T>(ArchiveFile? entry, T? Function(String) parse) {
    if (entry == null) return null;
    return ExportImportFailure.guardSync(
      ExportImportFailureReason.unreadableOrWrongFormat,
      'Could not parse ${entry.name}',
      () => parse(utf8.decode(entry.content as List<int>)),
    );
  }

  /// Lets the user pick a file and returns its path.
  ///
  /// A dismissed picker is [ExportImportFailureReason.cancelled], which is
  /// not an error, and is kept apart from the ways a pick can be wrong
  /// (#1103). A pick the plugin could not hand back as a path is
  /// [ExportImportFailureReason.unreadableOrWrongFormat].
  Future<String> _pickPath() async {
    final result = await _pickFile();
    if (result == null) {
      throw const ExportImportFailure(
        ExportImportFailureReason.cancelled,
        'The user dismissed the file picker',
      );
    }
    return result.path ??
        (throw ExportImportFailure(
          ExportImportFailureReason.unreadableOrWrongFormat,
          'The file picker returned "${result.name}" without a readable path',
        ));
  }

  /// Decodes the file at [path] as a zip.
  ///
  /// A file that cannot be read and bytes the zip decoder rejects are
  /// [ExportImportFailureReason.unreadableOrWrongFormat]. Note that the
  /// decoder accepts a plain `.csv` as an *empty* archive rather than
  /// rejecting it — that case is caught by [_missingEntry] instead.
  Future<Archive> _decodeArchive(String path) async {
    final zipBytes = await ExportImportFailure.guard(
      ExportImportFailureReason.unreadableOrWrongFormat,
      'Could not read the file $path',
      () => File(path).readAsBytes(),
    );
    return ExportImportFailure.guardSync(
      ExportImportFailureReason.unreadableOrWrongFormat,
      'The file $path is not a zip archive',
      () => ZipDecoder().decodeBytes(zipBytes),
    );
  }

  /// The archive's [entryName] entry, or [_missingEntry] when it has none.
  ArchiveFile _requireEntry(Archive archive, String entryName) =>
      archive.findFile(entryName) ?? (throw _missingEntry(entryName));

  /// A zip that decodes but lacks a required entry is some other zip, not
  /// an OpenNutriTracker backup.
  ExportImportFailure _missingEntry(String entryName) => ExportImportFailure(
    ExportImportFailureReason.unreadableOrWrongFormat,
    'Required entry $entryName not found in the archive',
  );

  /// Decodes one archive entry holding a JSON array of [T] objects. A
  /// decode or `fromJson` failure is reported as wrong format rather than
  /// escaping as a bare `FormatException` / `TypeError`.
  List<T> _decodeJsonList<T>(
    ArchiveFile entry,
    T Function(Map<String, dynamic>) fromJson,
  ) {
    return ExportImportFailure.guardSync(
      ExportImportFailureReason.unreadableOrWrongFormat,
      'Could not parse ${entry.name}',
      () {
        final jsonString = utf8.decode(entry.content as List<int>);
        return (_decodeFinite(jsonString) as List)
            .cast<Map<String, dynamic>>()
            .map(fromJson)
            .toList();
      },
    );
  }

  /// The keys the bundle's files keep a date under.
  static const _dateKeys = {
    'addedAt',
    'createdAt',
    'date',
    'dateTime',
    'day',
    'updatedAt',
  };

  /// [StrictImportValues.decodeJson] for a file of the bundle. The CSV reader
  /// refuses `Infinity` the same way.
  static Object? _decodeFinite(String source) =>
      StrictImportValues.decodeJson(source, dateKeys: _dateKeys);

  /// CSV counterpart of [_decodeJsonList].
  List<T> _decodeCsv<T>(ArchiveFile entry, List<T> Function(String) parse) {
    return ExportImportFailure.guardSync(
      ExportImportFailureReason.unreadableOrWrongFormat,
      'Could not parse ${entry.name}',
      () => parse(utf8.decode(entry.content as List<int>)),
    );
  }
}
