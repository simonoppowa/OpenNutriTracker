import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

/// The full name of the ISO [weekday] (1 = Monday) in the app language, in
/// the form a heading uses.
String weekdayName(BuildContext context, int weekday) => DateFormat(
  'cccc',
  Localizations.localeOf(context).toLanguageTag(),
  // 1 January 2024 was a Monday.
).format(DateTime.utc(2024, 1, weekday));
