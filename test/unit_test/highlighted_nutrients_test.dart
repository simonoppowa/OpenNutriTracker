import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/highlighted_nutrients.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_nutrients.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/daily_nutrient_panel.dart';

import '../helpers/test_l10n.dart';

/// #1312, the nutrients put at a glance.
void main() {
  CalorieWidgetNutrient nutrient(String id, double consumed, double? goal) =>
      CalorieWidgetNutrient(id: id, consumed: consumed, goal: goal, unit: 'g');

  test('every nutrient of the Diary panel can be chosen, in its order', () {
    expect(highlightableNutrients.map((n) => n.key), NutrientPanelKeys.all);
  });

  for (final (id, consumed, goal, text) in [
    ('fiber', 0.0, 30.0, '0/30 g'),
    ('fiber', 9.44, 30.0, '9.4/30 g'),
    ('fiber', 12.6, 9.5, '13/9.5 g'),
    ('fiber', 12.0, null, '12 g'),
    ('sugar', 12.0, 50.0, '12/50 g limit'),
  ]) {
    test('$consumed $id of $goal reads "$text"', () {
      expect(highlightAmountText(l10nEn, nutrient(id, consumed, goal)), text);
    });
  }

  test('progress stays between none and all, also without a goal', () {
    expect(highlightProgress(nutrient('fiber', 15, 30)), 0.5);
    expect(highlightProgress(nutrient('fiber', 45, 30)), 1);
    expect(highlightProgress(nutrient('fiber', 15, null)), 0);
    expect(highlightProgress(nutrient('fiber', 15, 0)), 0);
  });

  test('nothing chosen adds nothing up', () {
    expect(highlightTotals(const {}, intakes: const []), isEmpty);
    // A key of a newer version, kept but not known here.
    expect(highlightTotals(const {'caffeine'}, intakes: const []), isEmpty);
  });
}
