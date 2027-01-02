import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/domain/entity/calories_profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/energy_equation_entity.dart';
import 'package:opennutritracker/core/domain/entity/kcal_goal_breakdown_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_pal_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_weight_goal_entity.dart';
import 'package:opennutritracker/core/utils/calc/calorie_goal_calc.dart';
import 'package:opennutritracker/core/utils/calc/pal_calc.dart';
import 'package:opennutritracker/core/utils/calc/tdee_calc.dart';

/// Mifflin-St Jeor 1990 with the EFSA 2013 activity levels (#1311).
///
/// Every expected number is written out by hand from the abstract of
/// https://doi.org/10.1093/ajcn/51.2.241 (resting energy) and
/// https://doi.org/10.2903/j.efsa.2013.3005 (activity levels), never taken
/// from the code. See `docs/tdee-mifflin-st-jeor-verification.md`.
UserEntity _user({
  required int age,
  required double heightCM,
  required double weightKG,
  UserGenderEntity gender = UserGenderEntity.male,
  CaloriesProfileEntity? caloriesProfile,
  UserPALEntity pal = UserPALEntity.sedentary,
  UserWeightGoalEntity goal = UserWeightGoalEntity.maintainWeight,
}) {
  final yesterday = DateTime.now().subtract(const Duration(days: 1));
  return UserEntity(
    birthday: DateTime(yesterday.year - age, yesterday.month, yesterday.day),
    heightCM: heightCM,
    weightKG: weightKG,
    gender: gender,
    caloriesProfile: caloriesProfile,
    goal: goal,
    pal: pal,
  );
}

const _mifflin = EnergyEquationEntity.mifflinStJeor;

