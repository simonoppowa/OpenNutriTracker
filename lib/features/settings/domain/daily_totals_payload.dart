import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/utils/calc/macro_calc.dart';
import 'package:opennutritracker/core/utils/tracked_day_reconciler.dart';

/// What the app sends for one day (#1674), always in kcal, grams and
/// millilitres. Every field is documented in `docs/daily-totals-format.md`;
/// a change to the fields changes that page and what the user agreed to.
///
/// [row] is the day as the Diary has it, or null for a day without entries,
/// whose goals are then [emptyDayGoals].
///
/// [importedWorkoutKcal] is the energy of the day's workouts that came from
/// Apple Health or Health Connect. The Diary adds it to the day's goals; here
/// it is taken out again, because nothing read from those two leaves the
/// device. On such a day the macro goals are worked out from what is left with
/// [macroSplit], the user's own percentages where set: a row does not tell
/// whether its workouts were added at that split or at the default one, so
/// neither can be taken out of it exactly. Goals set in grams stay as they
/// are: a workout does not raise them.
///
/// For the same reason a calorie goal made from active energy (#1756) is not
/// sent, nor the macro goals that are a share of it. Unlike a workout, the
/// energy cannot be taken out: there is no goal without it. On a day without
/// entries, [emptyDayGoalFromActiveEnergy] says that, and
/// [emptyDayMacroGoalsInGrams] whether its macro goals are the user's own.
Map<String, Object?> dailyTotalsPayload({
  required String day,
  required int dayStartMinutes,
  required TrackedDayDBO? row,
  required TrackedDayGoals? emptyDayGoals,
  required bool emptyDayGoalFromActiveEnergy,
  required bool emptyDayMacroGoalsInGrams,
  required double importedWorkoutKcal,
  required ({double? carbs, double? fat, double? protein}) macroSplit,
  required int waterMl,
}) {
  // Without a row the goals hold no workouts yet.
  final imported = row == null ? 0.0 : importedWorkoutKcal;
  final fromActiveEnergy = row == null
      ? emptyDayGoalFromActiveEnergy
      : row.goalFromActiveEnergy ?? false;
  final macrosInGrams = row == null
      ? emptyDayMacroGoalsInGrams
      : row.macroGoalsInGrams ?? false;
  final kcalGoal = fromActiveEnergy
      ? null
      : _goal(row == null ? emptyDayGoals?.kcal : row.calorieGoal - imported);
  // Macro goals set in grams are not raised by a workout (#642).
  final keepsMacros = macrosInGrams || imported == 0 && !fromActiveEnergy;
  double? macroGoal(double? stored, double Function(double kcal) ofKcal) =>
      stored == null || keepsMacros
      ? _goal(stored)
      : (kcalGoal == null ? null : ofKcal(kcalGoal));

  String two(int value) => '$value'.padLeft(2, '0');
  return {
    'version': 1,
    'date': day,
    'day_starts_at':
        '${two(dayStartMinutes ~/ 60)}:${two(dayStartMinutes % 60)}',
    'energy_kcal': _tracked(row?.caloriesTracked).round(),
    'energy_goal_kcal': kcalGoal?.round(),
    'carbs_g': _tenths(_tracked(row?.carbsTracked)),
    'carbs_goal_g': _tenths(
      macroGoal(
        row == null ? emptyDayGoals?.carbs : row.carbsGoal,
        (kcal) =>
            MacroCalc.getTotalCarbsGoal(kcal, userCarbsGoal: macroSplit.carbs),
      ),
    ),
    'fat_g': _tenths(_tracked(row?.fatTracked)),
    'fat_goal_g': _tenths(
      macroGoal(
        row == null ? emptyDayGoals?.fat : row.fatGoal,
        (kcal) =>
            MacroCalc.getTotalFatsGoal(kcal, userFatsGoal: macroSplit.fat),
      ),
    ),
    'protein_g': _tenths(_tracked(row?.proteinTracked)),
    'protein_goal_g': _tenths(
      macroGoal(
        row == null ? emptyDayGoals?.protein : row.proteinGoal,
        (kcal) => MacroCalc.getTotalProteinsGoal(
          kcal,
          userProteinsGoal: macroSplit.protein,
        ),
      ),
    ),
    'water_ml': waterMl,
  };
}

/// Like the Diary, reads a missing or broken total as nothing tracked.
double _tracked(double? value) =>
    value == null || !value.isFinite || value < 0 ? 0 : value;

/// Null when the goal is not known, which a broken old value is too.
double? _goal(double? value) =>
    value == null || !value.isFinite ? null : (value < 0 ? 0.0 : value);

double? _tenths(double? value) =>
    value == null ? null : (value * 10).round() / 10;
