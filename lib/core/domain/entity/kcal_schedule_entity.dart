import 'package:equatable/equatable.dart';
import 'package:opennutritracker/core/utils/extensions.dart';

/// The calorie targets of chosen weekdays and single dates, and whether they
/// are paused (#749).
///
/// The one place that says which target a day has. `CalorieGoalCalc` turns
/// it into the goal.
class KcalScheduleEntity extends Equatable {
  /// In kcal, keyed by ISO weekday (1 = Monday). A weekday without an entry
  /// uses the normal goal.
  final Map<int, int> weekdayTargets;

  /// The exceptions for single dates, in kcal, keyed by `yyyy-MM-dd`. One
  /// goes before the target of its weekday; null means the normal goal.
  final Map<String, int?> dateTargets;

  /// Whether every day uses the normal goal for now. The targets are kept.
  final bool paused;

  const KcalScheduleEntity({
    this.weekdayTargets = const {},
    this.dateTargets = const {},
    this.paused = false,
  });

  /// No day has a target.
  static const none = KcalScheduleEntity();

  /// Whether any target is set, also while the schedule is paused.
  bool get hasTargets => weekdayTargets.isNotEmpty || dateTargets.isNotEmpty;

  /// Whether any day can have a target in effect.
  bool get isActive => !paused && hasTargets;

  /// The target in effect on [day], a day label, or null for the normal
  /// goal.
  int? targetOn(DateTime day) => paused ? null : storedTargetOn(day);

  /// The target set for [day], a day label, also while the schedule is
  /// paused.
  int? storedTargetOn(DateTime day) => isException(day)
      ? dateTargets[day.toParsedDay()]
      : weekdayTargets[day.weekday];

  /// Whether [day], a day label, has an exception of its own.
  bool isException(DateTime day) =>
      dateTargets.isNotEmpty && dateTargets.containsKey(day.toParsedDay());

  @override
  List<Object?> get props => [weekdayTargets, dateTargets, paused];
}
