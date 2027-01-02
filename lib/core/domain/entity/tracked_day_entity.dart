import 'package:equatable/equatable.dart';
import 'package:flutter/material.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/domain/entity/nutrient_goal_keys.dart';
import 'package:opennutritracker/core/domain/entity/user_weight_goal_entity.dart';

class TrackedDayEntity extends Equatable {
  static const maxKcalDifferenceOverGoal = 500;
  static const maxKcalDifferenceUnderGoal = 1000;

  static const defaultKcalLimits = (
    over: maxKcalDifferenceOverGoal,
    under: maxKcalDifferenceUnderGoal,
  );

  /// The same two limits mirrored for a day tracked under "gain weight"
  /// (#548). By default that goal adds 500 kcal to the calorie goal, so a day
  /// 500 under has no surplus left, just as a day 500 over has no deficit left
  /// when losing weight.
  static const gainWeightKcalLimits = (
    over: maxKcalDifferenceUnderGoal,
    under: maxKcalDifferenceOverGoal,
  );

  final DateTime day;
  final double calorieGoal;
  final double caloriesTracked;
  final double? carbsGoal;
  final double? carbsTracked;
  final double? fatGoal;
  final double? fatTracked;
  final double? proteinGoal;
  final double? proteinTracked;

  // #173: user-set per-nutrient targets. Null means "fall back to the
  // default reference"; non-null means the user has set their own goal
  // in Settings → Calculations.
  //
  // Unit convention (mirrors TrackedDayDBO):
  //   fibreGoal, satFatGoal, sugarsGoal               — grams
  //   sodiumGoal, calciumGoal, ironGoal,
  //   potassiumGoal, magnesiumGoal, vitaminB12Goal    — milligrams
  //   vitaminDGoal                                    — micrograms
  final double? fibreGoal;
  final double? satFatGoal;
  final double? sugarsGoal;
  // Follow-up to #173: the remaining seven panel nutrients. The three
  // D / B12 / Mg fields are wired here too even though their panel rows
  // only land when #160's expansion follow-up rebases through.
  final double? sodiumGoal;
  final double? calciumGoal;
  final double? ironGoal;
  final double? potassiumGoal;
  final double? vitaminDGoal;
  final double? vitaminB12Goal;
  final double? magnesiumGoal;

  /// Whether the macro goals were set in grams (#642); see [TrackedDayDBO].
  final bool? macroGoalsInGrams;

  /// The weight goal the day was tracked under. Null on days from before it
  /// was stored; those keep the limits they were always rated by.
  final UserWeightGoalEntity? weightGoal;

  const TrackedDayEntity({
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
  });

  factory TrackedDayEntity.fromTrackedDayDBO(TrackedDayDBO trackedDayDBO) {
    // A running total that took in a NaN nutriment stays NaN on disk (#1254)
    // until `ensureTrackedDayTotalsFinite` rebuilds it on the next profile
    // open. NaN.toInt() throws in the Trends and Diary cards, so meanwhile a
    // non-finite total reads as nothing tracked rather than taking the card
    // down.
    double? finite(double? value) =>
        value != null && value.isFinite ? value : null;
    return TrackedDayEntity(
      day: trackedDayDBO.calendarDay,
      calorieGoal: trackedDayDBO.calorieGoal,
      caloriesTracked: finite(trackedDayDBO.caloriesTracked) ?? 0,
      carbsGoal: trackedDayDBO.carbsGoal,
      carbsTracked: finite(trackedDayDBO.carbsTracked),
      fatGoal: trackedDayDBO.fatGoal,
      fatTracked: finite(trackedDayDBO.fatTracked),
      proteinGoal: trackedDayDBO.proteinGoal,
      proteinTracked: finite(trackedDayDBO.proteinTracked),
      fibreGoal: trackedDayDBO.fibreGoal,
      satFatGoal: trackedDayDBO.satFatGoal,
      sugarsGoal: trackedDayDBO.sugarsGoal,
      sodiumGoal: trackedDayDBO.sodiumGoal,
      calciumGoal: trackedDayDBO.calciumGoal,
      ironGoal: trackedDayDBO.ironGoal,
      potassiumGoal: trackedDayDBO.potassiumGoal,
      vitaminDGoal: trackedDayDBO.vitaminDGoal,
      vitaminB12Goal: trackedDayDBO.vitaminB12Goal,
      magnesiumGoal: trackedDayDBO.magnesiumGoal,
      macroGoalsInGrams: trackedDayDBO.macroGoalsInGrams,
      weightGoal: trackedDayDBO.weightGoal == null
          ? null
          : UserWeightGoalEntity.fromUserWeightGoalDBO(
              trackedDayDBO.weightGoal!,
            ),
    );
  }

