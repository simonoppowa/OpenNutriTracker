import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/kcal_goal_breakdown_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_pal_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_weight_goal_entity.dart';
import 'package:opennutritracker/core/utils/calc/calorie_goal_calc.dart';
import 'package:opennutritracker/core/utils/calc/unit_calc.dart';

/// The short "how today's target is built" summary (#1308). Its rows must
/// add up to the target the rest of the app shows, in whole display units,
/// and must leave out any term that contributes nothing.
void main() {
  // Yesterday (not `day - 1`) so the date stays valid on the 1st of the
  // month; captured once so components can't straddle a midnight rollover.
  final yesterday = DateTime.now().subtract(const Duration(days: 1));

  UserEntity buildUser({
    UserWeightGoalEntity goal = UserWeightGoalEntity.loseWeight,
    double? weeklyWeightGoalKg,
    double? targetWeightKg,
    bool taperEnabled = false,
    double weightKG = 80.0,
  }) {
    return UserEntity(
      birthday: DateTime(yesterday.year - 30, yesterday.month, yesterday.day),
      heightCM: 180.0,
      weightKG: weightKG,
      gender: UserGenderEntity.male,
      goal: goal,
      pal: UserPALEntity.active,
      weeklyWeightGoalKg: weeklyWeightGoalKg,
      targetWeightKg: targetWeightKg,
      caloriesTaperEnabled: taperEnabled,
    );
  }

  KcalGoalBreakdownEntity breakdownFor(
    UserEntity user, {
    double? manual,
    double activities = 0,
  }) => KcalGoalBreakdownEntity.compute(
    user: user,
    userKcalAdjustment: manual,
    totalKcalActivities: activities,
  );

  List<KcalGoalSummaryTerm> termsOf(KcalGoalSummary summary) =>
      summary.rows.map((row) => row.term).toList();

  int sumOf(KcalGoalSummary summary) =>
      summary.rows.fold(0, (sum, row) => sum + row.value);

  void expectRowsAddUp(KcalGoalBreakdownEntity breakdown) {
    for (final kilojoules in [false, true]) {
      final summary = breakdown.summary(kilojoules: kilojoules);
      final shownTotal =
          (kilojoules
                  ? UnitCalc.kcalToKj(breakdown.totalKcalGoal)
                  : breakdown.totalKcalGoal)
              .round();
      expect(summary.total, shownTotal, reason: 'kilojoules: $kilojoules');
      expect(sumOf(summary), summary.total, reason: 'kilojoules: $kilojoules');
    }
  }

  // Reference male profile (see kcal_goal_info_screen_test.dart):
  // TDEE = 864 − 9.72×30 + 1.27×(14.2×80 + 503×1.80) = 3164.98 kcal.
  group('rows', () {
    test('lose weight: maintenance, the deficit, and the target', () {
      final breakdown = breakdownFor(buildUser());
      final summary = breakdown.summary();

      expect(termsOf(summary), [
        KcalGoalSummaryTerm.maintenance,
        KcalGoalSummaryTerm.weightGoal,
      ]);
      expect(summary.rows[0].value, 3165);
      expect(summary.rows[1].value, -500);
      expect(summary.total, 2665);
      expectRowsAddUp(breakdown);
    });

    test('gain weight: the surplus is a positive row', () {
      final breakdown = breakdownFor(
        buildUser(goal: UserWeightGoalEntity.gainWeight),
      );
      final summary = breakdown.summary();

      expect(termsOf(summary), [
        KcalGoalSummaryTerm.maintenance,
        KcalGoalSummaryTerm.weightGoal,
      ]);
      expect(summary.rows[1].value, 500);
      expect(summary.total, 3665);
      expectRowsAddUp(breakdown);
    });

    test('maintain weight: no zero goal row', () {
      final breakdown = breakdownFor(
        buildUser(goal: UserWeightGoalEntity.maintainWeight),
      );
      final summary = breakdown.summary();

      expect(termsOf(summary), [KcalGoalSummaryTerm.maintenance]);
      expect(summary.total, 3165);
      expectRowsAddUp(breakdown);
    });

    test('logged activities add a positive row', () {
      final breakdown = breakdownFor(buildUser(), activities: 180);
      final summary = breakdown.summary();

      expect(termsOf(summary), [
        KcalGoalSummaryTerm.maintenance,
        KcalGoalSummaryTerm.weightGoal,
        KcalGoalSummaryTerm.activities,
      ]);
      expect(summary.rows[2].value, 180);
      expect(summary.total, 2845);
      expectRowsAddUp(breakdown);
    });

    test('without logged activities there is no activity row', () {
      final summary = breakdownFor(buildUser(), activities: 0).summary();

      expect(termsOf(summary), isNot(contains(KcalGoalSummaryTerm.activities)));
    });

    test('a user kcal adjustment gets its own signed row', () {
      final breakdown = breakdownFor(buildUser(), manual: -150);
      final summary = breakdown.summary();

      expect(termsOf(summary), [
        KcalGoalSummaryTerm.maintenance,
        KcalGoalSummaryTerm.weightGoal,
        KcalGoalSummaryTerm.manualAdjustment,
      ]);
      expect(summary.rows[2].value, -150);
      expect(summary.total, 2515);
      expectRowsAddUp(breakdown);
    });

    test('a zero user kcal adjustment adds no row', () {
      final summary = breakdownFor(buildUser(), manual: 0).summary();

      expect(
        termsOf(summary),
        isNot(contains(KcalGoalSummaryTerm.manualAdjustment)),
      );
    });

    test('a weekly pace sets the goal row', () {
      // −0.5 kg/week × 1100 = −550 kcal/day.
      final breakdown = breakdownFor(buildUser(weeklyWeightGoalKg: -0.5));
      final summary = breakdown.summary();

      expect(summary.rows[1].term, KcalGoalSummaryTerm.weightGoal);
      expect(summary.rows[1].value, -550);
      expect(summary.total, 2615);
      expectRowsAddUp(breakdown);
    });

    test('the taper shows the scaled-down adjustment, not the full one', () {
      // 3 kg above a 75 kg target → factor 0.5 → −250.
      final breakdown = breakdownFor(
        buildUser(weightKG: 78.0, targetWeightKg: 75.0, taperEnabled: true),
      );
      final summary = breakdown.summary();

      expect(summary.rows[1].value, -250);
      expectRowsAddUp(breakdown);
    });

    test('a fully tapered goal (target reached) has no goal row', () {
      final breakdown = breakdownFor(
        buildUser(weightKG: 75.0, targetWeightKg: 75.0, taperEnabled: true),
      );

      expect(termsOf(breakdown.summary()), [KcalGoalSummaryTerm.maintenance]);
      expectRowsAddUp(breakdown);
    });

    test('everything at once keeps the calculation order', () {
      final breakdown = breakdownFor(
        buildUser(
          weeklyWeightGoalKg: -0.25,
          weightKG: 78.3,
          targetWeightKg: 75.0,
          taperEnabled: true,
        ),
        manual: 120,
        activities: 312.5,
      );

      expect(termsOf(breakdown.summary()), [
        KcalGoalSummaryTerm.maintenance,
        KcalGoalSummaryTerm.weightGoal,
        KcalGoalSummaryTerm.manualAdjustment,
        KcalGoalSummaryTerm.activities,
      ]);
      expectRowsAddUp(breakdown);
    });
  });

  group('total', () {
    test('is the same number the goal calculation returns, rounded', () {
      final user = buildUser(weeklyWeightGoalKg: -0.4);
      final breakdown = breakdownFor(user, manual: 75, activities: 212.3);

      expect(
        breakdown.summary().total,
        CalorieGoalCalc.getTotalKcalGoal(
          user,
          212.3,
          kcalUserAdjustment: 75,
        ).round(),
      );
    });

    test('is not clamped: a goal below zero shows as calculated', () {
      // The app does not clamp the goal anywhere (CalorieGoalCalc,
      // GetKcalGoalUsecase, the dashboard), so the summary must not either,
      // or it would disagree with Home.
      final breakdown = breakdownFor(buildUser(), manual: -4000);
      final summary = breakdown.summary();

      expect(breakdown.totalKcalGoal, lessThan(0));
      expect(summary.total, breakdown.totalKcalGoal.round());
      expect(summary.total, -1335);
      expectRowsAddUp(breakdown);
    });

    test('a goal of exactly zero keeps its rows and sums to 0', () {
      final user = buildUser();
      final tdee = CalorieGoalCalc.getTdee(user)!;
      // Cancel TDEE − 500 with the manual offset.
      final breakdown = breakdownFor(user, manual: -(tdee - 500));
      final summary = breakdown.summary();

      expect(summary.total, 0);
      expect(termsOf(summary), [
        KcalGoalSummaryTerm.maintenance,
        KcalGoalSummaryTerm.weightGoal,
        KcalGoalSummaryTerm.manualAdjustment,
      ]);
      expectRowsAddUp(breakdown);
    });
  });

  group('rounding', () {
    test('rows always add up to the shown target, in kcal and kJ', () {
      // Fractional TDEE, tapered adjustment and activity kcal: rounding
      // each row on its own drifts from the rounded total for some of
      // these. The summary must not.
      var naiveMismatches = 0;
      for (var weight = 76.0; weight <= 80.0; weight += 0.1) {
        for (var activities = 0.0; activities <= 1.0; activities += 0.1) {
          final breakdown = breakdownFor(
            buildUser(
              weightKG: weight,
              targetWeightKg: 75.0,
              taperEnabled: true,
            ),
            manual: 10.4,
            activities: 100 + activities,
          );
          final naive =
              breakdown.tdeeKcal!.round() +
              breakdown.effectiveAdjustmentKcal!.round() +
              breakdown.manualKcalAdjustment.round() +
              breakdown.activityKcal.round();
          if (naive != breakdown.totalKcalGoal.round()) naiveMismatches++;
          expectRowsAddUp(breakdown);
        }
      }
      // Guards the test itself: the inputs must include cases where
      // rounding each row separately would not add up.
      expect(naiveMismatches, greaterThan(0));
    });

    test('the first row matches the TDEE shown in step 1', () {
      final breakdown = breakdownFor(buildUser(), activities: 99.6);

      expect(breakdown.summary().rows.first.value, breakdown.tdeeKcal!.round());
    });
  });

  // #671: a fixed goal replaces maintenance, the weight goal and the manual
  // offset with one row; logged activities still add to it.
  group('fixed goal', () {
    KcalGoalBreakdownEntity fixedFor(
      double fixed, {
      double activities = 0,
      double? manual = 150,
    }) => KcalGoalBreakdownEntity.compute(
      user: buildUser(),
      userKcalAdjustment: manual,
      fixedKcalGoal: fixed,
      totalKcalActivities: activities,
    );

    test('one row for the goal, then the activities', () {
      final summary = fixedFor(2000, activities: 320).summary();
      expect(termsOf(summary), [
        KcalGoalSummaryTerm.fixedGoal,
        KcalGoalSummaryTerm.activities,
      ]);
      expect(summary.rows.first.value, 2000);
      expect(summary.total, 2320);
    });

    test('without activities the goal is the only row', () {
      final summary = fixedFor(2000).summary();
      expect(termsOf(summary), [KcalGoalSummaryTerm.fixedGoal]);
      expect(summary.total, 2000);
    });

    test('rows add up in kcal and kJ', () {
      expectRowsAddUp(fixedFor(1837, activities: 211.6));
      expectRowsAddUp(fixedFor(500));
      expectRowsAddUp(fixedFor(10000, activities: 0.4));
    });

    test('an invalid stored goal falls back to the calculated rows', () {
      final summary = KcalGoalBreakdownEntity.compute(
        user: buildUser(),
        fixedKcalGoal: 20,
        totalKcalActivities: 0,
      ).summary();
      expect(termsOf(summary), isNot(contains(KcalGoalSummaryTerm.fixedGoal)));
      expect(termsOf(summary).first, KcalGoalSummaryTerm.maintenance);
    });
  });

  group('a day with its own weekday target (#749)', () {
    KcalGoalBreakdownEntity scheduled({double activities = 0}) =>
        KcalGoalBreakdownEntity.compute(
          user: buildUser(),
          userKcalAdjustment: 150,
          totalKcalActivities: activities,
          scheduledKcalTarget: 2401,
          scheduledWeekday: DateTime.saturday,
        );

    test('starts from the target, not from maintenance', () {
      final breakdown = scheduled(activities: 320.4);

      expect(breakdown.summary().rows, const [
        KcalGoalSummaryRow(
          term: KcalGoalSummaryTerm.weekdayTarget,
          value: 2401,
        ),
        KcalGoalSummaryRow(term: KcalGoalSummaryTerm.activities, value: 320),
      ]);
      expectRowsAddUp(breakdown);
    });

    test('is one row without an activity', () {
      expect(termsOf(scheduled().summary()), [
        KcalGoalSummaryTerm.weekdayTarget,
      ]);
      expectRowsAddUp(scheduled());
    });

    test('wins over a fixed daily goal, which stays for the other days', () {
      KcalGoalBreakdownEntity both(int? target) =>
          KcalGoalBreakdownEntity.compute(
            user: buildUser(),
            fixedKcalGoal: 2000,
            scheduledKcalTarget: target,
            scheduledWeekday: DateTime.saturday,
            totalKcalActivities: 100,
          );

      expect(both(2401).totalKcalGoal, 2501);
      expect(both(2401).usesFixedGoal, isFalse);
      expectRowsAddUp(both(2401));
      expect(both(null).totalKcalGoal, 2100);
      expect(both(null).usesFixedGoal, isTrue);
      expectRowsAddUp(both(null));
    });
  });
}
