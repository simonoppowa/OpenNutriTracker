import 'package:flutter/material.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The meal a food is being added to: an [IntakeTypeEntity] under the names
/// the add-food screens use. An extra meal (#1562) is
/// `AddMealType(IntakeTypeEntity.extra(name))`.
extension type const AddMealType(IntakeTypeEntity _intakeType)
    implements Object {
  static const breakfastType = AddMealType(IntakeTypeEntity.breakfast);
  static const lunchType = AddMealType(IntakeTypeEntity.lunch);
  static const dinnerType = AddMealType(IntakeTypeEntity.dinner);
  static const snackType = AddMealType(IntakeTypeEntity.snack);

  /// The four meals every user has, without the extra ones.
  static const values = [breakfastType, lunchType, dinnerType, snackType];
}

extension AddMealExtension on AddMealType {
  static AddMealType fromIntakeTypeEntity(IntakeTypeEntity intakeType) =>
      AddMealType(intakeType);

  String getTypeName(BuildContext context) {
    final type = getIntakeType();
    final extraMeal = type.extraMeal;
    if (extraMeal != null) return extraMeal;
    return switch (type.storedType) {
      IntakeTypeDBO.breakfast => S.of(context).breakfastLabel,
      IntakeTypeDBO.lunch => S.of(context).lunchLabel,
      IntakeTypeDBO.dinner => S.of(context).dinnerLabel,
      IntakeTypeDBO.snack => S.of(context).snackLabel,
    };
  }

  IntakeTypeEntity getIntakeType() => _intakeType;
}
