import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/kcal_schedule_entity.dart';
import 'package:opennutritracker/core/utils/day_range.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/reload_diary_and_trends.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/core/utils/schema_org_recipe_parser.dart';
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
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';

part 'export_import_event.dart';

part 'export_import_state.dart';

class ExportImportBloc extends Bloc<ExportImportEvent, ExportImportState> {
  static const exportZipFileName = 'opennutritracker-export.zip';

  /// Names its days, so the zips of two periods cannot be mixed up and
  /// neither passes for a full backup.
  static String rangeExportZipFileName(DayRange range) =>
      'opennutritracker-export-${range.startKey}-to-${range.endKey}.zip';

  static const userActivityJsonFileName = 'user_activity.json';
  static const userIntakeJsonFileName = 'user_intake.json';
  static const trackedDayJsonFileName = 'user_tracked_day.json';
  static const recipeJsonFileName = 'user_recipes.json';
  static const weightLogJsonFileName = 'weight_log.json';
  // #70 follow-up: saved Custom activity templates (name + typical kcal).
  static const customActivityTemplateJsonFileName =
      'custom_activity_templates.json';
  // #1363: the profile's goal settings (kcal adjustment, macro split,
  // per-meal shares, water goal).
  static const goalSettingsJsonFileName = 'goal_settings.json';
  // #1307: the active profile's starred foods and meals.
  static const favouriteJsonFileName = 'user_favourites.json';

  static final _log = Logger('ExportImportBloc');

  final ExportDataUsecase _exportDataUsecase;
  final ImportDataUsecase _importDataUsecase;
  final ImportMealsCsvUsecase _importMealsCsvUsecase;
  final ImportRecipesCsvUsecase _importRecipesCsvUsecase;
  final DownloadSampleCsvUsecase _downloadSampleCsvUsecase;
  final DownloadSampleJsonUsecase _downloadSampleJsonUsecase;
  final ImportMealsJsonUsecase _importMealsJsonUsecase;
  final ImportRecipesJsonUsecase _importRecipesJsonUsecase;
  final SettingsBloc _settingsBloc;

