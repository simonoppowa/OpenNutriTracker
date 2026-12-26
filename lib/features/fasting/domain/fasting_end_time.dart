/// Clock arithmetic for setting a fast by the time it ends (#1286).
class FastingEndTime {
  /// The next moment after [now] at which the clock reads [hour]:[minute].
  ///
  /// A time that is not later than [now] means tomorrow. The day is built
  /// from calendar fields rather than by adding 24 hours, so the clock time
  /// holds across a daylight-saving change. In the hour that the clocks repeat
  /// in autumn, a time that has passed once still comes again.
  static DateTime next(DateTime now, int hour, int minute) {
    final today = DateTime(now.year, now.month, now.day, hour, minute);
    if (today.isAfter(now)) return today;
    final again = today.add(const Duration(hours: 1));
    if (again.hour == today.hour && again.isAfter(now)) return again;
    return DateTime(now.year, now.month, now.day + 1, hour, minute);
  }

  /// Minutes from [now] to [end], or 0 once [end] is reached.
  ///
  /// A started minute counts as a whole one: a fast is stored in whole
  /// minutes, and it should not finish before the time the user chose.
  static int minutesUntil(DateTime end, {required DateTime now}) {
    final left = end.difference(now);
    if (left <= Duration.zero) return 0;
    return (left.inMicroseconds / Duration.microsecondsPerMinute).ceil();
  }
}
