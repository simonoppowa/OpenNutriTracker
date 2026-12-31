import 'dart:math';

import 'package:opennutritracker/core/utils/calc/macro_calc.dart';

/// The macro goals of one day, in grams. Null where the day has none.
typedef DayMacroGoals = ({double? carbs, double? fat, double? protein});

/// Moves a day's macro goals along with the energy its activities burned.
///
/// The macro split is a share of the whole calorie goal, activities
/// included: Home, a goal edit and "How your goal is calculated" all work
/// that way. Older builds added burned energy to the stored day in the
/// default 60/25/15 split instead, whatever split the user had set. A row
/// does not say which way its goals were made, but its numbers do: a saved
/// split has whole percentages, and default credit on top of another split
/// leaves odd ones.
class ActivityMacroCalc {
  /// How far off a whole percentage a share may be. Wide enough for floating
  /// point, far too narrow for default credit on a computed calorie goal to pass.
  static const _tolerancePct = 1e-6;

  /// The macro goals of a day whose calorie goal became [kcalAfter] when its
  /// activities changed by [burnedKcal], down as well as up.
  ///
  /// [goals] that are a split of the calorie goal before stay that split of
  /// the one after. It is read from the day itself, so a split the user
  /// changed since does not matter. Other goals (from an older build, or not
  /// a split at all) move by the default split, as they always have, so an
  /// activity takes off what it once added.
  ///
  /// Taking energy off never makes a goal negative. Where it would, the goals
  /// cannot hold the default credit, so they shrink with the calorie goal.
  static DayMacroGoals move(
    DayMacroGoals goals, {
    required double kcalAfter,
    required double burnedKcal,
  }) {
    if (burnedKcal == 0) return goals;
    final kcalBefore = kcalAfter - burnedKcal;
    final split = _splitOf(goals, kcalBefore);
    if (split != null) {
      final kcal = max(kcalAfter, 0.0);
      return (
        carbs: MacroCalc.getTotalCarbsGoal(kcal, userCarbsGoal: split.carbs),
        fat: MacroCalc.getTotalFatsGoal(kcal, userFatsGoal: split.fat),
        protein: MacroCalc.getTotalProteinsGoal(
          kcal,
          userProteinsGoal: split.protein,
        ),
      );
    }

    double? plus(double? goal, double credit) =>
        goal == null ? null : goal + credit;
    final moved = (
      carbs: plus(goals.carbs, MacroCalc.getTotalCarbsGoal(burnedKcal)),
      fat: plus(goals.fat, MacroCalc.getTotalFatsGoal(burnedKcal)),
      protein: plus(goals.protein, MacroCalc.getTotalProteinsGoal(burnedKcal)),
    );
    bool negative(double? goal) => goal != null && goal < 0;
    if (burnedKcal > 0 ||
        !(negative(moved.carbs) ||
            negative(moved.fat) ||
            negative(moved.protein))) {
      return moved;
    }
    final left = kcalBefore > 0 ? max(kcalAfter / kcalBefore, 0.0) : 0.0;
    double? shrink(double? goal) => goal == null ? null : max(goal * left, 0.0);
    return (
      carbs: shrink(goals.carbs),
      fat: shrink(goals.fat),
      protein: shrink(goals.protein),
    );
  }

  /// The split of [kcal] that [goals] are, as fractions, or null when they
  /// are not one in whole percentages.
  static ({double carbs, double fat, double protein})? _splitOf(
    DayMacroGoals goals,
    double kcal,
  ) {
    double? fraction(double? grams, double kcalPerGram) {
      if (grams == null || !(kcal > 0)) return null;
      final pct = grams * kcalPerGram / kcal * 100;
      if (!pct.isFinite || pct < 0) return null;
      final whole = pct.roundToDouble();
      return (pct - whole).abs() <= _tolerancePct ? whole / 100 : null;
    }

    final carbs = fraction(goals.carbs, MacroCalc.carbsKcalPerGram);
    final fat = fraction(goals.fat, MacroCalc.fatKcalPerGram);
    final protein = fraction(goals.protein, MacroCalc.proteinKcalPerGram);
    if (carbs == null || fat == null || protein == null) return null;
    // Builds before the split was rounded to 100 % could store 98 to 101 %.
    final total = carbs + fat + protein;
    if (total < 0.975 || total > 1.015) return null;
    return (carbs: carbs, fat: fat, protein: protein);
  }
}
