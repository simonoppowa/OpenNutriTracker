import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:file_picker/file_picker.dart';
import 'package:meta/meta.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/dbo/favourite_meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/recipe_dbo.dart';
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
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/csv_data_exporter.dart';
import 'package:opennutritracker/core/utils/day_range.dart';
import 'package:opennutritracker/core/utils/export_write_verifier.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/core/utils/user_image_storage.dart';
import 'package:opennutritracker/features/settings/domain/custom_meal_backup.dart';
import 'package:opennutritracker/features/settings/domain/export_import_failure.dart';
import 'package:opennutritracker/features/settings/domain/goal_settings_backup.dart';
import 'package:opennutritracker/features/settings/domain/health_deletions_backup.dart';
import 'package:opennutritracker/features/settings/domain/tracked_day_boundary_record.dart';

/// The two export shapes available from Settings → Export / Import App Data.
/// JSON is the canonical backup-and-restore format the app re-imports from;
/// CSV is a one-way spreadsheet-friendly view for analysis / sharing.
enum ExportFormat { json, csv }

/// Hands [bytes] to the platform's save dialog, offering [fileName].
///
/// Returns where the platform says the file went, or null when the user
/// dismissed the dialog. Throws when the platform reports the write failed.
typedef SaveExportFile =
    Future<Uri?> Function(String fileName, Uint8List bytes);

Future<Uri?> _saveWithFilePicker(String fileName, Uint8List bytes) =>
    FilePicker.saveFile(
      fileName: fileName,
      type: FileType.custom,
      allowedExtensions: [_exportExtension],
      bytes: bytes,
    );

const _exportExtension = 'zip';

/// An export whose bytes reached the location the user picked.
class SavedExport {
  /// The name the file was saved under, when the platform's answer carries
  /// one.
  ///
  /// It can differ from the name offered in the save dialog: Android's
  /// document providers rename a file that would replace an existing one,
  /// so a second export to Downloads lands as
  /// `opennutritracker-export (1).zip` (#763). Null when the answer names
  /// no file, for example a Downloads document id like `msf:1234`.
  final String? fileName;

  const SavedExport({this.fileName});
}

class ExportDataUsecase {
  final UserActivityRepository _userActivityRepository;
  final IntakeRepository _intakeRepository;
  final TrackedDayRepository _trackedDayRepository;
  final RecipeRepository _recipeRepository;
  final CustomMealDataSource _customMealDataSource;
  final WeightLogRepository _weightLogRepository;
  final CustomActivityTemplateRepository _customActivityTemplateRepository;
  final ConfigRepository _configRepository;
  final FavouriteMealRepository _favouriteMealRepository;

  /// Null only in tests that do not look at the user's goal settings.
  final UserRepository? _userRepository;

  /// Null only in tests that do not look at the waist log.
  final WaistLogRepository? _waistLogRepository;

  /// Null only in tests that do not look at the hip log.
  final HipLogRepository? _hipLogRepository;

  /// Null only in tests that do not look at the body fat log.
  final BodyFatLogRepository? _bodyFatLogRepository;

  /// Null only in tests that do not look at the custom trackers.
  final CustomTrackerRepository? _customTrackerRepository;

  /// Seam for tests: `FilePicker.saveFile` is static and needs a platform
  /// channel.
  final SaveExportFile _saveFile;

  ExportDataUsecase(
    this._userActivityRepository,
    this._intakeRepository,
    this._trackedDayRepository,
    this._recipeRepository,
    this._customMealDataSource,
    this._weightLogRepository,
    this._customActivityTemplateRepository,
    this._configRepository,
    this._favouriteMealRepository, {
    UserRepository? userRepository,
    WaistLogRepository? waistLogRepository,
    HipLogRepository? hipLogRepository,
    CustomTrackerRepository? customTrackerRepository,
    SaveExportFile saveFile = _saveWithFilePicker,
    BodyFatLogRepository? bodyFatLogRepository,
  }) : _userRepository = userRepository,
       _waistLogRepository = waistLogRepository,
       _hipLogRepository = hipLogRepository,
       _bodyFatLogRepository = bodyFatLogRepository,
       _customTrackerRepository = customTrackerRepository,
       _saveFile = saveFile;