  ExportImportBloc(
    this._exportDataUsecase,
    this._importDataUsecase,
    this._importMealsCsvUsecase,
    this._importRecipesCsvUsecase,
    this._downloadSampleCsvUsecase,
    this._downloadSampleJsonUsecase,
    this._importMealsJsonUsecase,
    this._importRecipesJsonUsecase,
    this._settingsBloc,
  ) : super(ExportImportInitial()) {
    on<ExportDataEvent>((event, emit) async {
      try {
        emit(ExportImportLoadingState());

        final range = event.range;
        final result = await _exportDataUsecase.exportData(
          range == null ? exportZipFileName : rangeExportZipFileName(range),
          userActivityJsonFileName,
          userIntakeJsonFileName,
          trackedDayJsonFileName,
          recipeJsonFileName,
          weightLogJsonFileName,
          customActivityTemplateJsonFileName,
          format: event.format,
          goalSettingsJsonFileName: goalSettingsJsonFileName,
          favouriteJsonFileName: favouriteJsonFileName,
          range: range,
        );

        if (result != null) {
          emit(ExportImportSuccess(savedFileName: result.fileName));
        } else {
          emit(ExportImportInitial());
        }
      } catch (e, stackTrace) {
        emit(_failed('Export (${event.format.name})', e, stackTrace));
      }
    });

    on<ImportDataEvent>((event, emit) async {
      var previousTargets = KcalScheduleEntity.none;
      try {
        emit(ExportImportLoadingState());

        previousTargets = await _kcalSchedule();
        final result = event.format == ExportFormat.csv
            ? await _importDataUsecase.importDataCsv(filePath: event.filePath)
            : await _importDataUsecase.importData(
                userActivityJsonFileName,
                userIntakeJsonFileName,
                trackedDayJsonFileName,
                recipeJsonFileName,
                weightLogJsonFileName,
                customActivityTemplateJsonFileName,
                goalSettingsJsonFileName: goalSettingsJsonFileName,
                favouriteJsonFileName: favouriteJsonFileName,
                filePath: event.filePath,
              );
        if (result) {
          await _syncTodayGoals(previousTargets);
          emit(ExportImportSuccess());
          _reloadAfterRestore();
        } else {
          emit(ExportImportInitial());
        }
      } catch (e, stackTrace) {
        final incomplete = _isIncomplete(e);
        if (incomplete) await _syncTodayGoals(previousTargets);
        emit(_failed('Import (${event.format.name})', e, stackTrace));
        if (incomplete) _reloadAfterRestore();
      }
    });

    on<ImportMealsCsvEvent>((event, emit) async {
      try {
        emit(ExportImportLoadingState());
        final result = await _importMealsCsvUsecase.importFromPickedFile();
        if (result == null) {
          // User cancelled the file picker — go back to initial.
          emit(ExportImportInitial());
        } else if (result.imported == 0) {
          emit(CsvImportErrorState(result.errorMessages));
        } else {
          emit(CsvImportResultState(
            imported: result.imported,
            skipped: result.skipped,
            errorMessages: result.errorMessages,
            anyHadBarcode: result.anyImportedHadBarcode,
          ));
          _reloadEntries();
        }
      } catch (e, stackTrace) {
        _log.severe('Import meals CSV failed', e, stackTrace);
        _emitImportFailed(
          emit,
          e,
          otherwise: const CsvImportErrorState([]),
        );
      }
    });

    on<ImportRecipesCsvEvent>((event, emit) async {
      try {
        emit(ExportImportLoadingState());
        final result = await _importRecipesCsvUsecase.importFromPickedFile();
        if (result == null) {
          emit(ExportImportInitial());
        } else if (result.imported == 0) {
          emit(CsvImportErrorState(result.errorMessages));
        } else {
          emit(RecipeCsvImportResultState(
            imported: result.imported,
            skipped: result.skippedRows,
            errorMessages: result.errorMessages,
          ));
          _reloadEntries();
        }
      } catch (e, stackTrace) {
        _log.severe('Import recipes CSV failed', e, stackTrace);
        _emitImportFailed(
          emit,
          e,
          otherwise: const CsvImportErrorState([]),
        );
      }
    });

    on<DownloadSampleCsvEvent>((event, emit) async {
      try {
        emit(ExportImportLoadingState());
        final saved = await _downloadSampleCsvUsecase.downloadSample();
        emit(saved ? ExportImportSuccess() : ExportImportInitial());
      } catch (e, stackTrace) {
        emit(_failed('Download meals CSV sample', e, stackTrace));
      }
    });

    on<DownloadSampleRecipesCsvEvent>((event, emit) async {
      try {
        emit(ExportImportLoadingState());
        final saved =
            await _downloadSampleCsvUsecase.downloadRecipeSample();
        emit(saved ? ExportImportSuccess() : ExportImportInitial());
      } catch (e, stackTrace) {
        emit(_failed('Download recipes CSV sample', e, stackTrace));
      }
    });

    on<DownloadSampleJsonEvent>((event, emit) async {
      try {
        emit(ExportImportLoadingState());
        final saved = await _downloadSampleJsonUsecase.downloadSample();
        emit(saved ? ExportImportSuccess() : ExportImportInitial());
      } catch (e, stackTrace) {
        emit(_failed('Download meals JSON sample', e, stackTrace));
      }
    });

    on<ImportMealsJsonEvent>((event, emit) async {
      try {
        emit(ExportImportLoadingState());
        final filePath = event.filePath;
        final result = filePath == null
            ? await _importMealsJsonUsecase.importFromPickedFile()
            : await _importMealsJsonUsecase.importFromFile(filePath);
        if (result == null) {
          // User cancelled the file picker.
          emit(ExportImportInitial());
        } else if (result.imported == 0) {
          emit(JsonImportErrorState(result.errorMessages));
        } else {
          emit(JsonImportResultState(
            imported: result.imported,
            savedAsCustomMeals: result.savedAsCustomMeals,
            errorMessages: result.errorMessages,
          ));
          _reloadEntries();
        }
      } catch (e, stackTrace) {
        _log.severe('Import meals JSON failed', e, stackTrace);
        _emitImportFailed(
          emit,
          e,
          otherwise: JsonImportErrorState([e.toString()]),
        );
      }
    });

    on<ImportRecipesJsonEvent>((event, emit) async {
      try {
        emit(ExportImportLoadingState());
        final filePath = event.filePath;
        final askAboutPhotos = event.askAboutPhotos;
        final result = filePath == null
            ? await _importRecipesJsonUsecase.importFromPickedFile(
                askAboutPhotos: askAboutPhotos,
              )
            : await _importRecipesJsonUsecase.importFromFile(
                filePath,
                askAboutPhotos: askAboutPhotos,
              );
        if (result == null) {
          emit(ExportImportInitial());
        } else if (result.toReview case final content?) {
          emit(RecipeFileReviewState(content));
        } else if (result.imported == 0) {
          emit(RecipeJsonImportErrorState(result.errorMessages));
        } else {
          emit(RecipeJsonImportResultState(
            imported: result.imported,
            skipped: result.skippedRecipes,
            errorMessages: result.errorMessages,
            missingPhotos: result.missingPhotos,
          ));
          _reloadEntries();
        }
      } catch (e, stackTrace) {
        _log.severe('Import recipes JSON failed', e, stackTrace);
        _emitImportFailed(
          emit,
          e,
          otherwise: RecipeJsonImportErrorState([e.toString()]),
        );
      }
    });

    on<DownloadSampleRecipesJsonEvent>((event, emit) async {
      try {
        emit(ExportImportLoadingState());
        // Reuses the meals download usecase shape — recipes share the
        // same single-file save flow.
        final saved =
            await _downloadSampleJsonUsecase.downloadRecipeSample();
        emit(saved ? ExportImportSuccess() : ExportImportInitial());
      } catch (e, stackTrace) {
        emit(_failed('Download recipes JSON sample', e, stackTrace));
      }
    });

    on<ResetExportImportStateEvent>((event, emit) {
      emit(ExportImportInitial());
    });
  }

