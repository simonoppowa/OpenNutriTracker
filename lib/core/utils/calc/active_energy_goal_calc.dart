import 'dart:math' as math;

import 'package:equatable/equatable.dart';
import 'package:opennutritracker/core/domain/entity/active_energy_reading.dart';
import 'package:opennutritracker/core/domain/entity/calories_profile_entity.dart';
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
/// level (#1756). Not used by the app yet: see `docs/active-energy-goal.md`
/// for the reasoning, an example and what is left to connect.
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
  static ActiveEnergyGoal getGoal(
    UserEntity user, {
    required ActiveEnergyReading reading,
    required double loggedActivitiesKcal,
    double? kcalUserAdjustment,
  }) {
    final activityLevelGoal = CalorieGoalCalc.getTotalKcalGoal(
      user,
      0,
      kcalUserAdjustment: kcalUserAdjustment,
      caloriesTaperEnabled: user.caloriesTaperEnabled,
    );
    final active = reading.kcal;
    if (active == null || !_isPlausible(active)) {
      return ActiveEnergyGoal(
        totalKcal: activityLevelGoal + loggedActivitiesKcal,
        fallback: reading.fallback ?? ActiveEnergyFallback.implausible,
      );
    }

    final resting = getRestingKcal(user);
    final tdee = CalorieGoalCalc.getTdee(user);
    if (resting == null || tdee == null) {
      return ActiveEnergyGoal(
        totalKcal: activityLevelGoal + loggedActivitiesKcal,
        fallback: ActiveEnergyFallback.noBodyData,
      );
    }
    final adjustments = activityLevelGoal - tdee;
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

  static bool _isPlausible(double kcal) =>
      kcal.isFinite && kcal >= 0 && kcal <= maxPlausibleActiveKcal;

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
  /// in `TDEECalc.getTDEEKcalIOM2005`. Null when one of the values is missing.
  static double? getRestingKcal(UserEntity user) {
    final UserEntity(:age, :gender, :heightCM, :weightKG) = user;
    if (age == null || gender == null || heightCM == null || weightKG == null) {
      return null;
    }
    const male = 5.0;
    const female = -161.0;
    final constant = switch (gender) {
      UserGenderEntity.male => male,
      UserGenderEntity.female => female,
      UserGenderEntity.nonBinary => switch (user.caloriesProfile ??
          CaloriesProfileEntity.averaged) {
        CaloriesProfileEntity.testosteroneTypical => male,
        CaloriesProfileEntity.estrogenTypical => female,
        CaloriesProfileEntity.averaged => (male + female) / 2,
      },
    };
    return 10 * weightKG + 6.25 * heightCM - 5 * age + constant;
  }
}
