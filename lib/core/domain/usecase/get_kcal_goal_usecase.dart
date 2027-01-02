import 'package:collection/collection.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/utils/calc/active_energy_goal_calc.dart';
import 'package:opennutritracker/core/utils/calc/calorie_goal_calc.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';

class GetKcalGoalUsecase {
  final UserRepository _userRepository;
  final ConfigRepository _configRepository;
  final UserActivityRepository _userActivityRepository;

  GetKcalGoalUsecase(
    this._userRepository,
    this._configRepository,
    this._userActivityRepository,
  );

  /// The calorie goal of [day], or of the current logical day without one.
  /// Applies the target of the day's weekday, if it has one (#749).
  ///
  /// [day] is a day label or a moment, read the way `TrackedDayDataSource`
  /// reads it, so the weekday is always that of the row the goal is written
  /// to. The activities counted are those of the same day.
  ///
  /// On the current logical day the goal can go by active energy instead of
  /// the activity level (#1756), see `ConfigEntity.activeEnergyFor`. The
  /// activities are then not added.
  ///
  /// [applySchedule] false gives the normal goal, whatever the weekday and
  /// without active energy: it is what past days start from.
  Future<double> getKcalGoal({
    UserEntity? userEntity,
    double? totalKcalActivitiesParam,
    double? kcalUserAdjustment,
    DateTime? day,
    bool applySchedule = true,
  }) async {
    final user = userEntity ?? await _userRepository.getUserData();
    final config = await _configRepository.getConfig();
    // #586: the query takes a day label, so "today" has to be resolved
    // through the boundary first. A raw DateTime.now() asks for the
    // wall-clock date, which between midnight and the boundary is a
    // different day than the one Home's activity list shows — the goal
    // would silently drop those burned calories.
    final dayLabel = day == null
        ? DayBoundaryCalc.currentLogicalDayLabel(
            config.dayStartOffsetHours,
            config.dayStartOffsetMinutes,
          )
        : DayBoundaryCalc.dayLabelOf(day, config.dayStartOffsetTotalMinutes);
    final totalKcalActivities =
        totalKcalActivitiesParam ??
        (await _userActivityRepository.getAllUserActivityByDate(
          dayLabel,
          dayStartOffsetHours: config.dayStartOffsetHours,
          dayStartOffsetMinutes: config.dayStartOffsetMinutes,
        )).map((activity) => activity.burnedKcal).toList().sum;
    final activeEnergy = applySchedule
        ? config.activeEnergyFor(dayLabel)
        : null;
    if (activeEnergy != null) {
      return ActiveEnergyGoalCalc.getGoal(
        user,
        reading: activeEnergy,
        loggedActivitiesKcal: totalKcalActivities,
        kcalUserAdjustment: config.userKcalAdjustment,
        energyEquation: config.energyEquation,
      ).totalKcal;
    }
    return CalorieGoalCalc.getTotalKcalGoal(
      user,
      totalKcalActivities,
      kcalUserAdjustment: config.userKcalAdjustment,
      caloriesTaperEnabled: user.caloriesTaperEnabled,
      fixedKcalGoal: config.userFixedKcalGoal,
      energyEquation: config.energyEquation,
      scheduledKcalTarget: applySchedule
          ? config.weekdayKcalTargets[dayLabel.weekday]
          : null,
    );
  }
}
