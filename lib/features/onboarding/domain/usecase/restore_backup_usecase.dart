import 'package:logging/logging.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/features/settings/domain/export_import_failure.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_data_usecase.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/export_import_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';

/// How a restore from the onboarding intro page ended (#1355).
enum RestoreBackupOutcome {
  /// The backup's diary, recipes, weight log, favourites and goal settings
  /// are now in the profile being set up.
  restored,

  /// The user dismissed the file picker. Nothing was written.
  cancelled,

  /// The picked file is not a backup this app can read, or the import
  /// failed. [ImportDataUsecase] decodes every entry before it writes one,
  /// so a file that does not decode leaves the profile untouched.
  /// An [ExportImportFailureReason.importIncomplete] did write a part.
  failed,

  /// The active profile already has a body profile, so it is not a new
  /// one. Refused before the picker opens, so nothing was written.
  profileHasData,
}

class RestoreBackupResult {
  final RestoreBackupOutcome outcome;

  /// Why the restore failed, for the message. Set only for
  /// [RestoreBackupOutcome.failed].
  final ExportImportFailureReason? failureReason;

  const RestoreBackupResult(this.outcome, [this.failureReason]);
}

/// Restores a JSON backup into the profile onboarding is setting up, so a
/// user moving phones does not have to finish the wizard before importing
/// (#1355).
///
/// It runs the same [ImportDataUsecase.importData] as Settings → Import,
/// with the same file names, so a backup is accepted or rejected exactly
/// as it is there. The backup carries no body profile (height, weight,
/// birthday, PAL, goal; see `docs/export-format.md`), so onboarding still
/// asks for those afterwards.
class RestoreBackupUsecase {
  static final _log = Logger('RestoreBackupUsecase');

  final ImportDataUsecase _importDataUsecase;

  /// Whether the active profile already has a body profile.
  final Future<bool> Function() _hasUserData;

  /// Whether the active profile holds anything a backup brings back.
  final Future<bool> Function() _hasDiaryData;

  final SettingsBloc Function() _settingsBloc;

  RestoreBackupUsecase(
    this._importDataUsecase, {
    required Future<bool> Function() hasUserData,
    required Future<bool> Function() hasDiaryData,
    required SettingsBloc Function() settingsBloc,
  }) : _hasUserData = hasUserData,
       _hasDiaryData = hasDiaryData,
       _settingsBloc = settingsBloc;

  /// Whether the active profile's boxes hold diary data a backup restores:
  /// meals, activities, tracked days, weigh-ins or favourites.
  static bool holdsDiaryData(HiveDBProvider hive) =>
      hive.intakeBox.isNotEmpty ||
      hive.userActivityBox.isNotEmpty ||
      hive.trackedDayBox.isNotEmpty ||
      hive.weightLogBox.isNotEmpty ||
      hive.favouriteMealBox.isNotEmpty;

  /// Whether an earlier launch restored a backup that onboarding never
  /// finished: diary data, but no body profile yet.
  ///
  /// Onboarding keeps no diary of its own before the body profile is saved,
  /// so data there came from a restore, also one stopped partway. Asked
  /// when onboarding opens, so a restore the app was closed in the middle
  /// of still keeps the demo, which would wipe it, off, and is finished
  /// once the body profile is saved. A failed check counts as none.
  Future<bool> hasUnfinishedRestore() async {
    try {
      return !await _hasUserData() && await _hasDiaryData();
    } catch (error, stackTrace) {
      _log.warning(
        'Could not check for an unfinished restore',
        error,
        stackTrace,
      );
      return false;
    }
  }

  /// Lets the user pick a backup and writes it to the active profile.
  ///
  /// Only the JSON bundle is offered: it is the format meant for restoring.
  /// The CSV bundle leaves out recipes, the weight log, favourites and the
  /// goal settings, and stays available under Settings → Import.
  Future<RestoreBackupResult> restore() async {
    // Onboarding always runs on a profile without a body profile: a first
    // run, a profile just added, or one the demo wiped. A profile that has
    // one is in use, and merging a backup into it from here would skip the
    // Settings dialog that says what an import does.
    if (await _hasUserData()) {
      return const RestoreBackupResult(RestoreBackupOutcome.profileHasData);
    }

    try {
      final imported = await _importDataUsecase.importData(
        ExportImportBloc.userActivityJsonFileName,
        ExportImportBloc.userIntakeJsonFileName,
        ExportImportBloc.trackedDayJsonFileName,
        ExportImportBloc.recipeJsonFileName,
        ExportImportBloc.weightLogJsonFileName,
        ExportImportBloc.customActivityTemplateJsonFileName,
        goalSettingsJsonFileName: ExportImportBloc.goalSettingsJsonFileName,
        favouriteJsonFileName: ExportImportBloc.favouriteJsonFileName,
      );
      if (imported) {
        return const RestoreBackupResult(RestoreBackupOutcome.restored);
      }
      // A profile switch overtook the import, which then wrote nothing.
      _log.warning('Restore abandoned: the active profile changed');
      return const RestoreBackupResult(
        RestoreBackupOutcome.failed,
        ExportImportFailureReason.unexpected,
      );
    } on ExportImportFailure catch (error, stackTrace) {
      if (error.reason == ExportImportFailureReason.cancelled) {
        return const RestoreBackupResult(RestoreBackupOutcome.cancelled);
      }
      _log.severe('Restore failed (${error.reason.name})', error, stackTrace);
      return RestoreBackupResult(RestoreBackupOutcome.failed, error.reason);
    } catch (error, stackTrace) {
      _log.severe('Restore failed (unexpected)', error, stackTrace);
      return const RestoreBackupResult(
        RestoreBackupOutcome.failed,
        ExportImportFailureReason.unexpected,
      );
    }
  }

  /// Finishes the restore once onboarding has saved the body profile:
  /// writes the goal settings that live on it, then recomputes today's
  /// goals.
  ///
  /// Settings → Import does both right away, but during onboarding there is
  /// no body profile yet. Until this runs, a row for today that came with
  /// the backup still holds the goals of the device it was exported on, and
  /// the Diary reads them off that row. A failure is logged: the data is
  /// already restored, and Home computes today's goal live.
  Future<void> finish() async {
    try {
      await _importDataUsecase.applyPendingUserGoalSettings();
      final settings = _settingsBloc();
      final day = await settings.getCurrentLogicalDay();
      await settings.updateTrackedDay(day);
      await settings.applyUserNutrientGoals(day);
    } catch (error, stackTrace) {
      _log.warning(
        'Could not finish the restore after onboarding',
        error,
        stackTrace,
      );
    }
  }
}