void main() {
  UserEntity man(UserPALEntity pal) =>
      _user(age: 30, heightCM: 180, weightKG: 80, pal: pal);
  UserEntity woman(UserPALEntity pal) => _user(
    age: 30,
    heightCM: 165,
    weightKG: 60,
    gender: UserGenderEntity.female,
    pal: pal,
  );

  group('hand-calculated values', () {
    // 10×80 + 6.25×180 − 5×30 + 5 = 1780 kcal at rest.
    const manExpected = {
      UserPALEntity.sedentary: 2492.0, // × 1.4
      UserPALEntity.lowActive: 2848.0, // × 1.6
      UserPALEntity.active: 3204.0, // × 1.8
      UserPALEntity.veryActive: 3560.0, // × 2.0
    };
    // 10×60 + 6.25×165 − 5×30 − 161 = 1320.25 kcal at rest.
    const womanExpected = {
      UserPALEntity.sedentary: 1848.35,
      UserPALEntity.lowActive: 2112.4,
      UserPALEntity.active: 2376.45,
      UserPALEntity.veryActive: 2640.5,
    };

    for (final pal in UserPALEntity.values) {
      test('man, ${pal.name}', () {
        expect(
          TDEECalc.getTDEEKcalMifflinStJeor(man(pal)),
          closeTo(manExpected[pal]!, 0.001),
        );
      });
      test('woman, ${pal.name}', () {
        expect(
          TDEECalc.getTDEEKcalMifflinStJeor(woman(pal)),
          closeTo(womanExpected[pal]!, 0.001),
        );
      });
    }

    test('the ends of the ages the equation was derived from', () {
      // 19: 700 + 1093.75 − 95 + 5 = 1703.75; × 1.4 = 2385.25
      expect(
        TDEECalc.getTDEEKcalMifflinStJeor(
          _user(age: 19, heightCM: 175, weightKG: 70),
        ),
        closeTo(2385.25, 0.001),
      );
      // 78: 700 + 1093.75 − 390 + 5 = 1408.75; × 1.4 = 1972.25
      expect(
        TDEECalc.getTDEEKcalMifflinStJeor(
          _user(age: 78, heightCM: 175, weightKG: 70),
        ),
        closeTo(1972.25, 0.001),
      );
    });

    test('outside those ages the same line continues, with no jump', () {
      double at(int age) => TDEECalc.getTDEEKcalMifflinStJeor(
        _user(age: age, heightCM: 175, weightKG: 70),
      )!;
      // 5 kcal a year at rest, × 1.4.
      expect(at(13) - at(19), closeTo(42, 0.001));
      expect(at(78) - at(95), closeTo(119, 0.001));
    });

    test('there is no BMI branch: BMI 17 and 45 use the same line', () {
      double at(double kg) => TDEECalc.getTDEEKcalMifflinStJeor(
        _user(age: 40, heightCM: 170, weightKG: kg),
      )!;
      // 10 kcal a kg at rest, × 1.4, over 80 kg.
      expect(at(130) - at(50), closeTo(1120, 0.001));
    });
  });

  test('the activity levels are not the IOM equation\'s', () {
    // The IOM PA for a sedentary user is 1.0, which would return the resting
    // energy alone.
    final user = man(UserPALEntity.sedentary);
    expect(PalCalc.getRestingEnergyMultiplier(user.pal!), 1.4);
    expect(
      PalCalc.getPAValueForFormula(palValue: 1.25, isMaleFormula: true),
      1,
    );
  });

  group('gender and calorie profile map as for IOM', () {
    UserEntity nonBinary(CaloriesProfileEntity? profile) => _user(
      age: 30,
      heightCM: 180,
      weightKG: 80,
      gender: UserGenderEntity.nonBinary,
      caloriesProfile: profile,
    );
    final cases = {
      // (1780 + 1614) / 2 = 1697; × 1.4
      null: 2375.8,
      CaloriesProfileEntity.averaged: 2375.8,
      // 1614 × 1.4
      CaloriesProfileEntity.estrogenTypical: 2259.6,
      // 1780 × 1.4
      CaloriesProfileEntity.testosteroneTypical: 2492.0,
    };
    cases.forEach((profile, expected) {
      test('non-binary, ${profile?.name ?? 'no profile'}', () {
        expect(
          TDEECalc.getTDEEKcalMifflinStJeor(nonBinary(profile)),
          closeTo(expected, 0.001),
        );
      });
    });
  });

  group('the goal', () {
    test('is unchanged for anyone who has not chosen', () {
      for (final pal in UserPALEntity.values) {
        for (final user in [man(pal), woman(pal)]) {
          final iom = TDEECalc.getTDEEKcalIOM2005(user);
          expect(CalorieGoalCalc.getTotalKcalGoal(user, 0), iom);
          expect(
            CalorieGoalCalc.getTotalKcalGoal(
              user,
              0,
              energyEquation: ConfigEntity.fromConfigDBO(
                ConfigDBO.empty(),
              ).energyEquation,
            ),
            iom,
          );
        }
      }
    });

    test('keeps the adjustment, offset and activity on top', () {
      final user = _user(
        age: 30,
        heightCM: 180,
        weightKG: 80,
        goal: UserWeightGoalEntity.loseWeight,
      );
      // 2492 − 500 + 100 + 250
      expect(
        CalorieGoalCalc.getTotalKcalGoal(
          user,
          250,
          kcalUserAdjustment: 100,
          energyEquation: _mifflin,
        ),
        closeTo(2342, 0.001),
      );
    });

    test('still trips the low-kcal warning', () {
      // 10×55 + 6.25×155 − 5×70 − 161 = 1007.75; × 1.4 − 500 = 910.85
      final user = _user(
        age: 70,
        heightCM: 155,
        weightKG: 55,
        gender: UserGenderEntity.female,
        goal: UserWeightGoalEntity.loseWeight,
      );
      final goal = CalorieGoalCalc.getTotalKcalGoal(
        user,
        0,
        energyEquation: _mifflin,
      );
      expect(goal, closeTo(910.85, 0.001));
      expect(
        CalorieGoalCalc.isBelowRecommendedDailyKcalFloor(
          goalKcal: goal,
          gender: user.gender,
        ),
        isTrue,
      );
    });
  });

  group('KcalGoalBreakdownEntity', () {
    for (final equation in EnergyEquationEntity.values) {
      for (final gender in UserGenderEntity.values) {
        test('adds up to the goal: ${equation.name}, ${gender.name}', () {
          final user = _user(
            age: 41,
            heightCM: 171,
            weightKG: 77,
            gender: gender,
            pal: UserPALEntity.active,
            goal: UserWeightGoalEntity.gainWeight,
          );
          final breakdown = KcalGoalBreakdownEntity.compute(
            user: user,
            energyEquation: equation,
            totalKcalActivities: 120,
          );
          expect(breakdown.energyEquation, equation);
          expect(
            breakdown.totalKcalGoal,
            CalorieGoalCalc.getTotalKcalGoal(
              user,
              120,
              energyEquation: equation,
            ),
          );
          final sides = [
            breakdown.tdeeMaleReferenceKcal,
            breakdown.tdeeFemaleReferenceKcal,
          ].nonNulls;
          expect(
            sides.reduce((a, b) => a + b) / sides.length,
            closeTo(breakdown.tdeeKcal!, 0.001),
          );
        });
      }
    }

    test('carries the EFSA level and no IOM coefficient', () {
      final breakdown = KcalGoalBreakdownEntity.compute(
        user: man(UserPALEntity.active),
        energyEquation: _mifflin,
        totalKcalActivities: 0,
      );
      expect(breakdown.palValue, 1.8);
      expect(breakdown.paMaleFormula, isNull);
      expect(breakdown.paFemaleFormula, isNull);
    });
  });

  group('stored value', () {
    ConfigEntity read(String? stored) =>
        ConfigEntity.fromConfigDBO(ConfigDBO.empty()..energyEquation = stored);

    test('null, empty and unknown names read as IOM 2005', () {
      for (final stored in [null, '', 'MifflinStJeor', 'nasem2023']) {
        expect(
          read(stored).energyEquation,
          EnergyEquationEntity.iom2005,
          reason: '$stored',
        );
      }
    });

    test('both keys round-trip and stay what they were written as', () {
      expect(read('iom2005').energyEquation, EnergyEquationEntity.iom2005);
      expect(read('mifflinStJeor').energyEquation, _mifflin);
      expect(EnergyEquationEntity.values.map((e) => e.key), [
        'iom2005',
        'mifflinStJeor',
      ]);
    });
  });
}
