import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:json_annotation/json_annotation.dart';
import 'package:opennutritracker/core/data/dbo/user_weight_goal_dbo.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';

part 'tracked_day_dbo.g.dart';

@HiveType(typeId: 9)
@JsonSerializable()
class TrackedDayDBO extends HiveObject {
  @HiveField(0)
  DateTime day;
  @HiveField(1)
  double calorieGoal;
  @HiveField(2)
  double caloriesTracked;
  @HiveField(3)
  double? carbsGoal;
  @HiveField(4)
  double? carbsTracked;
  @HiveField(5)
  double? fatGoal;
  @HiveField(6)
  double? fatTracked;
  @HiveField(7)
  double? proteinGoal;
  @HiveField(8)
  double? proteinTracked;

  // #173: user-configurable per-nutrient goals. Null means "use the
  // default reference value"; a non-null value means the user has set
  // their own target via Settings → Calculations.
  //
  // Unit convention (preserved across DBO / Entity / panel):
  //   fibreGoal, satFatGoal, sugarsGoal               — grams
  //   sodiumGoal, calciumGoal, ironGoal,
  //   potassiumGoal, magnesiumGoal, vitaminB12Goal    — milligrams
  //   vitaminDGoal                                    — micrograms
  // The diary panel renders each row in its own native unit, so storing
  // the goal in the same unit avoids any conversion math at read time.
  @HiveField(9)
  double? fibreGoal;
  @HiveField(10)
  double? satFatGoal;
  @HiveField(11)
  double? sugarsGoal;

  // Follow-up to #173: extend planning to the rest of the panel's
  // nutrients so every row the user sees can carry a personal target.
  // The three D / B12 / Mg fields are accepted on this branch but will
  // only render once #160's expansion follow-up rebases through and
  // adds those panel rows.
  @HiveField(12)
  double? sodiumGoal;
  @HiveField(13)
  double? calciumGoal;
  @HiveField(14)
  double? ironGoal;
  @HiveField(15)
  double? potassiumGoal;
  @HiveField(16)
  double? vitaminDGoal;
  @HiveField(17)
  double? vitaminB12Goal;
  @HiveField(18)
  double? magnesiumGoal;

  // #642: whether the three macro goals above were set in grams, so the
  // day's activities are not in them. Kept per row because the setting can
  // change after the row was written. Null on rows from before gram goals
  // existed, which all hold the percentage split.
  @HiveField(19)
  bool? macroGoalsInGrams;
  // #548: the weight goal this day's calorie goal was set under, which
  // decides how far over or under that goal the day may end. Null on days
  // written before the field existed. Field 19 is skipped: PR #1555 uses it.
  @HiveField(20)
  @JsonKey(unknownEnumValue: JsonKey.nullForUndefinedEnumValue)
  UserWeightGoalDBO? weightGoal;
  // #1756: true when the calorie goal above was made from the day's active
  // energy. The day's workouts are part of that energy, so logging, editing
  // or deleting an activity must not change the goals. Null on every other
  // row, and on those from before the field existed.
  @HiveField(21)
  bool? goalFromActiveEnergy;

  TrackedDayDBO({
    required this.day,
    required this.calorieGoal,
    required this.caloriesTracked,
    this.carbsGoal,
    this.carbsTracked,
    this.fatGoal,
    this.fatTracked,
    this.proteinGoal,
    this.proteinTracked,
    this.fibreGoal,
    this.satFatGoal,
    this.sugarsGoal,
    this.sodiumGoal,
    this.calciumGoal,
    this.ironGoal,
    this.potassiumGoal,
    this.vitaminDGoal,
    this.vitaminB12Goal,
    this.magnesiumGoal,
    this.macroGoalsInGrams,
    this.weightGoal,
    this.goalFromActiveEnergy,
  });

  /// The calendar day this row holds (#1309): [day], unless its date in
  /// the current time zone is not the row's key.
  ///
  /// Every writer keys a row by its day's `yyyy-MM-dd`. [day] itself is
  /// stored as an instant, so a local midnight written in one zone is
  /// the evening before in a zone further west, and its date there names
  /// the neighbouring row. The key, parsed to a local midnight, is the
  /// day the row was written for. A row outside a box has no key and
  /// keeps [day].
  DateTime get calendarDay {
    final rowKey = key;
    if (rowKey is! String) return day;
    String pad(int value, int width) => '$value'.padLeft(width, '0');
    final dayKey =
        '${pad(day.year, 4)}-${pad(day.month, 2)}-${pad(day.day, 2)}';
    if (dayKey == rowKey) return day;
    return DateTime.tryParse(rowKey) ?? day;
  }

  factory TrackedDayDBO.fromTrackedDayEntity(TrackedDayEntity entity) {
    return TrackedDayDBO(
      day: entity.day,
      calorieGoal: entity.calorieGoal,
      caloriesTracked: entity.caloriesTracked,
      carbsGoal: entity.carbsGoal,
      carbsTracked: entity.carbsTracked,
      fatGoal: entity.fatGoal,
      fatTracked: entity.fatTracked,
      proteinGoal: entity.proteinGoal,
      proteinTracked: entity.proteinTracked,
      fibreGoal: entity.fibreGoal,
      satFatGoal: entity.satFatGoal,
      sugarsGoal: entity.sugarsGoal,
      sodiumGoal: entity.sodiumGoal,
      calciumGoal: entity.calciumGoal,
      ironGoal: entity.ironGoal,
      potassiumGoal: entity.potassiumGoal,
      vitaminDGoal: entity.vitaminDGoal,
      vitaminB12Goal: entity.vitaminB12Goal,
      magnesiumGoal: entity.magnesiumGoal,
      macroGoalsInGrams: entity.macroGoalsInGrams,
      weightGoal: entity.weightGoal == null
          ? null
          : UserWeightGoalDBO.fromUserWeightGoalEntity(entity.weightGoal!),
      goalFromActiveEnergy: entity.goalFromActiveEnergy,
    );
  }

  factory TrackedDayDBO.fromJson(Map<String, dynamic> json) =>
      _$TrackedDayDBOFromJson(json);

  Map<String, dynamic> toJson() =>
      _$TrackedDayDBOToJson(this)..['day'] = calendarDay.toIso8601String();
}

/// A row whose [TrackedDayDBO.calorieGoal] is 0 has no goal: its day was
/// imported from another app, or got its row beside such a day, and nobody
/// knows what its goal was (#1641).
/// The macro goals of such a row are null. Nothing may turn the 0 into a
/// goal, or the day would be rated against a number nobody set.
extension TrackedDayGoalPresence on TrackedDayDBO {
  bool get hasNoGoal => calorieGoal == 0;

  /// Whether the day's goals include the energy of its activities, and so
  /// move when one is added, changed or taken away. A day without a goal
  /// stays without one. One whose goal came from active energy has its
  /// workouts in it already (#1756).
  bool get goalMovesWithActivities =>
      !hasNoGoal && goalFromActiveEnergy != true;
}
