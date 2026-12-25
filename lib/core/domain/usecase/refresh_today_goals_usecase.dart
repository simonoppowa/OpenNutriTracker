import 'package:opennutritracker/core/domain/entity/nutrient_goal_keys.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';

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
