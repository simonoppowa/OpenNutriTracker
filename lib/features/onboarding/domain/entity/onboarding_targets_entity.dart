import 'package:opennutritracker/core/utils/calc/macro_calc.dart';

/// The daily goals someone who knows them enters instead of the body data
/// they would be calculated from (#1754).
class OnboardingTargetsEntity {
  /// Inside the range of a fixed goal.
  final double kcal;

  /// Null splits the calories by percentage.
  final MacroGrams? macros;

  const OnboardingTargetsEntity({required this.kcal, this.macros});
}
