/// Skips a daylight-saving test in a zone without the transition it needs.
///
/// Null when the local calendar day that starts at [day] has [hours] hours:
/// 25 on an autumn fall-back day, 23 on a spring-forward day. Otherwise the
/// reason, which names the transition as [what].
String? skipUnlessDayHas(DateTime day, int hours, String what) {
  final nextDay = DateTime(day.year, day.month, day.day + 1);
  return nextDay.difference(day).inHours == hours
      ? null
      : 'no $what on $day in zone ${day.timeZoneName}; '
            'run `just test_dst` (TZ=Europe/Berlin)';
}
