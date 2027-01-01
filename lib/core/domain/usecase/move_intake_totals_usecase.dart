import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';

/// Carries a logged entry's totals to another day when an edit changes the
/// moment it was eaten.
///
/// A day's consumed totals are a running sum kept on its tracked-day row,
/// apart from the entries. Changing an entry's `dateTime` regroups the entry
/// at once — the Diary lists by `dateTime` — but not the sums: the day it
/// left would keep counting it and the day it reached would not. An edit
/// that only changes the amount stays on one row and does not come here.
///
/// Call inside the tracked-day lock, in the same step that stores the edit,
/// so no reconciliation sees the entry on one day and its totals on another
/// (#1317).
class MoveIntakeTotalsUsecase {
  final AddTrackedDayUsecase _addTrackedDayUsecase;
  final GetConfigUsecase _getConfigUsecase;
  final GetKcalGoalUsecase _getKcalGoalUsecase;
  final GetMacroGoalUsecase _getMacroGoalUsecase;

  MoveIntakeTotalsUsecase(
    this._addTrackedDayUsecase,
    this._getConfigUsecase,
    this._getKcalGoalUsecase,
    this._getMacroGoalUsecase,
  );

  /// The day the Diary lists [after] under, when that is another day than
  /// the one it lists [before] under; null when the edit kept the entry on
  /// its day.
  ///
  /// A changed time of day alone keeps it there, unless it crosses the
  /// configured day boundary.
  Future<DateTime?> dayMovedTo(IntakeEntity before, IntakeEntity after) async {
    if (before.dateTime == after.dateTime) return null;
    final offset =
        (await _getConfigUsecase.getConfig()).dayStartOffsetTotalMinutes;
    if (DayBoundaryCalc.dayKeyOf(before.dateTime, offset) ==
        DayBoundaryCalc.dayKeyOf(after.dateTime, offset)) {
      return null;
    }
    final day = DayBoundaryCalc.dayLabelOf(after.dateTime, offset);
    return DateTime(day.year, day.month, day.day);
  }

  /// Counts [after] on the row of the day its new `dateTime` lists it under,
  /// and takes [before] off the row of [fromDay], the day it was listed
  /// under. The two differ in amount too when the edit changed both.
  ///
  /// A day that has never been tracked gets its row first, as logging a
  /// food to it would have given it.
  ///
  /// When a write fails, the row of the new day is put back as it was. The
  /// caller puts back [fromDay] and the entry, with
  /// [AddTrackedDayUsecase.changeEntryOnDay].
  Future<void> move({
    required DateTime fromDay,
    required IntakeEntity before,
    required IntakeEntity after,
  }) async {
    // A moment or a label: the tracked-day source resolves either to the
    // row of the day the Diary lists it under.
    final toDay = after.dateTime;
    // Before the step below, which only puts back a row that exists.
    if (!await _addTrackedDayUsecase.hasTrackedDay(toDay)) {
      // No activities counted in: a day without a row has none logged, and
      // the default would add the ones burned today.
      final kcalGoal = await _getKcalGoalUsecase.getKcalGoal(
        totalKcalActivitiesParam: 0,
        day: toDay,
      );
      await _addTrackedDayUsecase.addNewTrackedDayIfAbsent(
        toDay,
        kcalGoal,
        await _getMacroGoalUsecase.getCarbsGoal(kcalGoal),
        await _getMacroGoalUsecase.getFatsGoal(kcalGoal),
        await _getMacroGoalUsecase.getProteinsGoal(kcalGoal),
      );
    }
    await _addTrackedDayUsecase.changeEntryOnDay(toDay, () async {
      await _addTrackedDayUsecase.addDayCaloriesTracked(toDay, after.totalKcal);
      await _addTrackedDayUsecase.addDayMacrosTracked(
        toDay,
        carbsTracked: after.totalCarbsGram,
        fatTracked: after.totalFatsGram,
        proteinTracked: after.totalProteinsGram,
      );
      await _addTrackedDayUsecase.removeDayCaloriesTracked(
        fromDay,
        before.totalKcal,
      );
      await _addTrackedDayUsecase.removeDayMacrosTracked(
        fromDay,
        carbsTracked: before.totalCarbsGram,
        fatTracked: before.totalFatsGram,
        proteinTracked: before.totalProteinsGram,
      );
    });
  }
}
