import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/extensions.dart';

import '../helpers/dst.dart';

void main() {
  group('DayBoundaryCalc.logicalDayOf', () {
    test('offset 0: midnight-exact rounds to the same wall-clock day', () {
      // The original behaviour, kept intact for everyone who has not
      // touched the new setting. A meal logged at 00:00:00 on Jan 15
      // belongs to Jan 15.
      final moment = DateTime(2024, 1, 15, 0, 0, 0);
      final logical = DayBoundaryCalc.logicalDayOf(moment, 0);
      expect(logical, DateTime(2024, 1, 15));
    });

    test('offset 0: late evening still rolls under today', () {
      // 23:59 with no offset is still today — this is the normal case
      // for anyone who has not set a custom boundary.
      final moment = DateTime(2024, 1, 15, 23, 59);
      final logical = DayBoundaryCalc.logicalDayOf(moment, 0);
      expect(logical, DateTime(2024, 1, 15));
    });

    test('offset 4: 01:00 resolves to the previous day', () {
      // The use case from the issue: a 01:00 snack while the user is
      // still up from the night before should file under yesterday's
      // diary, not the day that has technically just begun.
      final moment = DateTime(2024, 1, 15, 1, 0);
      final logical = DayBoundaryCalc.logicalDayOf(moment, 4);
      expect(logical, DateTime(2024, 1, 14));
    });

    test('offset 4: 05:00 resolves to today', () {
      // Once you cross the configured day boundary, you are firmly in
      // the new day. 05:00 with a 04:00 boundary is one hour into today.
      final moment = DateTime(2024, 1, 15, 5, 0);
      final logical = DayBoundaryCalc.logicalDayOf(moment, 4);
      expect(logical, DateTime(2024, 1, 15));
    });

    test('offset 4: 04:00 exact is the start of today (not the end of '
        'yesterday)', () {
      // The boundary itself is inclusive of the new day, so a 04:00
      // entry counts toward today.
      final moment = DateTime(2024, 1, 15, 4, 0);
      final logical = DayBoundaryCalc.logicalDayOf(moment, 4);
      expect(logical, DateTime(2024, 1, 15));
    });

    test('offset 4: 03:59 is the last minute of yesterday', () {
      final moment = DateTime(2024, 1, 15, 3, 59);
      final logical = DayBoundaryCalc.logicalDayOf(moment, 4);
      expect(logical, DateTime(2024, 1, 14));
    });

    test('mid-day entry stays in today for offsets at or below the hour', () {
      // A 14:00 entry resolves to today as long as the user's
      // configured boundary has already passed; at offset 12 we are
      // two hours into today, at offset 14 we would be on the cusp.
      final moment = DateTime(2024, 1, 15, 14, 0);
      for (final offset in [0, 1, 4, 8, 12]) {
        expect(
          DayBoundaryCalc.logicalDayOf(moment, offset),
          DateTime(2024, 1, 15),
          reason: 'offset=$offset',
        );
      }
      // At offset 15 or higher, 14:00 has not yet reached today's
      // boundary, so it still belongs to yesterday.
      expect(
        DayBoundaryCalc.logicalDayOf(moment, 15),
        DateTime(2024, 1, 14),
      );
    });

    test('offset 23: only the 23:00-23:59 window stays in today', () {
      // The extreme case: most of the calendar day belongs to "yesterday"
      // from the user's perspective. This is unusual but supported.
      expect(
        DayBoundaryCalc.logicalDayOf(DateTime(2024, 1, 15, 22, 59), 23),
        DateTime(2024, 1, 14),
      );
      expect(
        DayBoundaryCalc.logicalDayOf(DateTime(2024, 1, 15, 23, 0), 23),
        DateTime(2024, 1, 15),
      );
    });

    test('null offset behaves as 0 (no boundary configured yet)', () {
      // Fresh installs and existing users have no stored offset; null
      // should keep them on wall-clock midnight.
      final moment = DateTime(2024, 1, 15, 2, 0);
      expect(
        DayBoundaryCalc.logicalDayOf(moment, null),
        DateTime(2024, 1, 15),
      );
    });

    test('out-of-range offsets clamp to 0', () {
      // Defensive: a corrupt or hand-edited Hive value should not push
      // the diary into an impossible state. Anything outside 0-23 is
      // treated as the default.
      final moment = DateTime(2024, 1, 15, 2, 0);
      expect(
        DayBoundaryCalc.logicalDayOf(moment, -1),
        DateTime(2024, 1, 15),
      );
      expect(
        DayBoundaryCalc.logicalDayOf(moment, 24),
        DateTime(2024, 1, 15),
      );
      expect(
        DayBoundaryCalc.logicalDayOf(moment, 999),
        DateTime(2024, 1, 15),
      );
    });
  });

  group('DayBoundaryCalc.isSameLogicalDay', () {
    test('offset 0: behaves like wall-clock day equality', () {
      // A regression check — with no offset, the helper should be a
      // drop-in replacement for DateUtils.isSameDay.
      final a = DateTime(2024, 1, 15, 9, 0);
      final b = DateTime(2024, 1, 15, 23, 30);
      final c = DateTime(2024, 1, 16, 0, 30);
      expect(DayBoundaryCalc.isSameLogicalDay(a, b, 0), isTrue);
      expect(DayBoundaryCalc.isSameLogicalDay(a, c, 0), isFalse);
    });

    test('offset 4: a 02:00 snack matches the prior evening meal', () {
      // The exact scenario from #139 — a meal logged at 19:00 on Jan 14
      // and a snack logged at 02:00 on Jan 15 are the same logical day
      // under a 4-hour boundary.
      final dinner = DateTime(2024, 1, 14, 19, 0);
      final snack = DateTime(2024, 1, 15, 2, 0);
      expect(DayBoundaryCalc.isSameLogicalDay(dinner, snack, 4), isTrue);
    });

    test('offset 4: an entry just after the boundary is a new day', () {
      final lateLog = DateTime(2024, 1, 15, 3, 30);
      final earlyLog = DateTime(2024, 1, 15, 5, 30);
      expect(DayBoundaryCalc.isSameLogicalDay(lateLog, earlyLog, 4), isFalse);
    });
  });

  group('DayBoundaryCalc.logicalDayOfMinutes (hour + minute companion)', () {
    // #139 follow-up: shift workers on 04:30 / 03:45 want their day to
    // actually start at that time. The total-minutes form lets the
    // hours and minutes fields compose without losing precision.
    test('4 hours + 0 minutes = 240 minutes total, same as offset-4 hours', () {
      // The composition contract: a clean 4-hour boundary expressed as
      // total minutes should resolve identically to the hour-only path.
      final moment = DateTime(2024, 1, 15, 1, 0);
      expect(
        DayBoundaryCalc.logicalDayOfMinutes(moment, 4 * 60),
        DayBoundaryCalc.logicalDayOf(moment, 4),
      );
      expect(
        DayBoundaryCalc.logicalDayOfMinutes(moment, 240),
        DateTime(2024, 1, 14),
      );
    });

    test('4 hours + 30 minutes = 270 minutes, snack at 04:15 is yesterday', () {
      // 04:30 is the new day, so 04:15 still belongs to the day before.
      // This is the exact scenario the follow-up exists to support.
      final snack = DateTime(2024, 1, 15, 4, 15);
      expect(
        DayBoundaryCalc.logicalDayOfMinutes(snack, 4 * 60 + 30),
        DateTime(2024, 1, 14),
      );
      // One minute past the boundary lands in today.
      final justAfter = DateTime(2024, 1, 15, 4, 31);
      expect(
        DayBoundaryCalc.logicalDayOfMinutes(justAfter, 4 * 60 + 30),
        DateTime(2024, 1, 15),
      );
    });

    test('0 hours + 15 minutes = 15 minutes, 00:10 rolls back', () {
      // A small minute-only offset is unusual but supported — a 00:15
      // boundary means anything before 00:15 is still yesterday.
      final lateNight = DateTime(2024, 1, 15, 0, 10);
      expect(
        DayBoundaryCalc.logicalDayOfMinutes(lateNight, 15),
        DateTime(2024, 1, 14),
      );
      final justAfter = DateTime(2024, 1, 15, 0, 20);
      expect(
        DayBoundaryCalc.logicalDayOfMinutes(justAfter, 15),
        DateTime(2024, 1, 15),
      );
    });

    test('total minutes out of range falls back to 0', () {
      // Defensive: negative or ≥ 24h values are a sign of corruption,
      // and we'd rather show wall-clock midnight than an impossible day.
      final moment = DateTime(2024, 1, 15, 2, 0);
      expect(
        DayBoundaryCalc.logicalDayOfMinutes(moment, -1),
        DateTime(2024, 1, 15),
      );
      expect(
        DayBoundaryCalc.logicalDayOfMinutes(moment, 24 * 60),
        DateTime(2024, 1, 15),
      );
      expect(
        DayBoundaryCalc.logicalDayOfMinutes(moment, null),
        DateTime(2024, 1, 15),
      );
    });

    test('isSameLogicalDayMinutes: 04:30 boundary groups 04:00 with previous '
        'evening', () {
      // The use case from the follow-up review: a hospitality worker
      // finishing at 04:00 wants that wind-down period filed with the
      // shift's evening meal, not the new day.
      final dinner = DateTime(2024, 1, 14, 21, 0);
      final wrapUp = DateTime(2024, 1, 15, 4, 0);
      expect(
        DayBoundaryCalc.isSameLogicalDayMinutes(dinner, wrapUp, 4 * 60 + 30),
        isTrue,
      );
    });
  });

  group('DayBoundaryCalc.isMomentInLogicalDayMinutes (#586)', () {
    // The day label is what the user tapped in the diary calendar. The
    // offset must move only the entry, never the label — shifting the
    // label was #586: selecting the 20th showed the 19th.
    final label = DateTime.utc(2026, 7, 20);
    const sixAm = 6 * 60;

    test('a midday entry stays on the day it was logged', () {
      expect(
        DayBoundaryCalc.isMomentInLogicalDayMinutes(
          label,
          DateTime(2026, 7, 20, 12, 0),
          sixAm,
        ),
        isTrue,
      );
    });

    test('an entry logged before the boundary belongs to the previous day', () {
      // 02:00 on the 21st is still "the 20th" under a 06:00 boundary.
      expect(
        DayBoundaryCalc.isMomentInLogicalDayMinutes(
          label,
          DateTime(2026, 7, 21, 2, 0),
          sixAm,
        ),
        isTrue,
      );
      // ...and by the same token the previous evening is not.
      expect(
        DayBoundaryCalc.isMomentInLogicalDayMinutes(
          label,
          DateTime(2026, 7, 19, 20, 0),
          sixAm,
        ),
        isFalse,
      );
    });

    test('a diary-added entry is a day label and is not rolled back', () {
      // Entries added from the diary carry the calendar cell itself as
      // their timestamp, so they must be matched verbatim.
      expect(
        DayBoundaryCalc.isMomentInLogicalDayMinutes(label, label, sixAm),
        isTrue,
      );
      expect(
        DayBoundaryCalc.isMomentInLogicalDayMinutes(
          label,
          DateTime.utc(2026, 7, 19),
          sixAm,
        ),
        isFalse,
      );
    });

    test('a zero offset matches plain calendar-day semantics', () {
      expect(
        DayBoundaryCalc.isMomentInLogicalDayMinutes(
          label,
          DateTime(2026, 7, 20, 2, 0),
          0,
        ),
        isTrue,
      );
      expect(
        DayBoundaryCalc.isMomentInLogicalDayMinutes(
          label,
          DateTime(2026, 7, 21, 2, 0),
          0,
        ),
        isFalse,
      );
    });

    test('a local-midnight label works too (diary before any day is tapped)',
        () {
      // _selectedDate starts life as DateTime.now(), so the label handed
      // to the query is not always UTC.
      expect(
        DayBoundaryCalc.isMomentInLogicalDayMinutes(
          DateTime(2026, 7, 20),
          DateTime(2026, 7, 20, 12, 0),
          sixAm,
        ),
        isTrue,
      );
    });

    test('an imported entry dated the 20th is a label, in either spelling',
        () {
      // JsonMealImporter dates an entry `DateTime(y, m, d)` — *local*
      // midnight — from its optional `date` field. Keying "is this a
      // label?" off the UTC flag alone filed every date-only import a
      // day early once a boundary was configured.
      expect(
        DayBoundaryCalc.isMomentInLogicalDayMinutes(
          label,
          DateTime(2026, 7, 20),
          sixAm,
        ),
        isTrue,
      );
      expect(
        DayBoundaryCalc.isMomentInLogicalDayMinutes(
          DateTime(2026, 7, 20),
          DateTime(2026, 7, 20),
          sixAm,
        ),
        isTrue,
      );
      // ...and it stays off the neighbouring day.
      expect(
        DayBoundaryCalc.isMomentInLogicalDayMinutes(
          DateTime.utc(2026, 7, 19),
          DateTime(2026, 7, 20),
          sixAm,
        ),
        isFalse,
      );
    });

    test('a minute past midnight is a moment again, not a label', () {
      // The carve-out is deliberately narrow: only a bare midnight reads
      // as a label, so a genuinely early entry still rolls back.
      expect(
        DayBoundaryCalc.isMomentInLogicalDayMinutes(
          label,
          DateTime(2026, 7, 21, 0, 1),
          sixAm,
        ),
        isTrue,
      );
      expect(
        DayBoundaryCalc.isMomentInLogicalDayMinutes(
          DateTime.utc(2026, 7, 21),
          DateTime(2026, 7, 21, 0, 1),
          sixAm,
        ),
        isFalse,
      );
    });
  });

  group('DayBoundaryCalc.dayKeyOf (#1317)', () {
    test('names the date of dayLabelOf, for moments and labels alike', () {
      // The tracked-day reconciliation keys rows with dayKeyOf and the
      // listing files entries with dayLabelOf; one disagreement would put
      // an entry's calories on another day's row.
      final moments = [
        for (var hour = 0; hour < 48; hour++)
          for (final minute in const [0, 1, 29, 59])
            DateTime(2026, 3, 28).add(Duration(hours: hour, minutes: minute)),
        DateTime(2026, 10, 25, 2, 30),
        DateTime(2026, 12, 31, 23, 59),
        DateTime(2027, 1, 1, 0, 0, 0, 0, 1),
        DateTime(2026, 10, 4),
        DateTime.utc(2026, 10, 4),
        DateTime.utc(2026, 10, 4, 1),
      ];
      for (final offset in const [null, -5, 0, 1, 240, 270, 1439, 1440]) {
        for (final moment in moments) {
          expect(
            DayBoundaryCalc.dayKeyOf(moment, offset),
            DayBoundaryCalc.dayLabelOf(moment, offset).toParsedDay(),
            reason: '$moment at $offset minutes',
          );
        }
      }
    });
  });

  group('DayBoundaryCalc.momentInLogicalDay', () {
    // The day and time of an entry the user picks rather than the clock:
    // "I had it on the 12th at 20:00", typed in after midnight on the 13th.
    final the12th = DateTime(2026, 12, 12);

    test('without a boundary the diary day is the calendar date', () {
      expect(
        DayBoundaryCalc.momentInLogicalDay(the12th, 20, 0, 0),
        DateTime(2026, 12, 12, 20),
      );
      expect(
        DayBoundaryCalc.momentInLogicalDay(the12th, 1, 30, null),
        DateTime(2026, 12, 12, 1, 30),
      );
    });

    test('a time before the boundary falls on the next calendar date', () {
      // With "Day starts at" 04:00, 01:30 on the diary's 12th is the
      // small hours of the 13th.
      expect(
        DayBoundaryCalc.momentInLogicalDay(the12th, 1, 30, 240),
        DateTime(2026, 12, 13, 1, 30),
      );
      expect(
        DayBoundaryCalc.momentInLogicalDay(the12th, 4, 0, 240),
        DateTime(2026, 12, 12, 4),
      );
      expect(
        DayBoundaryCalc.momentInLogicalDay(the12th, 3, 59, 240),
        DateTime(2026, 12, 13, 3, 59),
      );
    });

    test('a picked midnight is a moment, not a day label', () {
      // A bare midnight reads as "a day, no time": the time chip would
      // show nothing picked, and under a boundary the entry would be
      // filed by its calendar date instead of rolling back.
      final midnight = DayBoundaryCalc.momentInLogicalDay(the12th, 0, 0, 0);
      expect(DayBoundaryCalc.isDayLabel(midnight), isFalse);
      expect((midnight.hour, midnight.minute), (0, 0));
      expect(DayBoundaryCalc.dayLabelOf(midnight, 0), the12th);

      final underBoundary = DayBoundaryCalc.momentInLogicalDay(
        the12th,
        0,
        0,
        240,
      );
      expect(DayBoundaryCalc.isDayLabel(underBoundary), isFalse);
      expect(DayBoundaryCalc.dayLabelOf(underBoundary, 240), the12th);
    });

    test('is the inverse of dayLabelOf for every time of day', () {
      // Whatever is picked, the Diary lists the entry under the day that
      // was picked. One disagreement would log a food to a day the user
      // did not choose.
      //
      // Winter and month-end dates only: no zone moves its clocks on or
      // next to them. The nights of a clock change have a test below.
      final labels = [
        the12th,
        DateTime.utc(2026, 12, 12),
        DateTime(2026, 12, 31),
        DateTime(2026, 2, 28),
      ];
      for (final offset in const [null, -5, 0, 1, 240, 270, 1439, 1440]) {
        for (final label in labels) {
          for (var hour = 0; hour < 24; hour++) {
            for (final minute in const [0, 1, 29, 30, 59]) {
              final moment = DayBoundaryCalc.momentInLogicalDay(
                label,
                hour,
                minute,
                offset,
              );
              expect(
                DayBoundaryCalc.dayKeyOf(moment, offset),
                label.toParsedDay(),
                reason: '$label $hour:$minute at $offset minutes',
              );
            }
          }
        }
      }
    });
  });

  group('DayBoundaryCalc.momentInLogicalDay in the night of a clock change', () {
    for (final (night, hours) in [
      (DateTime(2026, 3, 29), 23),
      (DateTime(2026, 10, 25), 25),
    ]) {
      test('every time of day stays on the picked day (${night.month})', () {
        for (final offset in const [0, 60, 120, 150, 180, 240]) {
          for (final dayBefore in [1, 0]) {
            final label = DateTime(night.year, night.month, night.day - dayBefore);
            for (var minute = 0; minute < 24 * 60; minute += 10) {
              final moment = DayBoundaryCalc.momentInLogicalDay(
                label,
                minute ~/ 60,
                minute % 60,
                offset,
              );
              expect(
                DayBoundaryCalc.dayKeyOf(moment, offset),
                label.toParsedDay(),
                reason: '$label $minute min at $offset minutes: $moment',
              );
              expect(DayBoundaryCalc.isDayLabel(moment), isFalse);
            }
          }
        }
      }, skip: skipUnlessDayHas(night, hours, 'clock change'));
    }
  });

  group('ConfigEntity-level clamping (via the minutes companion)', () {
    // The actual clamping happens at the entity boundary, but the
    // data-source code path also defends itself. This documents the
    // expected behaviour at the call-site level: a stored 99-minute
    // value should not be able to produce a > 23:59 total offset.
    test('clamped minute=99 inside data-source path resolves as 59', () {
      // The data sources apply `.clamp(0, 59)` to the minute parameter
      // before composing the total. With hours=4 and minutes=99, the
      // effective offset is 4*60 + 59 = 299 minutes, not 4*60 + 99.
      const hours = 4;
      const rawMinutes = 99;
      final clampedTotal = hours * 60 + rawMinutes.clamp(0, 59);
      expect(clampedTotal, 299);
      // And 04:30 still rolls back to yesterday under this offset.
      final moment = DateTime(2024, 1, 15, 4, 30);
      expect(
        DayBoundaryCalc.logicalDayOfMinutes(moment, clampedTotal),
        DateTime(2024, 1, 14),
      );
    });
  });
}
