import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/calories_profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_pal_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_weight_goal_entity.dart';
import 'package:opennutritracker/core/utils/calc/dri_reference.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/daily_nutrient_panel.dart';

/// #245: the IOM Dietary Reference Intakes table should return the
/// canonical adult RDA / AI / UL for a known life-stage, and should
/// return null for nutrients the IOM does not publish a reference for
/// (saturated fat, added sugar). The widget treats null as "no DRI
/// bar to show" — a guard against silently substituting a guess.
void main() {
  UserEntity user({
    required int age,
    required UserGenderEntity gender,
    CaloriesProfileEntity? caloriesProfile,
  }) {
    final now = DateTime(2026, 5, 16);
    return UserEntity(
      birthday: DateTime(now.year - age, now.month, now.day),
      heightCM: 170,
      weightKG: 70,
      gender: gender,
      goal: UserWeightGoalEntity.maintainWeight,
      pal: UserPALEntity.sedentary,
      caloriesProfile: caloriesProfile,
    );
  }

  group('getReferenceFor', () {
    test('male 25 — calcium matches the IOM 1000 mg RDA', () {
      final ref = getReferenceFor(
        nutrient: NutrientPanelKeys.calcium,
        user: user(age: 25, gender: UserGenderEntity.male),
      );
      expect(ref, isNotNull);
      expect(ref!.amount, 1000);
      expect(ref.unit, 'mg');
      expect(ref.basis, 'RDA');
    });

    test('male 25 — iron is 8 mg (IOM RDA for adult men)', () {
      final ref = getReferenceFor(
        nutrient: NutrientPanelKeys.iron,
        user: user(age: 25, gender: UserGenderEntity.male),
      );
      expect(ref!.amount, 8);
    });

    test('female 25 — iron is 18 mg (IOM RDA for menstruating women)', () {
      final ref = getReferenceFor(
        nutrient: NutrientPanelKeys.iron,
        user: user(age: 25, gender: UserGenderEntity.female),
      );
      expect(ref!.amount, 18);
    });

    test('female 60 — iron drops to 8 mg post-menopause', () {
      final ref = getReferenceFor(
        nutrient: NutrientPanelKeys.iron,
        user: user(age: 60, gender: UserGenderEntity.female),
      );
      expect(ref!.amount, 8);
    });

    test('male 75 — vitamin D climbs to 20 µg in the 71+ band', () {
      final ref = getReferenceFor(
        nutrient: NutrientPanelKeys.vitaminD,
        user: user(age: 75, gender: UserGenderEntity.male),
      );
      expect(ref!.amount, 20);
      expect(ref.unit, 'µg');
    });

    test('nutrient with no IOM RDA returns null (saturated fat)', () {
      final ref = getReferenceFor(
        nutrient: NutrientPanelKeys.saturatedFat,
        user: user(age: 25, gender: UserGenderEntity.male),
      );
      expect(ref, isNull);
    });

    test('nutrient with no IOM RDA returns null (sugar)', () {
      final ref = getReferenceFor(
        nutrient: NutrientPanelKeys.sugar,
        user: user(age: 25, gender: UserGenderEntity.female),
      );
      expect(ref, isNull);
    });

    test('non-binary estrogen-typical at 25 — iron uses the female row', () {
      final ref = getReferenceFor(
        nutrient: NutrientPanelKeys.iron,
        user: user(
          age: 25,
          gender: UserGenderEntity.nonBinary,
          caloriesProfile: CaloriesProfileEntity.estrogenTypical,
        ),
      );
      expect(ref!.amount, 18);
    });

    test('non-binary testosterone-typical at 25 — iron uses the male row', () {
      final ref = getReferenceFor(
        nutrient: NutrientPanelKeys.iron,
        user: user(
          age: 25,
          gender: UserGenderEntity.nonBinary,
          caloriesProfile: CaloriesProfileEntity.testosteroneTypical,
        ),
      );
      expect(ref!.amount, 8);
    });

    test('non-binary averaged at 25 — iron sits at the female / male midpoint', () {
      final ref = getReferenceFor(
        nutrient: NutrientPanelKeys.iron,
        user: user(
          age: 25,
          gender: UserGenderEntity.nonBinary,
          caloriesProfile: CaloriesProfileEntity.averaged,
        ),
      );
      // female 18 mg + male 8 mg averaged = 13 mg.
      expect(ref!.amount, 13);
    });

    test('non-binary with no profile picked defaults to averaged', () {
      final ref = getReferenceFor(
        nutrient: NutrientPanelKeys.magnesium,
        user: user(age: 25, gender: UserGenderEntity.nonBinary),
      );
      // female 310 mg + male 400 mg averaged = 355 mg.
      expect(ref!.amount, 355);
    });
  });

  group('getReferenceFor — nutrients added in #1624', () {
    double amount(String key, int age, UserGenderEntity gender) =>
        getReferenceFor(
          nutrient: key,
          user: user(age: age, gender: gender),
        )!.amount;

    const male = UserGenderEntity.male;
    const female = UserGenderEntity.female;

    test('zinc: 11 mg men, 8 mg women (IOM RDA)', () {
      expect(amount(NutrientPanelKeys.zinc, 25, male), 11);
      expect(amount(NutrientPanelKeys.zinc, 75, male), 11);
      expect(amount(NutrientPanelKeys.zinc, 25, female), 8);
    });

    test('phosphorus: 700 mg for every adult', () {
      expect(amount(NutrientPanelKeys.phosphorus, 25, male), 700);
      expect(amount(NutrientPanelKeys.phosphorus, 60, female), 700);
    });

    test('vitamin A: 900 µg RAE men, 700 µg RAE women', () {
      final ref = getReferenceFor(
        nutrient: NutrientPanelKeys.vitaminA,
        user: user(age: 40, gender: male),
      )!;
      expect(ref.amount, 900);
      expect(ref.unit, 'µg');
      expect(amount(NutrientPanelKeys.vitaminA, 40, female), 700);
    });

    test('vitamin C: 90 mg men, 75 mg women', () {
      expect(amount(NutrientPanelKeys.vitaminC, 30, male), 90);
      expect(amount(NutrientPanelKeys.vitaminC, 30, female), 75);
    });

    test('vitamin B6: 1.3 mg to 50, then 1.7 mg men and 1.5 mg women', () {
      expect(amount(NutrientPanelKeys.vitaminB6, 45, male), 1.3);
      expect(amount(NutrientPanelKeys.vitaminB6, 45, female), 1.3);
      expect(amount(NutrientPanelKeys.vitaminB6, 55, male), 1.7);
      expect(amount(NutrientPanelKeys.vitaminB6, 55, female), 1.5);
    });

    test('niacin: 16 mg men, 14 mg women', () {
      expect(amount(NutrientPanelKeys.niacin, 25, male), 16);
      expect(amount(NutrientPanelKeys.niacin, 25, female), 14);
    });

    // The IOM's published adult values, men then women, in the panel's units.
    for (final (key, men, women, unit, basis) in [
      (NutrientPanelKeys.thiamin, 1.2, 1.1, 'mg', 'RDA'),
      (NutrientPanelKeys.riboflavin, 1.3, 1.1, 'mg', 'RDA'),
      (NutrientPanelKeys.pantothenicAcid, 5.0, 5.0, 'mg', 'AI'),
      (NutrientPanelKeys.vitaminE, 15.0, 15.0, 'mg', 'RDA'),
      (NutrientPanelKeys.copper, 0.9, 0.9, 'mg', 'RDA'),
      (NutrientPanelKeys.manganese, 2.3, 1.8, 'mg', 'AI'),
      (NutrientPanelKeys.selenium, 55.0, 55.0, 'µg', 'RDA'),
    ]) {
      test('$key: $men $unit men, $women $unit women ($basis)', () {
        for (final (gender, expected) in [(male, men), (female, women)]) {
          for (final age in [25, 40, 60, 80]) {
            final ref = getReferenceFor(
              nutrient: key,
              user: user(age: age, gender: gender),
            )!;
            expect(ref.amount, expected, reason: '$gender, $age');
            expect(ref.unit, unit);
            expect(ref.basis, basis);
          }
        }
      });
    }

    // Open Food Facts gives total folate and all vitamin K; the IOM's
    // references are for DFE and rest on K1.
    test('total folate and vitamin K have no reference', () {
      for (final key in ['folate_total', 'vitamin_k']) {
        expect(NutrientPanelKeys.all, isNot(contains(key)));
        expect(
          getReferenceFor(
            nutrient: key,
            user: user(age: 25, gender: male),
          ),
          isNull,
        );
      }
    });

    test('every new nutrient has a row for every life stage', () {
      for (final key in [
        NutrientPanelKeys.zinc,
        NutrientPanelKeys.phosphorus,
        NutrientPanelKeys.vitaminA,
        NutrientPanelKeys.vitaminC,
        NutrientPanelKeys.vitaminB6,
        NutrientPanelKeys.niacin,
      ]) {
        for (final gender in [male, female]) {
          for (final age in [25, 40, 60, 80]) {
            expect(
              getReferenceFor(
                nutrient: key,
                user: user(age: age, gender: gender),
              ),
              isNotNull,
              reason: '$key, $gender, $age',
            );
          }
        }
      }
    });
  });
}