  /// Exports user activity, intake, tracked day, recipe, custom meal,
  /// weight-log, body-fat-log, waist-log, hip-log, Custom activity template,
  /// favourites and custom tracker data, plus the profile's goal settings, to
  /// a zip at a user-specified location, in the [format] the user picked.
  ///
  /// JSON export contains JSON files only and is what the app re-imports
  /// from. CSV export contains CSV files only and is intended for
  /// opening in a spreadsheet — recipes, custom meals, photos, the weight
  /// body fat, waist and hip logs, Custom activity templates, goal settings,
  /// favourites and custom trackers are omitted from CSV because their shape
  /// doesn't flatten cleanly. A user who wants both can run the export twice.
  /// See `docs/export-format.md` for the schema.
  ///
  /// With a [range], only what the Diary lists on those days goes in; see
  /// [assembleArchive].
  ///
  /// Returns the [SavedExport] once the zip is written, or null when the
  /// user dismissed the save dialog. A save under another name than
  /// [exportZipFileName] is a success too: the platform picked a free name
  /// rather than replace an older export (#763).
  Future<SavedExport?> exportData(
    String exportZipFileName,
    String userActivityJsonFileName,
    String userIntakeJsonFileName,
    String trackedDayJsonFileName,
    String recipeJsonFileName,
    String weightLogJsonFileName,
    String customActivityTemplateJsonFileName, {
    ExportFormat format = ExportFormat.json,
    String favouriteJsonFileName = 'user_favourites.json',
    String userActivityCsvFileName = 'user_activity.csv',
    String userIntakeCsvFileName = 'user_intake.csv',
    String trackedDayCsvFileName = 'user_tracked_day.csv',
    String goalSettingsJsonFileName = 'goal_settings.json',
    DayRange? range,
  }) async {
    final archive = await assembleArchive(
      format: format,
      range: range,
      userActivityJsonFileName: userActivityJsonFileName,
      userIntakeJsonFileName: userIntakeJsonFileName,
      trackedDayJsonFileName: trackedDayJsonFileName,
      recipeJsonFileName: recipeJsonFileName,
      weightLogJsonFileName: weightLogJsonFileName,
      customActivityTemplateJsonFileName: customActivityTemplateJsonFileName,
      goalSettingsJsonFileName: goalSettingsJsonFileName,
      favouriteJsonFileName: favouriteJsonFileName,
      userActivityCsvFileName: userActivityCsvFileName,
      userIntakeCsvFileName: userIntakeCsvFileName,
      trackedDayCsvFileName: trackedDayCsvFileName,
    );

    // Save the zip file to the user-specified location
    final zipBytes = ZipEncoder().encode(archive);
    if (zipBytes.isEmpty) {
      // We built the archive ourselves a few lines up, so this should be
      // unreachable — but if it ever happens, fail loudly rather than
      // handing FilePicker.saveFile an empty payload and calling that
      // a successful export.
      throw StateError('Export archive was empty, refusing to save it');
    }

    // Anything the save dialog or the read-back check throws is a failure
    // to get the bytes onto disk, and is reported as such (#1103) — the
    // verifier's StateError in particular carries the path and the byte
    // count that make it diagnosable.
    return ExportImportFailure.guard(
      ExportImportFailureReason.writeFailed,
      'Could not save $exportZipFileName',
      () async {
        final savedUri = await _saveFile(
          exportZipFileName,
          Uint8List.fromList(zipBytes),
        );

        if (savedUri == null) {
          // User cancelled the save dialog.
          return null;
        }

        // Reads back whatever savedUri points at, so a renamed file is
        // checked at its new name, not the one we offered.
        ExportWriteVerifier.verify(savedUri, zipBytes.length);
        return SavedExport(fileName: _savedFileName(savedUri));
      },
    );
  }

