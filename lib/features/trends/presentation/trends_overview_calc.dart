// The figures that a Trends tile and the card on its page both show. Both
// read them from here, so they cannot differ.

import 'dart:math';

import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/utils/calc/calendar_day_calc.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/features/trends/domain/entity/nutrient_day_entity.dart';
import 'package:opennutritracker/features/trends/domain/entity/trends_nutrient.dart';

/// The per-day average of [values] over a window of [windowDays] days: a day
/// without a value counts as zero, and the result is 0 when no value is
/// present.
double windowAverage(Iterable<double?> values, int windowDays) {
  final present = values.nonNulls.toList();
  if (present.isEmpty || windowDays <= 0) return 0;
  return present.reduce((a, b) => a + b) / windowDays;
}

/// The mean of the [goals] above zero; null when no day has a goal.
///
/// A day without a tracked-day row has no goal rather than a goal of zero, so
/// dividing by the range showed a week with one day logged a seventh of the
/// goal. A stored goal of zero, which an import can bring in, counts as none
/// too.
double? averageGoal(Iterable<double?> goals) {
  final present = goals.nonNulls.where((g) => g > 0).toList();
  if (present.isEmpty) return null;
  return present.reduce((a, b) => a + b) / present.length;
}

/// Whether no day of [days] that counts anything eaten lacks a goal (#1641).
/// A row without a goal and without food, as a failed import leaves behind,
/// has nothing to rate.
bool allEatenDaysHaveGoals(List<TrackedDayEntity> days) =>
    days.every((d) => d.hasGoal || !d.hasConsumed);

/// The average calorie goal of [days] in kcal. Null when there is none, or
/// when it would also rate eaten days that have no goal (#1641).
double? averageCalorieGoal(List<TrackedDayEntity> days) =>
    allEatenDaysHaveGoals(days)
    ? averageGoal(days.map((d) => d.calorieGoal))
    : null;

/// The average water a day in ml over the [windowDays] days ending [today],
/// the window's total over its days, and how many of them have any logged.
({int averageMl, int loggedDays}) waterAverage(
  Map<DateTime, int> byDay,
  DateTime today,
  int windowDays,
) {
  final logged = [
    for (final day in CalendarDayCalc.daysEnding(today, windowDays))
      if (byDay[day] case final ml? when ml > 0) ml,
  ];
  return (
    averageMl: windowAverage(
      logged.map((ml) => ml.toDouble()),
      windowDays,
    ).round(),
    loggedDays: logged.length,
  );
}

/// One nutrient over the window. [totals] has null for a day without entries
/// and for one whose foods have no value; [average] is over the
/// [daysWithValue] only, and null when there are none.
typedef NutrientWindow = ({
  List<DateTime> window,
  List<NutrientDayEntity?> days,
  List<double?> totals,
  int loggedDays,
  int daysWithValue,
  double? average,
});

/// The daily totals of [nutrient] over the [windowDays] days ending [today].
/// [nutrientDays] is by [DayBoundaryCalc.dayKeyOf].
NutrientWindow nutrientWindow(
  Map<String, NutrientDayEntity> nutrientDays,
  TrendsNutrient nutrient, {
  required DateTime today,
  required int windowDays,
}) {
  // One key per calendar day, as on the calorie card (#1224).
  final window = CalendarDayCalc.daysEnding(today, windowDays);
  final days = [
    for (final day in window) nutrientDays[DayBoundaryCalc.dayKeyOf(day, 0)],
  ];
  final totals = [for (final day in days) day?.totalOf(nutrient)];
  final known = totals.nonNulls.toList();
  return (
    window: window,
    days: days,
    totals: totals,
    loggedDays: days.nonNulls.length,
    daysWithValue: known.length,
    average: known.isEmpty
        ? null
        : known.reduce((a, b) => a + b) / known.length,
  );
}

/// How often one custom tracker was logged on each day of the window ending
/// [today] (#1304). [countByDay] is by [DayBoundaryCalc.dayKeyOf]. [most] is
/// the highest count of a day, 0 without any entry.
({List<DateTime> window, List<int> counts, int loggedDays, int total, int most})
trackerWindow(
  Map<String, int> countByDay, {
  required DateTime today,
  required int windowDays,
}) {
  // One key per calendar day, as on the calorie card (#1224).
  final window = CalendarDayCalc.daysEnding(today, windowDays);
  final counts = [
    for (final day in window) countByDay[DayBoundaryCalc.dayKeyOf(day, 0)] ?? 0,
  ];
  return (
    window: window,
    counts: counts,
    loggedDays: counts.where((count) => count > 0).length,
    total: counts.fold(0, (a, b) => a + b),
    most: counts.fold(0, max),
  );
}
