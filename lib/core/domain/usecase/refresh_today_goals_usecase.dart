import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/nutrient_goal_keys.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/calc/macro_calc.dart';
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
          if (await _isUpToDate(getTrackedDay)) {
            await _addMissingWeightGoal(getTrackedDay);
          } else {
            await refreshTodayGoals();
          }
        } catch (e, stack) {
          _log.warning('Could not refresh the goals of today', e, stack);
        }
      });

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

  /// Whether today has no row, or one with the live goals the way logging
  /// leaves them: the user's split of the goal without activities, plus the
  /// default split of what the activities burned. [refreshTodayGoals] writes
  /// the user's split of the sum instead, as a goal edit does. Rewriting the
  /// row on every start would take the credit out of the form that deleting
  /// an activity expects.
  Future<bool> _isUpToDate(GetTrackedDayUsecase getTrackedDay) async {
    final config = await _getConfigUsecase.getConfig();
    final row = await getTrackedDay.getTrackedDay(
      DayBoundaryCalc.currentLogicalDayMinutes(
        config.dayStartOffsetTotalMinutes,
      ),
    );
    if (row == null) return true;
    final nutrients = config.userNutrientGoals;
    if (nutrients != null && !mapEquals(row.nutrientGoals, nutrients)) {
      return false;
    }

    final kcal = await _getKcalGoalUsecase.getKcalGoal();
    final base = await _getKcalGoalUsecase.getKcalGoal(
      totalKcalActivitiesParam: 0,
    );
    final burned = kcal - base;
    final carbs = await _getMacroGoalUsecase.getCarbsGoal(base);
    final fat = await _getMacroGoalUsecase.getFatsGoal(base);
    final protein = await _getMacroGoalUsecase.getProteinsGoal(base);
    bool same(double? stored, double live) =>
        stored != null && (stored - live).abs() < 1e-6;
    return same(row.calorieGoal, kcal) &&
        same(row.carbsGoal, carbs + MacroCalc.getTotalCarbsGoal(burned)) &&
        same(row.fatGoal, fat + MacroCalc.getTotalFatsGoal(burned)) &&
        same(row.proteinGoal, protein + MacroCalc.getTotalProteinsGoal(burned));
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
