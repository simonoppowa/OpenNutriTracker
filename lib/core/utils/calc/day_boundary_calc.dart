import 'package:meta/meta.dart';

/// Helper for the configurable diary day boundary (#139).
///
/// Some reporters live by a 04:00-to-04:00 day rather than the wall-clock
/// 00:00-to-00:00 one — night shifts, late-eaters, anyone for whom a 02:00
/// snack genuinely belongs to the same day as the evening meal that
/// preceded it. The user can pick an hour-of-day (and, since the #139
/// follow-up, a minute-of-hour) in Settings → Calculations to shift the
/// diary's day boundary; an entry logged before that time is filed under
/// the previous wall-clock day.
///
/// The offset only affects which logical day an entry aggregates under.
/// Stored timestamps remain wall-clock (i.e. `DateTime.now()` at the time
/// the entry was created). Notification scheduling has its own timing
/// logic and is intentionally untouched here.
class DayBoundaryCalc {
  /// The clock every "now" below reads.
  ///
  /// A boundary only misbehaves between midnight and the offset, so a
  /// test that reads the real clock silently proves nothing for most of
  /// the day — which is how the `…Today…` reads went a release without
  /// anyone noticing they asked for the wrong day (#586). Tests pin this
  /// and restore it; production never assigns it.
  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  /// Returns the wall-clock midnight of the logical day that [moment]
  /// belongs to, given a configured [offsetHours] in the range 0–23.
  ///
  /// With offsetHours = 0 this is equivalent to stripping the time portion
  /// (the original behaviour). With offsetHours = 4, anything before 04:00
  /// rolls back to the previous wall-clock day's midnight.
  ///
  /// A null or out-of-range [offsetHours] is treated as 0 so existing
  /// users (and freshly upgraded ones with no stored value yet) keep the
  /// original behaviour without surprise.
  static DateTime logicalDayOf(DateTime moment, int? offsetHours) {
    final totalMinutes = _sanitiseHours(offsetHours) * 60;
    return _logicalDayOfTotalMinutes(moment, totalMinutes);
  }

  /// The logical day for "now", given the configured [offsetHours].
  static DateTime currentLogicalDay(int? offsetHours) =>
      logicalDayOf(clock(), offsetHours);

  /// True when [a] and [b] resolve to the same logical day under
  /// [offsetHours].
  static bool isSameLogicalDay(DateTime a, DateTime b, int? offsetHours) {
    final dayA = logicalDayOf(a, offsetHours);
    final dayB = logicalDayOf(b, offsetHours);
    return dayA.year == dayB.year &&
        dayA.month == dayB.month &&
        dayA.day == dayB.day;
  }

  /// Returns the wall-clock midnight of the logical day that [moment]
  /// belongs to, given a configured offset expressed as a single
  /// [offsetTotalMinutes] value — i.e. `hours * 60 + minutes`.
  ///
  /// This is the form the rest of the app should reach for once it has
  /// both the hours and minutes companion fields available. The
  /// hours-only overload above is retained so existing call sites
  /// remain valid; it simply delegates here with a multiplied value.
  ///
  /// Out-of-range values (negative, or ≥ 24 h) are treated as 0 — the
  /// same defensive behaviour as the hours-only overload.
  static DateTime logicalDayOfMinutes(
    DateTime moment,
    int? offsetTotalMinutes,
  ) {
    return _logicalDayOfTotalMinutes(
      moment,
      _sanitiseTotalMinutes(offsetTotalMinutes),
    );
  }

  /// The logical day for "now", given the configured [offsetTotalMinutes].
  static DateTime currentLogicalDayMinutes(int? offsetTotalMinutes) =>
      logicalDayOfMinutes(clock(), offsetTotalMinutes);

  /// When the logical day labelled [dayLabel] begins and ends, in the time
  /// zone the device is in now, for a query that takes moments (#1756).
  ///
  /// A day begins at the first moment the clock shows the boundary or a later
  /// time, and ends where the next one begins, so no moment falls in two days
  /// or in none. This names the same day as [logicalDayOfMinutes], also when
  /// the clocks skip the boundary: at 02:30 in Berlin that day begins at
  /// 03:00.
  ///
  /// Known limit: when the clocks repeat the boundary (02:30 in Berlin), the
  /// day begins the first time. [logicalDayOfMinutes] puts the repeated
  /// 02:00 to 02:29 on the day before again (see [_shiftedClock]); here they
  /// stay in the day that has begun, because one window cannot leave them
  /// out.
  static ({DateTime start, DateTime end}) logicalDayWindow(
    DateTime dayLabel,
    int? offsetTotalMinutes,
  ) {
    final minutes = _sanitiseTotalMinutes(offsetTotalMinutes);
    DateTime startOf(int day) => _firstMomentShowing(
      DateTime.utc(dayLabel.year, dayLabel.month, day, 0, minutes),
    );
    return (start: startOf(dayLabel.day), end: startOf(dayLabel.day + 1));
  }

