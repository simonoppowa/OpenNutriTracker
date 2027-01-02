import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/active_energy_reading.dart';
import 'package:opennutritracker/core/domain/entity/calories_profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_pal_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_weight_goal_entity.dart';
import 'package:opennutritracker/core/utils/calc/active_energy_goal_calc.dart';
import 'package:opennutritracker/core/utils/calc/calorie_goal_calc.dart';

UserEntity _user({
  UserGenderEntity gender = UserGenderEntity.male,
  CaloriesProfileEntity? caloriesProfile,
  double heightCM = 180,
  double weightKG = 80,
  UserWeightGoalEntity goal = UserWeightGoalEntity.maintainWeight,
  UserPALEntity pal = UserPALEntity.lowActive,
  double? targetWeightKg,
  bool caloriesTaperEnabled = false,
}) {
  final now = DateTime.now();
  return UserEntity(
    birthday: DateTime(now.year - 30, now.month, now.day),
    heightCM: heightCM,
    weightKG: weightKG,
    gender: gender,
    goal: goal,
    pal: pal,
    caloriesProfile: caloriesProfile,
    targetWeightKg: targetWeightKg,
    caloriesTaperEnabled: caloriesTaperEnabled,
  );
}

ActiveEnergyGoal _goal(
  UserEntity user,
  double kcal, {
  double logged = 0,
  double? adjustment,
}) => ActiveEnergyGoalCalc.getGoal(
  user,
  reading: ActiveEnergyReading.measured(kcal),
  loggedActivitiesKcal: logged,
  kcalUserAdjustment: adjustment,
);

void main() {
  group('resting energy (Mifflin-St Jeor)', () {
    // Worked by hand from the published equation.
    test('uses the constant of the reference the profile calls for', () {
      double resting(UserGenderEntity gender, [CaloriesProfileEntity? p]) =>
          ActiveEnergyGoalCalc.getRestingKcal(
            _user(gender: gender, caloriesProfile: p),
          )!;

      expect(resting(UserGenderEntity.male), 1780);
      expect(resting(UserGenderEntity.female), 1614);
      expect(resting(UserGenderEntity.nonBinary), 1697);
      expect(
        resting(
          UserGenderEntity.nonBinary,
          CaloriesProfileEntity.testosteroneTypical,
        ),
        1780,
      );
      expect(
        resting(
          UserGenderEntity.nonBinary,
          CaloriesProfileEntity.estrogenTypical,
        ),
        1614,
      );
    });
  });

  group('a day with active energy', () {
    test('is resting plus active energy, whatever the activity level', () {
      for (final pal in UserPALEntity.values) {
        final goal = _goal(_user(pal: pal), 620);
        expect(goal.totalKcal, closeTo(2400, 1e-6), reason: '$pal');
        expect(goal.restingKcal, 1780);
        expect(goal.activeKcal, 620);
        expect(goal.fallback, isNull);
        expect(goal.raisedToMinimum, isFalse);
      }
    });

    test('never adds logged activities, they are in the active energy', () {
      expect(_goal(_user(), 620, logged: 300), _goal(_user(), 620));
    });

    test('keeps the weight goal and the manual adjustment', () {
      final user = _user(goal: UserWeightGoalEntity.loseWeight);
      expect(_goal(user, 620).totalKcal, closeTo(1900, 1e-6));
      expect(_goal(user, 620, adjustment: 150).totalKcal, closeTo(2050, 1e-6));
    });

    test('keeps the taper near the target weight', () {
      final user = _user(
        goal: UserWeightGoalEntity.loseWeight,
        targetWeightKg: 77,
        caloriesTaperEnabled: true,
      );
      // 3 kg to go is half way through the taper: -250.
      expect(_goal(user, 620).totalKcal, closeTo(2150, 1e-6));
    });

    test('grows with the day', () {
      final goals = [
        for (final kcal in [0.0, 40.0, 300.0, 620.0])
          _goal(_user(), kcal).totalKcal,
      ];
      expect(goals, [1780, 1820, 2080, 2400].map((g) => closeTo(g, 1e-6)));
    });
  });

  group('the recommended minimum', () {
    test('holds the goal of a young day', () {
      final user = _user(goal: UserWeightGoalEntity.loseWeight);
      // 1780 + 40 - 500 = 1320, below 1500.
      final morning = _goal(user, 40);
      expect(morning.totalKcal, 1500);
      expect(morning.raisedToMinimum, isTrue);
      expect(
        CalorieGoalCalc.isBelowRecommendedDailyKcalFloor(
          goalKcal: morning.totalKcal,
          gender: user.gender,
        ),
        isFalse,
      );
    });

    test('is that of the profile', () {
      final user = _user(
        gender: UserGenderEntity.female,
        heightCM: 165,
        weightKG: 60,
        goal: UserWeightGoalEntity.loseWeight,
      );
      expect(_goal(user, 0).totalKcal, 1200);
    });

    test('does not hide the warning about the own settings', () {
      // The activity level alone already gives less than 1200 here.
      final user = _user(
        gender: UserGenderEntity.female,
        heightCM: 150,
        weightKG: 45,
        pal: UserPALEntity.sedentary,
        goal: UserWeightGoalEntity.loseWeight,
      );
      const adjustment = -300.0;
      final withLevel = CalorieGoalCalc.getTotalKcalGoal(
        user,
        0,
        kcalUserAdjustment: adjustment,
      );
      expect(withLevel, lessThan(1200));

      final goal = _goal(user, 10, adjustment: adjustment);
      expect(goal.totalKcal, withLevel);
      expect(
        CalorieGoalCalc.isBelowRecommendedDailyKcalFloor(
          goalKcal: goal.totalKcal,
          gender: user.gender,
        ),
        isTrue,
      );
    });
  });

  group('falls back to the activity level', () {
    void expectFallback(
      ActiveEnergyReading reading,
      ActiveEnergyFallback reason,
    ) {
      final user = _user(goal: UserWeightGoalEntity.loseWeight);
      final goal = ActiveEnergyGoalCalc.getGoal(
        user,
        reading: reading,
        loggedActivitiesKcal: 300,
        kcalUserAdjustment: 100,
      );
      expect(goal.fallback, reason);
      expect(goal.restingKcal, isNull);
      expect(goal.activeKcal, isNull);
      expect(goal.raisedToMinimum, isFalse);
      // The goal of today's app, logged activities included.
      expect(
        goal.totalKcal,
        CalorieGoalCalc.getTotalKcalGoal(user, 300, kcalUserAdjustment: 100),
      );
    }

    for (final reason in ActiveEnergyFallback.values) {
      test('when the reading is missing: ${reason.name}', () {
        expectFallback(ActiveEnergyReading.missing(reason), reason);
      });
    }

    for (final kcal in [
      double.nan,
      double.infinity,
      double.negativeInfinity,
      -1.0,
      ActiveEnergyGoalCalc.maxPlausibleActiveKcal + 1,
    ]) {
      test('when the reading is $kcal', () {
        expectFallback(
          ActiveEnergyReading.measured(kcal),
          ActiveEnergyFallback.implausible,
        );
      });
    }

    test('but not at the edges of the plausible range', () {
      expect(_goal(_user(), 0).fallback, isNull);
      expect(
        _goal(_user(), ActiveEnergyGoalCalc.maxPlausibleActiveKcal).fallback,
        isNull,
      );
    });
  });
}
