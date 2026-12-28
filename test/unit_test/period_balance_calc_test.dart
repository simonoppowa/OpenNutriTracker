import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/logged_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/features/trends/presentation/period_balance_calc.dart';

// #1507: Trends adds up what was eaten over the period and the goals of the
// same days, so one day over its average goal no longer reads as a mistake.

final _today = DateTime(2026, 8, 20);

LoggedDayEntity _logged({
  int entries = 1,
  int? energy,
  int? carbs,
  int? fat,
  int? protein,
}) => LoggedDayEntity(
  entries: entries,
  withEnergy: energy ?? entries,
  withCarbs: carbs ?? entries,
  withFat: fat ?? entries,
  withProtein: protein ?? entries,
);

TrackedDayEntity _row(
  DateTime day, {
  double kcal = 2000,
  double kcalGoal = 2000,
  double? carbs = 100,
  double? carbsGoal = 200,
  double? fat = 50,
  double? fatGoal = 60,
  double? protein = 70,
  double? proteinGoal = 80,
}) => TrackedDayEntity(
  day: day,
  calorieGoal: kcalGoal,
  caloriesTracked: kcal,
  carbsGoal: carbsGoal,
  carbsTracked: carbs,
  fatGoal: fatGoal,
  fatTracked: fat,
  proteinGoal: proteinGoal,
  proteinTracked: protein,
);

PeriodBalance _balance(
  List<TrackedDayEntity> rows,
  Map<String, LoggedDayEntity> logged, {
  int windowDays = 7,
  DateTime? today,
}) => periodBalance(
  trackedDays: rows,
  logged: logged,
  windowDays: windowDays,
  today: today ?? _today,
);

