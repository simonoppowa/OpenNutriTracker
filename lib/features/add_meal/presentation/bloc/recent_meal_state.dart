part of 'recent_meal_bloc.dart';

abstract class RecentMealState extends Equatable {
  const RecentMealState();
}

class RecentMealInitial extends RecentMealState {
  @override
  List<Object> get props => [];
}

class RecentMealLoadingState extends RecentMealState {
  @override
  List<Object?> get props => [];
}

class RecentMealLoadedState extends RecentMealState {
  final List<MealEntity> recentMeals;
  final bool usesImperialUnits;

  /// Whether there is nothing to filter at all, as opposed to a query that
  /// matches none of the foods there are (#576).
  final bool historyIsEmpty;

  const RecentMealLoadedState({
    required this.recentMeals,
    this.usesImperialUnits = false,
    this.historyIsEmpty = false,
  });

  @override
  List<Object?> get props => [recentMeals, usesImperialUnits, historyIsEmpty];
}

class RecentMealFailedState extends RecentMealState {
  @override
  List<Object?> get props => [];
}