  /// The first local moment whose clock reading is [reading], given as UTC
  /// fields, or later.
  ///
  /// `DateTime(y, m, d, h, min)` cannot say: it moves a time the clocks skip
  /// past the change by as much as they skip, and does not promise which of
  /// two repeated times it gives.
  static DateTime _firstMomentShowing(DateTime reading) {
    // The two offsets that can apply: a day either side is past any change.
    const day = Duration(days: 1);
    final before = reading.subtract(day).toLocal().timeZoneOffset;
    final after = reading.add(day).toLocal().timeZoneOffset;
    var moment = reading.subtract(before > after ? before : after).toLocal();
    // Runs only near a clock change, for as many minutes as the clocks move.
    while (_shiftedClock(moment, 0).isBefore(reading)) {
      moment = moment.add(const Duration(minutes: 1));
    }
    return moment;
  }

  /// Composes the hours + minutes pair the data layer passes around into
  /// the single total-minutes value the calculations below expect. A
  /// stored minute value outside 0-59 cannot inflate the total.
  static int totalMinutesOf(int offsetHours, int offsetMinutes) =>
      offsetHours * 60 + offsetMinutes.clamp(0, 59);

  /// The label of the logical day "now" falls in, from an hours +
  /// minutes pair.
  ///
  /// Queries that mean "today" must resolve the boundary *before* they
  /// filter, because the query itself takes a day label: on a 06:00
  /// boundary at 02:00, "today" is yesterday's label (#586).
  static DateTime currentLogicalDayLabel(int offsetHours, int offsetMinutes) =>
      currentLogicalDayMinutes(totalMinutesOf(offsetHours, offsetMinutes));

  /// True when the entry logged at [moment] belongs to the logical day
  /// labelled [dayLabel], given [offsetTotalMinutes].
  ///
  /// Use this — not [isSameLogicalDayMinutes] — whenever one side is a
  /// calendar date the user picked rather than a clock reading. A day
  /// label names a column in the diary; only its calendar date carries
  /// meaning, and applying the offset to it shifts the whole selection
  /// (#586: with a 06:00 boundary, tapping the 20th listed the 19th's
  /// entries, because subtracting six hours from midnight lands in the
  /// previous day). Only [moment] is resolved through the boundary.
  static bool isMomentInLogicalDayMinutes(
    DateTime dayLabel,
    DateTime moment,
    int? offsetTotalMinutes, {
    bool clockReading = false,
  }) {
    final momentDay = dayLabelOf(
      moment,
      offsetTotalMinutes,
      clockReading: clockReading,
    );
    return momentDay.year == dayLabel.year &&
        momentDay.month == dayLabel.month &&
        momentDay.day == dayLabel.day;
  }

  /// The day label the Diary files [moment] under, given
  /// [offsetTotalMinutes] — the one rule both the listing above and the
  /// tracked-day row keying go through, so an entry and the row holding
  /// its calories can never name different days (#1317).
  ///
  /// A [moment] that is already a label is returned as-is: rolling it
  /// back would file it a day early. See [isDayLabel] for who writes
  /// them.
  static DateTime dayLabelOf(
    DateTime moment,
    int? offsetTotalMinutes, {
    bool clockReading = false,
  }) => !clockReading && isDayLabel(moment)
      ? moment
      : logicalDayOfMinutes(moment, offsetTotalMinutes);

  /// The date of [dayLabelOf] as `yyyy-MM-dd`, the key of the tracked-day
  /// row holding [moment]'s entry, without building the label: a local
  /// midnight costs a time-zone lookup, and the pass that checks every
  /// logged entry against its row (#1317) spent most of its time on it.
  /// Shifting [moment] lands on the same date.
  static String dayKeyOf(
    DateTime moment,
    int? offsetTotalMinutes, {
    bool clockReading = false,
  }) {
    final day = !clockReading && isDayLabel(moment)
        ? moment
        : _shiftedClock(moment, _sanitiseTotalMinutes(offsetTotalMinutes));
    String pad(int value, int width) => '$value'.padLeft(width, '0');
    return '${pad(day.year, 4)}-${pad(day.month, 2)}-${pad(day.day, 2)}';
  }

  /// True when [a] and [b] resolve to the same logical day under
  /// [offsetTotalMinutes].
  ///
  /// Both arguments must be real timestamps. If either is a user-picked
  /// calendar date, reach for [isMomentInLogicalDayMinutes] instead.
  static bool isSameLogicalDayMinutes(
    DateTime a,
    DateTime b,
    int? offsetTotalMinutes,
  ) {
    final dayA = logicalDayOfMinutes(a, offsetTotalMinutes);
    final dayB = logicalDayOfMinutes(b, offsetTotalMinutes);
    return dayA.year == dayB.year &&
        dayA.month == dayB.month &&
        dayA.day == dayB.day;
  }

