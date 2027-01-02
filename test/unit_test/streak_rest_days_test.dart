import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/features/trends/presentation/trends_calc.dart';

/// #533: rest days of the streak, worked out from the tracked days alone.
/// `just test_dst` also runs this file in zones with clock changes.
void main() {
  final today = DateTime(2026, 6, 15);

  DateTime ago(int days, {DateTime? from}) {
    final end = from ?? today;
    return DateTime(end.year, end.month, end.day - days);
  }

  TrackedDayEntity day(DateTime date, {double kcal = 2000}) =>
      TrackedDayEntity(day: date, calorieGoal: 2000, caloriesTracked: kcal);

  /// On track from [first] to [last] days ago, without the days in [missed].
  List<TrackedDayEntity> run(
    int first,
    int last, {
    Set<int> missed = const {},
    DateTime? from,
  }) => [
    for (var i = first; i >= last; i--)
      if (!missed.contains(i)) day(ago(i, from: from)),
  ];

  StreakStats stats(
    List<TrackedDayEntity> days, {
    bool restDays = true,
    DateTime? on,
  }) => StreakHistory(days, restDays: restDays).on(on ?? today);

  group('saving', () {
    test('a rest day is saved by the 7th day that counts, at most two', () {
      int savedAfter(int days) => stats(run(days - 1, 0)).restDaysSaved;
      expect(savedAfter(6), 0);
      expect(savedAfter(7), 1);
      expect(savedAfter(13), 1);
      expect(savedAfter(14), 2);
      expect(savedAfter(70), 2);
    });

    test('one used is saved again by the next seven days', () {
      // 14 days, a rest day, then 7 more.
      final used = stats(run(7, 0, missed: {0}, from: today) + run(22, 9));
      expect(used.current, 21);
      expect(used.restDaysSaved, 2);
    });

    test('the next one is saved seven days after one of two was used', () {
      int savedAfter(int days) => stats([
        ...run(60, 21),
        ...run(19, 20 - days),
      ], on: ago(20 - days)).restDaysSaved;
      expect(savedAfter(1), 1);
      expect(savedAfter(6), 1);
      expect(savedAfter(7), 2);
    });

    test('a streak that ends takes its saved rest days with it', () {
      final s = stats([
        ...run(20, 7),
        day(ago(6), kcal: 5000),
        ...run(5, 2),
        day(ago(0)),
      ]);
      // The day missed after the break has nothing left to use.
      expect(s.current, 1);
      expect(s.longest, 14);
      expect(s.restDaysSaved, 0);
      expect(s.lastRestDay, isNull);
    });
  });

  group('a day without food', () {
    test('uses a rest day and is never counted as a day itself', () {
      final s = stats(run(9, 0, missed: {2}));
      expect(s.current, 9);
      expect(s.longest, 9);
      expect(s.restDaysSaved, 0);
      expect(s.lastRestDay, ago(2));
    });

    test('ends the streak when no rest day is saved yet', () {
      final s = stats(run(8, 0, missed: {2}));
      expect(s.current, 2);
      expect(s.longest, 6);
      expect(s.lastRestDay, isNull);
    });

    test('two in a row need two saved', () {
      final two = stats(run(16, 0, missed: {1, 2}));
      expect(two.current, 15);
      expect(two.restDaysSaved, 0);
      expect(two.lastRestDay, ago(1));

      final one = stats(run(10, 0, missed: {1, 2}));
      expect(one.current, 1);
      expect(one.longest, 8);
    });

    test('three in a row always end it', () {
      expect(stats(run(60, 0, missed: {1, 2, 3})).current, 1);
    });

    test('may have a row, with an activity or a deleted entry', () {
      for (final left in [0.0, 0.1 + 0.2 - 0.3, -1e-12]) {
        final emptied = TrackedDayEntity(
          day: ago(1),
          calorieGoal: 2000,
          caloriesTracked: left,
          carbsTracked: left,
          fatTracked: left,
          proteinTracked: left,
        );
        final s = stats([...run(8, 2), emptied, day(today)]);
        expect(s.current, 8, reason: '$left');
        expect(s.lastRestDay, ago(1), reason: '$left');
      }
    });

    test('may have a row without a goal', () {
      final noGoal = TrackedDayEntity(
        day: ago(1),
        calorieGoal: 0,
        caloriesTracked: 0,
      );
      expect(stats([...run(8, 2), noGoal, day(today)]).current, 8);
    });
  });

  test('a day with food that is off track still ends the streak', () {
    for (final kcal in [300.0, 5000.0]) {
      final s = stats([...run(30, 2), day(ago(1), kcal: kcal), day(today)]);
      expect(s.current, 1, reason: '$kcal');
    }
    final eatenWithoutGoal = TrackedDayEntity(
      day: ago(1),
      calorieGoal: 0,
      caloriesTracked: 2000,
    );
    expect(stats([...run(30, 2), eatenWithoutGoal, day(today)]).current, 1);
  });

  group('today not logged yet', () {
    test('uses no rest day', () {
      final s = stats(run(14, 1));
      expect(s.current, 14);
      expect(s.todayOpen, isTrue);
      expect(s.restDaysSaved, 2);
      expect(s.lastRestDay, isNull);
    });

    test('keeps a streak whose latest day is a rest day', () {
      final s = stats(run(8, 2));
      expect(s.current, 7);
      expect(s.todayOpen, isTrue);
      expect(s.restDaysSaved, 0);
      expect(s.lastRestDay, ago(1));
    });

    test('is not ended by food that is off track so far', () {
      final s = stats([...run(8, 2), day(today, kcal: 100)]);
      expect(s.current, 7);
      expect(s.todayOpen, isTrue);
    });
  });

  group('changes afterwards', () {
    test('food logged late turns the rest day into a day that counts', () {
      final before = run(10, 0, missed: {2});
      expect(stats(before).restDaysSaved, 0);

      final after = stats([...before, day(ago(2))]);
      expect(after, stats(run(10, 0)));
      expect(after.current, 11);
      expect(after.restDaysSaved, 1);
      expect(after.lastRestDay, isNull);
    });

    test('a day whose food is deleted becomes a rest day', () {
      final full = run(10, 0);
      final deleted = [
        for (final d in full) d.day == ago(2) ? day(d.day, kcal: 0) : d,
      ];
      expect(stats(deleted), stats(run(10, 0, missed: {2})));
      expect(stats(deleted).current, 10);
    });

    test('deleting food early in a streak can take the rest day a later day '
        'used', () {
      expect(stats(run(10, 0, missed: {2})).current, 10);
      expect(stats(run(10, 0, missed: {2, 9})).current, 2);
    });

    test('neither the order of the days nor their time of day matters', () {
      final days = run(40, 0, missed: {3, 12, 20});
      final expected = stats(days);
      final shuffled = [
        for (final d in days)
          day(DateTime(d.day.year, d.day.month, d.day.day, 12, 30)),
      ]..shuffle(Random(1));
      expect(stats(shuffled), expected);
    });

    test('logging a day that was missed never shortens the streak', () {
      final random = Random(533);
      for (var round = 0; round < 500; round++) {
        final missed = {
          for (var i = 1; i < 60; i++)
            if (random.nextInt(8) == 0) i,
        };
        final before = stats(run(60, 0, missed: missed));
        for (final late in missed) {
          final after = stats(run(60, 0, missed: {...missed}..remove(late)));
          expect(
            after.current,
            greaterThanOrEqualTo(before.current),
            reason: 'missed $missed, $late logged late',
          );
          expect(after.longest, greaterThanOrEqualTo(before.longest));
        }
      }
    });
  });

  group('off', () {
    test('every streak is what it was before rest days existed', () {
      final random = Random(533);
      for (var round = 0; round < 1000; round++) {
        final days = [
          for (var i = random.nextInt(50); i >= 0; i--)
            if (random.nextInt(6) != 0)
              day(ago(i), kcal: random.nextInt(9) == 0 ? 5000 : 2000),
        ];
        final onTrack = {
          for (final d in days)
            if (d.isOnTrack) d.day,
        };
        final s = stats(days, restDays: false);
        expect(
          (current: s.current, longest: s.longest, todayOpen: s.todayOpen),
          _streakStatsBefore(
            onTrack,
            onTrack.fold(today, (a, b) => b.isBefore(a) ? b : a),
            today,
          ),
        );
        expect(s.restDaysSaved, 0);
        expect(s.lastRestDay, isNull);
      }
    });

    test('switched on and off again leaves nothing behind', () {
      final days = run(20, 0, missed: {4});
      final before = stats(days, restDays: false);
      expect(before.current, 4);
      expect(stats(days).current, 20);
      expect(stats(days, restDays: false), before);
    });
  });

  test('no days, or only days to come', () {
    const none = (
      current: 0,
      longest: 0,
      todayOpen: false,
      restDaysSaved: 0,
      lastRestDay: null,
    );
    expect(stats([]), none);
    // As after the clock was set back.
    expect(stats([day(ago(-1)), day(ago(-2))]), none);
  });

  // Clock changes in Europe/Berlin, America/Los_Angeles and Africa/Cairo,
  // where the day in April starts at 01:00.
  for (final change in [
    DateTime(2026, 3, 8),
    DateTime(2026, 3, 29),
    DateTime(2026, 4, 24),
    DateTime(2026, 10, 25),
    DateTime(2026, 10, 30),
    DateTime(2026, 11, 1),
  ]) {
    test('around a clock change on ${change.month}/${change.day}', () {
      for (var after = 1; after <= 5; after++) {
        final end = DateTime(change.year, change.month, change.day + after);
        // The day of the change is missed, then the days on both sides.
        for (final missed in [after - 1, after, after + 1]) {
          if (missed < 1) continue;
          final s = stats(
            run(20, 0, missed: {missed}, from: end),
            on: end,
          );
          expect(s.current, 20, reason: '$after after, $missed missed');
          expect(s.lastRestDay, ago(missed, from: end));
        }
      }
    });
  }

  test('ends on the logical day, whatever the zone', () {
    // 02:00 on the 16th belongs to the 15th when the day starts at 04:00.
    final logicalToday = DayBoundaryCalc.logicalDayOfMinutes(
      DateTime(2026, 6, 16, 2),
      4 * 60,
    );
    final days = run(8, 2);
    expect(stats(days, on: logicalToday).current, 7);
    expect(stats(days, on: logicalToday).lastRestDay, ago(1));

    // At 04:00 the 15th is over too, and nothing is saved for it.
    final next = DayBoundaryCalc.logicalDayOfMinutes(
      DateTime(2026, 6, 16, 4),
      4 * 60,
    );
    expect(stats(days, on: next).current, 0);
  });

  test('a calendar day in UTC names the same day as a local one', () {
    // West of UTC the moment of a UTC midnight is still the day before.
    final days = [
      for (final d in run(10, 0, missed: {1}))
        day(DateTime.utc(d.day.year, d.day.month, d.day.day)),
    ];
    expect(stats(days), stats(run(10, 0, missed: {1})));
    expect(stats(days, on: DateTime.utc(2026, 6, 15)).current, 10);
  });
}

/// `streakStats` as it was before #533 added rest days.
({int current, int longest, bool todayOpen}) _streakStatsBefore(
  Set<DateTime> onTrackDays,
  DateTime windowStart,
  DateTime today,
) {
  final total = DateTime.utc(today.year, today.month, today.day)
      .difference(
        DateTime.utc(windowStart.year, windowStart.month, windowStart.day),
      )
      .inDays;
  var longest = 0;
  var run = 0;
  for (var i = 0; i <= total; i++) {
    final day = DateTime(
      windowStart.year,
      windowStart.month,
      windowStart.day + i,
    );
    run = onTrackDays.contains(day) ? run + 1 : 0;
    longest = max(longest, run);
  }
  var current = 0;
  final end = onTrackDays.contains(today) ? 0 : 1;
  for (var i = end; i <= total + end; i++) {
    if (!onTrackDays.contains(
      DateTime(today.year, today.month, today.day - i),
    )) {
      break;
    }
    current++;
  }
  return (
    current: current,
    longest: max(longest, current),
    todayOpen: end > 0 && current > 0,
  );
}
