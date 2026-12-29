import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/kcal_goal_breakdown_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/utils/calc/active_energy_goal_calc.dart';
import 'package:opennutritracker/core/utils/calc/bmi_calc.dart';
import 'package:opennutritracker/core/utils/calc/calorie_goal_calc.dart';
import 'package:opennutritracker/core/utils/calc/met_calc.dart';
import 'package:opennutritracker/core/utils/calc/tdee_calc.dart';

import '../fixture/physical_activity_entity_fixtures.dart';
import '../fixture/user_entity_fixtures.dart';

/// #1754: a value that is worked out from body data is missing with it,
/// instead of being worked out from an assumed one.
void main() {
  final complete = UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
  final running = PhysicalActivityFixtures.vigorousRunning;

  UserEntity without(String value) {
    T? unless<T extends Object>(String name, T? field) =>
        value == name ? null : field;
    return UserEntity(
      birthday: unless('birthday', complete.birthday),
      heightCM: unless('height', complete.heightCM),
      weightKG: unless('weight', complete.weightKG),
      gender: unless('gender', complete.gender),
      goal: unless('goal', complete.goal),
      pal: unless('pal', complete.pal),
    );
  }

  test('nothing is calculated without any body data', () {
    final user = UserEntity.withoutBodyData();
    expect(user.age, isNull);
    expect(BMICalc.getBMI(user), isNull);
    expect(TDEECalc.getTDEEKcalIOM2005(user), isNull);
    expect(ActiveEnergyGoalCalc.getRestingKcal(user), isNull);
    expect(METCalc.getTotalBurnedKcal(user, running, 30), isNull);
    expect(CalorieGoalCalc.canCalculateGoal(user), isFalse);
  });

  test('the fixed goal and logged activities still count', () {
    expect(
      CalorieGoalCalc.getTotalKcalGoal(
        UserEntity.withoutBodyData(),
        250,
        fixedKcalGoal: 1900,
      ),
      2150,
    );
  });

  for (final value in [
    'birthday',
    'height',
    'weight',
    'gender',
    'goal',
    'pal',
  ]) {
    test('one missing value ($value) is enough to calculate no goal', () {
      final user = without(value);
      expect(CalorieGoalCalc.canCalculateGoal(user), isFalse);
      expect(
        KcalGoalBreakdownEntity.compute(
          user: user,
          fixedKcalGoal: 1900,
          totalKcalActivities: 0,
        ).isCalculable,
        isFalse,
      );
    });
  }

  test('with all of them the goal is calculated', () {
    expect(CalorieGoalCalc.canCalculateGoal(complete), isTrue);
    expect(BMICalc.getBMI(complete), isNotNull);
  });
}
