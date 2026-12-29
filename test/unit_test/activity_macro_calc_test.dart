import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/calc/activity_macro_calc.dart';
import 'package:opennutritracker/core/utils/calc/macro_calc.dart';

DayMacroGoals _split(double kcal, int carbs, int fat, int protein) => (
  carbs: MacroCalc.getTotalCarbsGoal(kcal, userCarbsGoal: carbs / 100),
  fat: MacroCalc.getTotalFatsGoal(kcal, userFatsGoal: fat / 100),
  protein: MacroCalc.getTotalProteinsGoal(
    kcal,
    userProteinsGoal: protein / 100,
  ),
);

DayMacroGoals _move(DayMacroGoals goals, double kcalBefore, double burned) =>
    ActivityMacroCalc.move(
      goals,
      kcalAfter: kcalBefore + burned,
      burnedKcal: burned,
    );

void main() {
  test('every split the dialog can save stays that split, to the last bit '
      'what Home works out', () {
    const kcal = 2413.37;
    for (var carbs = 5; carbs <= 90; carbs++) {
      for (var fat = 5; carbs + fat <= 95; fat++) {
        final protein = 100 - carbs - fat;
        final moved = _move(_split(kcal, carbs, fat, protein), kcal, 321.09);
        expect(moved, _split(kcal + 321.09, carbs, fat, protein));
      }
    }
  });

  test('a split older builds rounded to 99 or 101 % is one too', () {
    expect(
      _move(_split(2000, 33, 33, 33), 2000, 500),
      _split(2500, 33, 33, 33),
    );
    expect(
      _move(_split(2000, 34, 33, 34), 2000, 500),
      _split(2500, 34, 33, 34),
    );
  });

  test('goals that miss a macro move by the default split, and the missing '
      'one stays missing', () {
    final moved = _move((carbs: 25, fat: null, protein: 100), 2000, 500);
    expect(moved.carbs, 25 + 75);
    expect(moved.fat, isNull);
    expect(moved.protein, 100 + 18.75);
  });

  test('nothing burned changes nothing', () {
    const goals = (carbs: 12.3, fat: null, protein: -4.0);
    expect(_move(goals, 0, 0), goals);
    expect(_move(goals, 2000, 0), goals);
  });

  test('more taken off than the day has ends at 0, not below', () {
    for (final goals in [
      _split(400, 5, 75, 20),
      (carbs: 7.0, fat: 90.0, protein: 11.0),
    ]) {
      expect(_move(goals, 400, -500), (carbs: 0.0, fat: 0.0, protein: 0.0));
    }
  });

  test('a day with no calorie goal gives only finite goals', () {
    for (final kcal in [0.0, -20.0]) {
      for (final burned in [300.0, -300.0]) {
        final moved = _move((carbs: 0, fat: 0, protein: 0), kcal, burned);
        for (final goal in [moved.carbs!, moved.fat!, moved.protein!]) {
          expect(goal.isFinite, isTrue);
          expect(goal, greaterThanOrEqualTo(0));
        }
      }
    }
  });

  test('where one macro would become negative, all shrink with the calorie '
      'goal', () {
    final moved = _move((carbs: 40, fat: 200, protein: 151), 2500, -500);
    expect(moved.carbs, closeTo(40 * 0.8, 1e-9));
    expect(moved.fat, closeTo(200 * 0.8, 1e-9));
    expect(moved.protein, closeTo(151 * 0.8, 1e-9));
  });
}
