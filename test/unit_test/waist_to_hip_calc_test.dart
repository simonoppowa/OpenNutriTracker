import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/hip_log_entity.dart';
import 'package:opennutritracker/core/domain/entity/waist_log_entity.dart';
import 'package:opennutritracker/core/utils/calc/waist_to_hip_calc.dart';

WaistLogEntity _waist(int day, double cm) =>
    WaistLogEntity(day: DateTime(2026, 3, day), waistCm: cm);

HipLogEntity _hip(int day, double cm) =>
    HipLogEntity(day: DateTime(2026, 3, day), hipCm: cm);

void main() {
  test('divides the waist by the hips of the same day', () {
    expect(WaistToHipCalc.latestRatio([_waist(2, 80)], [_hip(2, 100)]), (
      day: DateTime(2026, 3, 2),
      ratio: 0.8,
    ));
  });

  test('takes the latest day with both, whatever order the logs are in', () {
    final waist = [_waist(2, 80), _waist(9, 90), _waist(5, 85)];
    final hips = [_hip(9, 100), _hip(5, 100), _hip(2, 100)];
    final expected = (day: DateTime(2026, 3, 9), ratio: 0.9);
    expect(WaistToHipCalc.latestRatio(waist, hips), expected);
    expect(WaistToHipCalc.latestRatio(waist.reversed, hips), expected);
  });

  test('a later measurement of only one of them does not change it', () {
    final expected = (day: DateTime(2026, 3, 2), ratio: 0.8);
    expect(
      WaistToHipCalc.latestRatio(
        [_waist(9, 95), _waist(2, 80)],
        [_hip(2, 100)],
      ),
      expected,
    );
    expect(
      WaistToHipCalc.latestRatio([_waist(2, 80)], [_hip(9, 95), _hip(2, 100)]),
      expected,
    );
  });

  test('never combines two days, not even neighbouring ones', () {
    expect(WaistToHipCalc.latestRatio([_waist(2, 80)], [_hip(3, 100)]), isNull);
  });

  test('is missing with only one of the two, or neither', () {
    expect(WaistToHipCalc.latestRatio([_waist(2, 80)], []), isNull);
    expect(WaistToHipCalc.latestRatio([], [_hip(2, 100)]), isNull);
    expect(WaistToHipCalc.latestRatio([], []), isNull);
  });

  for (final cm in [0.0, -100.0, double.nan, double.infinity]) {
    test('hips of $cm give no ratio, and an older day still counts', () {
      expect(
        WaistToHipCalc.latestRatio([_waist(2, 80)], [_hip(2, cm)]),
        isNull,
      );
      expect(
        WaistToHipCalc.latestRatio(
          [_waist(1, 90), _waist(2, 80)],
          [_hip(1, 100), _hip(2, cm)],
        ),
        (day: DateTime(2026, 3, 1), ratio: 0.9),
      );
    });
  }
}
