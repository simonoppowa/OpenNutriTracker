// Summed intake against summed goals over the Trends window (#1507), kept
// Flutter-free so it can be unit-tested directly.

import 'package:opennutritracker/core/domain/entity/logged_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';

/// One figure summed over the days that have both an intake value and a goal.
///
/// [days] is how many those are. At 0 there is no data, which is not the same
/// as an [intake] of 0. [incomplete] says that an entry on one of the days
/// has no value for this figure, so [intake] can be too low.
typedef BalanceTotal = ({
  double intake,
  double goal,
  int days,
  bool incomplete,
});

/// [loggedDayCount] counts the days of the window with at least one entry;
/// [includesToday] says whether today, which is not over yet, is one of them.
typedef PeriodBalance = ({
  int loggedDayCount,
  bool includesToday,
  BalanceTotal energy,
  BalanceTotal carbs,
  BalanceTotal fat,
  BalanceTotal protein,
});

/// Adds up intake and goal over the [windowDays] calendar days ending on
/// [today].
///
/// Each day is measured against its own stored goal, which already includes
/// that day's activities. A day without a key in [logged] is left out on both
/// sides: nothing logged is unknown, not zero, and its goal alone would read
/// as eating too little.
PeriodBalance periodBalance({
  required Iterable<TrackedDayEntity> trackedDays,
  required Map<String, LoggedDayEntity> logged,
  required int windowDays,
  required DateTime today,
}) {
  final rows = {
    for (final row in trackedDays) DayBoundaryCalc.dayKeyOf(row.day, 0): row,
  };
  // Calendar dates, not 24-hour steps, so a clock change inside the window
  // neither skips nor repeats a day (#1207).
  final window = [
    for (var i = 0; i < windowDays; i++)
      DayBoundaryCalc.dayKeyOf(
        DateTime(today.year, today.month, today.day - i),
        0,
      ),
  ];
  final loggedKeys = window.where(logged.containsKey).toList();

  BalanceTotal total(
    int Function(LoggedDayEntity) withValue,
    double? Function(TrackedDayEntity) intakeOf,
    double? Function(TrackedDayEntity) goalOf,
  ) {
    var intake = 0.0;
    var goal = 0.0;
    var days = 0;
    var incomplete = false;
    for (final key in loggedKeys) {
      final day = logged[key]!;
      final row = rows[key];
      if (row == null || withValue(day) == 0) continue;
      final dayIntake = intakeOf(row);
      final dayGoal = goalOf(row);
      if (dayIntake == null || !dayIntake.isFinite) continue;
      if (dayGoal == null || !dayGoal.isFinite || dayGoal <= 0) continue;
      intake += dayIntake;
      goal += dayGoal;
      days++;
      if (withValue(day) < day.entries) incomplete = true;
    }
    return (intake: intake, goal: goal, days: days, incomplete: incomplete);
  }

  return (
    loggedDayCount: loggedKeys.length,
    includesToday: window.isNotEmpty && logged.containsKey(window.first),
    energy: total(
      (d) => d.withEnergy,
      (r) => r.caloriesTracked,
      (r) => r.calorieGoal,
    ),
    carbs: total((d) => d.withCarbs, (r) => r.carbsTracked, (r) => r.carbsGoal),
    fat: total((d) => d.withFat, (r) => r.fatTracked, (r) => r.fatGoal),
    protein: total(
      (d) => d.withProtein,
      (r) => r.proteinTracked,
      (r) => r.proteinGoal,
    ),
  );
}
