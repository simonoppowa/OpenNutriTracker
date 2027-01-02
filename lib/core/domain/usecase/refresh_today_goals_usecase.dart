import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/nutrient_goal_keys.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';

/// Writes the live kcal, macro and nutrient goals onto the logical today's row.
///
/// Home shows today's goals from the live settings and the Diary shows the
/// day's row, so whatever makes another date the logical today has to
/// refresh that row, as a goal edit does (#1441). Only an existing row:
/// nothing was logged, and the days before keep the goals they were
/// stored with (#1394).
///
/// Call it inside the tracked-day lock: the goal counts the day's
/// activities, so no boundary move may land between the read and the write
/// (#1317).
class RefreshTodayGoalsUsecase {
  static final _log = Logger('RefreshTodayGoalsUsecase');

  final GetConfigUsecase _getConfigUsecase;
  final AddTrackedDayUsecase _addTrackedDayUsecase;
  final GetKcalGoalUsecase _getKcalGoalUsecase;
  final GetMacroGoalUsecase _getMacroGoalUsecase;

  RefreshTodayGoalsUsecase(
    this._getConfigUsecase,
    this._addTrackedDayUsecase,
    this._getKcalGoalUsecase,
    this._getMacroGoalUsecase,
  );

  /// [refreshTodayGoals] for the app start, which may be the first time the
  /// app is open on a day that was planned ahead. Takes the lock itself, and
  /// never throws: stale goals must not keep the app from starting.
  ///
  /// Runs on every start, so a row that is up to date is left as it is.
  Future<void> refreshOnAppStart(GetTrackedDayUsecase getTrackedDay) =>
      withTrackedDayLock(() async {
        try {
          if (!await refreshIfOutdated(getTrackedDay)) {
            await _addMissingWeightGoal(getTrackedDay);
          }
        } catch (e, stack) {
          _log.warning('Could not refresh the goals of today', e, stack);
        }
      });

  /// [refreshTodayGoals] unless today's row has those goals already. Returns
  /// whether it wrote them.
  Future<bool> refreshIfOutdated(GetTrackedDayUsecase getTrackedDay) async {
    if (await _isUpToDate(getTrackedDay)) return false;
    await refreshTodayGoals();
    return true;
  }

  /// A row an older build wrote has no weight goal to rate the day by (#548).
  /// Writing its calorie goal again adds it, and leaves the macros as they
  /// are.
  Future<void> _addMissingWeightGoal(GetTrackedDayUsecase getTrackedDay) async {
    final config = await _getConfigUsecase.getConfig();
    final today = DayBoundaryCalc.currentLogicalDayMinutes(
      config.dayStartOffsetTotalMinutes,
    );
    final row = await getTrackedDay.getTrackedDay(today);
    if (row == null || row.weightGoal != null) return;
    await _addTrackedDayUsecase.updateDayCalorieGoal(today, row.calorieGoal);
  }

  /// Whether today has no row, or one with the goals [refreshTodayGoals]
  /// would write. A row on which an older build credited an activity by the
  /// default split instead of the user's is not up to date.
  Future<bool> _isUpToDate(GetTrackedDayUsecase getTrackedDay) async {
    final config = await _getConfigUsecase.getConfig();
    final today = DayBoundaryCalc.currentLogicalDayMinutes(
      config.dayStartOffsetTotalMinutes,
    );
    final row = await getTrackedDay.getTrackedDay(today);
    if (row == null) return true;
    // The same number can come from active energy or not (#1756).
    if ((row.goalFromActiveEnergy ?? false) !=
        config.isGoalFromActiveEnergyOn(today)) {
      return false;
    }
    final nutrients = config.userNutrientGoals;
    if (nutrients != null && !mapEquals(row.nutrientGoals, nutrients)) {
      return false;
    }

    final kcal = await _getKcalGoalUsecase.getKcalGoal();
    final carbs = await _getMacroGoalUsecase.getCarbsGoal(kcal);
    final fat = await _getMacroGoalUsecase.getFatsGoal(kcal);
    final protein = await _getMacroGoalUsecase.getProteinsGoal(kcal);
    bool same(double? stored, double live) =>
        stored != null && (stored - live).abs() < 1e-6;
    return same(row.calorieGoal, kcal) &&
        same(row.carbsGoal, carbs) &&
        same(row.fatGoal, fat) &&
        same(row.proteinGoal, protein);
  }

  Future<void> refreshTodayGoals() async {
    final config = await _getConfigUsecase.getConfig();
    final today = DayBoundaryCalc.currentLogicalDayMinutes(
      config.dayStartOffsetTotalMinutes,
    );
    if (!await _addTrackedDayUsecase.hasTrackedDay(today)) return;

    final kcalGoal = await _getKcalGoalUsecase.getKcalGoal();
    final carbsGoal = await _getMacroGoalUsecase.getCarbsGoal(kcalGoal);
    final fatGoal = await _getMacroGoalUsecase.getFatsGoal(kcalGoal);
    final proteinGoal = await _getMacroGoalUsecase.getProteinsGoal(kcalGoal);

    await _addTrackedDayUsecase.updateDayCalorieGoal(today, kcalGoal);
    await _addTrackedDayUsecase.updateDayMacroGoals(
      today,
      carbsGoal: carbsGoal,
      fatGoal: fatGoal,
      proteinGoal: proteinGoal,
    );

    // The set the profile stored (#1316). None stored: the row keeps its own.
    final nutrients = config.userNutrientGoals;
    if (nutrients == null) return;
    await _addTrackedDayUsecase.updateDayNutrientGoals(
      today,
      fibreGoal: nutrients[NutrientGoalKeys.fibre],
      satFatGoal: nutrients[NutrientGoalKeys.satFat],
      sugarsGoal: nutrients[NutrientGoalKeys.sugars],
      sodiumGoal: nutrients[NutrientGoalKeys.sodium],
      calciumGoal: nutrients[NutrientGoalKeys.calcium],
      ironGoal: nutrients[NutrientGoalKeys.iron],
      potassiumGoal: nutrients[NutrientGoalKeys.potassium],
      vitaminDGoal: nutrients[NutrientGoalKeys.vitaminD],
      vitaminB12Goal: nutrients[NutrientGoalKeys.vitaminB12],
      magnesiumGoal: nutrients[NutrientGoalKeys.magnesium],
      clearAll: true,
    );
  }
}
