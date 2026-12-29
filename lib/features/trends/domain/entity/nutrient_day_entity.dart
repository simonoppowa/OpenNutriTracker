import 'package:opennutritracker/features/trends/domain/entity/trends_nutrient.dart';

/// The nutrient totals of one day with at least one entry (#1507).
///
/// A food that does not say how much of a nutrient it has leaves that total
/// unknown instead of adding 0 to it.
class NutrientDayEntity {
  int _entries = 0;
  final _totals = List<double>.filled(TrendsNutrient.values.length, 0);
  final _entriesWithValue = List<int>.filled(TrendsNutrient.values.length, 0);

  /// Adds one logged food. [amountOf] gives how much of a nutrient it
  /// contributes, null when that is unknown.
  void addEntry(double? Function(TrendsNutrient) amountOf) {
    _entries++;
    for (final nutrient in TrendsNutrient.values) {
      final amount = amountOf(nutrient);
      if (amount == null) continue;
      _totals[nutrient.index] += amount;
      _entriesWithValue[nutrient.index]++;
    }
  }

  /// The day's total, null when none of its foods has a value.
  double? totalOf(TrendsNutrient nutrient) =>
      _entriesWithValue[nutrient.index] == 0 ? null : _totals[nutrient.index];

  /// Whether a food of the day has no value, so the total can be too low.
  bool isIncomplete(TrendsNutrient nutrient) =>
      _entriesWithValue[nutrient.index] < _entries;
}
