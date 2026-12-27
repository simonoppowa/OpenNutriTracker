import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';

/// How the JSON backup holds the saved custom meals (#1752).
class CustomMealBackup {
  static const jsonFileName = 'user_custom_meals.json';

  /// [meal] as JSON, which has no NaN or infinity. A row saved before #1259
  /// or imported from a CSV file can hold one, and it must not fail the whole
  /// backup; reading it as an entity makes the nutrients among them unknown.
  static Map<String, dynamic> toJson(MealDBO meal) {
    final json = MealDBO.fromMealEntity(MealEntity.fromMealDBO(meal)).toJson();
    if (meal.servingQuantity?.isFinite == false) json['servingQuantity'] = null;
    return json;
  }
}
