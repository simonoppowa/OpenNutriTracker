// Pure helpers behind the Trends cards — kept free of widgets so they can be
// unit-tested directly.

import 'dart:math' as math;

import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/utils/calc/calendar_day_calc.dart';

/// With rest days on (#533), this many on-track days of a streak save one
/// rest day.
const streakDaysPerRestDay = 7;

/// How many rest days can be saved at a time. Days on track add nothing while
/// all of them are saved.
const maxSavedRestDays = 2;

/// What [streakStats] says about one day. [restDaysSaved] and [lastRestDay]
/// belong to the current streak: 0 and null once it ended, and always while
/// rest days are off.
typedef StreakStats = ({
  int current,
  int longest,
  bool todayOpen,
  int restDaysSaved,
  DateTime? lastRestDay,
});

/// Current and longest run of on-track days within [windowStart]..[today]
/// (both date-only, inclusive). A day not present in [onTrackDays] — whether
/// off-track or simply untracked — breaks the run. [current] counts the run
/// ending at [today]; while today isn't on track, which it can still become,
/// the run ending the day before (#549). The window then starts a day earlier,
/// so a run as long as the window doesn't lose a day overnight.
/// [todayOpen] says that [current] is such a run, which today can still join.
///
/// [daysWithFood] switches rest days on (#533): a past day that is not in it
/// uses up a saved rest day, if there is one, and the run goes on without
/// counting that day. A day with food that is off track still breaks the run.
/// Null means off. Everything comes from the days handed in, so food logged
/// late or deleted, an import and a restore all give what they would have
/// given from the start.
StreakStats streakStats(
  Set<DateTime> onTrackDays,
  DateTime windowStart,
  DateTime today, {
  Set<DateTime>? daysWithFood,
}) {
  // Calendar days, not a 24-hour span: across a spring-forward the span is an
  // hour short and `.inDays` would drop today from the window (#1224).
  final total = CalendarDayCalc.daysBetween(windowStart, today);
  final isTodayOpen = !onTrackDays.contains(today);

  var run = 0;
  var longest = 0;
  // The on-track days that saved rest days are made of. Counting towards the
  // next one from every 7th day of the run instead would let food logged late
  // move that day to where all are saved, and so end a run it is part of.
  var restCredit = 0;
  DateTime? lastRestDay;
  for (var i = isTodayOpen && total >= 0 ? -1 : 0; i <= total; i++) {
    final day = DateTime(
      windowStart.year,
      windowStart.month,
      windowStart.day + i,
    );
    if (onTrackDays.contains(day)) {
      run++;
      if (run > longest) longest = run;
      if (daysWithFood != null &&
          restCredit < maxSavedRestDays * streakDaysPerRestDay) {
        restCredit++;
      }
    } else if (i == total) {
      // Today is not over: it neither breaks the run nor uses a rest day.
    } else if (restCredit >= streakDaysPerRestDay &&
        !daysWithFood!.contains(day)) {
      restCredit -= streakDaysPerRestDay;
      lastRestDay = day;
    } else {
      run = 0;
      restCredit = 0;
      lastRestDay = null;
    }
  }

  return (
    current: run,
    longest: longest,
    todayOpen: isTodayOpen && run > 0,
    restDaysSaved: restCredit ~/ streakDaysPerRestDay,
    lastRestDay: lastRestDay,
  );
}

/// The streak over all of a profile's tracked days. Trends and the Android
/// widget both count with it, so they cannot show different numbers.
class StreakHistory {
  final bool restDays;
  final Set<DateTime> _onTrack;
  final Set<DateTime> _withFood;

  /// [restDays] is the profile's setting (#533).
  StreakHistory(Iterable<TrackedDayEntity> days, {required this.restDays})
    : _onTrack = {
        for (final d in days)
          if (d.isOnTrack) _dateOf(d.day),
      },
      _withFood = {
        for (final d in days)
          if (d.hasLoggedFood) _dateOf(d.day),
      };

  static DateTime _dateOf(DateTime day) =>
      DateTime(day.year, day.month, day.day);

  bool isOnTrack(DateTime day) => _onTrack.contains(_dateOf(day));

  /// The streak as it stands on [day], going by the days known now. With
  /// [asOpen], [day] itself does not count even if it is on track already.
  StreakStats on(DateTime day, {bool asOpen = false}) {
    final today = _dateOf(day);
    final first = _onTrack.fold(today, (a, b) => b.isBefore(a) ? b : a);
    return streakStats(
      asOpen ? _onTrack.difference({today}) : _onTrack,
      first,
      today,
      daysWithFood: restDays ? _withFood : null,
    );
  }
}

/// Linear trend through weight [points] (sorted ascending by date), returning
/// the weekly rate of change and, when a [targetKg] is set and the trend moves
/// toward it, a whole-week estimate of when it'll be reached.
///
/// Returns null when there's too little data (fewer than two points) to draw a
/// line. [weeksToTarget] is null when there's no target, the weight is flat, or
/// the trend is moving away from the target (so we don't promise a date the
/// user isn't heading for).
({double ratePerWeek, int? weeksToTarget})? weightProjection(
  List<({DateTime date, double kg})> points,
  double? targetKg,
) {
  if (points.length < 2) return null;

  // One calendar day is one x unit, however many hours it had (#1224).
  final first = points.first.date;
  final xs = [
    for (final p in points)
      CalendarDayCalc.daysBetween(first, p.date).toDouble(),
  ];
  final ys = [for (final p in points) p.kg];
  final n = points.length;
  final meanX = xs.reduce((a, b) => a + b) / n;
  final meanY = ys.reduce((a, b) => a + b) / n;

  var numerator = 0.0;
  var denominator = 0.0;
  for (var i = 0; i < n; i++) {
    numerator += (xs[i] - meanX) * (ys[i] - meanY);
    denominator += (xs[i] - meanX) * (xs[i] - meanX);
  }
  final slopePerDay = denominator == 0 ? 0.0 : numerator / denominator;
  final ratePerWeek = slopePerDay * 7;

  int? weeksToTarget;
  if (targetKg != null && slopePerDay.abs() > 1e-6) {
    final current = ys.last;
    final daysToTarget = (targetKg - current) / slopePerDay;
    // Only project when heading toward the target and within a sane horizon.
    if (daysToTarget > 0 && daysToTarget < 3650) {
      weeksToTarget = (daysToTarget / 7).ceil();
    }
  }

  return (ratePerWeek: ratePerWeek, weeksToTarget: weeksToTarget);
}

/// The y range a chart of [values] spans: a little under the lowest to a
/// little over the highest, so a period's changes fill the chart instead of
/// sitting on top of a bar from zero. Values that are all positive keep the
/// range at or above zero. [minSpan] keeps a flat period from stretching
/// tiny differences across the whole chart.
({double min, double max}) fittedRange(
  Iterable<double> values, {
  double minSpan = 1,
}) {
  if (values.isEmpty) return (min: 0, max: minSpan);
  final lo = values.reduce(math.min), hi = values.reduce(math.max);
  final pad = math.max(hi - lo, minSpan) * 0.15;
  return (min: lo >= 0 && lo - pad < 0 ? 0 : lo - pad, max: hi + pad);
}
