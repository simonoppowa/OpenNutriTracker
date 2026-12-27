import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/calc/waist_to_height_calc.dart';

void main() {
  test('divides the waist by the height', () {
    expect(WaistToHeightCalc.getRatio(waistCm: 90, heightCm: 180), 0.5);
  });

  for (final (reason, waistCm, heightCm) in <(String, double?, double?)>[
    ('no measurement', null, 180),
    ('no height', 90, null),
    ('a height of zero', 90, 0),
    ('a negative height', 90, -180),
    ('a height that is not a number', 90, double.nan),
    ('an infinite height', 90, double.infinity),
  ]) {
    test('$reason gives no ratio', () {
      expect(
        WaistToHeightCalc.getRatio(waistCm: waistCm, heightCm: heightCm),
        isNull,
      );
    });
  }
}
