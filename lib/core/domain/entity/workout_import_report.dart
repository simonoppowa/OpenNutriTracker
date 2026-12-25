/// What one workout import did with everything the health store returned.
///
/// Counts only, never a workout's type, time or energy. Every workout found
/// is in exactly one of the counts, so nothing is left out without a reason
/// the user can be shown (#1638).
class WorkoutImportReport {
  /// Whether the run got to the end. False when import is switched off or the
  /// profile changed mid-run: the counts then say nothing about the workouts
  /// that were not looked at.
  final bool completed;

  /// Start of the window that was read. Set whenever [completed] is true.
  final DateTime? from;

  final int imported;

  /// Skipped because an activity on file came from the same record.
  final int alreadyImported;

  /// Skipped because the user deleted the imported activity earlier.
  final int deletedEarlier;

  /// Skipped because no energy could be matched to the workout.
  final int withoutEnergy;

  /// Skipped because the workout ends when it starts, or before.
  final int withoutDuration;

  const WorkoutImportReport({
    required this.completed,
    this.from,
    this.imported = 0,
    this.alreadyImported = 0,
    this.deletedEarlier = 0,
    this.withoutEnergy = 0,
    this.withoutDuration = 0,
  });

  int get found =>
      imported +
      alreadyImported +
      deletedEarlier +
      withoutEnergy +
      withoutDuration;

  /// Whether the store held workouts that are neither in the diary nor
  /// deleted by the user. "No new workouts" would be untrue for them.
  bool get hasUnusableWorkouts => withoutEnergy + withoutDuration > 0;
}
