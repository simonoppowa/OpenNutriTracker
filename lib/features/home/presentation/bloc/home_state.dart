part of 'home_bloc.dart';

abstract class HomeState extends Equatable {
  const HomeState();
}

class HomeInitial extends HomeState {
  @override
  List<Object> get props => [];
}

class HomeLoadingState extends HomeState {
  @override
  List<Object?> get props => [];
}

/// The data could not be read. Nothing from an earlier load is kept.
class HomeFailedState extends HomeState {
  @override
  List<Object?> get props => [];
}

class HomeLoadedState extends HomeState {
  final bool showDisclaimerDialog;
  final double totalKcalDaily;
  // #749: the ISO weekday whose own target today's goal is, or null on a
  // day with the normal goal or a target for its date.
  final int? kcalTargetWeekday;
  // #749: whether today's goal is a target set for this date only.
  final bool isKcalTargetForDate;
  final double totalKcalLeft;
  final double totalKcalSupplied;
  final double totalKcalBurned;
  final double totalCarbsIntake;
  final double totalFatsIntake;
  final double totalProteinsIntake;
  final double totalCarbsGoal;
  final double totalFatsGoal;
  final double totalProteinsGoal;
  final List<UserActivityEntity> userActivityList;
  final List<IntakeEntity> breakfastIntakeList;
  final List<IntakeEntity> lunchIntakeList;
  final List<IntakeEntity> dinnerIntakeList;
  final List<IntakeEntity> snackIntakeList;
  // #1562: the meals the user added in Settings, and any other extra meal
  // with entries today. Empty for everyone who has neither.
  final List<ExtraMealSection> extraMeals;
  // Food serving units (g/oz). Sourced from the food-units preference.
  final bool usesImperialUnits;
  // Body weight unit (kg/lb/st) for the home weight chip, independent of food.
  final BodyWeightUnit bodyWeightUnit;
  final bool showActivityTracking; // #277
  final bool showMealMacros;
  final double userWeightKg;
  // #150: recommended kcal target for each meal section, derived from the
  // daily goal and the share configured under Settings → Calculations.
  final double breakfastKcalTarget;
  final double lunchKcalTarget;
  final double dinnerKcalTarget;
  final double snackKcalTarget;
  // #150 follow-up: per-meal share percentages. A 0% share signals that the
  // user has explicitly opted out of seeing that meal section (e.g. OMAD has
  // 0% snack), so the section is hidden while empty rather than showing an
  // empty header with a 0-kcal target (one with intakes still shows, #1305).
  final int breakfastSharePct;
  final int lunchSharePct;
  final int dinnerSharePct;
  final int snackSharePct;
  final UserGenderEntity userGender;
  final CaloriesProfileEntity? userCaloriesProfile;
  // #32: hydration totals for the home chip. waterMlToday is summed across
  // every entry that falls within the configured logical day; waterGoalMl
  // is the user-configurable target (Settings → Calculations).
  final int waterMlToday;
  final int waterGoalMl;
  final List<WaterIntakeEntity> waterIntakes;

  const HomeLoadedState({
    required this.showDisclaimerDialog,
    required this.totalKcalDaily,
    required this.totalKcalLeft,
    required this.totalKcalSupplied,
    required this.totalKcalBurned,
    required this.totalCarbsIntake,
    required this.totalFatsIntake,
    required this.totalProteinsIntake,
    required this.totalCarbsGoal,
    required this.totalFatsGoal,
    required this.totalProteinsGoal,
    required this.userActivityList,
    required this.breakfastIntakeList,
    required this.lunchIntakeList,
    required this.dinnerIntakeList,
    required this.snackIntakeList,
    required this.usesImperialUnits,
    required this.bodyWeightUnit,
    required this.userWeightKg,
    required this.breakfastKcalTarget,
    required this.lunchKcalTarget,
    required this.dinnerKcalTarget,
    required this.snackKcalTarget,
    required this.breakfastSharePct,
    required this.lunchSharePct,
    required this.dinnerSharePct,
    required this.snackSharePct,
    required this.userGender,
    required this.userCaloriesProfile,
    required this.waterMlToday,
    required this.waterGoalMl,
    required this.waterIntakes,
    this.kcalTargetWeekday,
    this.isKcalTargetForDate = false,
    this.showActivityTracking = true,
    this.showMealMacros = true,
    this.extraMeals = const [],
  });

  @override
  List<Object?> get props => [
    breakfastIntakeList,
    lunchIntakeList,
    dinnerIntakeList,
    snackIntakeList,
    extraMeals,
    usesImperialUnits,
    bodyWeightUnit,
    userWeightKg,
    totalKcalDaily,
    kcalTargetWeekday,
    isKcalTargetForDate,
    waterMlToday,
    waterGoalMl,
    waterIntakes,
    showActivityTracking,
    // Without these, a load that differs only in its targets is dropped.
    breakfastKcalTarget,
    lunchKcalTarget,
    dinnerKcalTarget,
    snackKcalTarget,
  ];
}
