import 'package:opennutritracker/generated/l10n.dart';

/// [minutes] as whole minutes with the unit, e.g. "30 min". Anything between
/// 0 and one minute reads "<1 min", since "0 min" would say there was none.
String formatMinutes(S s, double minutes) {
  final value = minutes > 0 && minutes < 1 ? '<1' : '${minutes.toInt()}';
  return '$value ${s.minuteShortLabel}';
}
