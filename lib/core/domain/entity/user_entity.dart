import 'package:opennutritracker/core/data/dbo/user_dbo.dart';
import 'package:opennutritracker/core/domain/entity/calories_profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_pal_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_weight_goal_entity.dart';
import 'package:opennutritracker/core/utils/bounds/validator.dart';

class UserEntity {
  /// This and the five fields below are null until the user has entered them:
  /// someone who gave only their own targets in onboarding has no body data
  /// (#1754). A reader hides what it cannot work out, or asks for the value.
  /// It never fills in one of its own.
  DateTime? birthday;
  double? heightCM;
  double? weightKG;
  UserGenderEntity? gender;
  UserWeightGoalEntity? goal;
  UserPALEntity? pal;
  double? weeklyWeightGoalKg;

  /// Optional calorie-reference profile. Only meaningful when [gender] is
  /// [UserGenderEntity.nonBinary]; for binary users this is `null` and the
  /// existing male/female formulas apply directly. When null for non-binary
  /// users, the calc layer treats it as [CaloriesProfileEntity.averaged].
  CaloriesProfileEntity? caloriesProfile;

  /// #119: Optional concrete target weight in kg. Stored alongside the
  /// existing [weeklyWeightGoalKg] rate so the Profile screen can surface
  /// a "X kg to your target" line. Calorie computation deliberately does
  /// not consume this field yet — a tapering adjustment as the target
  /// nears is a separate scope question.
  double? targetWeightKg;

  /// Opt-in linear taper that scales the daily kcal deficit down as
  /// current weight approaches [targetWeightKg]. The toggle only has
  /// anything to act on when a target weight is set, so Profile gates
  /// the surfacing behind that condition.
  bool caloriesTaperEnabled;

  UserEntity({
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

  /// Someone who set their own targets and entered nothing about their body
  /// (#1754).
  UserEntity.withoutBodyData()
    : this(
        birthday: null,
        heightCM: null,
        weightKG: null,
        gender: null,
        goal: null,
        pal: null,
      );

  factory UserEntity.fromUserDBO(UserDBO userDBO) {
    return UserEntity(
      birthday: userDBO.birthday,
      heightCM: userDBO.heightCM,
      weightKG: userDBO.weightKG,
      gender: switch (userDBO.gender) {
        null => null,
        final gender => UserGenderEntity.fromUserGenderDBO(gender),
      },
      goal: switch (userDBO.goal) {
        null => null,
        final goal => UserWeightGoalEntity.fromUserWeightGoalDBO(goal),
      },
      pal: switch (userDBO.pal) {
        null => null,
        final pal => UserPALEntity.fromUserPALDBO(pal),
      },
      weeklyWeightGoalKg: userDBO.weeklyWeightGoalKg,
      caloriesProfile: userDBO.caloriesProfile == null
          ? null
          : CaloriesProfileEntity.fromDBO(userDBO.caloriesProfile!),
      targetWeightKg: userDBO.targetWeightKg,
      caloriesTaperEnabled: userDBO.caloriesTaperEnabled,
    );
  }

  /// Null without a birthday.
  int? get age => switch (birthday) {
    null => null,
    final birthday => ValueValidator.ageInYears(birthday),
  };
}
