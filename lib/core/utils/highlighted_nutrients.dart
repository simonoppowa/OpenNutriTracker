import 'package:flutter/widgets.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/utils/energy_macros_visibility.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_nutrients.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/daily_nutrient_panel.dart';
import 'package:opennutritracker/features/trends/domain/entity/trends_nutrient.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The nutrients that can be put at a glance (#1312): those the Diary panel
/// totals for a day, in its order.
final List<TrendsNutrient> highlightableNutrients = [
  for (final key in NutrientPanelKeys.all)
    TrendsNutrient.values.firstWhere((nutrient) => nutrient.key == key),
];

/// The ones the user chose. Call it from a build method, like
/// [shownNutrients], which decides.
List<TrendsNutrient> highlightedNutrients(BuildContext context) {
  final chosen = shownNutrients(context).highlights;
  return [
    for (final nutrient in highlightableNutrients)
      if (chosen.contains(nutrient.key)) nutrient,
  ];
}

/// A day's totals of the nutrients in [keys], with the goals the Diary panel
/// shows for them. Without a [user] the goals are the general references.
List<CalorieWidgetNutrient> highlightTotals(
  Set<String> keys, {
  required List<IntakeEntity> intakes,
  UserEntity? user,
  TrackedDayEntity? trackedDay,
}) => keys.isEmpty
    ? const []
    : CalorieWidgetNutrients.forDay(
        intakes: intakes,
        visibility: {
          for (final key in NutrientPanelKeys.all) key: keys.contains(key),
        },
        user: user,
        trackedDay: trackedDay,
      );

/// "12/30 g", or "12 g" without a goal. A nutrient whose goal is a limit says
/// so, as on the Diary panel: "x/y" alone reads as an amount to reach.
String highlightAmountText(S s, CalorieWidgetNutrient nutrient) {
  final goal = nutrient.goal;
  final eaten = _amount(nutrient.consumed);
  if (goal == null) return '$eaten ${nutrient.unit}';
  final text = '$eaten/${_amount(goal)} ${nutrient.unit}';
  return _limited.contains(nutrient.id)
      ? '$text ${s.nutrientPanelLimitLabel}'
      : text;
}

const _limited = {
  NutrientPanelKeys.sodium,
  NutrientPanelKeys.saturatedFat,
  NutrientPanelKeys.sugar,
};

String _amount(double value) =>
    value.toStringAsFixed(value == 0 || value >= 10 ? 0 : 1);

/// How much of its goal is eaten, 0 to 1. 0 without a goal.
double highlightProgress(CalorieWidgetNutrient nutrient) {
  final goal = nutrient.goal;
  if (goal == null || goal <= 0) return 0;
  return (nutrient.consumed / goal).clamp(0.0, 1.0);
}

/// [tiles] two by two: their amounts are longer than those of the macros,
/// which fit three to a row. With [fill] an odd one keeps half the width.
List<List<Widget>> inPairs(List<Widget> tiles, {required bool fill}) => [
  for (var i = 0; i < tiles.length; i += 2)
    [
      tiles[i],
      if (i + 1 < tiles.length)
        tiles[i + 1]
      else if (fill)
        const SizedBox.shrink(),
    ],
];
