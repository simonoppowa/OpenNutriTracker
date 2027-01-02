import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:opennutritracker/core/data/dbo/calories_profile_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_gender_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_pal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_weight_goal_dbo.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';

part 'user_dbo.g.dart';

@HiveType(typeId: 5)
class UserDBO extends HiveObject {
  // 0 to 5 are null until the user has entered them: someone who gave only
  // their own targets in onboarding has no body data (#1754). Leave them null
  // rather than storing a stand-in, which BMI, calorie credits and the
  // calculated goal would use as if the user had entered it.
  @HiveField(0)
  DateTime? birthday;
  @HiveField(1)
  double? heightCM;
  @HiveField(2)
  double? weightKG;
  @HiveField(3)
  UserGenderDBO? gender;
  @HiveField(4)
  UserWeightGoalDBO? goal;
  @HiveField(5)
  UserPALDBO? pal;
  @HiveField(6)
  double? weeklyWeightGoalKg;
  @HiveField(7)
  CaloriesProfileDBO? caloriesProfile;
  @HiveField(8)
  double? targetWeightKg;
  // Opt-in linear taper that scales the daily kcal deficit down as
  // current weight approaches the target. Sits next to targetWeightKg
  // because the toggle only has anything to act on once a target
  // weight is set; lives on the user, not on app config, since it's a
  // personal weight-goal preference rather than an app-wide setting.
  @HiveField(9)
  bool caloriesTaperEnabled;

  UserDBO({
    required this.birthday,
    required this.heightCM,
    required this.weightKG,
    required this.gender,
    required this.goal,
    required this.pal,
    this.weeklyWeightGoalKg,
    this.caloriesProfile,
    this.targetWeightKg,
    this.caloriesTaperEnabled = false,
  });

  /// The direction the calorie goal really has. A weekly rate replaces
  /// [goal] in `CalorieGoalCalc.getKcalGoalAdjustment`, and the two can
  /// disagree when the rate was set last: "Maintain Weight" with +0.5 kg a
  /// week is a surplus. Null when the user has set neither.
  UserWeightGoalDBO? get effectiveGoal => switch (weeklyWeightGoalKg) {
    null => goal,
    > 0 => UserWeightGoalDBO.gainWeight,
    < 0 => UserWeightGoalDBO.loseWeight,
    _ => UserWeightGoalDBO.maintainWeight,
  };

  factory UserDBO.fromUserEntity(UserEntity entity) {
    return UserDBO(
      birthday: entity.birthday,
      heightCM: entity.heightCM,
      weightKG: entity.weightKG,
      gender: switch (entity.gender) {
        null => null,
        final gender => UserGenderDBO.fromUserGenderEntity(gender),
      },
      goal: switch (entity.goal) {
        null => null,
        final goal => UserWeightGoalDBO.fromUserWeightGoalEntity(goal),
      },
      pal: switch (entity.pal) {
        null => null,
        final pal => UserPALDBO.fromUserPALEntity(pal),
      },
      weeklyWeightGoalKg: entity.weeklyWeightGoalKg,
      caloriesProfile: entity.caloriesProfile == null
          ? null
          : CaloriesProfileDBO.fromEntity(entity.caloriesProfile!),
      targetWeightKg: entity.targetWeightKg,
      caloriesTaperEnabled: entity.caloriesTaperEnabled,
    );
  }
}