  /// The file name at the end of [savedUri], or null when it is not one.
  ///
  /// Android hands back the saved document's URI path. It ends in the file
  /// name when the user saves through the device's storage root
  /// (`/document/primary:Download/x (1).zip`), but is an opaque id when
  /// they save through the Downloads root (`/document/2106` on a Pixel 6,
  /// `/document/msf:1234` elsewhere). Only a last segment ending in `.zip`
  /// is taken for a name, so an id is never shown to the user as one.
  ///
  /// Saved with no folder in between, the segment starts with the volume
  /// (`/document/primary:x.zip`, `home:` for the Documents root, an id like
  /// `1A2B-3C4D:` for an SD card), which is no part of the name.
  ///
  /// Only the last segment is decoded, and a name that does not decode
  /// (`%FF` is valid URI syntax but not UTF-8) is left unknown. The file is
  /// already written by now, so this must never throw: anything thrown
  /// here would be reported as a failed write.
  static String? _savedFileName(Uri savedUri) {
    final segments = savedUri.path.split('/');
    final startsWithVolume =
        !savedUri.isScheme('file') &&
        segments.length > 1 &&
        segments[segments.length - 2] == 'document';
    String last;
    try {
      last = Uri.decodeComponent(segments.last);
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
    if (startsWithVolume) last = last.substring(last.indexOf(':') + 1);
    if (!last.toLowerCase().endsWith('.$_exportExtension')) return null;
    return last;
  }

  /// Builds the bundle in memory, without touching the file picker.
  ///
  /// Split out so a test can assert what actually lands in the archive.
  /// Before this seam existed, the only thing covered was which photo
  /// paths get *collected*. Nothing checked that
  /// the bytes reached the zip under the right name, which is the half of
  /// #1061 that matters to someone restoring a backup.
  ///
  /// Extracted from @AzazelSensei's #1083, which had the seam and the test
  /// this exists for. The automatic export (#1356) uses it too.
  ///
  /// With a [range] the bundle is a part of the diary to hand to someone,
  /// not a backup (#694). It holds the intakes and activities listed on
  /// those days, the rows of the days that have either, and the photos on
  /// those intakes. Everything that belongs to the profile rather than to a
  /// day (recipes, saved custom meals, favourites, weight log, templates,
  /// goal settings, health deletions) stays out. A row without an entry is
  /// left out because it would read as a day of 0 kcal.
  Future<Archive> assembleArchive({
    required ExportFormat format,
    required String userActivityJsonFileName,
    required String userIntakeJsonFileName,
    required String trackedDayJsonFileName,
    required String recipeJsonFileName,
    required String weightLogJsonFileName,
    required String customActivityTemplateJsonFileName,
    String goalSettingsJsonFileName = 'goal_settings.json',
    String favouriteJsonFileName = 'user_favourites.json',
    String userActivityCsvFileName = 'user_activity.csv',
    String userIntakeCsvFileName = 'user_intake.csv',
    String trackedDayCsvFileName = 'user_tracked_day.csv',
    DayRange? range,
  }) async {
    final archive = Archive();
    final imagePaths = <String>[];

    // Serialize the data and its boundary together before a boundary move
    // or profile switch can change either half of the backup.
    await withTrackedDayLock(() async {
      final config = await _configRepository.getConfigDBO();
      final offsetMinutes = ConfigEntity.fromConfigDBO(
        config,
      ).dayStartOffsetTotalMinutes;
      // The days in [range] with an entry the export carries.
      final exportedDays = <String>{};
      // Also notes the day in [exportedDays], so the entries and activities
      // have to be filtered before the tracked days.
      bool takeIfInRange(DateTime moment, {bool clockReading = false}) {
        if (range == null) return true;
        final key = DayBoundaryCalc.dayKeyOf(
          moment,
          offsetMinutes,
          clockReading: clockReading,
        );
        if (!range.containsKey(key)) return false;
        exportedDays.add(key);
        return true;
      }

      // Activity dataset
      final fullUserActivity = [
        for (final activity
            in await _userActivityRepository.getAllUserActivityDBO())
          // An imported workout's date is always a clock reading, as in
          // UserActivityDataSource.
          if (takeIfInRange(
            activity.loggedWallClock,
            clockReading: activity.externalId != null,
          ))
            activity,
      ];
      if (format == ExportFormat.json) {
        final bytes = utf8.encode(
          jsonEncode(fullUserActivity.map((a) => a.toJson()).toList()),
        );
        archive.addFile(
          ArchiveFile(userActivityJsonFileName, bytes.length, bytes),
        );
      } else {
        final bytes = utf8.encode(
          CsvDataExporter.userActivitiesToCsv(fullUserActivity),
        );
        archive.addFile(
          ArchiveFile(userActivityCsvFileName, bytes.length, bytes),
        );
      }

      // Intake dataset
      final fullIntake = [
        for (final intake in await _intakeRepository.getAllIntakesDBO())
          if (takeIfInRange(intake.loggedWallClock)) intake,
      ];
      if (format == ExportFormat.json) {
        final bytes = utf8.encode(
          jsonEncode(fullIntake.map((i) => i.toJson()).toList()),
        );
        archive.addFile(
          ArchiveFile(userIntakeJsonFileName, bytes.length, bytes),
        );
      } else {
        final bytes = utf8.encode(CsvDataExporter.intakesToCsv(fullIntake));
        archive.addFile(
          ArchiveFile(userIntakeCsvFileName, bytes.length, bytes),
        );
      }

      // Tracked day dataset
      final fullTrackedDay = [
        for (final row in await _trackedDayRepository.getAllTrackedDaysDBO())
          if (range == null ||
              exportedDays.contains(row.calendarDay.toParsedDay()))
            row,
      ];
      if (format == ExportFormat.json) {
        final bytes = utf8.encode(
          jsonEncode(fullTrackedDay.map((d) => d.toJson()).toList()),
        );
        archive.addFile(
          ArchiveFile(trackedDayJsonFileName, bytes.length, bytes),
        );
      } else {
        final bytes = utf8.encode(
          CsvDataExporter.trackedDaysToCsv(fullTrackedDay),
        );
        archive.addFile(
          ArchiveFile(trackedDayCsvFileName, bytes.length, bytes),
        );
      }

      // The boundary those rows are keyed by (#1317), so a restore under
      // another one can move them. Left out while this profile's rows have
      // none on record, which reads the same as a bundle from before it.
      final keyedBy = config.trackedDaysOffsetMinutes;
      if (keyedBy != null) {
        final bytes = utf8.encode(
          format == ExportFormat.json
              ? TrackedDayBoundaryRecord.toJson(keyedBy)
              : TrackedDayBoundaryRecord.toCsv(keyedBy),
        );
        final name = format == ExportFormat.json
            ? TrackedDayBoundaryRecord.jsonFileName
            : TrackedDayBoundaryRecord.csvFileName;
        archive.addFile(ArchiveFile(name, bytes.length, bytes));
      }

      if (range != null) {
        if (format == ExportFormat.json) {
          imagePaths.addAll(
            userImagePaths(
              recipes: const [],
              customMeals: const [],
              intakes: fullIntake,
            ),
          );
        }
        return;
      }

      // Recipes, photos, weight log and Custom activity templates — JSON
      // only. The recipe shape doesn't flatten to CSV without lossy
      // denormalisation; meal / recipe photos are binary blobs; the
      // weight log is a JSON-only dataset for now; templates are a small
      // JSON-only convenience. A user who needs spreadsheet-shaped
      // recipes can fall back to the dedicated Sample / Import recipes
      // CSV path under Import Custom Meal Data.
      if (format == ExportFormat.json) {
        final fullRecipes = _recipeRepository.getAllRecipesDBO();
        final recipeBytes = utf8.encode(
          jsonEncode(fullRecipes.map((r) => r.toJson()).toList()),
        );
        archive.addFile(
          ArchiveFile(recipeJsonFileName, recipeBytes.length, recipeBytes),
        );

        // The saved custom meals. The diary holds only those that were
        // logged, so without this file a restore on another device lost the
        // rest, and left the saved meals empty (#1752).
        final customMeals = _customMealDataSource.getAllCustomMeals();
        final customMealBytes = utf8.encode(
          jsonEncode(customMeals.map(CustomMealBackup.toJson).toList()),
        );
        archive.addFile(
          ArchiveFile(
            CustomMealBackup.jsonFileName,
            customMealBytes.length,
            customMealBytes,
          ),
        );

        // Export the current library version while preserving when it was
        // starred.
        final fullFavourites = await _favouriteMealRepository
            .getAllFavouritesDBO();
        final favouriteBytes = utf8.encode(
          jsonEncode(fullFavourites.map((f) => f.toJson()).toList()),
        );
        archive.addFile(
          ArchiveFile(
            favouriteJsonFileName,
            favouriteBytes.length,
            favouriteBytes,
          ),
        );

        // Every user-attached photo, under its relative slug (e.g.
        // `recipe_images/<id>.webp`). The slug matches what we persist on
        // the DBO, so import can drop the bytes back into place without
        // translating filenames.
        imagePaths.addAll(
          userImagePaths(
            recipes: fullRecipes,
            customMeals: customMeals,
            intakes: fullIntake,
            favourites: fullFavourites,
          ),
        );

        // Weight-log dataset
        final fullWeightLog = await _weightLogRepository.getAllEntriesDBO();
        final weightLogBytes = utf8.encode(
          jsonEncode(fullWeightLog.map((entry) => entry.toJson()).toList()),
        );
        archive.addFile(
          ArchiveFile(
            weightLogJsonFileName,
            weightLogBytes.length,
            weightLogBytes,
          ),
        );

        // Waist-log dataset (#1629)
        final waistLogRepository = _waistLogRepository;
        if (waistLogRepository != null) {
          final fullWaistLog = await waistLogRepository.getAllEntriesDBO();
          final waistLogBytes = utf8.encode(
            jsonEncode(fullWaistLog.map((entry) => entry.toJson()).toList()),
          );
          archive.addFile(
            ArchiveFile(
              WaistLogRepository.backupFileName,
              waistLogBytes.length,
              waistLogBytes,
            ),
          );
        }

        // Hip-log dataset (#1629)
        final hipLogRepository = _hipLogRepository;
        if (hipLogRepository != null) {
          final fullHipLog = await hipLogRepository.getAllEntriesDBO();
          final hipLogBytes = utf8.encode(
            jsonEncode(fullHipLog.map((entry) => entry.toJson()).toList()),
          );
          archive.addFile(
            ArchiveFile(
              HipLogRepository.backupFileName,
              hipLogBytes.length,
              hipLogBytes,
            ),
          );
        }

        // Body-fat dataset (#1287)
        final bodyFatLogRepository = _bodyFatLogRepository;
        if (bodyFatLogRepository != null) {
          final fullBodyFatLog = await bodyFatLogRepository.getAllEntriesDBO();
          final bodyFatLogBytes = utf8.encode(
            jsonEncode(fullBodyFatLog.map((entry) => entry.toJson()).toList()),
          );
          archive.addFile(
            ArchiveFile(
              BodyFatLogRepository.backupFileName,
              bodyFatLogBytes.length,
              bodyFatLogBytes,
            ),
          );
        }

        // Custom activity templates (#70 follow-up)
        final fullTemplates = await _customActivityTemplateRepository
            .allTemplateDBOs();
        final templatesBytes = utf8.encode(
          jsonEncode(
            fullTemplates.map((template) => template.toJson()).toList(),
          ),
        );
        archive.addFile(
          ArchiveFile(
            customActivityTemplateJsonFileName,
            templatesBytes.length,
            templatesBytes,
          ),
        );

        // The custom trackers and what was logged on them (#1304), whether
        // or not they are switched on.
        final customTrackers = _customTrackerRepository;
        if (customTrackers != null) {
          for (final (name, rows) in [
            (
              CustomTrackerRepository.trackersFileName,
              customTrackers.getAllTrackersDBO().map((t) => t.toJson()),
            ),
            (
              CustomTrackerRepository.eventsFileName,
              customTrackers.getAllEventsDBO().map((e) => e.toJson()),
            ),
          ]) {
            final bytes = utf8.encode(jsonEncode(rows.toList()));
            archive.addFile(ArchiveFile(name, bytes.length, bytes));
          }
        }

        // The profile's goal settings (#1363), so a restore after a reset or
        // a reinstall brings back the goals and not just the diary. The
        // weekly pace and the taper come from the user (#1395).
        final users = _userRepository;
        final goalSettings = GoalSettingsBackup.fromConfigDBO(
          config,
          user: users != null && await users.hasUserData()
              ? await users.getUserDBO()
              : null,
        );
        final goalSettingsBytes = utf8.encode(
          jsonEncode(goalSettings.toJson()),
        );
        archive.addFile(
          ArchiveFile(
            goalSettingsJsonFileName,
            goalSettingsBytes.length,
            goalSettingsBytes,
          ),
        );

        // The health records the user deleted (#1422), so the health import
        // does not bring them back after a restore. Left out when there are
        // none, which reads the same as a bundle from before the file.
        final healthDeletions = HealthDeletionsBackup.toJson(
          ConfigDataSource.datedHealthDeletions(config),
          now: DateTime.now(),
          lastImportAt: config.healthLastImportAt,
        );
        if (healthDeletions != null) {
          final bytes = utf8.encode(healthDeletions);
          archive.addFile(
            ArchiveFile(
              HealthDeletionsBackup.jsonFileName,
              bytes.length,
              bytes,
            ),
          );
        }
      }
    });

    for (final path in imagePaths) {
      await _addUserImage(archive, path);
    }
    return archive;
  }

  /// The relative slug of every user-attached photo that belongs in a JSON
  /// bundle, in archive order and without repeats.
  ///
  /// **Intakes are a source in their own right, not a duplicate of the
  /// templates.** A custom meal logged with *Save for next time* off writes
  /// no custom-meal record ([`edit_meal_screen`], #249), but the intake keeps
  /// its `localImagePath` and the diary card renders it. Gathering only from
  /// recipes and custom meals therefore put the reference in the JSON and
  /// left the bytes out of the zip, so a restore lost the photo with nothing
  /// failing anywhere (#1061).
  ///
  /// Deduplicated because the ordinary case — a saved custom meal that has
  /// also been logged — reaches this twice, and two archive entries with one
  /// name would double the bundle for every photographed meal.
  ///
  /// Pure, and separated from the file reads for that reason: which photos
  /// belong in the bundle is the part worth testing, and it needs no
  /// filesystem to answer.
  @visibleForTesting
  static List<String> userImagePaths({
    required Iterable<RecipeDBO> recipes,
    required Iterable<MealDBO> customMeals,
    required Iterable<IntakeDBO> intakes,
    Iterable<FavouriteMealDBO> favourites = const [],
  }) {
    final seen = <String>{};
    final paths = <String>[];

    void add(String? relativePath) {
      if (relativePath == null) return;
      final sanitized = UserImageStorage.sanitizeRelative(relativePath);
      if (sanitized == null || !seen.add(sanitized)) return;
      paths.add(sanitized);
    }

    for (final recipe in recipes) {
      add(recipe.imagePath);
    }
    for (final meal in customMeals) {
      add(meal.localImagePath);
    }
    for (final intake in intakes) {
      add(intake.meal.localImagePath);
    }
    for (final favourite in favourites) {
      add(favourite.meal.localImagePath);
    }
    return paths;
  }

  /// Adds the bytes for one already-sanitized slug, if the file is still
  /// there. A missing file is not an error: the photo may have been cleared
  /// by the OS, and losing one image is not worth failing an export over.
  Future<void> _addUserImage(Archive archive, String sanitized) async {
    final absolute = await UserImageStorage.absolutePath(sanitized);
    final file = File(absolute);
    if (!await file.exists()) return;
    final bytes = await file.readAsBytes();
    archive.addFile(ArchiveFile(sanitized, bytes.length, bytes));
  }
}
