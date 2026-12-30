import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/diary_import/domain/diary_import_failure.dart';
import 'package:opennutritracker/features/diary_import/domain/diary_import_plan.dart';
import 'package:opennutritracker/features/diary_import/domain/mfp_nutrition_file.dart';
import 'package:opennutritracker/features/diary_import/domain/nutrition_file_reader.dart';
import 'package:opennutritracker/features/diary_import/domain/usecase/import_diary_history_usecase.dart';

sealed class DiaryImportState {
  const DiaryImportState();
}

/// Nothing picked yet; [failure] says why the last file was refused.
class DiaryImportStart extends DiaryImportState {
  final DiaryImportFailure? failure;

  const DiaryImportStart({this.failure});
}

class DiaryImportReading extends DiaryImportState {
  const DiaryImportReading();
}

/// What the file holds and what importing it would do. Nothing is saved.
class DiaryImportPreview extends DiaryImportState {
  final MfpNutritionFile file;
  final DiaryImportPlan plan;

  /// The meals there are to choose from, in the user's order (#1562).
  final List<IntakeTypeEntity> meals;

  /// The meal each name in the file goes to; null where the user has to say.
  final Map<String, IntakeTypeEntity?> mealTypes;

  /// Whether days that hold only a part of this file get the rest.
  final bool completeDays;

  const DiaryImportPreview({
    required this.file,
    required this.plan,
    required this.meals,
    required this.mealTypes,
    this.completeDays = false,
  });

  List<MapEntry<String, List<MfpMealEntry>>> get daysToWrite =>
      plan.daysToWrite(completeDays: completeDays);

  /// The names that occur on the days to write. The others need no meal.
  Set<String> get mealNamesToWrite => {
    for (final day in daysToWrite)
      for (final entry in day.value) entry.mealName,
  };

  bool get canImport =>
      daysToWrite.isNotEmpty &&
      mealNamesToWrite.every((name) => mealTypes[name] != null);

  DiaryImportPreview copyWith({
    Map<String, IntakeTypeEntity?>? mealTypes,
    bool? completeDays,
  }) => DiaryImportPreview(
    file: file,
    plan: plan,
    meals: meals,
    mealTypes: mealTypes ?? this.mealTypes,
    completeDays: completeDays ?? this.completeDays,
  );
}

class DiaryImportRunning extends DiaryImportState {
  /// Between 0 and 1.
  final double progress;

  const DiaryImportRunning(this.progress);
}

class DiaryImportEnded extends DiaryImportState {
  final DiaryImportResult result;

  const DiaryImportEnded(this.result);
}

typedef PickDiaryFile = Future<PlatformFile?> Function();
typedef ReadDiaryFile = Future<MfpNutritionFile> Function(String path);

Future<PlatformFile?> _pickAnyFile() => FilePicker.pickFile(type: FileType.any);

Future<MfpNutritionFile> _readInBackground(String path) =>
    compute(readNutritionFile, path);

class DiaryImportCubit extends Cubit<DiaryImportState> {
  static final _log = Logger('DiaryImportCubit');

  /// MyFitnessPal's own meal names. It lets people rename them, and what it
  /// writes for other languages is not known, so any other name is asked for.
  static const _knownMeals = {
    'breakfast': IntakeTypeEntity.breakfast,
    'lunch': IntakeTypeEntity.lunch,
    'dinner': IntakeTypeEntity.dinner,
    'snacks': IntakeTypeEntity.snack,
    'snack': IntakeTypeEntity.snack,
  };

  final ImportDiaryHistoryUsecase _importUsecase;
  final PickDiaryFile _pickFile;
  final ReadDiaryFile _readFile;

  /// The profile the preview was made for.
  ProfileStamp? _startedOn;

  DiaryImportCubit(
    this._importUsecase, {
    PickDiaryFile pickFile = _pickAnyFile,
    ReadDiaryFile readFile = _readInBackground,
  }) : _pickFile = pickFile,
       _readFile = readFile,
       super(const DiaryImportStart());

  Future<void> chooseFile() async {
    final before = state;
    if (before is DiaryImportReading || before is DiaryImportRunning) return;
    emit(const DiaryImportReading());
    try {
      final picked = await _pickFile();
      if (isClosed) return;
      if (picked == null) {
        emit(before);
        return;
      }
      final path = picked.path;
      if (path == null) {
        throw const DiaryImportFailure(DiaryImportFailureReason.unreadable);
      }
      final startedOn = ProfileStamp.now();
      final file = await _readFile(path);
      final plan = await _importUsecase.plan(file.entries);
      final meals = await _importUsecase.getMeals();
      if (isClosed) return;
      _startedOn = startedOn;
      emit(
        DiaryImportPreview(
          file: file,
          plan: plan,
          meals: meals,
          mealTypes: {
            for (final entry in file.entries)
              entry.mealName: _mealFor(entry.mealName, meals),
          },
        ),
      );
    } on DiaryImportFailure catch (failure) {
      _log.info('$failure');
      if (!isClosed) emit(DiaryImportStart(failure: failure));
    } catch (e, stackTrace) {
      _log.severe('Could not read the picked file', e, stackTrace);
      if (isClosed) return;
      emit(
        const DiaryImportStart(
          failure: DiaryImportFailure(DiaryImportFailureReason.unreadable),
        ),
      );
    }
  }

  /// The meal called [name]: an extra meal of the user's, else one of
  /// [_knownMeals].
  static IntakeTypeEntity? _mealFor(String name, List<IntakeTypeEntity> meals) {
    final extra = IntakeTypeEntity.extra(name);
    return extra.isExtra && meals.contains(extra)
        ? extra
        : _knownMeals[name.toLowerCase()];
  }

  void setMealType(String mealName, IntakeTypeEntity type) {
    final preview = state;
    if (preview is! DiaryImportPreview) return;
    emit(preview.copyWith(mealTypes: {...preview.mealTypes, mealName: type}));
  }

  void setCompleteDays(bool completeDays) {
    final preview = state;
    if (preview is! DiaryImportPreview) return;
    emit(preview.copyWith(completeDays: completeDays));
  }

  Future<void> startImport() async {
    final preview = state;
    final startedOn = _startedOn;
    if (preview is! DiaryImportPreview ||
        !preview.canImport ||
        startedOn == null) {
      return;
    }
    emit(const DiaryImportRunning(0));
    final days = {for (final day in preview.daysToWrite) day.key};
    final result = await _importUsecase.import(
      // Whole days, with the entries that are already logged: that is how an
      // incomplete day is told from one with entries of its own.
      [
        for (final entry in preview.file.entries)
          if (days.contains(entry.day.toParsedDay())) entry,
      ],
      mealTypes: {
        for (final MapEntry(:key, :value) in preview.mealTypes.entries)
          key: ?value,
      },
      startedOn: startedOn,
      completeDays: preview.completeDays,
      onProgress: (done, total) {
        if (!isClosed) emit(DiaryImportRunning(done / total));
      },
    );
    if (!isClosed) emit(DiaryImportEnded(result));
  }
}
