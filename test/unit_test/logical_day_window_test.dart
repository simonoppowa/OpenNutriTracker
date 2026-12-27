import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';

/// The time of a day that Apple Health is asked about (#1756). `just
/// test_dst` runs this in Europe/Berlin too, where a day can have 23 or 25
/// hours; in UTC every day has 24.
void main() {
  const midnight = 0;
  const fourAm = 4 * 60;
  const lateEvening = 23 * 60 + 30;

  test('starts at the boundary and ends at the next one', () {
    final window = DayBoundaryCalc.logicalDayWindow(
      DateTime(2026, 10, 31),
      fourAm + 30,
    );
    expect(window.start, DateTime(2026, 10, 31, 4, 30));
    expect(window.end, DateTime(2026, 11, 1, 4, 30));
  });

  test('takes the date of a Diary cell, which is a UTC midnight', () {
    expect(
      DayBoundaryCalc.logicalDayWindow(DateTime.utc(2026, 10, 5), fourAm),
      DayBoundaryCalc.logicalDayWindow(DateTime(2026, 10, 5), fourAm),
    );
  });

  test('takes a boundary out of range as midnight', () {
    for (final offset in [null, -1, 24 * 60]) {
      final window = DayBoundaryCalc.logicalDayWindow(
        DateTime(2026, 10, 5),
        offset,
      );
      expect(window.start, DateTime(2026, 10, 5), reason: '$offset');
    }
  });

  for (final offset in [midnight, fourAm, lateEvening]) {
    test('over a year, boundary $offset: no gap, no overlap, and every '
        'moment in the window of the day it is listed on', () {
      for (var day = 1; day <= 365; day++) {
        final window = DayBoundaryCalc.logicalDayWindow(
          DateTime(2026, 1, day),
          offset,
        );
        final next = DayBoundaryCalc.logicalDayWindow(
          DateTime(2026, 1, day + 1),
          offset,
        );
        expect(window.end, next.start);

        for (
          var moment = window.start;
          moment.isBefore(window.end);
          moment = moment.add(const Duration(minutes: 30))
        ) {
          expect(
            DayBoundaryCalc.logicalDayOfMinutes(moment, offset),
            DateTime(2026, 1, day),
            reason: '$moment',
          );
        }
      }
    });
  }

  test('is as long as the day is on a clock change', () {
    Duration length(DateTime day) {
      final window = DayBoundaryCalc.logicalDayWindow(day, midnight);
      return window.end.difference(window.start);
    }

    final offsetChange =
        DateTime(2026, 3, 30).timeZoneOffset -
        DateTime(2026, 3, 29).timeZoneOffset;
    if (offsetChange == Duration.zero) {
      markTestSkipped('No clock change on 2026-03-29 in this time zone');
      return;
    }
    expect(length(DateTime(2026, 3, 29)), const Duration(hours: 23));
    expect(length(DateTime(2026, 10, 25)), const Duration(hours: 25));
  });
}
