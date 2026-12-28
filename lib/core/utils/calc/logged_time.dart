/// The clock an entry was logged on, kept across a change of time zone
/// (#1309).
///
/// Hive stores a local `DateTime` as an instant and reads it back in the
/// device's current zone. Every day key — the Diary's listing, the
/// tracked-day row an entry's calories went to, Trends — is taken from
/// those local fields. An entry logged at 22:30 in UTC−3 is 03:30 the
/// next morning once the phone is set to UTC+2, so it moved to the next
/// day while its calories stayed on the row of the day it was logged on.
///
/// Entries now record the UTC offset of the zone they were logged in, and
/// every reader takes the date from the clock in that zone. An entry
/// stays on the calendar day it was logged on, wherever it is read.
///
/// Entries stored before the offset was recorded carry `null` and are
/// read in the current zone, as before: the zone they were logged in is
/// not known. A UTC value is a Diary day label, not a clock reading, and
/// is never shifted.
abstract final class LoggedTime {
  /// The offset to record for an entry stamped [moment]: the current
  /// zone's offset at that instant, or null for a UTC day label.
  static int? offsetOf(DateTime moment) =>
      moment.isUtc ? null : moment.timeZoneOffset.inMinutes;

  /// The moment an entry's ISO-8601 time in a backup names, as Hive hands
  /// one back: local, or UTC for a day label (written with a `Z`).
  static DateTime momentOfText(String text) {
    final moment = DateTime.parse(text);
    return _offsetInText(text) == null ? moment : moment.toLocal();
  }

  /// The offset to record for an entry restored from [text]: the one it
  /// carries, or else the current zone's, as builds up to 2.7.0 wrote the
  /// clock without one. Null for a day label. Without it, a restored entry
  /// would move with the next change of zone (#1309).
  static int? offsetOfText(String text) =>
      _offsetInText(text) ?? offsetOf(DateTime.parse(text));

  /// The time an export writes for an entry: the clock it was logged on,
  /// or a day label with its `Z`. The offset is left out and written beside
  /// it ([exportOffset]), because builds up to 2.7.0 read a time with an
  /// offset as UTC and would list the entry by UTC's date.
  static String exportText(DateTime stored, int? loggedOffsetMinutes) {
    if (stored.isUtc || loggedOffsetMinutes == null) {
      return stored.toIso8601String();
    }
    final clock = wallClock(stored, loggedOffsetMinutes).toIso8601String();
    return clock.substring(0, clock.length - 1); // Without the `Z`.
  }

  /// The offset [exportText]'s clock was read in. An entry with none
  /// recorded is read, and written, in the current zone. Null for a day
  /// label.
  static int? exportOffset(DateTime stored, int? loggedOffsetMinutes) =>
      stored.isUtc ? null : loggedOffsetMinutes ?? offsetOf(stored);

  /// An export's [text] and [offsetMinutes] as one time for [momentOfText]
  /// and [offsetOfText]. [text] alone when it names a zone itself or has no
  /// time of day, or the offset is missing or not one a zone can have.
  static String withOffset(String text, Object? offsetMinutes) {
    if (offsetMinutes is! num || !(offsetMinutes.abs() < 24 * 60)) return text;
    if (!text.contains(':') || DateTime.parse(text).isUtc) return text;
    final minutes = offsetMinutes.toInt();
    String pad(int value) => '$value'.padLeft(2, '0');
    return '${text.trim()}${minutes < 0 ? '-' : '+'}'
        '${pad(minutes.abs() ~/ 60)}:${pad(minutes.abs() % 60)}';
  }

  static final _textOffset = RegExp(r'([+-])(\d\d):?(\d\d)?$');

  static int? _offsetInText(String text) {
    // `DateTime.parse` returns UTC only for a time with a zone. Without this
    // the day of a bare `2026-04-08` would read as an offset.
    if (!DateTime.parse(text).isUtc) return null;
    final match = _textOffset.firstMatch(text.trim());
    if (match == null) return null;
    final minutes =
        int.parse(match.group(2)!) * 60 + int.parse(match.group(3) ?? '0');
    return match.group(1) == '-' ? -minutes : minutes;
  }

  /// [stored]'s wall clock in the zone [loggedOffsetMinutes] was recorded
  /// in, for day keys: a UTC `DateTime` whose fields are that clock, so
  /// no lookup of the current zone is needed. Unchanged when there is no
  /// recorded offset, or [stored] is a UTC day label.
  static DateTime wallClock(DateTime stored, int? loggedOffsetMinutes) {
    if (stored.isUtc || loggedOffsetMinutes == null) return stored;
    return DateTime.fromMicrosecondsSinceEpoch(
      stored.microsecondsSinceEpoch +
          loggedOffsetMinutes * Duration.microsecondsPerMinute,
      isUtc: true,
    );
  }

  /// [stored]'s wall clock in the zone it was logged in, as a local
  /// `DateTime` of the current zone: the same date and time of day the
  /// entry was logged at. This is what entities carry, so the screens,
  /// and everything that groups entries by day, see the logged clock.
  ///
  /// Saved again, it records the current zone's offset, which reads back
  /// to the same wall clock.
  ///
  /// A clock the current zone skips has no local `DateTime`: 02:30 on the
  /// night Berlin springs forward turns into 03:30, which beside a 03:00
  /// boundary is another day. That one is returned as [wallClock] has it.
  static DateTime localWallClock(DateTime stored, int? loggedOffsetMinutes) {
    if (stored.isUtc || loggedOffsetMinutes == null) return stored;
    if (stored.timeZoneOffset.inMinutes == loggedOffsetMinutes) return stored;
    final clock = wallClock(stored, loggedOffsetMinutes);
    final local = DateTime(
      clock.year,
      clock.month,
      clock.day,
      clock.hour,
      clock.minute,
      clock.second,
      clock.millisecond,
      clock.microsecond,
    );
    final skipped = local.hour != clock.hour || local.minute != clock.minute;
    return skipped ? clock : local;
  }
}
