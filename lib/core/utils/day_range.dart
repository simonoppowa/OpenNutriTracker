import 'package:equatable/equatable.dart';
import 'package:opennutritracker/core/utils/calc/calendar_day_calc.dart';
import 'package:opennutritracker/core/utils/extensions.dart';

/// A run of diary days, [start] and [end] included.
///
/// Both ends are day labels, not moments: only the calendar date counts.
/// They are kept at UTC midnight, where every day is 24 hours long, so
/// stepping through the days cannot skip or repeat one at a clock change.
class DayRange extends Equatable {
  final DateTime start;
  final DateTime end;

  DayRange._(this.start, this.end);

  /// The days from [a] to [b], in either order.
  factory DayRange(DateTime a, DateTime b) {
    final first = DateTime.utc(a.year, a.month, a.day);
    final last = DateTime.utc(b.year, b.month, b.day);
    return last.isBefore(first)
        ? DayRange._(last, first)
        : DayRange._(first, last);
  }

  /// The [length] days that end on [lastDay].
  factory DayRange.endingOn(DateTime lastDay, int length) => DayRange(
    DateTime.utc(lastDay.year, lastDay.month, lastDay.day - (length - 1)),
    lastDay,
  );

  int get length => CalendarDayCalc.daysBetween(start, end) + 1;

  Iterable<DateTime> get days => Iterable.generate(
    length,
    (i) => DateTime.utc(start.year, start.month, start.day + i),
  );

  late final String startKey = start.toParsedDay();

  late final String endKey = end.toParsedDay();

  /// Whether the day with the `yyyy-MM-dd` key [dayKey] is in the range.
  /// Keys in that form sort like the days they name.
  bool containsKey(String dayKey) =>
      dayKey.compareTo(startKey) >= 0 && dayKey.compareTo(endKey) <= 0;

  @override
  List<Object?> get props => [start, end];
}
