import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/kcal_goal_breakdown_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_weight_goal_entity.dart';
import 'package:opennutritracker/core/utils/calc/calorie_goal_calc.dart';

import '../fixture/user_entity_fixtures.dart';

/// #119 follow-up: tests for the optional linear calorie taper.
///
/// The taper scales the daily kcal deficit (or surplus, for gainers)
/// down as the user's current weight approaches their target weight,
/// so the last few kg feel like maintenance rather than an ever-thinner
/// slice of food. These tests pin the four corners of the curve plus
/// the toggle-off escape hatch.
void main() {
  group('Calorie taper helper', () {
    test('toggle off returns the raw adjustment regardless of distance', () {
      final result = CalorieGoalCalc.applyTargetWeightTaper(
        baseAdjustment: -500,
        currentWeightKg: 80,
        targetWeightKg: 75,
        taperEnabled: false,
      );
      expect(result, equals(-500));
    });

    test('null target weight returns the raw adjustment', () {
      final result = CalorieGoalCalc.applyTargetWeightTaper(
        baseAdjustment: -500,
        currentWeightKg: 80,
        targetWeightKg: null,
        taperEnabled: true,
      );
      expect(result, equals(-500));
    });

    test('no adjustment is unaffected by the taper', () {
      final result = CalorieGoalCalc.applyTargetWeightTaper(
        baseAdjustment: 0,
        currentWeightKg: 80,
        targetWeightKg: 75,
        taperEnabled: true,
      );
      expect(result, equals(0));
    });

    group('deficit', () {
      test('above 5kg from target keeps the full deficit', () {
        final result = CalorieGoalCalc.applyTargetWeightTaper(
          baseAdjustment: -500,
          currentWeightKg: 90, // 15kg above a 75kg target
          targetWeightKg: 75,
          taperEnabled: true,
        );
        expect(result, equals(-500));
      });

      test('exactly 5kg from target is still the full deficit', () {
        final result = CalorieGoalCalc.applyTargetWeightTaper(
          baseAdjustment: -500,
          currentWeightKg: 80,
          targetWeightKg: 75,
          taperEnabled: true,
        );
        expect(result, equals(-500));
      });

      test('midway through the taper interpolates linearly', () {
        // 3kg away → 3km is halfway between the 5kg full and 1kg zero
        // anchors, so the deficit should be half of -500.
        final result = CalorieGoalCalc.applyTargetWeightTaper(
          baseAdjustment: -500,
          currentWeightKg: 78,
          targetWeightKg: 75,
          taperEnabled: true,
        );
        expect(result, closeTo(-250, 0.0001));
      });

      test('within 1kg of target collapses to zero', () {
        final result = CalorieGoalCalc.applyTargetWeightTaper(
          baseAdjustment: -500,
          currentWeightKg: 75.5,
          targetWeightKg: 75,
          taperEnabled: true,
        );
        expect(result, equals(0));
      });

      test('exactly 1kg from target collapses to zero', () {
        final result = CalorieGoalCalc.applyTargetWeightTaper(
          baseAdjustment: -500,
          currentWeightKg: 76,
          targetWeightKg: 75,
          taperEnabled: true,
        );
        expect(result, equals(0));
      });

      test('at the target the deficit is zero (maintenance)', () {
        final result = CalorieGoalCalc.applyTargetWeightTaper(
          baseAdjustment: -500,
          currentWeightKg: 75,
          targetWeightKg: 75,
          taperEnabled: true,
        );
        expect(result, equals(0));
      });

      test('past the target the deficit is zero', () {
        final result = CalorieGoalCalc.applyTargetWeightTaper(
          baseAdjustment: -500,
          currentWeightKg: 70, // already below the 75kg target
          targetWeightKg: 75,
          taperEnabled: true,
        );
        expect(result, equals(0));
      });
    });

    group('surplus', () {
      test('more than 5kg below target keeps the full surplus', () {
        final result = CalorieGoalCalc.applyTargetWeightTaper(
          baseAdjustment: 500,
          currentWeightKg: 60,
          targetWeightKg: 70,
          taperEnabled: true,
        );
        expect(result, equals(500));
      });

      test('midway through the taper interpolates linearly', () {
        // 3kg below target → halfway between full surplus and zero.
        final result = CalorieGoalCalc.applyTargetWeightTaper(
          baseAdjustment: 500,
          currentWeightKg: 67,
          targetWeightKg: 70,
          taperEnabled: true,
        );
        expect(result, closeTo(250, 0.0001));
      });

      test('within 1kg of target collapses to zero', () {
        final result = CalorieGoalCalc.applyTargetWeightTaper(
          baseAdjustment: 500,
          currentWeightKg: 69.5,
          targetWeightKg: 70,
          taperEnabled: true,
        );
        expect(result, equals(0));
      });

      test('past the target the surplus is zero', () {
        final result = CalorieGoalCalc.applyTargetWeightTaper(
          baseAdjustment: 500,
          currentWeightKg: 72, // already above the 70kg target
          targetWeightKg: 70,
          taperEnabled: true,
        );
        expect(result, equals(0));
      });
    });
  });

  // A weekly rate sets the adjustment over the goal, so the taper has to go
  // by the rate as well: "Maintain Weight" used to switch it off, and "Gain
  // Weight" used to drop a deficit to zero far above the target.
  group('Calorie taper of a profile', () {
    const targetKg = 75.0;

    // Weight, and the share of the adjustment that is left there: far from the
    // target, 5, 3 and 1 kg before it, and past it.
    const deficit = [
      (90.0, 1.0),
      (80.0, 1.0),
      (78.0, 0.5),
      (76.0, 0.0),
      (74.0, 0.0),
    ];
    const surplus = [
      (60.0, 1.0),
      (70.0, 1.0),
      (72.0, 0.5),
      (74.0, 0.0),
      (76.0, 0.0),
    ];

    UserEntity user(
      UserWeightGoalEntity goal,
      double? rate,
      double weightKg, {
      bool taper = true,
    }) {
      final base = UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
      return UserEntity(
        birthday: base.birthday,
        heightCM: base.heightCM,
        weightKG: weightKg,
        gender: base.gender,
        goal: goal,
        pal: base.pal,
        weeklyWeightGoalKg: rate,
        targetWeightKg: targetKg,
        caloriesTaperEnabled: taper,
      );
    }

    void expectAdjustment(UserEntity user, double expected) {
      final reason = 'at ${user.weightKG} kg';
      final total = CalorieGoalCalc.getTotalKcalGoal(
        user,
        0,
        caloriesTaperEnabled: user.caloriesTaperEnabled,
      );
      expect(
        total - CalorieGoalCalc.getTdee(user)!,
        closeTo(expected, 1e-6),
        reason: reason,
      );
      // The explanation screen reads this one.
      final breakdown = KcalGoalBreakdownEntity.compute(
        user: user,
        totalKcalActivities: 0,
      );
      expect(breakdown.totalKcalGoal, total, reason: reason);
      expect(
        breakdown.effectiveAdjustmentKcal,
        closeTo(expected, 1e-6),
        reason: reason,
      );
    }

    for (final goal in UserWeightGoalEntity.values) {
      for (final rate in [-0.5, 0.0, 0.5, null]) {
        test('${goal.name} with a weekly rate of $rate', () {
          final full = CalorieGoalCalc.getKcalGoalAdjustment(
            goal,
            weeklyWeightGoalKg: rate,
          );
          final left = full < 0 ? deficit : surplus;
          for (final (weightKg, share) in left) {
            expectAdjustment(user(goal, rate, weightKg), full * share);
            expectAdjustment(user(goal, rate, weightKg, taper: false), full);
          }
        });
      }
    }
  });
}
