import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/kcal_goal_breakdown_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_pal_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_weight_goal_entity.dart';
import 'package:opennutritracker/core/utils/bounds/validator.dart';
import 'package:opennutritracker/core/utils/calc/calorie_goal_calc.dart';
import 'package:opennutritracker/core/utils/calc/dri_reference.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/daily_nutrient_panel.dart';

/// The age used to be the days since birth divided by 365, so every leap day
/// lived through moved it a day ahead of the birthday.
void main() {
  /// The birthday of someone who turns [years] in [inDays] days (0: today).
  DateTime turning(int years, {int inDays = 0}) {
    final today = DateTime.now();
    final year = today.year - years;
    // A leap day has no counterpart in most years: count from 28 February.
    final leapDay = DateTime(year, today.month, today.day).day != today.day;
    return DateTime(year, today.month, (leapDay ? 28 : today.day) + inDays);
  }

  UserEntity user(
    DateTime birthday, {
    UserGenderEntity gender = UserGenderEntity.female,
  }) => UserEntity(
    birthday: birthday,
    heightCM: 170,
    weightKG: 70,
    gender: gender,
    goal: UserWeightGoalEntity.maintainWeight,
    pal: UserPALEntity.sedentary,
  );

  group('UserEntity.age', () {
    for (final years in [14, 19, 31, 51, 71, 100]) {
      test('turns $years on the birthday, not before', () {
        expect(user(turning(years, inDays: 1)).age, years - 1);
        expect(user(turning(years)).age, years);
        expect(user(turning(years, inDays: -1)).age, years);
      });
    }

    test('is the calendar age for a year-only birthday', () {
      final today = DateTime.now();
      final hadFirstOfJuly = today.month >= DateTime.july;
      expect(
        user(ValueValidator.birthdayFromYear(today.year - 40)).age,
        hadFirstOfJuly ? 40 : 39,
      );
    });

    test('is 0 for a birthday in the future', () {
      expect(user(turning(0, inDays: 1)).age, 0);
      expect(user(turning(-5)).age, 0);
    });
  });

  group('what the age feeds changes on the birthday', () {
    test('calorie goal: one year of the equation, 9.72 or 7.31 kcal', () {
      double goal(UserGenderEntity gender, int inDays) =>
          CalorieGoalCalc.getTotalKcalGoal(
            user(turning(40, inDays: inDays), gender: gender),
            0,
          );
      for (final (gender, kcalPerYear) in [
        (UserGenderEntity.male, 9.72),
        (UserGenderEntity.female, 7.31),
        (UserGenderEntity.nonBinary, 8.515),
      ]) {
        expect(
          goal(gender, 1) - goal(gender, 0),
          closeTo(kcalPerYear, 1e-6),
          reason: '$gender',
        );
        expect(goal(gender, 0), goal(gender, -1), reason: '$gender');
      }
    });

    test('calorie goal explanation', () {
      int? age(int inDays) => KcalGoalBreakdownEntity.compute(
        user: user(turning(40, inDays: inDays)),
        totalKcalActivities: 0,
      ).age;
      expect([age(1), age(0), age(-1)], [39, 40, 40]);
    });

    // The last year of one age group and the first of the next.
    for (final (years, nutrient, before, after) in [
      (31, NutrientPanelKeys.magnesium, 310, 320),
      (51, NutrientPanelKeys.iron, 18, 8),
      (71, NutrientPanelKeys.vitaminD, 15, 20),
    ]) {
      test('nutrient reference at $years', () {
        double? amount(int inDays) => getReferenceFor(
          nutrient: nutrient,
          user: user(turning(years, inDays: inDays)),
        )?.amount;
        expect([amount(1), amount(0), amount(-1)], [before, after, after]);
      });
    }
  });
}
