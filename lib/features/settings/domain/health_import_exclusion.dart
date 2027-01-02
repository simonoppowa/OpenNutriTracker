import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/calc/macro_calc.dart';
import 'package:opennutritracker/core/utils/extensions.dart';

/// Leaves what was read from Apple Health or Health Connect out of an export
/// that is sent to a server (#585). The app tells the user that none of it
/// leaves the device, and the daily totals keep to the same rule.
class HealthImportExclusion {
  final ConfigDBO _config;

  /// The energy of the workouts left out, by diary day.
  final Map<String, double> _kcalByDay;

  HealthImportExclusion(
    this._config,
    Iterable<UserActivityDBO> activities,
    int dayStartOffsetMinutes,
  ) : _kcalByDay = {} {
    for (final activity in activities.where(isImported)) {
      if (!activity.burnedKcal.isFinite) continue;
      final day = DayBoundaryCalc.dayKeyOf(
        activity.loggedWallClock,
        dayStartOffsetMinutes,
        clockReading: activity.externalId != null,
      );
      _kcalByDay[day] = (_kcalByDay[day] ?? 0) + activity.burnedKcal;
    }
  }

  /// Also true for a copy of an imported workout, which has the energy that
  /// was reported but not the id of the record.
  static bool isImported(UserActivityDBO activity) =>
      activity.externalId != null || activity.sourceReportedKcal != null;

  /// [row] as it goes into the file: without the energy its workouts added to
  /// the goals. What is left is split by the user's own percentages, as in
  /// the daily totals, unless the macro goals are in grams, which a workout
  /// does not raise.
  Map<String, dynamic> trackedDayToJson(TrackedDayDBO row) {
    final json = row.toJson();
    final imported = _kcalByDay[row.calendarDay.toParsedDay()] ?? 0;
    if (imported == 0 || row.hasNoGoal || !row.calorieGoal.isFinite) {
      return json;
    }
    final kcal = (row.calorieGoal - imported).clamp(0.0, double.infinity);
    json['calorieGoal'] = kcal;
    if (row.macroGoalsInGrams ?? false) return json;
    return json..addAll({
      if (row.carbsGoal != null)
        'carbsGoal': MacroCalc.getTotalCarbsGoal(
          kcal,
          userCarbsGoal: _config.userCarbGoalPct,
        ),
      if (row.fatGoal != null)
        'fatGoal': MacroCalc.getTotalFatsGoal(
          kcal,
          userFatsGoal: _config.userFatGoalPct,
        ),
      if (row.proteinGoal != null)
        'proteinGoal': MacroCalc.getTotalProteinsGoal(
          kcal,
          userProteinsGoal: _config.userProteinGoalPct,
        ),
    });
  }
}
