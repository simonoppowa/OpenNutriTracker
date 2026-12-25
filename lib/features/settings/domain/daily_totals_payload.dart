import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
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
/// device.
Map<String, Object?> dailyTotalsPayload({
  required String day,
  required int dayStartMinutes,
  required TrackedDayDBO? row,
  required TrackedDayGoals? emptyDayGoals,
  required double importedWorkoutKcal,
  required int waterMl,
}) {
  final kcalGoal = row?.calorieGoal ?? emptyDayGoals?.kcal;
  // One factor for all four: the macro goals are shares of the kcal goal.
  // Without a row the goals hold no workouts yet.
  var share = 1.0;
  if (row != null && row.calorieGoal > 0 && row.calorieGoal.isFinite) {
    share = 1 - importedWorkoutKcal / row.calorieGoal;
    if (!share.isFinite) share = 1;
  }
  double? goal(double? value) => _goal(value == null ? null : value * share);

  String two(int value) => '$value'.padLeft(2, '0');
  return {
    'version': 1,
    'date': day,
    'day_starts_at':
        '${two(dayStartMinutes ~/ 60)}:${two(dayStartMinutes % 60)}',
    'energy_kcal': _tracked(row?.caloriesTracked).round(),
    'energy_goal_kcal': goal(kcalGoal)?.round(),
    'carbs_g': _tenths(_tracked(row?.carbsTracked)),
    'carbs_goal_g': _tenths(goal(row?.carbsGoal ?? emptyDayGoals?.carbs)),
    'fat_g': _tenths(_tracked(row?.fatTracked)),
    'fat_goal_g': _tenths(goal(row?.fatGoal ?? emptyDayGoals?.fat)),
    'protein_g': _tenths(_tracked(row?.proteinTracked)),
    'protein_goal_g': _tenths(goal(row?.proteinGoal ?? emptyDayGoals?.protein)),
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
