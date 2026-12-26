import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/nutrient_goal_keys.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/diary_import_meal_code.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/diary_import/domain/diary_import_plan.dart';
import 'package:opennutritracker/features/diary_import/domain/mfp_nutrition_file.dart';

/// How far an import came.
class DiaryImportResult {
  final int entries;
  final int days;

  /// False when it stopped early. The days written so far are complete, and
  /// importing the file again adds the rest.
  final bool finished;

  const DiaryImportResult({
    required this.entries,
    required this.days,
    required this.finished,
  });
}

typedef _Totals = ({double kcal, double carbs, double fat, double protein});

/// Writes the entries of a [MfpNutritionFile] into the diary (#1641).
class ImportDiaryHistoryUsecase {
  /// Days written under one lock, so other writers and the screen get their
  /// turn in between.
  static const _daysPerBatch = 60;

  static final _log = Logger('ImportDiaryHistoryUsecase');

  final IntakeRepository _intakeRepository;
  final TrackedDayRepository _trackedDayRepository;
  final ConfigRepository _configRepository;
  final GetKcalGoalUsecase _getKcalGoalUsecase;
  final GetMacroGoalUsecase _getMacroGoalUsecase;

  ImportDiaryHistoryUsecase(
    this._intakeRepository,
    this._trackedDayRepository,
    this._configRepository,
    this._getKcalGoalUsecase,
    this._getMacroGoalUsecase,
  );

  /// Compares [entries] with what is logged now.
  Future<DiaryImportPlan> plan(List<MfpMealEntry> entries) async {
    final offset =
        (await _configRepository.getConfig()).dayStartOffsetTotalMinutes;
    final logged = <String, Set<String>>{};
    for (final intake in await _intakeRepository.getAllIntakesDBO()) {
      logged
          .putIfAbsent(
            DayBoundaryCalc.dayKeyOf(intake.loggedWallClock, offset),
            () => {},
          )
          .add(intake.id);
    }
    return DiaryImportPlan.of(entries, logged);
  }

  /// Imports [entries], filing each under the meal [mealTypes] gives its
  /// name. Days with entries are skipped; with [completeDays], those that
  /// hold only part of this file get the rest. [entries] must hold all the
  /// file has for a day, also what is already logged.
  ///
  /// What is logged is checked again for each batch, under the lock that
  /// writes it, since the preview may be minutes old. Stops when the profile
  /// that was active at [startedOn] no longer is, or when a write fails: the
  /// failed batch is taken back, so no day is left half imported.
  Future<DiaryImportResult> import(
    List<MfpMealEntry> entries, {
    required Map<String, IntakeTypeEntity> mealTypes,
    required ProfileStamp startedOn,
    bool completeDays = false,
    void Function(int done, int total)? onProgress,
  }) async {
    final byDay = DiaryImportPlan.byDay(entries);
    final days = byDay.keys.toList()..sort();
    var writtenEntries = 0;
    var writtenDays = 0;
    DiaryImportResult result({required bool finished}) => DiaryImportResult(
      entries: writtenEntries,
      days: writtenDays,
      finished: finished,
    );

    for (var start = 0; start < days.length; start += _daysPerBatch) {
      final batch = [
        for (final day in days.skip(start).take(_daysPerBatch)) ...byDay[day]!,
      ];
      try {
        final written = await withTrackedDayLockOnProfile(() async {
          final toWrite = (await plan(
            batch,
          )).daysToWrite(completeDays: completeDays);
          await _writeDays(toWrite, mealTypes);
          return toWrite;
        }, startedOn: startedOn);
        if (written == null) return result(finished: false);
        writtenDays += written.length;
        writtenEntries += written.fold(0, (sum, day) => sum + day.value.length);
      } catch (e, stackTrace) {
        _log.severe(
          'Diary import stopped after $writtenDays days',
          e,
          stackTrace,
        );
        return result(finished: false);
      }
      onProgress?.call(
        (start + _daysPerBatch).clamp(0, days.length),
        days.length,
      );
      // Lets the screen draw the progress before the next batch.
      await Future<void>.delayed(Duration.zero);
    }
    return result(finished: true);
  }

