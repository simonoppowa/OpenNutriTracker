import 'dart:math' as math;

import 'package:equatable/equatable.dart';
import 'package:opennutritracker/core/domain/entity/active_energy_reading.dart';
import 'package:opennutritracker/core/domain/entity/calories_profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/energy_equation_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/utils/calc/calorie_goal_calc.dart';

/// A day's calorie goal, and what it was made from.
class ActiveEnergyGoal extends Equatable {
  final double totalKcal;

  /// The two parts that stand in for the activity-level estimate, null when
  /// [fallback] says why the goal goes by the activity level after all.
  final double? restingKcal;
  final double? activeKcal;
  final ActiveEnergyFallback? fallback;

  /// Whether the parts add up to less than [totalKcal], because the goal was
  /// held at the recommended daily minimum.
  final bool raisedToMinimum;

  const ActiveEnergyGoal({
    required this.totalKcal,
    this.restingKcal,
    this.activeKcal,
    this.fallback,
    this.raisedToMinimum = false,
  });

  @override
  List<Object?> get props => [
    totalKcal,
    restingKcal,
    activeKcal,
    fallback,
    raisedToMinimum,
  ];
}

/// The calorie goal with the day's active energy in place of the activity
/// level (#1756). See `docs/active-energy-goal.md` for the reasoning and an
/// example, and `ConfigEntity.activeEnergyFor` for the days it is used on.
class ActiveEnergyGoalCalc {
  /// More than this in a day is a broken record, not a person. The app's own
  /// limit, not a published one: high enough for an ultra-endurance race.
  static const double maxPlausibleActiveKcal = 10000;

  /// The goal of a day whose active energy so far is [reading].
  ///
  /// The activity level stands for all movement of a day, so its estimate is
  /// replaced as a whole, by resting plus active energy. The weight goal and
  /// [kcalUserAdjustment] stay. [loggedActivitiesKcal] is only added when
  /// the goal falls back to the activity level: a workout is part of the
  /// active energy already.
  ///
  /// Early in the day there is little active energy yet. The goal does not
  /// go below the recommended daily minimum for that, unless the user's own
  /// settings put it there with the activity level too; then it stays where
  /// they put it, and the low-calorie warning still sees it.
  ///
  /// [energyEquation] only matters for that lower limit and the fallback. The
  /// measured goal has no estimate of the whole day in it.
  static ActiveEnergyGoal getGoal(
    UserEntity user, {
    required ActiveEnergyReading reading,
    required double loggedActivitiesKcal,
    double? kcalUserAdjustment,
    EnergyEquationEntity energyEquation = EnergyEquationEntity.defaultEquation,
  }) {
    final activityLevelGoal = CalorieGoalCalc.getTotalKcalGoal(
      user,
      0,
      kcalUserAdjustment: kcalUserAdjustment,
      caloriesTaperEnabled: user.caloriesTaperEnabled,
      energyEquation: energyEquation,
    );
    final active = reading.kcal;
    if (active == null || !isUsable(reading)) {
      return ActiveEnergyGoal(
        totalKcal: activityLevelGoal + loggedActivitiesKcal,
        fallback: reading.fallback ?? ActiveEnergyFallback.implausible,
      );
    }

    final resting = getRestingKcal(user);
    final adjustments =
        activityLevelGoal -
        CalorieGoalCalc.getTdee(user, energyEquation: energyEquation);
    final measuredGoal = resting + active + adjustments;
    final minimum = math.min(
      activityLevelGoal,
      CalorieGoalCalc.recommendedDailyKcalFloor(
        gender: user.gender,
        caloriesProfile: user.caloriesProfile,
      ),
    );
    return ActiveEnergyGoal(
      totalKcal: math.max(measuredGoal, minimum),
      restingKcal: resting,
      activeKcal: active,
      raisedToMinimum: measuredGoal < minimum,
    );
  }

  /// Whether [getGoal] makes the goal from [reading], rather than falling
  /// back to the activity level.
  static bool isUsable(ActiveEnergyReading reading) {
    final kcal = reading.kcal;
    return kcal != null &&
        kcal.isFinite &&
        kcal >= 0 &&
        kcal <= maxPlausibleActiveKcal;
  }

  /// Energy a whole day at rest takes, by Mifflin-St Jeor.
  ///
  /// Not the IOM 2005 equation of the activity-level goal: that one gives a
  /// day's total only, and its lowest level already holds everyday movement.
  ///
  /// Mifflin MD, St Jeor ST, Hill LA, Scott BJ, Daugherty SA, Koh YO (1990).
  /// A new predictive equation for resting energy expenditure in healthy
  /// individuals. Am J Clin Nutr 51(2):241-247.
  /// https://doi.org/10.1093/ajcn/51.2.241
  ///
  /// Gender and calorie profile pick the constant, or the mean of both, as
  /// in `TDEECalc.getTDEEKcalIOM2005`.
  static double getRestingKcal(UserEntity user) =>
      10 * user.weightKG +
      6.25 * user.heightCM -
      5 * user.age +
      getRestingConstant(user.gender, user.caloriesProfile);

  /// The last term of [getRestingKcal], which the goal screen shows too.
  static double getRestingConstant(
    UserGenderEntity gender,
    CaloriesProfileEntity? caloriesProfile,
  ) {
    const male = 5.0;
    const female = -161.0;
    return switch (gender) {
      UserGenderEntity.male => male,
      UserGenderEntity.female => female,
      UserGenderEntity.nonBinary => switch (caloriesProfile ??
          CaloriesProfileEntity.averaged) {
        CaloriesProfileEntity.testosteroneTypical => male,
        CaloriesProfileEntity.estrogenTypical => female,
        CaloriesProfileEntity.averaged => (male + female) / 2,
      },
    };
  }
}
