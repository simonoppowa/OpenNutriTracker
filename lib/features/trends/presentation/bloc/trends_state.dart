part of 'trends_bloc.dart';

abstract class TrendsState extends Equatable {
  const TrendsState();

  @override
  List<Object?> get props => [];
}

class TrendsInitial extends TrendsState {
  const TrendsInitial();
}

class TrendsLoading extends TrendsState {
  const TrendsLoading();
}

class TrendsLoaded extends TrendsState {
  final int rangeDays; // the selected range chip: 7, 30, 90, or 0 for "All"
  final int windowDays; // effective span the charts plot over (resolved "All")
  final List<TrackedDayEntity> days; // tracked days over the selected window
  final List<TrackedDayEntity> priorWeek; // the 7 days before this week
  final List<WeightLogEntity> weight; // full weight history, windowed in the UI
  // Every tracked day before the window, for the streak card only: a streak
  // does not end where the picked range starts.
  final List<TrackedDayEntity> daysBeforeWindow;
  // #1287: the full history; empty hides the card.
  final List<BodyFatLogEntity> bodyFat;
  final BodyWeightUnit bodyWeightUnit;
  final double? targetWeightKg; // user's #119 target, for the chart reference
  final Map<DateTime, int> waterByDay; // ml logged per calendar day
  final int waterGoalMl;
  // #1306: water amounts follow the food unit preference (ml / fl oz).
  final bool usesImperialFoodUnits;
  // #1507: the days with food logged, by day key. Null when not read.
  final Map<String, LoggedDayEntity>? loggedDays;
  // The configured day start (#139), in minutes after midnight, so the
  // cards' windows end on the same logical today as the bloc's ranges.
  final int dayStartMinutes;
  final List<TrendsChart> chartOrder; // #531
  // #1507: nutrient totals of the days with food logged, by day key. Null
  // when the entries could not be read.
  final Map<String, NutrientDayEntity>? nutrientDays;
  // The nutrients the settings let the chart offer. Empty hides its card.
  final List<TrendsNutrient> nutrients;
  // #1304: empty, which hides the card, without a tracker and while they are
  // switched off.
  final List<CustomTrackerCountsEntity> customTrackers;

  const TrendsLoaded({
    required this.rangeDays,
    required this.windowDays,
    required this.days,
    required this.priorWeek,
    required this.weight,
    this.daysBeforeWindow = const [],
    this.bodyFat = const [],
    required this.bodyWeightUnit,
    required this.targetWeightKg,
    required this.waterByDay,
    required this.waterGoalMl,
    this.usesImperialFoodUnits = false,
    this.loggedDays,
    this.dayStartMinutes = 0,
    this.chartOrder = TrendsChart.values,
    this.nutrientDays,
    this.nutrients = const [],
    this.customTrackers = const [],
  });

  /// The Diary's today, which every window on the page ends on.
  DateTime get logicalToday =>
      DayBoundaryCalc.currentLogicalDayMinutes(dayStartMinutes);

  /// The days the weight and body fat charts plot over. Their readings are
  /// dated by the wall clock, so those charts end on its date, a day past
  /// [logicalToday] until the day starts. "All" reaches back that much
  /// further, or it would drop the first reading.
  int get weightWindowDays => rangeDays == 0
      ? windowDays +
            CalendarDayCalc.daysBetween(
              logicalToday,
              DayBoundaryCalc.currentLogicalDayMinutes(0),
            )
      : windowDays;

  @override
  List<Object?> get props => [
        rangeDays,
        windowDays,
        days,
        priorWeek,
        weight,
        daysBeforeWindow,
        bodyFat,
        bodyWeightUnit,
        targetWeightKg,
        waterByDay,
        waterGoalMl,
        usesImperialFoodUnits,
        loggedDays,
        dayStartMinutes,
        chartOrder,
        nutrientDays,
        nutrients,
        customTrackers,
      ];
}

class TrendsFailed extends TrendsState {
  final String message;

  const TrendsFailed(this.message);

  @override
  List<Object?> get props => [message];
}
