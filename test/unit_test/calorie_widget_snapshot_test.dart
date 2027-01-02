import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/shown_nutrients.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_nutrients.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_snapshot.dart';

void main() {
  group('CalorieWidgetSnapshot.fromHome', () {
    test('hidden figures are not in what is written (#1312)', () {
      CalorieWidgetSnapshot snapshot({required bool hidden}) =>
          CalorieWidgetSnapshot.fromHome(
            consumedKcal: 777,
            goalKcal: 2222,
            offsetMinutes: 0,
            shown: ShownNutrients.ofSwitch(!hidden),
          );

      expect(snapshot(hidden: false).toJson()['consumed'], 777);

      final json = snapshot(hidden: true).toJson();
      expect(json['hasData'], isFalse);
      expect(json['consumed'], 0);
      expect(json['goal'], 0);
      expect(json.keys, isNot(contains('macros')));
    });

    test('hiding takes calories, carbs and fat, and leaves protein, water and '
        'the nutrients (#1312)', () {
      final json = CalorieWidgetSnapshot.fromHome(
        consumedKcal: 777,
        goalKcal: 2222,
        offsetMinutes: 0,
        now: DateTime(2026, 9, 23, 13, 0),
        shown: const ShownNutrients.ofSwitch(false),
        macros: const CalorieWidgetMacros(
          proteinIntakeG: 9,
          proteinGoalG: 75,
          carbsIntakeG: 20,
          carbsGoalG: 300,
          fatsIntakeG: 4,
          fatsGoalG: 67,
        ),
        water: const CalorieWidgetWater(intakeMl: 750, goalMl: 1900),
        nutrients: const [
          CalorieWidgetNutrient(id: 'fiber', consumed: 12, unit: 'g'),
        ],
      ).toJson();

      expect(json, {
        'hasData': false,
        'day': '2026-09-23',
        'offsetMinutes': 0,
        'consumed': 0,
        'goal': 0,
        'macros': {
          'protein': {'g': 9, 'goalG': 75},
        },
        'water': {'ml': 750, 'goalMl': 1900},
        'nutrients': [
          {'id': 'fiber', 'consumed': 12.0, 'unit': 'g'},
        ],
      });
      // Read back for a language change, it is still the protein alone.
      expect(
        CalorieWidgetMacros.fromJson(json['macros'])?.toJson(),
        json['macros'],
      );
    });

    test('each hidden value is left out, whatever else is hidden (#1312)', () {
      const macros = CalorieWidgetMacros(
        proteinIntakeG: 9,
        proteinGoalG: 75,
        carbsIntakeG: 20,
        carbsGoalG: 300,
        fatsIntakeG: 4,
        fatsGoalG: 67,
      );
      for (final energy in [true, false]) {
        for (final carbs in [true, false]) {
          for (final fat in [true, false]) {
            for (final protein in [true, false]) {
              final shown = ShownNutrients(
                energy: energy,
                carbs: carbs,
                fat: fat,
                protein: protein,
              );
              final json = CalorieWidgetSnapshot.fromHome(
                consumedKcal: 777,
                goalKcal: 2222,
                offsetMinutes: 0,
                shown: shown,
                macros: macros,
              ).toJson();

              expect(json['hasData'], energy, reason: '$shown');
              expect(json['consumed'], energy ? 777 : 0, reason: '$shown');
              expect(json['goal'], energy ? 2222 : 0, reason: '$shown');
              final rows = {
                if (protein) 'protein': {'g': 9, 'goalG': 75},
                if (carbs) 'carbs': {'g': 20, 'goalG': 300},
                if (fat) 'fat': {'g': 4, 'goalG': 67},
              };
              expect(
                json['macros'],
                rows.isEmpty ? isNull : rows,
                reason: '$shown',
              );
              // Read back for a language change, nothing is added.
              expect(
                CalorieWidgetMacros.fromJson(json['macros'])?.toJson(),
                json['macros'],
                reason: '$shown',
              );
            }
          }
        }
      }
    });

    test('macros with a row of another shape are not read', () {
      expect(CalorieWidgetMacros.fromJson(<String, Object?>{}), isNull);
      expect(
        CalorieWidgetMacros.fromJson({
          'protein': {'g': 9, 'goalG': 75},
          'carbs': 20,
        }),
        isNull,
      );
    });

    test('maps supplied intake and goal to rounded kilocalories', () {
      final snapshot = CalorieWidgetSnapshot.fromHome(
        consumedKcal: 180.4,
        goalKcal: 2000.6,
        offsetMinutes: 0,
        now: DateTime(2026, 9, 23, 13, 0),
      );

      expect(snapshot.hasData, isTrue);
      expect(snapshot.consumedKcal, 180);
      expect(snapshot.goalKcal, 2001);
      expect(snapshot.dayId, '2026-09-23');
      expect(snapshot.toJson(), {
        'hasData': true,
        'day': '2026-09-23',
        'offsetMinutes': 0,
        'consumed': 180,
        'goal': 2001,
      });
    });

    test('no macro figures are stored as an absent key, not a null', () async {
      // Older readers decode the same snapshot unchanged.
      final snapshot = CalorieWidgetSnapshot.fromHome(
        consumedKcal: 10,
        goalKcal: 2000,
        offsetMinutes: 0,
        now: DateTime(2026, 9, 23, 13, 0),
      );

      expect(snapshot.toJson().containsKey('macros'), isFalse);
      expect(CalorieWidgetMacros.fromJson(snapshot.toJson()['macros']), isNull);
    });

    test('macro figures round-trip grams and goals', () async {
      const macros = CalorieWidgetMacros(
        proteinIntakeG: 9,
        proteinGoalG: 75,
        carbsIntakeG: 20,
        carbsGoalG: 300,
        fatsIntakeG: 4,
        fatsGoalG: 67,
      );
      final snapshot = CalorieWidgetSnapshot.fromHome(
        consumedKcal: 10,
        goalKcal: 2000,
        offsetMinutes: 0,
        now: DateTime(2026, 9, 23, 13, 0),
        macros: macros,
      );

      expect(snapshot.macros, macros);
      expect(CalorieWidgetMacros.fromJson(snapshot.toJson()['macros']), macros);
    });

    test('a snapshot without a goal carries no macro rows', () {
      final snapshot = CalorieWidgetSnapshot.fromHome(
        consumedKcal: 40,
        goalKcal: 0,
        offsetMinutes: 0,
        now: DateTime(2026, 9, 23, 8, 0),
        macros: const CalorieWidgetMacros(
          proteinIntakeG: 9,
          proteinGoalG: 75,
          carbsIntakeG: 20,
          carbsGoalG: 300,
          fatsIntakeG: 4,
          fatsGoalG: 67,
        ),
      );

      expect(snapshot.macros, isNull);
    });

    test('a zero goal is a placeholder, not a progress ring', () {
      final snapshot = CalorieWidgetSnapshot.fromHome(
        consumedKcal: 40,
        goalKcal: 0,
        offsetMinutes: 0,
        now: DateTime(2026, 9, 23, 8, 0),
      );

      expect(snapshot.hasData, isFalse);
      expect(snapshot.toJson()['hasData'], isFalse);
      expect(snapshot.toJson()['consumed'], 0);
    });

    test('an out-of-range offset is treated as midnight', () {
      final snapshot = CalorieWidgetSnapshot.fromHome(
        consumedKcal: 10,
        goalKcal: 2000,
        offsetMinutes: 24 * 60,
        now: DateTime(2026, 9, 23, 1, 0),
      );

      expect(snapshot.offsetMinutes, 0);
      expect(snapshot.dayId, '2026-09-23');
    });
  });

  group('CalorieWidgetSnapshot water', () {
    CalorieWidgetSnapshot fromHome({
      double goalKcal = 2000,
      CalorieWidgetWater? water,
      CalorieWidgetMacros? macros,
    }) => CalorieWidgetSnapshot.fromHome(
      consumedKcal: 10,
      goalKcal: goalKcal,
      offsetMinutes: 0,
      now: DateTime(2026, 9, 23, 13, 0),
      macros: macros,
      water: water,
    );

    test('water is stored in millilitres next to its goal', () {
      final snapshot = fromHome(
        water: const CalorieWidgetWater(intakeMl: 750, goalMl: 1900),
      );

      expect(snapshot.toJson()['water'], {'ml': 750, 'goalMl': 1900});
    });

    test('no water figures are an absent key, not a null', () {
      final json = fromHome().toJson();

      expect(json.containsKey('water'), isFalse);
      expect(CalorieWidgetWater.fromJson(json['water']), isNull);
    });

    test('water round-trips through JSON', () {
      const water = CalorieWidgetWater(intakeMl: 750, goalMl: 1900);
      final snapshot = fromHome(water: water);

      expect(snapshot.water, water);
      expect(CalorieWidgetWater.fromJson(snapshot.toJson()['water']), water);
    });

    test('a water goal of zero or less hides water', () {
      for (final goal in [0, -500]) {
        final snapshot = fromHome(
          water: CalorieWidgetWater(intakeMl: 300, goalMl: goal),
        );

        expect(snapshot.water, isNull, reason: 'goal $goal');
        expect(snapshot.toJson().containsKey('water'), isFalse);
      }
    });

    test('water does not need a calorie goal', () {
      final snapshot = fromHome(
        goalKcal: 0,
        water: const CalorieWidgetWater(intakeMl: 300, goalMl: 1900),
      );

      expect(snapshot.hasData, isFalse);
      expect(snapshot.toJson()['water'], {'ml': 300, 'goalMl': 1900});
    });

    test('water and macros travel together beside the ring keys', () {
      const macros = CalorieWidgetMacros(
        proteinIntakeG: 9,
        proteinGoalG: 75,
        carbsIntakeG: 20,
        carbsGoalG: 300,
        fatsIntakeG: 4,
        fatsGoalG: 67,
      );
      final json = fromHome(
        macros: macros,
        water: const CalorieWidgetWater(intakeMl: 250, goalMl: 1900),
      ).toJson();

      expect(json, {
        'hasData': true,
        'day': '2026-09-23',
        'offsetMinutes': 0,
        'consumed': 10,
        'goal': 2000,
        'macros': macros.toJson(),
        'water': {'ml': 250, 'goalMl': 1900},
      });
    });

    test('reading rounds fractions and floors negatives at zero', () {
      expect(
        CalorieWidgetWater.fromJson({'ml': 750.6, 'goalMl': 1899.4}),
        const CalorieWidgetWater(intakeMl: 751, goalMl: 1899),
      );
      expect(
        CalorieWidgetWater.fromJson({'ml': -20, 'goalMl': 1900}),
        const CalorieWidgetWater(intakeMl: 0, goalMl: 1900),
      );
    });

    test('reading anything that is not a water map gives null', () {
      expect(CalorieWidgetWater.fromJson(null), isNull);
      expect(CalorieWidgetWater.fromJson('750'), isNull);
      expect(CalorieWidgetWater.fromJson(<String, Object?>{}), isNull);
      expect(CalorieWidgetWater.fromJson({'ml': 'x', 'goalMl': 1900}), isNull);
    });

    test('a snapshot written before water existed reads without it', () {
      // The shape an older app wrote: ring keys and labels only.
      final old = <String, Object?>{
        'hasData': true,
        'day': '2026-09-23',
        'offsetMinutes': 0,
        'consumed': 180,
        'goal': 2000,
      };

      expect(CalorieWidgetWater.fromJson(old['water']), isNull);
      expect(CalorieWidgetMacros.fromJson(old['macros']), isNull);
    });
  });

  group('CalorieWidgetSnapshot nutrients', () {
    const fiber = CalorieWidgetNutrient(
      id: 'fiber',
      consumed: 12.5,
      goal: 30,
      unit: 'g',
    );
    const sodium = CalorieWidgetNutrient(
      id: 'sodium',
      consumed: 800,
      unit: 'mg',
    );

    CalorieWidgetSnapshot fromHome({
      double goalKcal = 2000,
      List<CalorieWidgetNutrient> nutrients = const [],
    }) => CalorieWidgetSnapshot.fromHome(
      consumedKcal: 10,
      goalKcal: goalKcal,
      offsetMinutes: 0,
      now: DateTime(2026, 9, 23, 13, 0),
      nutrients: nutrients,
    );

    test('the tracked nutrients sit beside the ring keys', () {
      final json = fromHome(nutrients: [fiber, sodium]).toJson();

      expect(json, {
        'hasData': true,
        'day': '2026-09-23',
        'offsetMinutes': 0,
        'consumed': 10,
        'goal': 2000,
        'nutrients': [
          {'id': 'fiber', 'consumed': 12.5, 'goal': 30.0, 'unit': 'g'},
          {'id': 'sodium', 'consumed': 800.0, 'unit': 'mg'},
        ],
      });
    });

    test('no nutrients are an absent key, not an empty list or a null', () {
      final json = fromHome().toJson();

      expect(json.containsKey('nutrients'), isFalse);
      expect(CalorieWidgetNutrient.listFromJson(json['nutrients']), isEmpty);
    });

    test('nutrients round-trip through the encoded snapshot', () {
      final snapshot = fromHome(nutrients: [fiber, sodium]);

      final decoded = jsonDecode(jsonEncode(snapshot.toJson()))['nutrients'];

      expect(CalorieWidgetNutrient.listFromJson(decoded), [fiber, sodium]);
    });

    test('the nutrients do not need a calorie goal', () {
      final snapshot = fromHome(goalKcal: 0, nutrients: [fiber]);

      expect(snapshot.hasData, isFalse);
      expect(snapshot.nutrients, [fiber]);
    });

    test('a snapshot written before nutrients existed reads without them', () {
      // The shape the one-row widget's app wrote: ring, macros and water.
      final old = <String, Object?>{
        'hasData': true,
        'day': '2026-09-23',
        'offsetMinutes': 0,
        'consumed': 180,
        'goal': 2000,
        'macros': {
          'protein': {'g': 9, 'goalG': 75},
          'carbs': {'g': 20, 'goalG': 300},
          'fat': {'g': 4, 'goalG': 67},
        },
        'water': {'ml': 750, 'goalMl': 1900},
      };

      expect(CalorieWidgetNutrient.listFromJson(old['nutrients']), isEmpty);
      expect(CalorieWidgetMacros.fromJson(old['macros']), isNotNull);
      expect(CalorieWidgetWater.fromJson(old['water']), isNotNull);
    });

    test('a new write keeps every key an older reader decodes', () {
      // An older extension reads these five and ignores the rest.
      final json = fromHome(nutrients: [fiber]).toJson();

      for (final key in [
        'hasData',
        'day',
        'offsetMinutes',
        'consumed',
        'goal',
      ]) {
        expect(json.containsKey(key), isTrue, reason: key);
      }
    });

    test('the widget kinds the app reloads are the extension\'s kinds', () {
      expect(CalorieWidgetSnapshot.iosWidgetKind, 'CalorieProgressWidget');
      expect(
        CalorieWidgetSnapshot.macrosSmallIosWidgetKind,
        'MacrosSmallWidget',
      );
      expect(CalorieWidgetSnapshot.waterSmallIosWidgetKind, 'WaterSmallWidget');
    });
  });

  group('CalorieWidgetSnapshot logical day', () {
    test('a 04:00 boundary files 01:00 under the previous day', () {
      final snapshot = CalorieWidgetSnapshot.fromHome(
        consumedKcal: 100,
        goalKcal: 2000,
        offsetMinutes: 4 * 60,
        now: DateTime(2026, 9, 23, 1, 0),
      );

      expect(snapshot.dayId, '2026-09-22');
      expect(snapshot.isCurrentAt(DateTime(2026, 9, 23, 2, 0)), isTrue);
      expect(snapshot.isCurrentAt(DateTime(2026, 9, 23, 5, 0)), isFalse);
    });

    test('the next boundary is the following day at the offset', () {
      final snapshot = CalorieWidgetSnapshot.fromHome(
        consumedKcal: 100,
        goalKcal: 2000,
        offsetMinutes: 4 * 60,
        now: DateTime(2026, 9, 23, 1, 0),
      );

      expect(snapshot.nextBoundary(), DateTime(2026, 9, 23, 4, 0));
    });

    test('the boundary is a clock time when the clocks change', () {
      // Both 2026 changes in Berlin; a plain day in other zones.
      for (final (now, end) in [
        (DateTime(2026, 10, 25, 1), DateTime(2026, 10, 25, 4)),
        (DateTime(2026, 3, 29, 1), DateTime(2026, 3, 29, 4)),
      ]) {
        final snapshot = CalorieWidgetSnapshot.fromHome(
          consumedKcal: 100,
          goalKcal: 2000,
          offsetMinutes: 4 * 60,
          now: now,
        );
        expect(snapshot.nextBoundary(), end);
        expect(snapshot.isCurrentAt(end), isFalse);
        expect(
          snapshot.isCurrentAt(end.subtract(const Duration(seconds: 1))),
          isTrue,
        );
      }
    });

    test('isCurrentAt follows DayBoundaryCalc for the stored offset', () {
      final now = DateTime(2026, 9, 23, 18, 30);
      final snapshot = CalorieWidgetSnapshot.fromHome(
        consumedKcal: 500,
        goalKcal: 2200,
        offsetMinutes: 0,
        now: now,
      );
      final logical = DayBoundaryCalc.logicalDayOfMinutes(now, 0);

      expect(snapshot.dayId, CalorieWidgetSnapshot.formatDayId(logical));
      expect(snapshot.isCurrentAt(now), isTrue);
      expect(snapshot.isCurrentAt(DateTime(2026, 9, 24, 0, 5)), isFalse);
    });
  });
}