  /// Only used to bring days logged ahead in line afterwards, so failing to
  /// read them does not fail the import.
  Future<KcalScheduleEntity> _kcalSchedule() async {
    try {
      return await _settingsBloc.getKcalSchedule();
    } catch (e, stackTrace) {
      _log.warning('Could not read the weekday targets', e, stackTrace);
      return KcalScheduleEntity.none;
    }
  }

  /// Brings today's tracked-day goals in line with the profile and the
  /// goal settings now on the device, the way the kcal, macro and nutrient
  /// goal screens do.
  ///
  /// Home computes today's goals live, but the Diary reads them off the
  /// stored row. An import can leave that row behind the restored goal
  /// settings (#1363), or bring in a row for today that was computed for
  /// the profile the backup came from. Both are recomputed here, before
  /// the screens reload. Past days keep the goals they were logged with.
  ///
  /// "Today" is the logical day, as in the goal dialogs (#1382): with the
  /// day boundary moved past midnight, an import between midnight and the
  /// boundary still refreshes the day Home and the Diary show (#1394).
  /// Resolved once, so both writes land on the same row.
  ///
  /// Days logged ahead of time follow when a calorie target of their own is
  /// in effect now or was before, in [previousTargets] (#749).
  Future<void> _syncTodayGoals(KcalScheduleEntity previousTargets) async {
    try {
      final day = await _settingsBloc.getCurrentLogicalDay();
      await _settingsBloc.updateTrackedDay(day);
      await _settingsBloc.applyUserNutrientGoals(day);
      await _settingsBloc.updateDaysWithKcalTargets(previousTargets);
    } catch (e, stackTrace) {
      // The data is already imported. A stale goal on today's row is not
      // worth reporting the whole import as failed.
      _log.warning(
        "Could not recompute today's goals after the import",
        e,
        stackTrace,
      );
    }
  }

  /// Whether an import that threw [error] may have stored part of its file.
  static bool _isIncomplete(Object error) =>
      error is ExportImportFailure &&
      error.reason == ExportImportFailureReason.importIncomplete;

  /// Ends a meal or recipe import that threw [error]. [otherwise] is the
  /// state for a file that could not be read, when nothing was stored.
  void _emitImportFailed(
    Emitter<ExportImportState> emit,
    Object error, {
    required ExportImportState otherwise,
  }) {
    if (!_isIncomplete(error)) return emit(otherwise);
    emit(const ExportImportError(ExportImportFailureReason.importIncomplete));
    _reloadEntries();
  }

  /// Has every screen that keeps entries, recipes or saved meals loaded read
  /// them again.
  ///
  /// It is done here and not in the dialogs because an import that fails
  /// halfway has already stored some, and a dialog can be dismissed while
  /// the import runs.
  void _reloadEntries() {
    if (!locator.isRegistered<HomeBloc>()) return;
    locator<HomeBloc>().add(const LoadItemsEvent());
    reloadDiaryAndTrends();
    locator<RecipesBloc>().add(const LoadRecipesEvent());
    locator<CustomMealsBloc>().add(LoadCustomMealsEvent());
  }

  /// [_reloadEntries], and what a full restore can replace besides: the
  /// goal settings (#1363), which the Settings dialogs read from their
  /// bloc, and the user the Profile page loaded before the import. Every
  /// edit there writes that whole user back, which would undo the restored
  /// weekly pace and calorie taper (#1395).
  void _reloadAfterRestore() {
    _reloadEntries();
    if (locator.isRegistered<SettingsBloc>()) {
      locator<SettingsBloc>().add(LoadSettingsEvent());
    }
    if (locator.isRegistered<ProfileBloc>()) {
      locator<ProfileBloc>().add(LoadProfileEvent());
    }
  }

  /// The state to emit when [operation] threw [error].
  ///
  /// Every failure is logged with its stack trace — before #1103 these
  /// catch sites bound `e` and never read it, which left a bug report
  /// with nothing but "it says error". A dismissed picker is not a
  /// failure: it goes back to [ExportImportInitial], so the dialog shows
  /// its description again instead of an error row.
  ExportImportState _failed(
    String operation,
    Object error,
    StackTrace stackTrace,
  ) {
    if (error is ExportImportFailure) {
      if (error.reason == ExportImportFailureReason.cancelled) {
        _log.fine('$operation cancelled by the user');
        return ExportImportInitial();
      }
      _log.severe(
        '$operation failed (${error.reason.name})',
        error,
        stackTrace,
      );
      return ExportImportError(error.reason);
    }
    _log.severe('$operation failed (unexpected)', error, stackTrace);
    return const ExportImportError(ExportImportFailureReason.unexpected);
  }
}
