import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/user_bmi_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/utils/calc/bmi_calc.dart';

import '../fixture/user_entity_fixtures.dart';

UserNutritionalStatus _statusOf(int heightCM, double weightKG) {
  final base = UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
  return BMICalc.getNutritionalStatus(
    BMICalc.getBMI(
      UserEntity(
        birthday: base.birthday,
        heightCM: heightCM.toDouble(),
        weightKG: weightKG,
        gender: base.gender,
        goal: base.goal,
        pal: base.pal,
      ),
    )!,
  );
}

void main() {
  /// Limit in tenths of a BMI point -> category below it, category from it on.
  const limits = {
    185: (
      UserNutritionalStatus.underWeight,
      UserNutritionalStatus.normalWeight,
    ),
    250: (UserNutritionalStatus.normalWeight, UserNutritionalStatus.preObesity),
    300: (
      UserNutritionalStatus.preObesity,
      UserNutritionalStatus.obesityClassI,
    ),
    350: (
      UserNutritionalStatus.obesityClassI,
      UserNutritionalStatus.obesityClassII,
    ),
    400: (
      UserNutritionalStatus.obesityClassII,
      UserNutritionalStatus.obesityClassIII,
    ),
  };

  // 64.0 kg at 160 cm is a BMI of exactly 25, but divides to
  // 24.999999999999996 in floating point.
  test('a height and weight exactly on a limit get the category above it', () {
    var pairs = 0;
    for (final MapEntry(key: limit, value: (below, from)) in limits.entries) {
      for (var cm = 120; cm <= 220; cm++) {
        // BMI * height² in whole numbers, so the pair is exact.
        final kgTimes100000 = limit * cm * cm;
        if (kgTimes100000 % 10000 != 0) continue; // no 0.1 kg step hits it
        final kg = kgTimes100000 / 100000;
        pairs++;
        expect(_statusOf(cm, kg), from, reason: '$cm cm, $kg kg');
        expect(_statusOf(cm, kg - 0.1), below, reason: '$cm cm, 0.1 kg under');
        expect(_statusOf(cm, kg + 0.1), from, reason: '$cm cm, 0.1 kg over');
      }
    }
    expect(pairs, 45);
  });

  test('a value that is really below a limit stays below it', () {
    for (final MapEntry(key: limit, value: (below, from)) in limits.entries) {
      expect(BMICalc.getNutritionalStatus(limit / 10 - 0.000001), below);
      expect(BMICalc.getNutritionalStatus(limit / 10), from);
    }
  });
}
