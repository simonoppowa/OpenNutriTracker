import 'package:equatable/equatable.dart';
import 'package:opennutritracker/core/utils/day_range.dart';

/// Energy (in kcal) and macros (in grams) of a day, or an average of days.
class PeriodFiguresEntity extends Equatable {
  final double kcal;
  final double carbs;
  final double fat;
  final double protein;

  const PeriodFiguresEntity({
    this.kcal = 0,
    this.carbs = 0,
    this.fat = 0,
    this.protein = 0,
  });

  PeriodFiguresEntity operator +(PeriodFiguresEntity other) =>
      PeriodFiguresEntity(
        kcal: kcal + other.kcal,
        carbs: carbs + other.carbs,
        fat: fat + other.fat,
        protein: protein + other.protein,
      );

  PeriodFiguresEntity operator /(num divisor) => PeriodFiguresEntity(
    kcal: kcal / divisor,
    carbs: carbs / divisor,
    fat: fat / divisor,
    protein: protein / divisor,
  );

  @override
  List<Object?> get props => [kcal, carbs, fat, protein];
}

class PeriodDayEntity extends Equatable {
  final DateTime day;

  /// What was eaten on [day], or null when nothing is logged on it. A day
  /// with only a zero-calorie food is logged, and has figures of zero.
  final PeriodFiguresEntity? eaten;

  /// The calorie goal stored for this very day, or null when it has none.
  final double? kcalGoal;

  const PeriodDayEntity({required this.day, this.eaten, this.kcalGoal});

  @override
  List<Object?> get props => [day, eaten, kcalGoal];
}

/// What was eaten on each day of [range], for the Diary's period summary
/// (#694).
class PeriodSummaryEntity extends Equatable {
  final DayRange range;

  /// Every day of [range], oldest first, whether logged or not.
  final List<PeriodDayEntity> days;

  const PeriodSummaryEntity({required this.range, required this.days});

  Iterable<PeriodFiguresEntity> get loggedFigures =>
      days.map((day) => day.eaten).nonNulls;

  int get loggedDays => loggedFigures.length;

  /// The average of the logged days, or null without one. A day that was
  /// not logged says nothing about what was eaten, so counting it as zero
  /// would make the average look too low.
  PeriodFiguresEntity? get dailyAverage {
    final logged = loggedFigures;
    if (logged.isEmpty) return null;
    return logged.reduce((a, b) => a + b) / logged.length;
  }

  @override
  List<Object?> get props => [range, days];
}
