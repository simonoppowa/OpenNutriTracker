import 'package:equatable/equatable.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';

/// Food cooked ahead, with the portions that are still there (#745).
class PreparedFoodEntity extends Equatable {
  /// Below this a rest is rounding, not food: amounts are shown and typed
  /// with two decimals, so a third of a portion comes back as 0.33.
  static const portionTolerance = 0.005;

  final String id;
  final MealEntity meal;
  final double portionsLeft;

  /// One portion in the meal's base unit, gram or millilitre. For a food
  /// counted in servings (#1751) that is [MealEntity.countedServing] a serving.
  final double portionSize;

  const PreparedFoodEntity({
    required this.id,
    required this.meal,
    required this.portionsLeft,
    required this.portionSize,
  });

  /// The unit stored with an entry logged from this food.
  String get portionUnit => meal.isCountedInServings
      ? MealEntity.countedServingUnit
      : meal.isLiquid
      ? 'ml'
      : meal.isSolid
      ? 'g'
      : 'g/ml';

  @override
  List<Object?> get props => [id, meal, portionsLeft, portionSize];
}
