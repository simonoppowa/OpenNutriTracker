import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';

MealNutrimentsEntity _n({
  double? energy,
  double? carbs,
  double? fat,
  double? protein,
}) =>
    MealNutrimentsEntity(
      energyKcal100: energy,
      carbohydrates100: carbs,
      fat100: fat,
      proteins100: protein,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
    );

void main() {
  group('Atwater energy consistency', () {
    test('coherent product has a small relative error and is consistent', () {
      // 4*10 + 4*5 + 9*5 = 105 vs declared 100 -> 5% error.
      final n = _n(energy: 100, carbs: 10, fat: 5, protein: 5);
      expect(atwaterEnergyRelativeError(n)! < 0.10, isTrue);
      expect(isAtwaterConsistent(n), isTrue);
    });

    test('declared kcal far above macro-implied energy is inconsistent', () {
      // macros imply 4*5 + 4*1 + 9*1 = 33 vs declared 100 -> 67% error.
      final n = _n(energy: 100, carbs: 5, fat: 1, protein: 1);
      expect(atwaterEnergyRelativeError(n)! > atwaterEnergyTolerance, isTrue);
      expect(isAtwaterConsistent(n), isFalse);
    });

    test('a unit slip (kJ logged as kcal) is caught', () {
      // ~2252 kJ stored where kcal expected, against ~540 kcal of macros.
      final n = _n(energy: 2252, carbs: 57, fat: 31, protein: 6);
      expect(isAtwaterConsistent(n), isFalse);
    });

    test('no declared energy -> no opinion (treated as consistent)', () {
      final n = _n(energy: null, carbs: 10, fat: 5, protein: 5);
      expect(atwaterEnergyRelativeError(n), isNull);
      expect(isAtwaterConsistent(n), isTrue);
    });

    test('no macros at all -> no opinion (treated as consistent)', () {
      final n = _n(energy: 200);
      expect(atwaterEnergyRelativeError(n), isNull);
      expect(isAtwaterConsistent(n), isTrue);
    });

    test('boundary just under 25% stays consistent', () {
      // declared 100, macros imply 4*15+4*5+9*5 = 125 -> 25% over; nudge under.
      final n = _n(energy: 100, carbs: 14, fat: 5, protein: 5);
      // 4*14+4*5+9*5 = 121 -> 21% -> consistent.
      expect(isAtwaterConsistent(n), isTrue);
    });
  });

  group('macro energy that conflicts with the energy of an entry', () {
    double? conflict(double? kcal, [double? carbs, double? fat, double? p]) =>
        conflictingMacroKcal(kcal: kcal, carbs: carbs, fat: fat, protein: p);

    test('is named when it is far above or far below', () {
      expect(conflict(100, 50, 10, 10), 330);
      expect(conflict(1000, 50, 10, 10), 330);
      expect(conflict(500, 0, 0, 0), 0);
    });

    test('is judged the same for an energy that was rounded in kJ', () {
      // 8 kcal are 33.47 kJ in the form, which is 7.9995 kcal again. The
      // macros are 13 kcal, exactly the 5 kcal of rounding above it.
      expect(conflict(8, 1, 1, 0), isNull);
      expect(conflict(33.47 / 4.184, 1, 1, 0), isNull);
      expect(conflict(7.9, 1, 1, 0), 13);
    });

    test('is not named within the tolerance of food labels', () {
      expect(conflict(330, 50, 10, 10), isNull);
      // 330 is exactly 25% of 440 below it.
      expect(conflict(440, 50, 10, 10), isNull);
      expect(conflict(441, 50, 10, 10), 330);
      // A diet drink: 100% off, but only by rounding.
      expect(conflict(1, 0, 0, 0), isNull);
      expect(conflict(5, 0, 0, 0), isNull);
    });

    test('with a macro missing, only too much is a conflict', () {
      expect(conflict(500, 10), isNull);
      expect(conflict(500, 10, 5), isNull);
      expect(conflict(100, null, 50), 450);
    });

    test('cannot be told without energy or without macros', () {
      expect(conflict(null, 50, 10, 10), isNull);
      expect(conflict(0, 50, 10, 10), isNull);
      expect(conflict(100), isNull);
    });
  });
}
