import 'package:equatable/equatable.dart';

/// The calorie targets of chosen weekdays, and whether they are paused
/// (#749).
///
/// The one place that says which target a day has. `CalorieGoalCalc` turns
/// it into the goal.
class KcalScheduleEntity extends Equatable {
  /// In kcal, keyed by ISO weekday (1 = Monday). A weekday without an entry
  /// uses the normal goal.
  final Map<int, int> weekdayTargets;

  /// Whether every day uses the normal goal for now. The targets are kept.
  final bool paused;

  const KcalScheduleEntity({
    this.weekdayTargets = const {},
    this.paused = false,
  });

  /// No day has a target.
  static const none = KcalScheduleEntity();

  /// Whether any day has a target in effect.
  bool get isActive => !paused && weekdayTargets.isNotEmpty;

  /// The target in effect on [day], a day label, or null for the normal
  /// goal.
  int? targetOn(DateTime day) => paused ? null : storedTargetOn(day);

  /// The target set for [day], a day label, also while the schedule is
  /// paused.
  int? storedTargetOn(DateTime day) => weekdayTargets[day.weekday];

  @override
  List<Object?> get props => [weekdayTargets, paused];
}
