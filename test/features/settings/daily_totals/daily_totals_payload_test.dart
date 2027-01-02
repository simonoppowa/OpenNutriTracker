import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/utils/tracked_day_reconciler.dart';
import 'package:opennutritracker/features/settings/domain/daily_totals_payload.dart';

import 'daily_totals_harness.dart';

void main() {
  Map<String, Object?> payload({
    TrackedDayDBO? row,
    TrackedDayGoals? emptyDayGoals,
    bool emptyDayGoalFromActiveEnergy = false,
    bool emptyDayMacroGoalsInGrams = false,
    double importedWorkoutKcal = 0,
    ({double? carbs, double? fat, double? protein}) macroSplit = (
      carbs: null,
      fat: null,
      protein: null,
    ),
  }) => dailyTotalsPayload(
    day: '2026-12-24',
    dayStartMinutes: 4 * 60 + 5,
    row: row,
    emptyDayGoals: emptyDayGoals,
    emptyDayGoalFromActiveEnergy: emptyDayGoalFromActiveEnergy,
    emptyDayMacroGoalsInGrams: emptyDayMacroGoalsInGrams,
    importedWorkoutKcal: importedWorkoutKcal,
    macroSplit: macroSplit,
    waterMl: 750,
  );

  // The whole map, so that a field added later fails here and reminds of the
  // documented format and of what users agreed to.
  test('holds exactly the documented fields', () {
    expect(payload(row: totalsRow('2026-12-24', kcal: 1839.6)), {
      'version': 1,
      'date': '2026-12-24',
      'day_starts_at': '04:05',
      'energy_kcal': 1840,
      'energy_goal_kcal': 2000,
      'carbs_g': 100.0,
      'carbs_goal_g': 300.0,
      'fat_g': 20.0,
      'fat_goal_g': 55.6,
      'protein_g': 30.0,
      'protein_goal_g': 75.0,
      'water_ml': 750,
    });
  });

  test('takes imported workouts out of all four goals', () {
    final sent = payload(
      row: totalsRow('2026-12-24', kcalGoal: 2500),
      importedWorkoutKcal: 500,
    );
    expect(sent['energy_goal_kcal'], 2000);
    expect(sent['carbs_goal_g'], 300.0);
    expect(sent['fat_goal_g'], 55.6);
    expect(sent['protein_goal_g'], 75.0);
  });

  test('with an own macro split, too, no imported energy is left', () {
    // 2000 kcal at 10/60/30 percent, and 500 kcal from Health Connect added
    // the way the import adds them: at the default split.
    final added = TrackedDayDBO(
      day: DateTime(2026, 12, 24),
      calorieGoal: 2500,
      caloriesTracked: 0,
      carbsGoal: 50.0 + 75,
      fatGoal: 2000 * 0.6 / 9 + 500 * 0.25 / 9,
      proteinGoal: 150.0 + 18.75,
    );
    // The same day after the user saved their goals again.
    final recalculated = TrackedDayDBO(
      day: DateTime(2026, 12, 24),
      calorieGoal: 2500,
      caloriesTracked: 0,
      carbsGoal: 62.5,
      fatGoal: 2500 * 0.6 / 9,
      proteinGoal: 187.5,
    );
    for (final row in [added, recalculated]) {
      final sent = payload(
        row: row,
        importedWorkoutKcal: 500,
        macroSplit: (carbs: 0.1, fat: 0.6, protein: 0.3),
      );
      expect(sent['energy_goal_kcal'], 2000);
      expect(sent['carbs_goal_g'], 50.0);
      expect(sent['fat_goal_g'], 133.3);
      expect(sent['protein_goal_g'], 150.0);
    }
  });

  test('macro goals set in grams stay: no workout raised them', () {
    final sent = payload(
      row: TrackedDayDBO(
        day: DateTime(2026, 12, 24),
        calorieGoal: 2500,
        caloriesTracked: 0,
        carbsGoal: 200,
        fatGoal: 60,
        proteinGoal: 140,
        macroGoalsInGrams: true,
      ),
      importedWorkoutKcal: 500,
    );
    expect(sent['energy_goal_kcal'], 2000);
    expect(sent['carbs_goal_g'], 200.0);
    expect(sent['fat_goal_g'], 60.0);
    expect(sent['protein_goal_g'], 140.0);
  });

  group('a goal made from active energy (#1756), which was read from Apple '
      'Health', () {
    TrackedDayDBO marked({bool inGrams = false}) => TrackedDayDBO(
      day: DateTime(2026, 9, 12),
      calorieGoal: 1930,
      caloriesTracked: 900,
      carbsGoal: 289.5,
      fatGoal: 53.6,
      proteinGoal: 72.4,
      macroGoalsInGrams: inGrams,
      goalFromActiveEnergy: true,
    );
    const goals = (
      kcal: 1930.0,
      carbs: 289.5,
      fat: 53.6,
      protein: 72.4,
      weightGoal: null,
    );
    const goalFields = [
      'energy_goal_kcal',
      'carbs_goal_g',
      'fat_goal_g',
      'protein_goal_g',
    ];

    test('is not sent, nor the macro goals that follow from it', () {
      final sent = payload(row: marked(), importedWorkoutKcal: 300);
      expect(
        [for (final field in goalFields) sent[field]],
        [null, null, null, null],
      );
      expect(sent['energy_kcal'], 900);
    });

    test('macro goals set in grams are the user\'s own and are sent', () {
      final sent = payload(row: marked(inGrams: true));
      expect(
        [for (final field in goalFields) sent[field]],
        [null, 289.5, 53.6, 72.4],
      );
    });

    test('the same goes for a day without entries', () {
      var sent = payload(
        emptyDayGoals: goals,
        emptyDayGoalFromActiveEnergy: true,
      );
      expect(
        [for (final field in goalFields) sent[field]],
        [null, null, null, null],
      );

      sent = payload(
        emptyDayGoals: goals,
        emptyDayGoalFromActiveEnergy: true,
        emptyDayMacroGoalsInGrams: true,
      );
      expect(sent['energy_goal_kcal'], isNull);
      expect(sent['carbs_goal_g'], 289.5);
    });
  });

  test('never sends a negative goal', () {
    final sent = payload(
      row: totalsRow('2026-12-24', kcalGoal: 300),
      importedWorkoutKcal: 500,
    );
    expect(sent['energy_goal_kcal'], 0);
    expect(sent['fat_goal_g'], 0);
  });

  test('a day without entries has zero totals and the goals if known', () {
    final known = payload(
      emptyDayGoals: (
        kcal: 1800,
        carbs: 270,
        fat: null,
        protein: 67.5,
        weightGoal: null,
      ),
      importedWorkoutKcal: 500,
    );
    expect(known['energy_kcal'], 0);
    expect(known['energy_goal_kcal'], 1800);
    expect(known['fat_goal_g'], isNull);
    expect(known['protein_goal_g'], 67.5);

    final unknown = payload();
    expect(unknown['carbs_g'], 0);
    expect(unknown.containsKey('energy_goal_kcal'), isTrue);
    expect(unknown['energy_goal_kcal'], isNull);
  });

  test('reads broken old rows as nothing tracked and no goal', () {
    final row = TrackedDayDBO(
      day: DateTime(2026, 12, 24),
      calorieGoal: double.nan,
      caloriesTracked: double.nan,
      carbsTracked: double.infinity,
      proteinTracked: -0.0000001,
    );
    final sent = payload(row: row, importedWorkoutKcal: 100);
    expect(sent['energy_kcal'], 0);
    expect(sent['energy_goal_kcal'], isNull);
    expect(sent['carbs_g'], 0);
    expect(sent['fat_g'], 0);
    expect(sent['protein_g'], 0);
    expect(sent['protein_goal_g'], isNull);
  });
}
