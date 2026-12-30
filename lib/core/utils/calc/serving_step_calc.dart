import 'package:opennutritracker/core/domain/entity/intake_entity.dart';

/// What − and + on a logged food change its amount by (#1300).
///
/// [IntakeEntity.amount] is in the food's base unit (grams, millilitres)
/// whatever unit it was logged in, servings included, so one serving is the
/// same step for all of them: the food's serving size.
abstract final class ServingStepCalc {
  /// The smallest serving size taken as one.
  static const double _minStep = 0.01;

  /// The smallest part of a serving − leaves. 1 oz of a food with 28 g
  /// servings is 1.01 of them; that is the last one, and not one to take off
  /// for a remainder of 0.35 g.
  static const double _minServingsLeft = 0.1;

  /// One serving of [intake]'s food, in the unit its amount is stored in.
  /// Null when the food has no serving size, and so no step.
  static double? stepOf(IntakeEntity intake) {
    final step = intake.meal.scalableServingQuantity;
    if (step == null || !step.isFinite || step < _minStep) return null;
    return step;
  }

  /// [intake]'s amount with one serving added or removed. Null when there is
  /// no step, or removing it would leave next to nothing: the last serving is
  /// only taken away by deleting the entry.
  static double? amountAfter(IntakeEntity intake, {required bool add}) {
    final step = stepOf(intake);
    if (step == null) return null;
    final amount = add ? intake.amount + step : intake.amount - step;
    if (!amount.isFinite) return null;
    return add || amount >= step * _minServingsLeft ? amount : null;
  }
}
