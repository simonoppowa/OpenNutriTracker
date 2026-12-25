import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/utils/tracked_day_reconciler.dart';
import 'package:opennutritracker/features/settings/domain/daily_totals_payload.dart';

import 'daily_totals_harness.dart';

void main() {
  Map<String, Object?> payload({
    TrackedDayDBO? row,
    TrackedDayGoals? emptyDayGoals,
    double importedWorkoutKcal = 0,
  }) => dailyTotalsPayload(
    day: '2026-12-24',
    dayStartMinutes: 4 * 60 + 5,
    row: row,
    emptyDayGoals: emptyDayGoals,
    importedWorkoutKcal: importedWorkoutKcal,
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
    expect(sent['carbs_goal_g'], 240.0);
    expect(sent['protein_goal_g'], 60.0);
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
      emptyDayGoals: (kcal: 1800, carbs: 270, fat: null, protein: 67.5),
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
