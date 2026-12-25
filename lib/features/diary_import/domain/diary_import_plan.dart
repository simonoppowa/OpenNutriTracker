import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/features/diary_import/domain/mfp_nutrition_file.dart';

/// What an import of a file would do to the diary as it is now.
class DiaryImportPlan {
  /// The entries of days with nothing logged yet, by day key.
  final Map<String, List<MfpMealEntry>> newDays;

  /// The missing entries of days that hold only entries of this same file,
  /// by day key: an import was interrupted there, or an entry was deleted
  /// since. The app cannot tell which, so the user decides.
  final Map<String, List<MfpMealEntry>> incompleteDays;

  /// Days left as they are because something is logged on them.
  final int skippedDays;

  const DiaryImportPlan({
    required this.newDays,
    required this.incompleteDays,
    required this.skippedDays,
  });

  /// [entries] by the key of their day.
  static Map<String, List<MfpMealEntry>> byDay(List<MfpMealEntry> entries) {
    final days = <String, List<MfpMealEntry>>{};
    for (final entry in entries) {
      days.putIfAbsent(entry.day.toParsedDay(), () => []).add(entry);
    }
    return days;
  }

  /// Sorts the days of [entries] by what [loggedIds] holds: the ids of the
  /// entries already in the diary, by day key.
  factory DiaryImportPlan.of(
    List<MfpMealEntry> entries,
    Map<String, Set<String>> loggedIds,
  ) {
    final newDays = <String, List<MfpMealEntry>>{};
    final incompleteDays = <String, List<MfpMealEntry>>{};
    var skippedDays = 0;
    for (final MapEntry(key: day, value: ofDay) in byDay(entries).entries) {
      final logged = loggedIds[day] ?? const <String>{};
      if (logged.isEmpty) {
        newDays[day] = ofDay;
        continue;
      }
      final missing = [
        for (final entry in ofDay)
          if (!logged.contains(entry.id)) entry,
      ];
      final onlyFromThisFile = ofDay.length - missing.length == logged.length;
      if (missing.isNotEmpty && onlyFromThisFile) {
        incompleteDays[day] = missing;
      } else {
        skippedDays++;
      }
    }
    return DiaryImportPlan(
      newDays: newDays,
      incompleteDays: incompleteDays,
      skippedDays: skippedDays,
    );
  }

  /// The days to write, oldest first.
  List<MapEntry<String, List<MfpMealEntry>>> daysToWrite({
    required bool completeDays,
  }) =>
      [...newDays.entries, if (completeDays) ...incompleteDays.entries]
        ..sort((a, b) => a.key.compareTo(b.key));
}
