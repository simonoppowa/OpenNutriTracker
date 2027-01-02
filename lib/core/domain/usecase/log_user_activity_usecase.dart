import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_activity_usercase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';

/// Writes an activity and raises the day's budget by what it burned — the
/// two halves that always have to happen together.
///
/// Logging an activity is never just a box insert: burned calories raise the
/// day's goal ceiling 1:1 (see `CalorieGoalCalc.getDailyKcalGoal`) and the
/// macro goals along with it, and a day that has never been tracked has to be
/// created first or there is nothing to raise. Every caller that writes an
/// activity outside the activity-detail screen goes through here rather than
/// re-deriving that sequence.
class LogUserActivityUsecase {
  static final _log = Logger('LogUserActivityUsecase');

  final AddUserActivityUsecase _addUserActivityUsecase;
  final AddTrackedDayUsecase _addTrackedDayUsecase;
  final GetKcalGoalUsecase _getKcalGoalUsecase;
  final GetMacroGoalUsecase _getMacroGoalUsecase;

  /// Reads the goals to go back to when a write fails; null only in tests.
  final GetTrackedDayUsecase? _getTrackedDayUsecase;

  LogUserActivityUsecase(
    this._addUserActivityUsecase,
    this._addTrackedDayUsecase,
    this._getKcalGoalUsecase,
    this._getMacroGoalUsecase, {
    GetTrackedDayUsecase? getTrackedDay,
  }) : _getTrackedDayUsecase = getTrackedDay;

  /// Persists [activity] and credits its burned energy to [day].
  ///
  /// [day] is a logical day label, not a moment — an activity's own timestamp
  /// can fall on the other side of a configured day boundary, so the caller
  /// resolves which diary column it belongs to. The budget is raised by
  /// [UserActivityEntity.burnedKcal], which is the figure the aggregation
  /// layer sums; entities that carry a user-entered kcal mirror it there.
  ///
  /// When this throws, the activity is not stored and the goals are back
  /// where they were, so the caller can try again without logging it twice.
  Future<void> logActivity(
    UserActivityEntity activity, {
    required DateTime day,
  }) => withTrackedDayLock(() async {
    // Held across both writes, so no reconciliation or boundary move
    // counts the activity before its day's goal has it (#1317).
    await _createDayIfAbsent(day);
    final before = await _getTrackedDayUsecase?.getTrackedDay(day);
    try {
      await changeDayGoals(day, activity.burnedKcal);
      // Last, so that a failure never leaves an activity to take back out.
      await _addUserActivityUsecase.addUserActivity(activity);
    } catch (_) {
      // Goals from active energy were not moved (#1756), and writing those of
      // a past day again would take the marker off it.
      if (before != null && before.goalFromActiveEnergy != true) {
        await _restoreDayGoals(day, before);
      }
      rethrow;
    }
  });

  Future<void> _restoreDayGoals(DateTime day, TrackedDayEntity before) async {
    // Each on its own: one that fails must not keep the other from running,
    // nor hide the failure that led here.
    for (final restore in [
      () => _addTrackedDayUsecase.updateDayCalorieGoal(day, before.calorieGoal),
      // As they were, mode included: a percentage day stays one (#642).
      () => _addTrackedDayUsecase.restoreDayMacroGoals(
        day,
        carbsGoal: before.carbsGoal,
        fatGoal: before.fatGoal,
        proteinGoal: before.proteinGoal,
        inGrams: before.macroGoalsInGrams,
      ),
    ]) {
      try {
        await restore();
      } catch (e, st) {
        _log.severe('Restoring the goals of a failed save failed', e, st);
      }
    }
  }

  Future<void> _createDayIfAbsent(DateTime day) async {
    final hasTrackedDay = await _addTrackedDayUsecase.hasTrackedDay(day);
    if (!hasTrackedDay) {
      final kcalGoal = await _getKcalGoalUsecase.getKcalGoal(
        totalKcalActivitiesParam: 0,
        day: day,
      );
      await _addTrackedDayUsecase.addNewTrackedDayIfAbsent(
        day,
        kcalGoal,
        await _getMacroGoalUsecase.getCarbsGoal(kcalGoal),
        await _getMacroGoalUsecase.getFatsGoal(kcalGoal),
        await _getMacroGoalUsecase.getProteinsGoal(kcalGoal),
      );
    }
  }

  /// Moves the goals of [day] by [kcalDiff] burned calories, down as well as
  /// up. A day without a tracked row has no goal to move. A day whose macro
  /// goals were set in grams keeps them (#642).
  ///
  /// For a caller that changed the energy of an activity already credited to
  /// [day]. Call it under [withTrackedDayLock] together with that change.
  Future<void> changeDayGoals(DateTime day, double kcalDiff) async {
    await _addTrackedDayUsecase.increaseDayCalorieGoal(day, kcalDiff);
    await _addTrackedDayUsecase.addDayActivityMacroGoals(day, kcalDiff);
  }
}
