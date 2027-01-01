import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/features/trends/presentation/trends_overview_calc.dart';

void main() {
  group('windowAverage', () {
    test('divides the values present by the window, as the card does', () {
      expect(windowAverage([1400, null, 700], 7), 300);
    });

    test('is 0 with no value present', () {
      expect(windowAverage([null, null], 7), 0);
      expect(windowAverage([], 30), 0);
    });

    test('is 0 for an empty window rather than dividing by zero', () {
      expect(windowAverage([100], 0), 0);
    });
  });

  group('averageGoal', () {
    test('averages the goals above zero', () {
      expect(averageGoal([2000, 0, 2400]), 2200);
    });

    test('is null when no day has a goal', () {
      expect(averageGoal([0, 0]), isNull);
      expect(averageGoal([]), isNull);
    });
  });

  group('averageCalorieGoal', () {
    TrackedDayEntity day(int d, {required double goal, double kcal = 0}) =>
        TrackedDayEntity(
          day: DateTime(2026, 6, d),
          calorieGoal: goal,
          caloriesTracked: kcal,
        );

    test('is the mean of the days that have one', () {
      expect(
        averageCalorieGoal([
          day(1, goal: 2000, kcal: 1800),
          day(2, goal: 2400, kcal: 1800),
          // A row without a goal and without food has nothing to rate.
          day(3, goal: 0),
        ]),
        2200,
      );
    });

    test('is null with an eaten day that has no goal (#1641)', () {
      expect(
        averageCalorieGoal([
          day(1, goal: 2000, kcal: 1800),
          day(2, goal: 0, kcal: 900),
        ]),
        isNull,
      );
    });

    test('is null with no days', () {
      expect(averageCalorieGoal([]), isNull);
    });
  });

  group('waterAverage', () {
    final today = DateTime(2026, 6, 20);

    test('totals the window, divides by its days and counts the logged', () {
      final byDay = {
        DateTime(2026, 6, 20): 1400,
        DateTime(2026, 6, 14): 700,
        // The day before a 7-day window: left out.
        DateTime(2026, 6, 13): 5000,
      };
      expect(waterAverage(byDay, today, 7), (averageMl: 300, loggedDays: 2));
    });

    test('rounds to the nearest ml', () {
      final day = DateTime(2026, 6, 20);
      expect(waterAverage({day: 1000}, today, 3).averageMl, 333);
      expect(waterAverage({day: 1001}, today, 2).averageMl, 501);
    });

    test('is 0 with nothing logged in the window', () {
      const none = (averageMl: 0, loggedDays: 0);
      expect(waterAverage({DateTime(2026, 1, 1): 900}, today, 7), none);
      expect(waterAverage(const {}, today, 7), none);
      expect(waterAverage(const {}, today, 0), none);
    });

    test('a little water in a long window is 0 ml a day, but logged', () {
      expect(waterAverage({today: 100}, today, 365), (
        averageMl: 0,
        loggedDays: 1,
      ));
    });

    test('a 30-day window starts 29 days back', () {
      expect(
        waterAverage({DateTime(2026, 5, 22): 3000}, today, 30).averageMl,
        100,
      );
      expect(waterAverage({DateTime(2026, 5, 21): 3000}, today, 30), (
        averageMl: 0,
        loggedDays: 0,
      ));
    });

    // Meaningful in a zone with both changes; `just test_dst` runs this file
    // under Europe/Berlin.
    test('counts each calendar day once across a clock change', () {
      // A day logged every day, each a different amount, so a day dropped
      // or counted twice changes the result.
      int amount(DateTime day) => 100 + day.month * 40 + day.day;
      final byDay = {
        for (var d = 0; d < 365; d++)
          DateTime(2026, 1, 1 + d): amount(DateTime(2026, 1, 1 + d)),
      };
      for (final today in [
        DateTime(2026, 3, 29),
        DateTime(2026, 3, 30),
        DateTime(2026, 4, 5),
        DateTime(2026, 10, 25),
        DateTime(2026, 10, 26),
        DateTime(2026, 11, 2),
      ]) {
        for (final windowDays in [7, 30]) {
          var sum = 0;
          for (var i = 0; i < windowDays; i++) {
            sum += amount(DateTime(today.year, today.month, today.day - i));
          }
          expect(waterAverage(byDay, today, windowDays), (
            averageMl: (sum / windowDays).round(),
            loggedDays: windowDays,
          ), reason: '$windowDays days to $today');
        }
      }
    });
  });
}