  /// The day's own nutrient goals, keyed by [NutrientGoalKeys]: only those
  /// it has, and only valid amounts (#1316).
  Map<String, double> get nutrientGoals => NutrientGoalKeys.sanitise({
    NutrientGoalKeys.fibre: ?fibreGoal,
    NutrientGoalKeys.satFat: ?satFatGoal,
    NutrientGoalKeys.sugars: ?sugarsGoal,
    NutrientGoalKeys.sodium: ?sodiumGoal,
    NutrientGoalKeys.calcium: ?calciumGoal,
    NutrientGoalKeys.iron: ?ironGoal,
    NutrientGoalKeys.potassium: ?potassiumGoal,
    NutrientGoalKeys.vitaminD: ?vitaminDGoal,
    NutrientGoalKeys.vitaminB12: ?vitaminB12Goal,
    NutrientGoalKeys.magnesium: ?magnesiumGoal,
  });

  /// True when the day counts anything eaten. A row can count nothing: its
  /// entries were deleted, a day-boundary move listed them on another day
  /// (the row stays for its goals, #1440), or it holds only an activity.
  bool get hasConsumed =>
      caloriesTracked != 0 ||
      (carbsTracked ?? 0) != 0 ||
      (fatTracked ?? 0) != 0 ||
      (proteinTracked ?? 0) != 0;

  /// False for a day imported from another app or beside such a day (#1641):
  /// what its goal was is not known, so it is shown without one and not
  /// rated.
  bool get hasGoal => calorieGoal > 0;

  /// Whether the day counts towards the streak: it ends within [kcalLimits]
  /// of its goal, by calories that were logged. With a goal below the lower
  /// limit a day without any is within the limits too, but logged nothing,
  /// and a day without a goal is never on track.
  /// For code without a BuildContext (#533).
  bool get isOnTrack =>
      hasGoal && isWithinKcalLimits && caloriesTracked > _maxKcalResidue;

  /// The rule behind the rating colours below. True for an empty day whose
  /// goal is below the lower limit, so it does not say that the day counts.
  bool get isWithinKcalLimits =>
      _hasExceededMaxKcalDifferenceGoal(calorieGoal, caloriesTracked);

  /// [hasConsumed] without what deleting a day's last entry leaves behind.
  /// A day without food can be a rest day of the streak (#533). It goes by
  /// the totals, so a day with nothing but water or black coffee has none.
  bool get hasLoggedFood => [
    caloriesTracked,
    carbsTracked ?? 0,
    fatTracked ?? 0,
    proteinTracked ?? 0,
  ].any((amount) => amount.abs() > _maxKcalResidue);

  // Deleting a day's last entry can leave its total just off zero.
  static const _maxKcalResidue = 1e-6;

  // TODO: make enum class for rating
  Color getCalendarDayRatingColor(BuildContext context) {
    if (!hasGoal) return Theme.of(context).colorScheme.outline;
    if (_hasExceededMaxKcalDifferenceGoal(calorieGoal, caloriesTracked)) {
      return Theme.of(context).colorScheme.primary;
    } else {
      return Theme.of(context).colorScheme.error;
    }
  }

  Color getRatingDayTextColor(BuildContext context) {
    if (!hasGoal) return Theme.of(context).colorScheme.onSurface;
    if (_hasExceededMaxKcalDifferenceGoal(calorieGoal, caloriesTracked)) {
      return Theme.of(context).colorScheme.onSecondaryContainer;
    } else {
      return Theme.of(context).colorScheme.onErrorContainer;
    }
  }

  Color getRatingDayTextBackgroundColor(BuildContext context) {
    if (!hasGoal) return Theme.of(context).colorScheme.surfaceContainerHighest;
    if (_hasExceededMaxKcalDifferenceGoal(calorieGoal, caloriesTracked)) {
      return Theme.of(context).colorScheme.secondaryContainer;
    } else {
      return Theme.of(context).colorScheme.errorContainer;
    }
  }

  /// How far this day may end over or under its calorie goal. The rating
  /// below reads them here, and so does the text that explains it (#1689).
  ({int over, int under}) get kcalLimits =>
      weightGoal == UserWeightGoalEntity.gainWeight
      ? gainWeightKcalLimits
      : defaultKcalLimits;

  bool _hasExceededMaxKcalDifferenceGoal(double calorieGoal, caloriesTracked) {
    double difference = calorieGoal - caloriesTracked;

    if (calorieGoal < caloriesTracked) {
      return difference.abs() < kcalLimits.over;
    } else {
      return difference < kcalLimits.under;
    }
  }

  @override
  List<Object?> get props => [
    day,
    calorieGoal,
    caloriesTracked,
    carbsGoal,
    carbsTracked,
    fatGoal,
    fatTracked,
    proteinGoal,
    proteinTracked,
    fibreGoal,
    satFatGoal,
    sugarsGoal,
    sodiumGoal,
    calciumGoal,
    ironGoal,
    potassiumGoal,
    vitaminDGoal,
    vitaminB12Goal,
    magnesiumGoal,
    macroGoalsInGrams,
    weightGoal,
  ];
}
