import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/fasting/domain/fasting_end_time.dart';

// #1286: a fast can be set by the time it ends. The daylight-saving groups
// need a zone with a transition, so they skip under `just test` in UTC and
// run under `just test_dst` (TZ=Europe/Berlin), like the #1207 tests.

String? _skipUnlessDayHas(int hours, DateTime day) {
  final actual = DateTime(
    day.year,
    day.month,
    day.day + 1,
  ).difference(day).inHours;
  return actual == hours
      ? null
      : '$day has $actual hours in zone ${day.timeZoneName}; '
            'run `just test_dst` (TZ=Europe/Berlin)';
}

void main() {
  group('FastingEndTime.next', () {
    test('a time later today stays today', () {
      expect(
        FastingEndTime.next(DateTime(2026, 6, 15, 8, 20), 20, 45),
        DateTime(2026, 6, 15, 20, 45),
      );
    });

    test('a time earlier than now is tomorrow', () {
      expect(
        FastingEndTime.next(DateTime(2026, 6, 15, 20), 0, 30),
        DateTime(2026, 6, 16, 0, 30),
      );
    });

    test('a time equal to now is the same time tomorrow', () {
      expect(
        FastingEndTime.next(DateTime(2026, 6, 15, 20, 30), 20, 30),
        DateTime(2026, 6, 16, 20, 30),
      );
    });

    test('the current minute, already under way, is tomorrow', () {
      expect(
        FastingEndTime.next(DateTime(2026, 6, 15, 20, 30, 40), 20, 30),
        DateTime(2026, 6, 16, 20, 30),
      );
    });

    test('tomorrow crosses the end of a month and of a year', () {
      expect(
        FastingEndTime.next(DateTime(2026, 12, 31, 20), 12, 0),
        DateTime(2027, 1, 1, 12),
      );
    });
  });

  group('FastingEndTime.minutesUntil', () {
    test('counts the minutes to the end', () {
      expect(
        FastingEndTime.minutesUntil(
          DateTime(2026, 6, 16, 12),
          now: DateTime(2026, 6, 15, 20, 30),
        ),
        15 * 60 + 30,
      );
    });

    test('rounds a started minute up, so the fast never ends early', () {
      expect(
        FastingEndTime.minutesUntil(
          DateTime(2026, 6, 15, 20, 31),
          now: DateTime(2026, 6, 15, 20, 30, 50),
        ),
        1,
      );
    });

    test('is zero once the end is reached or passed', () {
      final end = DateTime(2026, 6, 15, 20);
      expect(FastingEndTime.minutesUntil(end, now: end), 0);
      expect(
        FastingEndTime.minutesUntil(end, now: DateTime(2026, 6, 15, 23)),
        0,
      );
    });
  });

  group(
    'the night the clocks go forward',
    () {
      test('08:00 after 20:00 is 11 hours away, not 12', () {
        final now = DateTime(2026, 3, 28, 20);
        final end = FastingEndTime.next(now, 8, 0);

        expect(end, DateTime(2026, 3, 29, 8));
        expect(FastingEndTime.minutesUntil(end, now: now), 11 * 60);
      });

      test('a time that does not exist still ends after now', () {
        final now = DateTime(2026, 3, 29, 1, 50);
        final end = FastingEndTime.next(now, 2, 30);

        expect(end.isAfter(now), isTrue);
        expect(FastingEndTime.minutesUntil(end, now: now), greaterThan(0));
      });
    },
    skip: _skipUnlessDayHas(23, DateTime(2026, 3, 29)),
  );

  group('the night the clocks go back', () {
    test('08:00 after 20:00 is 13 hours away, not 12', () {
      final now = DateTime(2026, 10, 24, 20);
      final end = FastingEndTime.next(now, 8, 0);

      expect(end, DateTime(2026, 10, 25, 8));
      expect(FastingEndTime.minutesUntil(end, now: now), 13 * 60);
    });

    test('a time equal to now is 25 hours away', () {
      final now = DateTime(2026, 10, 24, 20);
      final end = FastingEndTime.next(now, 20, 0);

      expect(end, DateTime(2026, 10, 25, 20));
      expect(FastingEndTime.minutesUntil(end, now: now), 25 * 60);
    });
  }, skip: _skipUnlessDayHas(25, DateTime(2026, 10, 25)));
}
