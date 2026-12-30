import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/meal_order.dart';

/// The four usual meals, then [extraMeals].
List<IntakeTypeEntity> mealsWith(List<String> extraMeals) =>
    MealOrder.resolve(null, extraMeals);
