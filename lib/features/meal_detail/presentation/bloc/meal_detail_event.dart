part of 'meal_detail_bloc.dart';

abstract class MealDetailEvent extends Equatable {
  const MealDetailEvent();
}

class UpdateKcalEvent extends MealDetailEvent {
  final MealEntity meal;
  final double? totalCarbs;
  final double? totalFat;
  final double? totalProtein;
  final String? totalQuantity;
  final String? selectedUnit;

  const UpdateKcalEvent({
    required this.meal,
    this.totalCarbs,
    this.totalFat,
    this.totalProtein,
    this.totalQuantity,
    this.selectedUnit,
  });

  @override
  List<Object?> get props => [
        meal,
        totalCarbs,
        totalFat,
        totalProtein,
        totalQuantity,
        selectedUnit,
      ];
}

class LoadDailyTotalsEvent extends MealDetailEvent {
  final DateTime day;

  const LoadDailyTotalsEvent(this.day);

  @override
  List<Object?> get props => [day];
}

/// Fetch the full product record for a thin Open Food Facts search result so
/// the detail view can show serving options and micronutrients. A no-op for
/// non-OFF meals, already-detailed meals, or meals without a code.
class HydrateMealEvent extends MealDetailEvent {
  final MealEntity meal;

  const HydrateMealEvent(this.meal);

  @override
  List<Object?> get props => [meal];
}

/// The user asked for the product again from Open Food Facts (#677), to see a
/// correction made there. A no-op for a meal without
/// [MealEntity.hasOffBarcode], and while an earlier refresh is still running.
class RefreshMealEvent extends MealDetailEvent {
  final MealEntity meal;

  const RefreshMealEvent(this.meal);

  @override
  List<Object?> get props => [meal];
}
