part of 'custom_meals_bloc.dart';

abstract class CustomMealsState {}

class CustomMealsInitial extends CustomMealsState {}

class CustomMealsLoadingState extends CustomMealsState {}

class CustomMealsLoadedState extends CustomMealsState {
  final List<MealEntity> meals;

  CustomMealsLoadedState({required this.meals});
}

class CustomMealsFailedState extends CustomMealsState {}

/// Emitted when a delete or merge failed, so the UI can say so over the
/// list, which still holds the meal to try again with. Extends
/// [CustomMealsLoadedState] for the same reason as [CustomMealsMergedState].
class CustomMealsChangeFailedState extends CustomMealsLoadedState {
  CustomMealsChangeFailedState({required super.meals});
}

/// Emitted after a successful merge so the UI can surface a snackbar
/// referencing the survivor and the count of rewritten diary entries.
/// Extends [CustomMealsLoadedState] so existing list-rendering code keeps
/// working without a new branch in the BlocBuilder.
class CustomMealsMergedState extends CustomMealsLoadedState {
  final int rewrittenIntakeCount;
  final String winnerDisplayName;

  CustomMealsMergedState({
    required super.meals,
    required this.rewrittenIntakeCount,
    required this.winnerDisplayName,
  });
}

/// Emitted after a bulk delete that could not remove every meal. [meals]
/// still holds the ones that are left. Extends [CustomMealsLoadedState] for
/// the same reason as [CustomMealsMergedState].
class CustomMealsPartlyDeletedState extends CustomMealsLoadedState {
  final int deletedCount;
  final int selectedCount;

  CustomMealsPartlyDeletedState({
    required super.meals,
    required this.deletedCount,
    required this.selectedCount,
  });
}
