part of 'meal_detail_bloc.dart';

/// How a refresh the user asked for ended (#677).
///
/// Compared by identity, so that a listener sees every one: [MealEntity]
/// equality covers only the code and the name, and would call a product
/// whose figures were corrected the same as before. Not const for the same
/// reason, as two equal const objects are one object.
sealed class MealRefreshResult {}

class MealRefreshed extends MealRefreshResult {
  /// The fresh record.
  final MealEntity meal;

  MealRefreshed(this.meal);
}

/// Open Food Facts answered that it has no such product (any more). The old
/// record was kept.
class MealRefreshNotFound extends MealRefreshResult {}

/// The old record was kept.
class MealRefreshFailed extends MealRefreshResult {}

abstract class MealDetailState extends Equatable {
  final String totalQuantityConverted;
  final double totalKcal;
  final double totalCarbs;
  final double totalFat;
  final double totalProtein;

  final String selectedUnit;

  final double dayKcalConsumed;
  final double dayKcalGoal;

  /// Full product record once a thin OFF search result has been hydrated;
  /// null until then. The screen swaps the displayed meal for this when it
  /// arrives so serving options and micronutrients appear.
  final MealEntity? hydratedMeal;

  /// True while the hydration network call is in flight.
  final bool isHydrating;

  /// True while a refresh the user asked for is in flight.
  final bool isRefreshing;

  /// How the last refresh ended; null until one has.
  final MealRefreshResult? refreshResult;

  const MealDetailState({
    required this.totalQuantityConverted,
    this.totalKcal = 0,
    this.totalCarbs = 0,
    this.totalFat = 0,
    this.totalProtein = 0,
    required this.selectedUnit,
    this.dayKcalConsumed = 0,
    this.dayKcalGoal = 0,
    this.hydratedMeal,
    this.isHydrating = false,
    this.isRefreshing = false,
    this.refreshResult,
  });

  @override
  List<Object?> get props => [
        totalQuantityConverted,
        totalKcal,
        totalCarbs,
        totalFat,
        totalProtein,
        selectedUnit,
        dayKcalConsumed,
        dayKcalGoal,
        hydratedMeal,
        isHydrating,
        isRefreshing,
        refreshResult,
      ];

  MealDetailInitial copyWith({
    String? totalQuantityConverted,
    double? totalKcal,
    double? totalCarbs,
    double? totalFat,
    double? totalProtein,
    String? selectedUnit,
    double? dayKcalConsumed,
    double? dayKcalGoal,
    MealEntity? hydratedMeal,
    bool? isHydrating,
    bool? isRefreshing,
    MealRefreshResult? refreshResult,
  }) {
    return MealDetailInitial(
      totalQuantityConverted:
          totalQuantityConverted ?? this.totalQuantityConverted,
      totalKcal: totalKcal ?? this.totalKcal,
      totalCarbs: totalCarbs ?? this.totalCarbs,
      totalFat: totalFat ?? this.totalFat,
      totalProtein: totalProtein ?? this.totalProtein,
      selectedUnit: selectedUnit ?? this.selectedUnit,
      dayKcalConsumed: dayKcalConsumed ?? this.dayKcalConsumed,
      dayKcalGoal: dayKcalGoal ?? this.dayKcalGoal,
      hydratedMeal: hydratedMeal ?? this.hydratedMeal,
      isHydrating: isHydrating ?? this.isHydrating,
      isRefreshing: isRefreshing ?? this.isRefreshing,
      refreshResult: refreshResult ?? this.refreshResult,
    );
  }
}

class MealDetailInitial extends MealDetailState {
  const MealDetailInitial({
    required super.totalQuantityConverted,
    super.totalKcal,
    super.totalCarbs,
    super.totalFat,
    super.totalProtein,
    required super.selectedUnit,
    super.dayKcalConsumed,
    super.dayKcalGoal,
    super.hydratedMeal,
    super.isHydrating,
    super.isRefreshing,
    super.refreshResult,
  });
}