  /// The moment a clock reading of [hour]:[minute] falls at within the
  /// diary day labelled [dayLabel], given [offsetTotalMinutes] — the
  /// inverse of [dayLabelOf], for an entry whose day and time the user
  /// picks instead of the clock.
  ///
  /// A reading before the boundary belongs to the diary day that began on
  /// the previous calendar date, so it falls on the calendar date after
  /// the label: with a 04:00 boundary, 01:30 on the diary's 12th is 01:30
  /// on the 13th. Without a boundary the label's own date is the date.
  ///
  /// Never a day label itself: a picked midnight is stored a millisecond
  /// late, or [isDayLabel] would read it as "no time" and file it by its
  /// calendar date whatever the boundary.
  ///
  /// A reading the clocks skip that night does not exist: `DateTime` gives
  /// the moment as much later as they skip. When that is past the boundary,
  /// it is taken an hour back, so that it stays on the picked day.
  static DateTime momentInLogicalDay(
    DateTime dayLabel,
    int hour,
    int minute,
    int? offsetTotalMinutes,
  ) {
    final beforeBoundary =
        hour * 60 + minute < _sanitiseTotalMinutes(offsetTotalMinutes);
    DateTime withTime(DateTime moment) => isDayLabel(moment)
        ? moment.add(const Duration(milliseconds: 1))
        : moment;
    final moment = withTime(
      DateTime(
        dayLabel.year,
        dayLabel.month,
        dayLabel.day + (beforeBoundary ? 1 : 0),
        hour,
        minute,
      ),
    );
    return dayLabelOf(moment, offsetTotalMinutes).day == dayLabel.day
        ? moment
        : withTime(moment.subtract(const Duration(hours: 1)));
  }

  /// [moment]'s clock reading moved back by [totalMinutes], as UTC fields.
  ///
  /// The boundary is a time on the clock, not an amount of elapsed time.
  /// Subtracted from a local [moment], the hours a clock change repeats or
  /// skips count too, and beside a 04:00 boundary an entry at 03:30 landed
  /// on the wrong side of it that night. UTC fields have no such change, and
  /// `LoggedTime.wallClock` hands in the same reading, so an entry, its row
  /// and "today" agree (#1309). The native widgets follow the same rule.
  ///
  /// Known limit: beside a boundary inside an hour the clocks repeat (02:30
  /// in Berlin), "today" goes back a day when the clock does, until it reads
  /// the boundary again. The listing, the rows and the widgets go by the
  /// same rule, so they name the same day.
  /// Telling the two passes apart takes the logging zone's rules, and an
  /// entry records only its offset: Berlin's second 02:10 and an ordinary
  /// 02:10 at UTC+1 are stored alike.
  static DateTime _shiftedClock(DateTime moment, int totalMinutes) =>
      DateTime.utc(
        moment.year,
        moment.month,
        moment.day,
        moment.hour,
        moment.minute,
        moment.second,
        moment.millisecond,
        moment.microsecond,
      ).subtract(Duration(minutes: totalMinutes));

  static DateTime _logicalDayOfTotalMinutes(DateTime moment, int totalMinutes) {
    final shifted = _shiftedClock(moment, totalMinutes);
    return DateTime(shifted.year, shifted.month, shifted.day);
  }

  /// A bare midnight is how this app spells "the calendar day named
  /// y-m-d" (see [isMomentInLogicalDayMinutes]). Two writers produce
  /// one, in two different spellings:
  ///
  ///  * adding from the diary stamps the calendar cell itself —
  ///    table_calendar hands out `DateTime.utc(y, m, d)`, which
  ///    DayInfoWidget passes through AddMealScreenArguments into
  ///    MealDetailBloc.addIntake as the intake's `dateTime`;
  ///  * JsonMealImporter dates an entry `DateTime(y, m, d)` — *local*
  ///    midnight — from the optional `date` field (or the current diary
  ///    day when it is omitted), and CSV import can round-trip the same
  ///    shape.
  ///
  /// Hence midnight, not the UTC flag, is the marker: keying off
  /// `isUtc` alone moved every date-only import back a day as soon as a
  /// boundary was configured. The cost is that a live entry logged at
  /// exactly 00:00:00.000000 local stays on its wall-clock day instead
  /// of rolling back; `DateTime.now()` carries microseconds, so that is
  /// a rounding error against mis-filing every import.
  ///
  /// Where the clocks go forward at midnight (Cairo, Beirut, Santiago,
  /// Havana), that day has no 00:00 and its label, `DateTime(y, m, d)`, is
  /// 01:00. Only the hour is compared, so an entry's logged clock, which has
  /// UTC fields, is read alike. The zone is looked up for whole hours only.
  static bool isDayLabel(DateTime value) =>
      value.minute == 0 &&
      value.second == 0 &&
      value.millisecond == 0 &&
      value.microsecond == 0 &&
      (value.hour == 0 ||
          value.hour == DateTime(value.year, value.month, value.day).hour);

  static int _sanitiseHours(int? offsetHours) {
    if (offsetHours == null) return 0;
    if (offsetHours < 0 || offsetHours > 23) return 0;
    return offsetHours;
  }

  static int _sanitiseTotalMinutes(int? offsetTotalMinutes) {
    if (offsetTotalMinutes == null) return 0;
    if (offsetTotalMinutes < 0 || offsetTotalMinutes >= 24 * 60) return 0;
    return offsetTotalMinutes;
  }
}