  Future<void> _writeDays(
    List<MapEntry<String, List<MfpMealEntry>>> days,
    Map<String, IntakeTypeEntity> mealTypes,
  ) async {
    if (days.isEmpty) return;
    final intakes = <IntakeEntity>[];
    final added = <String, _Totals>{};
    for (final MapEntry(key: day, value: entries) in days) {
      final ofDay = [
        for (final entry in entries)
          _intakeOf(entry, mealTypes[entry.mealName]!),
      ];
      intakes.addAll(ofDay);
      added[day] = (
        kcal: ofDay.fold(0, (sum, intake) => sum + intake.totalKcal),
        carbs: ofDay.fold(0, (sum, intake) => sum + intake.totalCarbsGram),
        fat: ofDay.fold(0, (sum, intake) => sum + intake.totalFatsGram),
        protein: ofDay.fold(0, (sum, intake) => sum + intake.totalProteinsGram),
      );
    }

    final rows = {
      for (final row in await _trackedDayRepository.getAllTrackedDaysDBO())
        row.calendarDay.toParsedDay(): row,
    };
    final before = <DateTime, _Totals>{
      for (final day in added.keys)
        DateTime.parse(day): (
          kcal: rows[day]?.caloriesTracked ?? 0,
          carbs: rows[day]?.carbsTracked ?? 0,
          fat: rows[day]?.fatTracked ?? 0,
          protein: rows[day]?.proteinTracked ?? 0,
        ),
    };

    try {
      // The rows go first. Entries without a row would get one at the next
      // start of the app, with the goal of the nearest day.
      await _trackedDayRepository.addAllTrackedDays([
        for (final MapEntry(key: day, value: totals) in added.entries)
          if (!rows.containsKey(day))
            await _newRow(DateTime.parse(day), totals),
      ]);
      await _intakeRepository.upsertAllIntakeDBOs([
        for (final intake in intakes) IntakeDBO.fromIntakeEntity(intake),
      ]);
      for (final MapEntry(key: day, value: totals) in added.entries) {
        final row = rows[day];
        if (row == null) continue;
        final old = before[DateTime.parse(day)]!;
        await _trackedDayRepository.reconcileDayTracked(
          DateTime.parse(day),
          old.kcal + totals.kcal,
          old.carbs + totals.carbs,
          old.fat + totals.fat,
          old.protein + totals.protein,
        );
      }
    } catch (_) {
      await _takeBack(intakes, before);
      rethrow;
    }
  }

  /// Removes [intakes] and puts the totals of [before] back. A new row stays
  /// behind with nothing tracked, and the next import reuses it.
  Future<void> _takeBack(
    List<IntakeEntity> intakes,
    Map<DateTime, _Totals> before,
  ) async {
    try {
      for (final intake in intakes) {
        await _intakeRepository.deleteIntake(intake);
      }
      for (final MapEntry(key: day, value: old) in before.entries) {
        await _trackedDayRepository.reconcileDayTracked(
          day,
          old.kcal,
          old.carbs,
          old.fat,
          old.protein,
        );
      }
    } catch (e, stackTrace) {
      // The disk refuses writes altogether. The start of the app sums the
      // rows again, and the next preview shows a day that is incomplete.
      _log.severe('Could not take back a failed import', e, stackTrace);
    }
  }

  /// A row for a day that has none. What the goal was on a past day is not
  /// in the file, so such a day gets no goal rather than today's; today and
  /// planned days get the current one, as when logging on them.
  Future<TrackedDayDBO> _newRow(DateTime day, _Totals totals) async {
    final config = await _configRepository.getConfig();
    final today = DayBoundaryCalc.currentLogicalDayMinutes(
      config.dayStartOffsetTotalMinutes,
    );
    final isPast = day.isBefore(today);
    final kcalGoal = isPast
        ? 0.0
        : await _getKcalGoalUsecase.getKcalGoal(totalKcalActivitiesParam: 0);
    final nutrientGoals = isPast
        ? const <String, double>{}
        : NutrientGoalKeys.sanitise(config.userNutrientGoals);
    return TrackedDayDBO(
      day: day,
      calorieGoal: kcalGoal,
      caloriesTracked: totals.kcal,
      carbsGoal: isPast
          ? null
          : await _getMacroGoalUsecase.getCarbsGoal(kcalGoal),
      carbsTracked: totals.carbs,
      fatGoal: isPast ? null : await _getMacroGoalUsecase.getFatsGoal(kcalGoal),
      fatTracked: totals.fat,
      proteinGoal: isPast
          ? null
          : await _getMacroGoalUsecase.getProteinsGoal(kcalGoal),
      proteinTracked: totals.protein,
      fibreGoal: nutrientGoals[NutrientGoalKeys.fibre],
      satFatGoal: nutrientGoals[NutrientGoalKeys.satFat],
      sugarsGoal: nutrientGoals[NutrientGoalKeys.sugars],
      sodiumGoal: nutrientGoals[NutrientGoalKeys.sodium],
      calciumGoal: nutrientGoals[NutrientGoalKeys.calcium],
      ironGoal: nutrientGoals[NutrientGoalKeys.iron],
      potassiumGoal: nutrientGoals[NutrientGoalKeys.potassium],
      vitaminDGoal: nutrientGoals[NutrientGoalKeys.vitaminD],
      vitaminB12Goal: nutrientGoals[NutrientGoalKeys.vitaminB12],
      magnesiumGoal: nutrientGoals[NutrientGoalKeys.magnesium],
    );
  }

  /// The entry Quick Add would make: the totals per 100 g, and 100 g eaten.
  /// It is dated with the day alone, like one added from the Diary, so a
  /// later change of the day's start or of the time zone cannot move it.
  IntakeEntity _intakeOf(MfpMealEntry entry, IntakeTypeEntity type) =>
      IntakeEntity(
        id: entry.id,
        unit: 'g',
        amount: 100,
        type: type,
        dateTime: entry.day,
        meal: MealEntity(
          code: diaryImportMealCode(entry.id),
          name: entry.mealName,
          url: null,
          mealQuantity: '100',
          mealUnit: 'gml',
          servingQuantity: null,
          servingUnit: 'gml',
          servingSize: '',
          nutriments: entry.totals,
          source: MealSourceEntity.custom,
        ),
      );
}
