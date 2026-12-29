import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/bounds/ranges_const.dart';
import 'package:opennutritracker/core/utils/bounds/validator.dart';

/// Birthday bounds: the picker used to open on yesterday and accept any age,
/// and the profile screen accepted dates as far out as 2100. These pin the
/// replacement rules down.
void main() {
  group('ageInYears', () {
    final now = DateTime(2026, 8, 1);

    test('counts completed years', () {
      expect(ValueValidator.ageInYears(DateTime(1996, 8, 1), now: now), 30);
    });

    test('does not count a birthday that has not come round yet', () {
      expect(ValueValidator.ageInYears(DateTime(1996, 8, 2), now: now), 29);
    });

    test('counts the birthday itself on the day', () {
      expect(ValueValidator.ageInYears(DateTime(2013, 8, 1), now: now), 13);
    });

    test('handles a birthday earlier in the same month', () {
      expect(ValueValidator.ageInYears(DateTime(2000, 7, 31), now: now), 26);
    });

    test('handles a 29 February birthday in a non-leap year', () {
      expect(ValueValidator.ageInYears(DateTime(2000, 2, 29), now: now), 26);
    });

    test('a 29 February birthday counts from 1 March in a common year', () {
      final leapling = DateTime(2000, 2, 29);
      int ageOn(DateTime now) => ValueValidator.ageInYears(leapling, now: now);

      expect(ageOn(DateTime(2027, 2, 28)), 26);
      expect(ageOn(DateTime(2027, 3, 1)), 27);
      expect(ageOn(DateTime(2028, 2, 28)), 27);
      expect(ageOn(DateTime(2028, 2, 29)), 28);
      expect(ageOn(DateTime(2028, 3, 1)), 28);
    });

    test('changes at midnight and not during the day', () {
      final birthday = DateTime(1996, 8, 1);
      int ageOn(DateTime now) => ValueValidator.ageInYears(birthday, now: now);

      expect(ageOn(DateTime(2026, 7, 31, 23, 59, 59)), 29);
      expect(ageOn(DateTime(2026, 8, 1)), 30);
      expect(ageOn(DateTime(2026, 8, 1, 23, 59, 59)), 30);
    });

    test('a birthday stored in another time zone keeps its day', () {
      // Midnight on 1 August where it was entered, as the clock reads it six
      // hours further west and six hours further east.
      for (final stored in [
        DateTime(1996, 7, 31, 18),
        DateTime(1996, 8, 1, 6),
      ]) {
        int ageOn(DateTime now) => ValueValidator.ageInYears(stored, now: now);
        expect(ageOn(DateTime(2026, 7, 31)), 29, reason: '$stored');
        expect(ageOn(DateTime(2026, 8, 1)), 30, reason: '$stored');
      }
    });

    test('a year-only birthday counts from 1 July', () {
      final birthday = ValueValidator.birthdayFromYear(1990);
      int ageOn(DateTime now) => ValueValidator.ageInYears(birthday, now: now);

      expect(ageOn(DateTime(2026, 6, 30)), 35);
      expect(ageOn(DateTime(2026, 7, 1)), 36);
    });

    test('is never negative for a birthday in the future', () {
      expect(ValueValidator.ageInYears(DateTime(2026, 8, 2), now: now), 0);
      expect(ValueValidator.ageInYears(DateTime(2099, 1, 1), now: now), 0);
    });
  });

  group('getLastDate', () {
    test('is exactly minAgeYears before today', () {
      final now = DateTime(2026, 8, 1);
      expect(
        ValueValidator.getLastDate(now: now),
        DateTime(2026 - Ranges.minAgeYears, 8, 1),
      );
    });

    test('rejects a future birthday by construction', () {
      expect(ValueValidator.getLastDate().isBefore(DateTime.now()), isTrue);
    });

    test('a leap day does not hand out an extra day of slack', () {
      // 2028 is a leap year, 2015 is not. Left to normalise, Feb 29 2015
      // becomes Mar 1 2015 — a birthday that is still 12 by the count in
      // ageInYears, so the picker would offer a date the app rejects.
      final leapDay = DateTime(2028, 2, 29);
      final last = ValueValidator.getLastDate(now: leapDay);

      expect(last, DateTime(2015, 2, 28));
      expect(
        ValueValidator.ageInYears(last, now: leapDay),
        Ranges.minAgeYears,
        reason: 'the latest offered birthday must actually be old enough',
      );
    });

    test('someone turning 13 today is exactly at the boundary', () {
      final now = DateTime(2026, 8, 1);
      final thirteenToday = DateTime(2013, 8, 1);
      expect(ValueValidator.getLastDate(now: now), thirteenToday);
      expect(
        ValueValidator.ageInYears(thirteenToday, now: now),
        Ranges.minAgeYears,
      );
    });
  });

  group('isUnderAdultAge', () {
    final now = DateTime(2026, 8, 1);

    test('13 is under adult age', () {
      expect(
        ValueValidator.isUnderAdultAge(DateTime(2013, 8, 1), now: now),
        isTrue,
      );
    });

    test('17 is under adult age', () {
      expect(
        ValueValidator.isUnderAdultAge(DateTime(2009, 8, 1), now: now),
        isTrue,
      );
    });

    // The boundary is 19, not legal adulthood: IOM 2005 p. 204 heads its
    // equations "ages 19 years and older", so an 18-year-old is still being
    // handed a formula published for someone older (#987).
    test('18 is under adult-equation age', () {
      expect(
        ValueValidator.isUnderAdultAge(DateTime(2008, 8, 1), now: now),
        isTrue,
      );
    });

    test('19 today is not', () {
      expect(
        ValueValidator.isUnderAdultAge(DateTime(2007, 8, 1), now: now),
        isFalse,
      );
    });

    test('one day short of 19 still is', () {
      expect(
        ValueValidator.isUnderAdultAge(DateTime(2007, 8, 2), now: now),
        isTrue,
      );
    });
  });

  group('birthdayFromYear', () {
    test('is the middle of the year', () {
      expect(ValueValidator.birthdayFromYear(1990), DateTime(1990, 7, 1));
    });

    test('the age is never more than a year off, in either direction, and '
        'right for three birthdays in four', () {
      var same = 0;
      var total = 0;
      for (var month = 1; month <= 12; month++) {
        for (var day = 1; day <= 28; day++) {
          final real = DateTime(1990, month, day);
          for (var nowMonth = 1; nowMonth <= 12; nowMonth++) {
            final now = DateTime(2026, nowMonth, 15);
            final error =
                ValueValidator.ageInYears(
                  ValueValidator.birthdayFromYear(1990),
                  now: now,
                ) -
                ValueValidator.ageInYears(real, now: now);
            expect(error.abs(), lessThanOrEqualTo(1), reason: '$real, $now');
            if (error == 0) same++;
            total++;
          }
        }
      }
      expect(same / total, closeTo(0.75, 0.02));
    });
  });

  group('getLastBirthYear', () {
    test('lets nobody under 13 through, on any day of the year', () {
      for (var i = 0; i < 366; i++) {
        final now = DateTime(2028, 1, 1 + i);
        final youngest = DateTime(
          ValueValidator.getLastBirthYear(now: now),
          12,
          31,
        );
        expect(
          ValueValidator.ageInYears(youngest, now: now),
          greaterThanOrEqualTo(Ranges.minAgeYears),
          reason: '$now',
        );
      }
    });

    test('is the latest such year: on 1 January its youngest are just 13', () {
      final now = DateTime(2027, 1, 1);
      expect(ValueValidator.getLastBirthYear(now: now), 2013);
      expect(ValueValidator.ageInYears(DateTime(2013, 12, 31), now: now), 13);
      expect(ValueValidator.ageInYears(DateTime(2014, 12, 31), now: now), 12);
    });
  });

  group('getFirstBirthYear', () {
    test('covers every date that was accepted in full', () {
      for (final now in [DateTime(2026, 1, 1), DateTime(2026, 12, 31)]) {
        expect(
          ValueValidator.getFirstBirthYear(now: now),
          ValueValidator.getFirstDate(now: now).year,
        );
      }
    });
  });

  group('getInitialBirthYear', () {
    test('is 30 years back and on offer', () {
      final now = DateTime(2026, 8, 1);
      final initial = ValueValidator.getInitialBirthYear(now: now);

      expect(initial, 1996);
      expect(
        initial,
        inInclusiveRange(
          ValueValidator.getFirstBirthYear(now: now),
          ValueValidator.getLastBirthYear(now: now),
        ),
      );
    });
  });

  group('mayBeUnderAdultAge', () {
    final now = DateTime(2026, 8, 1);

    test('covers a year whose youngest are still 18', () {
      expect(ValueValidator.mayBeUnderAdultAge(2007, now: now), isTrue);
    });

    test('stops at the year before', () {
      expect(ValueValidator.mayBeUnderAdultAge(2006, now: now), isFalse);
    });
  });
}
