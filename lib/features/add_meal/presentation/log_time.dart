import 'package:flutter/foundation.dart';

/// When the food being added was eaten: the `dateTime` every entry of one
/// visit to the add-food screen is logged with.
///
/// Owned by that screen and handed, like its `LogTray`, to every screen it
/// opens — meal detail, the scanner, quick add, the review screen — so a
/// date or time picked on any of them is the one the others show and log
/// with. A food added to the "To log" list is written when the list is,
/// with whatever this holds then.
///
/// The value is an entry's `dateTime` as the rest of the app reads it: a
/// moment, or a bare midnight for a day without a time of day (see
/// `DayBoundaryCalc.isDayLabel`).
class LogTime extends ValueNotifier<DateTime> {
  LogTime(super.value);
}
