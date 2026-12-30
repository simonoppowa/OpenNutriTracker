import 'package:flutter/material.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/utils/custom_icons.dart';
import 'package:opennutritracker/core/utils/extra_meal_name.dart';

/// The meal of the day an entry is in: breakfast, lunch, dinner, snack, or an
/// extra meal the user named in Settings (#1562).
///
/// A value rather than an enum, so the name of an extra meal goes wherever
/// the type goes, through every screen between the "+" and the stored entry.
@immutable
final class IntakeTypeEntity {
  static const breakfast = IntakeTypeEntity._(IntakeTypeDBO.breakfast);
  static const lunch = IntakeTypeEntity._(IntakeTypeDBO.lunch);
  static const dinner = IntakeTypeEntity._(IntakeTypeDBO.dinner);
  static const snack = IntakeTypeEntity._(IntakeTypeDBO.snack);

  /// The four meals every user has. Extra meals are not in here:
  /// `ConfigEntity.meals` has both, in the user's order.
  static const values = [breakfast, lunch, dinner, snack];

  /// The type an entry in this meal is stored and exported with. Snack for an
  /// extra meal: a build that does not know extra meals lists it there.
  final IntakeTypeDBO storedType;

  /// The name of the extra meal, or null for one of the four in [values].
  final String? extraMeal;

  const IntakeTypeEntity._(this.storedType, [this.extraMeal]);

  /// The extra meal called [name], or snack when [name] is blank.
  factory IntakeTypeEntity.extra(String name) =>
      IntakeTypeEntity.fromStored(IntakeTypeDBO.snack, extraMeal: name);

  /// The meal of an entry stored with [type] and [extraMeal].
  factory IntakeTypeEntity.fromStored(IntakeTypeDBO type, {String? extraMeal}) {
    final name = ExtraMealName.clean(extraMeal);
    if (name != null) return IntakeTypeEntity._(IntakeTypeDBO.snack, name);
    return switch (type) {
      IntakeTypeDBO.breakfast => breakfast,
      IntakeTypeDBO.lunch => lunch,
      IntakeTypeDBO.dinner => dinner,
      IntakeTypeDBO.snack => snack,
    };
  }

  bool get isExtra => extraMeal != null;

  static const extraKeyPrefix = 'extra:';

  /// Identifies this meal, for example as the key of its sort order in the
  /// config; `extraMeal` is what to show. The prefix keeps an extra meal
  /// called "snack" apart from snack.
  String get key => switch (extraMeal) {
    null => storedType.name,
    final extra => '$extraKeyPrefix${ExtraMealName.keyOf(extra)}',
  };

  IconData getIconData() {
    if (isExtra) return Icons.restaurant_rounded;
    return switch (storedType) {
      IntakeTypeDBO.breakfast => Icons.bakery_dining_outlined,
      IntakeTypeDBO.lunch => Icons.lunch_dining_outlined,
      IntakeTypeDBO.dinner => Icons.dinner_dining_outlined,
      IntakeTypeDBO.snack => CustomIcons.food_apple_outline,
    };
  }

  @override
  bool operator ==(Object other) =>
      other is IntakeTypeEntity && other.key == key;

  @override
  int get hashCode => key.hashCode;

  @override
  String toString() => 'IntakeTypeEntity($key)';
}