void main() {
  test('a high-activity day is measured against its own raised goal', () {
    final balance = _balance(
      [
        _row(DateTime(2026, 8, 18), kcal: 2000, kcalGoal: 2000),
        // 900 kcal of exercise raised this day's goal, and it was eaten.
        _row(DateTime(2026, 8, 19), kcal: 2850, kcalGoal: 2900),
      ],
      {'2026-08-18': _logged(), '2026-08-19': _logged()},
    );

    expect(balance.energy.intake, 4850);
    expect(balance.energy.goal, 4900);
    expect(balance.energy.days, 2);
  });

  test('macros are summed against their own goals', () {
    final balance = _balance(
      [
        _row(DateTime(2026, 8, 18)),
        _row(DateTime(2026, 8, 19), carbs: 250, fat: 10, protein: 90),
      ],
      {'2026-08-18': _logged(), '2026-08-19': _logged()},
    );

    expect((balance.carbs.intake, balance.carbs.goal), (350, 400));
    expect((balance.fat.intake, balance.fat.goal), (60, 120));
    expect((balance.protein.intake, balance.protein.goal), (160, 160));
  });

  group('days without data', () {
    test('a day with nothing logged leaves its goal out too', () {
      final balance = _balance(
        [
          _row(DateTime(2026, 8, 18), kcal: 1900),
          // Only an activity: a row with a goal and nothing eaten.
          _row(DateTime(2026, 8, 19), kcal: 0, kcalGoal: 2600),
        ],
        {'2026-08-18': _logged()},
      );

      expect(balance.loggedDayCount, 1);
      expect((balance.energy.intake, balance.energy.goal), (1900, 2000));
    });

    test('a rounding residue on an emptied day does not count as logged', () {
      final balance = _balance([
        _row(DateTime(2026, 8, 19), kcal: 1e-13),
      ], const {});

      expect(balance.loggedDayCount, 0);
      expect(balance.energy.days, 0);
    });

    test('a measured zero counts against the goal', () {
      // Black coffee: logged, with a real value of 0 kcal.
      final balance = _balance(
        [_row(DateTime(2026, 8, 19), kcal: 0, carbs: 0)],
        {'2026-08-19': _logged()},
      );

      expect((balance.energy.intake, balance.energy.goal), (0, 2000));
      expect(balance.energy.days, 1);
      expect(balance.energy.incomplete, isFalse);
      expect(balance.carbs.days, 1);
    });

    test('a macro no entry has a value for is no data, not 0 g', () {
      final balance = _balance(
        [_row(DateTime(2026, 8, 19), protein: 0)],
        {'2026-08-19': _logged(entries: 2, protein: 0)},
      );

      expect(balance.protein.days, 0);
      expect(balance.protein.goal, 0);
      expect(balance.protein.incomplete, isFalse);
      expect(balance.energy.days, 1);
    });

    test('a macro some entries lack is counted and flagged', () {
      final balance = _balance(
        [_row(DateTime(2026, 8, 19), protein: 30)],
        {'2026-08-19': _logged(entries: 3, protein: 2)},
      );

      expect(balance.protein.intake, 30);
      expect(balance.protein.days, 1);
      expect(balance.protein.incomplete, isTrue);
      expect(balance.fat.incomplete, isFalse);
    });

    test('a day without a usable goal is left out of that figure only', () {
      final balance = _balance(
        [
          _row(DateTime(2026, 8, 17), carbsGoal: null),
          _row(DateTime(2026, 8, 18), kcalGoal: 0),
          _row(DateTime(2026, 8, 19), fatGoal: -5, proteinGoal: double.nan),
        ],
        {
          '2026-08-17': _logged(),
          '2026-08-18': _logged(),
          '2026-08-19': _logged(),
        },
      );

      expect(balance.loggedDayCount, 3);
      expect(balance.energy.days, 2);
      expect(balance.carbs.days, 2);
      expect(balance.fat.days, 2);
      expect(balance.protein.days, 2);
      expect(balance.protein.goal, 160);
    });

    test('a logged day without a row or without a total is not summed', () {
      final balance = _balance(
        [_row(DateTime(2026, 8, 19), carbs: null)],
        {'2026-08-18': _logged(), '2026-08-19': _logged()},
      );

      expect(balance.loggedDayCount, 2);
      expect(balance.energy.days, 1);
      expect(balance.carbs.days, 0);
    });

    test('an empty history gives no data', () {
      final balance = _balance(const [], const {});

      expect(balance.loggedDayCount, 0);
      expect(balance.includesToday, isFalse);
      expect(balance.energy.days, 0);
    });
  });

  group('the window', () {
    test('runs from its first day to today and no further', () {
      final days = [
        for (final d in [13, 14, 20, 21]) DateTime(2026, 8, d),
      ];
      final balance = _balance(
        [for (final day in days) _row(day, kcal: day.day.toDouble())],
        {for (final d in days) '2026-08-${d.day}': _logged()},
      );

      expect(balance.loggedDayCount, 2);
      expect(balance.energy.intake, 14 + 20);
      expect(balance.includesToday, isTrue);
    });

    test('ignores the time of day of today and of a row', () {
      final balance = _balance(
        [_row(DateTime(2026, 8, 20, 9, 30))],
        {'2026-08-20': _logged()},
        windowDays: 1,
        today: DateTime(2026, 8, 20, 23, 59),
      );

      expect(balance.energy.days, 1);
      expect(balance.includesToday, isTrue);
    });

    test('today is not named while it has no entry', () {
      final balance = _balance(
        [_row(DateTime(2026, 8, 19)), _row(_today, kcal: 0)],
        {'2026-08-19': _logged()},
      );

      expect(balance.includesToday, isFalse);
    });

    // Dart only knows the process zone; `just test_dst` runs this file under
    // Europe/Berlin, elsewhere these skip.
    for (final (name, change, hours) in [
      ('spring-forward', DateTime(2026, 3, 29), 23),
      ('fall-back', DateTime(2026, 10, 25), 25),
    ]) {
      final dayLength = DateTime(
        change.year,
        change.month,
        change.day + 1,
      ).difference(change).inHours;
      test(
        'across a $name counts every day once',
        () {
          final days = [
            for (var i = -3; i <= 3; i++)
              DateTime(change.year, change.month, change.day + i),
          ];
          String two(int value) => '$value'.padLeft(2, '0');
          final balance = _balance(
            [for (final day in days) _row(day, kcal: 100)],
            {
              for (final d in days)
                '${d.year}-${two(d.month)}-${two(d.day)}': _logged(),
            },
            today: days.last,
          );

          expect(balance.loggedDayCount, 7);
          expect(balance.energy.intake, 700);
          expect(balance.energy.goal, 14000);
        },
        skip: dayLength == hours
            ? null
            : 'no $name in this zone; run `just test_dst`',
      );
    }
  });
}
