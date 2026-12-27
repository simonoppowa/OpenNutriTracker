import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';

/// The time of a day that Apple Health is asked about (#1756). `just
/// test_dst` runs this in Europe/Berlin and America/Santiago too, whose
/// clocks change in the night and at midnight; in UTC they never do.
void main() {
  const midnight = 0;
  const fourAm = 4 * 60;
  const lateEvening = 22 * 60 + 30;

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

  group('around each clock change of the year, minute by minute', () {
    final changes = _clockChanges(2026);

    for (final offset in [0, 30, 90, 120, 150, 179, 180, 240, 1410, 1439]) {
      test('boundary $offset', () {
        if (changes.isEmpty) {
          markTestSkipped('No clock change in 2026 in this time zone');
          return;
        }
        for (final change in changes) {
          final windows =
              [
                    for (var day = -3; day <= 3; day++)
                      DateTime(change.year, change.month, change.day + day, 12),
                  ]
                  .map(
                    (noon) =>
                        (noon, DayBoundaryCalc.logicalDayWindow(noon, offset)),
                  )
                  .toList();

          // The clock's highest reading so far: a lower one is a repeat.
          var latestReading = _reading(
            change.subtract(const Duration(days: 1, minutes: 1)),
          );
          for (var minute = -24 * 60; minute <= 24 * 60; minute++) {
            final moment = change.add(Duration(minutes: minute));
            final repeated = !_reading(moment).isAfter(latestReading);
            if (!repeated) latestReading = _reading(moment);

            // Exactly one: no gap and no overlap.
            final (noon, window) = windows.singleWhere(
              (entry) =>
                  !moment.isBefore(entry.$2.start) &&
                  moment.isBefore(entry.$2.end),
            );
            final listed = DayBoundaryCalc.logicalDayOfMinutes(moment, offset);
            // A label can be 01:00 where midnight is skipped: compare dates.
            if (_date(listed) == _date(noon)) continue;

            // The one exception. The day has begun, and the repeated time
            // before the boundary is listed on the day before again.
            expect(repeated, isTrue, reason: '$moment is not a repeated time');
            expect(
              _date(listed),
              _date(DateTime(noon.year, noon.month, noon.day - 1, 12)),
              reason: '$moment',
            );
          }
        }
      });
    }
  });

  test('a boundary the clock skips starts the day at the next time it '
      'shows', () {
    if (!_isCentralEurope) {
      markTestSkipped('Needs the clock changes of Europe/Berlin');
      return;
    }
    final window = DayBoundaryCalc.logicalDayWindow(DateTime(2026, 3, 29), 150);
    // 02:00 is followed by 03:00, at 01:00 UTC.
    expect(window.start.toUtc(), DateTime.utc(2026, 3, 29, 1));
    expect(window.end.toUtc(), DateTime.utc(2026, 3, 30, 0, 30));
    expect(
      DayBoundaryCalc.logicalDayWindow(DateTime(2026, 3, 28), 150).end,
      window.start,
    );
  });

  test('a boundary the clock shows twice starts the day the first time', () {
    if (!_isCentralEurope) {
      markTestSkipped('Needs the clock changes of Europe/Berlin');
      return;
    }
    final window = DayBoundaryCalc.logicalDayWindow(
      DateTime(2026, 10, 25),
      150,
    );
    expect(window.start.toUtc(), DateTime.utc(2026, 10, 25, 0, 30));
    expect(window.end.toUtc(), DateTime.utc(2026, 10, 26, 1, 30));

    // From the first 02:30 on, "today" is the 25th. Its window has begun, so
    // there is something to read.
    final firstPass = DateTime.utc(2026, 10, 25, 0, 45).toLocal();
    expect(
      DayBoundaryCalc.logicalDayOfMinutes(firstPass, 150),
      DateTime(2026, 10, 25),
    );
    expect(window.start.isBefore(firstPass), isTrue);
  });
}

bool get _isCentralEurope =>
    DateTime.utc(2026, 3, 29, 0, 59).toLocal().timeZoneOffset ==
        const Duration(hours: 1) &&
    DateTime.utc(2026, 3, 29, 1).toLocal().timeZoneOffset ==
        const Duration(hours: 2);

/// The first moment after each clock change of [year] in this time zone.
List<DateTime> _clockChanges(int year) {
  final changes = <DateTime>[];
  var moment = DateTime.utc(year);
  while (moment.year == year) {
    final next = moment.add(const Duration(minutes: 15));
    if (next.toLocal().timeZoneOffset != moment.toLocal().timeZoneOffset) {
      changes.add(next.toLocal());
    }
    moment = next;
  }
  return changes;
}

/// What the clock on the wall shows, comparable across a clock change.
DateTime _reading(DateTime moment) => DateTime.utc(
  moment.year,
  moment.month,
  moment.day,
  moment.hour,
  moment.minute,
);

(int, int, int) _date(DateTime day) => (day.year, day.month, day.day);
