import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/active_energy_reading.dart';
import 'package:opennutritracker/core/domain/entity/energy_equation_entity.dart';
import 'package:opennutritracker/core/domain/entity/kcal_goal_breakdown_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_breakdown_usecase.dart';
import 'package:opennutritracker/core/utils/calc/calorie_goal_calc.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';

import '../helpers/active_energy_harness.dart';

/// The calorie goal of a day with the switch on (#1756), and its breakdown,
/// which has to give the same number.
void main() {
  late ActiveEnergyHarness app;
  final today = DateTime.utc(2026, 10, 14);
  final yesterday = DateTime.utc(2026, 10, 13);

  setUp(() async => app = await ActiveEnergyHarness.open());
  tearDown(() => app.close());

  Future<KcalGoalBreakdownEntity> breakdown() => GetKcalGoalBreakdownUsecase(
    app.userRepository,
    app.configRepository,
    app.activityRepository,
  ).getBreakdown();

  test('is unchanged while the switch is off', () async {
    await app.switchOn();
    await app.config.setConfigActiveEnergyGoalEnabled(false);

    expect(await app.kcalGoal.getKcalGoal(), kcal(2359));
    expect((await breakdown()).activeEnergyGoal, isNull);
  });

  test('is resting plus active energy plus the weight goal', () async {
    await app.switchOn(const ActiveEnergyReading.measured(650));

    expect(await app.kcalGoal.getKcalGoal(), kcal(1930));
  });

  test('does not add logged activities', () async {
    await app.switchOn(const ActiveEnergyReading.measured(650));
    await app.activityRepository.addUserActivity(app.ride(app.now));

    expect(await app.kcalGoal.getKcalGoal(), kcal(1930));
    expect(
      await app.kcalGoal.getKcalGoal(totalKcalActivitiesParam: 300),
      kcal(1930),
    );
  });

  test('goes by the activity level, activities included, when there is no '
      'usable value', () async {
    await app.activityRepository.addUserActivity(app.ride(app.now));
    for (final reading in [
      const ActiveEnergyReading.measured(20000),
      const ActiveEnergyReading.measured(-1),
      for (final fallback in ActiveEnergyFallback.values)
        ActiveEnergyReading.missing(fallback),
    ]) {
      await app.switchOn(reading);
      expect(await app.kcalGoal.getKcalGoal(), kcal(2659), reason: '$reading');
    }
  });

  test('of another day goes by the activity level', () async {
    await app.switchOn();

    expect(await app.kcalGoal.getKcalGoal(day: yesterday), kcal(2359));
    expect(
      await app.kcalGoal.getKcalGoal(day: DateTime.utc(2026, 10, 15)),
      kcal(2359),
    );
    expect(await app.kcalGoal.getKcalGoal(day: today), kcal(1930));
  });

  test('without the schedule is the one that starts past days, so it goes by '
      'the activity level', () async {
    await app.switchOn();

    expect(await app.kcalGoal.getKcalGoal(applySchedule: false), kcal(2359));
  });

  test('a fixed goal or a weekday target wins, with the activities on '
      'top', () async {
    await app.switchOn();
    await app.activityRepository.addUserActivity(app.ride(app.now));

    await app.config.setConfigFixedKcalGoal(2000);
    expect(await app.kcalGoal.getKcalGoal(), 2300);
    expect((await breakdown()).activeEnergyGoal, isNull);

    await app.config.setConfigWeekdayKcalTargets({today.weekday: 2100});
    expect(await app.kcalGoal.getKcalGoal(), 2400);
    expect((await breakdown()).activeEnergyGoal, isNull);
  });

  test('uses the chosen equation for the minimum and the fallback, and does '
      'not let it into the measured goal', () async {
    await app.config.setConfigEnergyEquation(
      EnergyEquationEntity.mifflinStJeor.key,
    );
    await app.switchOn(const ActiveEnergyReading.measured(650));
    expect(await app.kcalGoal.getKcalGoal(), kcal(1930));

    await app.storeReading(
      const ActiveEnergyReading.missing(ActiveEnergyFallback.noData),
    );
    // 1780 x 1.6 - 500
    expect(await app.kcalGoal.getKcalGoal(), kcal(2348));
  });

  group('the breakdown', () {
    Future<void> expectSameAsGoal() async {
      final shown = await breakdown();
      expect(shown.totalKcalGoal, await app.kcalGoal.getKcalGoal());
      for (final unit in EnergyUnit.values) {
        final summary = shown.summary(unit);
        expect(
          summary.rows.fold(0, (sum, row) => sum + row.value),
          summary.total,
        );
      }
    }

    Map<KcalGoalSummaryTerm, int> rows(KcalGoalBreakdownEntity shown) => {
      for (final row in shown.summary().rows) row.term: row.value,
    };

    test('shows resting and active energy in place of the maintenance '
        'estimate, and no activities', () async {
      await app.switchOn(const ActiveEnergyReading.measured(650));
      await app.config.setConfigKcalAdjustment(100);
      await app.activityRepository.addUserActivity(app.ride(app.now));

      await expectSameAsGoal();
      expect(rows(await breakdown()), {
        KcalGoalSummaryTerm.restingEnergy: 1780,
        KcalGoalSummaryTerm.activeEnergy: 650,
        KcalGoalSummaryTerm.weightGoal: -500,
        KcalGoalSummaryTerm.manualAdjustment: 100,
      });
    });

    test('shows an active energy of 0', () async {
      await app.switchOn(const ActiveEnergyReading.measured(0));

      expect(
        rows(await breakdown()),
        containsPair(KcalGoalSummaryTerm.activeEnergy, 0),
      );
    });

    test('shows what the daily minimum adds', () async {
      await app.switchOn(const ActiveEnergyReading.measured(40));

      await expectSameAsGoal();
      final shown = await breakdown();
      expect(
        shown.totalKcalGoal,
        CalorieGoalCalc.recommendedDailyKcalFloor(
          gender: ActiveEnergyHarness.user.gender,
        ),
      );
      expect(rows(shown), {
        KcalGoalSummaryTerm.restingEnergy: 1780,
        KcalGoalSummaryTerm.activeEnergy: 40,
        KcalGoalSummaryTerm.weightGoal: -500,
        KcalGoalSummaryTerm.dailyMinimum: 180,
      });
    });

    test('gives the reason when it goes by the activity level, and the usual '
        'rows', () async {
      await app.switchOn(
        const ActiveEnergyReading.missing(ActiveEnergyFallback.readFailed),
      );
      await app.activityRepository.addUserActivity(app.ride(app.now));

      await expectSameAsGoal();
      final shown = await breakdown();
      expect(shown.activeEnergyGoal?.fallback, ActiveEnergyFallback.readFailed);
      expect(rows(shown).keys, [
        KcalGoalSummaryTerm.maintenance,
        KcalGoalSummaryTerm.weightGoal,
        KcalGoalSummaryTerm.activities,
      ]);
    });
  });
}
