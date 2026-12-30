import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_picker_bounds.dart';

void main() {
  group('profile picker bounds', () {
    test('metric height minimum is clamped to 1', () {
      expect(minSelectableHeight(80, false), 1);
    });

    test('imperial height minimum is clamped to 1', () {
      expect(minSelectableHeight(5, true), 1);
    });

    test('metric height maximum keeps expected range', () {
      expect(maxSelectableHeight(170, false), 270);
    });

    test('weight minimum is clamped to 1 for metric and imperial', () {
      expect(minSelectableWeight(40, false), 1);
      expect(minSelectableWeight(80, true), 1);
    });

    test('weight maximum keeps expected range', () {
      expect(maxSelectableWeight(75, false), 125);
      expect(maxSelectableWeight(140, true), 240);
    });

    test('extreme negative persisted values still produce a valid metric range',
        () {
      expect(
        maxSelectableHeight(-200, false) >= minSelectableHeight(-200, false),
        isTrue,
      );
      expect(
        maxSelectableWeight(-200, false) >= minSelectableWeight(-200, false),
        isTrue,
      );
    });

    for (final (usesImperialUnits, weights) in [
      (false, [1.1, 2.0, 30.0, 48.0, 48.3, 50.99, 51.0, 51.05, 75.0, 640.0]),
      (true, [4.4, 66.0, 99.9, 100.0, 101.0, 160.0, 1410.9]),
    ]) {
      final unit = usesImperialUnits ? 'lb' : 'kg';
      final step = usesImperialUnits ? 0.2 : 0.1;

      for (final weight in weights) {
        test('$weight $unit is the middle value of the ruler', () {
          final minWeight = minSelectableWeight(weight, usesImperialUnits);
          final maxWeight = maxSelectableWeight(weight, usesImperialUnits);
          final divisions = weightDivisions(weight, usesImperialUnits);

          expect(minWeight, greaterThanOrEqualTo(1));
          expect(minWeight, lessThan(maxWeight));
          expect((minWeight + maxWeight) / 2, closeTo(weight, 1e-9));
          // The ruler opens on the middle value, so there has to be one.
          expect(divisions.isEven, isTrue);
          expect((maxWeight - minWeight) / divisions, closeTo(step, 1e-9));
        });
      }
    }

    test('a low weight reaches down to 1 and as far up', () {
      expect(minSelectableWeight(30, false), 1);
      expect(maxSelectableWeight(30, false), 59);
      expect(minSelectableWeight(66, true), 1);
      expect(maxSelectableWeight(66, true), 131);
    });

    test('a weight at or below the minimum still gets a whole range', () {
      for (final weight in [-200.0, 0.0, 1.0]) {
        expect(minSelectableWeight(weight, false), 1);
        expect(maxSelectableWeight(weight, false), 51);
        expect(weightDivisions(weight, false), 500);
        expect(minSelectableWeight(weight, true), 1);
        expect(maxSelectableWeight(weight, true), 101);
        expect(weightDivisions(weight, true), 500);
      }
    });

    for (final (usesImperialUnits, heights) in [
      (
        false,
        [1.5, 2.0, 30.0, 95.0, 95.3, 100.99, 101.0, 101.2, 170.18, 300.0],
      ),
      (true, [1.1, 3.0, 5.9, 10.95, 11.0, 11.1, 15.0]),
    ]) {
      final unit = usesImperialUnits ? 'ft' : 'cm';
      final step = usesImperialUnits ? 0.05 : 0.5;

      for (final height in heights) {
        test('$height $unit is the middle value of the ruler', () {
          final minHeight = minSelectableHeight(height, usesImperialUnits);
          final maxHeight = maxSelectableHeight(height, usesImperialUnits);
          final divisions = heightDivisions(height, usesImperialUnits);

          expect(minHeight, greaterThanOrEqualTo(1));
          expect(minHeight, lessThan(maxHeight));
          expect((minHeight + maxHeight) / 2, closeTo(height, 1e-9));
          // The ruler opens on the middle value, so there has to be one.
          expect(divisions.isEven, isTrue);
          expect((maxHeight - minHeight) / divisions, closeTo(step, 1e-9));
        });
      }
    }

    test('a low height reaches down to 1 and as far up', () {
      expect(minSelectableHeight(30, false), 1);
      expect(maxSelectableHeight(30, false), 59);
    });

    test('a height at or below the minimum still gets a whole range', () {
      for (final height in [-200.0, 0.0, 1.0]) {
        expect(minSelectableHeight(height, false), 1);
        expect(maxSelectableHeight(height, false), 101);
        expect(heightDivisions(height, false), 200);
      }
    });

    test('selected values are clamped to computed minimum', () {
      expect(clampHeightSelection(0.5, 1), 1);
      expect(clampWeightSelection(0.5, 1), 1);
      expect(clampHeightSelection(180, 1), 180);
      expect(clampWeightSelection(80, 1), 80);
    });
  });
}
