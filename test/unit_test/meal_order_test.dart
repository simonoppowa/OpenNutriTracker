import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/meal_list_draft.dart';
import 'package:opennutritracker/core/domain/entity/meal_order.dart';

import '../helpers/meals.dart';

const _usualKeys = ['breakfast', 'lunch', 'dinner', 'snack'];
const _usualNames = ['Breakfast', 'Lunch', 'Dinner', 'Snack'];

List<String> _keys(List<IntakeTypeEntity> meals) => [
  for (final meal in meals) meal.key,
];

IntakeTypeEntity _extra(String name) => IntakeTypeEntity.extra(name);

/// #1562: the order of the meals of the day, and the edits of it.
void main() {
  group('a stored order', () {
    List<String> resolved(List<String>? stored, List<String> extraMeals) =>
        _keys(MealOrder.resolve(stored, extraMeals));

    test('that is missing means the usual meals, then the extra ones', () {
      expect(resolved(null, []), _usualKeys);
      expect(resolved(null, ['Supper', 'Brunch']), [
        ..._usualKeys,
        'extra:supper',
        'extra:brunch',
      ]);
      expect(resolved([], ['Supper']), [..._usualKeys, 'extra:supper']);
    });

    test('places an extra meal between the usual ones, under its own '
        'spelling', () {
      final meals = MealOrder.resolve(
        ['breakfast', 'extra:second breakfast', 'lunch', 'dinner', 'snack'],
        ['Second Breakfast'],
      );
      expect(_keys(meals), [
        'breakfast',
        'extra:second breakfast',
        'lunch',
        'dinner',
        'snack',
      ]);
      expect(meals[1].extraMeal, 'Second Breakfast');
    });

    test('from a build that knows fewer meals keeps every meal', () {
      // Without lunch, snack and the second extra meal.
      expect(
        resolved(['extra:early', 'breakfast', 'dinner'], ['Supper', 'Early']),
        [
          'extra:early',
          'breakfast',
          'lunch',
          'dinner',
          'snack',
          'extra:supper',
        ],
      );
    });

    test('ignores repeats, unknown meals and extra meals that are gone', () {
      expect(
        resolved(
          [
            'breakfast',
            'brunch',
            'extra:gone',
            'extra:Supper ',
            'extra:supper',
            'breakfast',
            'extra:',
            '',
            'lunch',
            'dinner',
            'snack',
          ],
          ['Supper'],
        ),
        ['breakfast', 'extra:supper', 'lunch', 'dinner', 'snack'],
      );
    });

    test('keeps an extra meal called like a usual key apart from it', () {
      expect(resolved(['extra:snack', ..._usualKeys], ['snack']), [
        'extra:snack',
        ..._usualKeys,
      ]);
    });

    test('is written only when it says more than the names do', () {
      expect(MealOrder.toStored(mealsWith([])), isNull);
      expect(MealOrder.toStored(mealsWith(['Supper', 'Brunch'])), isNull);
      final moved = [
        _extra('Early'),
        ...mealsWith(['Supper']),
      ];
      final stored = MealOrder.toStored(moved);
      expect(stored, ['extra:early', ..._usualKeys, 'extra:supper']);
      expect(MealOrder.resolve(stored, MealOrder.namesOf(moved)), moved);
    });
  });

  group('a restored order', () {
    final usual = mealsWith([]);

    test('is taken over whole by a profile without extra meals', () {
      final restored = [
        usual[0],
        _extra('Second breakfast'),
        usual[1],
        usual[2],
        _extra('Supper'),
        usual[3],
        _extra('Late'),
      ];
      expect(MealOrder.merge(usual, restored), restored);
    });

    test('adds what is missing in its place and moves nothing', () {
      final own = [
        _extra('Shake'),
        usual[0],
        _extra('Brunch'),
        usual[1],
        usual[2],
        usual[3],
      ];
      final restored = [
        usual[0],
        _extra('Second breakfast'),
        usual[1],
        usual[2],
        usual[3],
        _extra('shake'),
        _extra('Supper'),
      ];
      expect(_keys(MealOrder.merge(own, restored)), [
        'extra:shake',
        'breakfast',
        'extra:brunch',
        'extra:second breakfast',
        'lunch',
        'dinner',
        'snack',
        'extra:supper',
      ]);
    });
  });

  group('editing', () {
    MealListDraft draft(
      List<String> extraMeals, {
      List<String> inDiary = const [],
    }) => MealListDraft(mealsWith(extraMeals), inDiary);

    test('moves a meal one place at a time, to both ends', () {
      final edited = draft(['Supper']);
      final supper = _extra('Supper');
      expect(edited.canMove(supper, up: false), isFalse);
      edited.move(supper, up: false);
      expect(_keys(edited.meals).last, 'extra:supper');

      edited
        ..move(supper, up: true)
        ..move(supper, up: true);
      expect(_keys(edited.meals), [
        'breakfast',
        'lunch',
        'extra:supper',
        'dinner',
        'snack',
      ]);

      edited
        ..move(supper, up: true)
        ..move(supper, up: true)
        ..move(supper, up: true);
      expect(_keys(edited.meals), ['extra:supper', ..._usualKeys]);
      expect(edited.canMove(supper, up: true), isFalse);
      expect(edited.renames, isEmpty);
    });

    test('a rename keeps the place', () {
      final edited = draft(['Supper', 'Late']);
      edited.move(_extra('Supper'), up: true);
      expect(
        edited.rename(_extra('Supper'), '  Second  dinner ', _usualNames),
        isNull,
      );
      expect(_keys(edited.meals), [
        'breakfast',
        'lunch',
        'dinner',
        'extra:second dinner',
        'snack',
        'extra:late',
      ]);
      expect(edited.renames, {'supper': 'Second dinner'});
    });

    test('refuses a blank name and one another meal has', () {
      final edited = draft(['Supper', 'Late']);
      for (final (name, problem) in [
        ('', ExtraMealNameProblem.empty),
        (' \n ', ExtraMealNameProblem.empty),
        ('LATE', ExtraMealNameProblem.taken),
        ('lunch ', ExtraMealNameProblem.taken),
      ]) {
        expect(edited.rename(_extra('Supper'), name, _usualNames), problem);
        expect(edited.add(name, _usualNames), problem);
      }
      expect(edited.meals, mealsWith(['Supper', 'Late']));
      expect(edited.renames, isEmpty);
    });

    test('takes another spelling of the same name', () {
      final edited = draft(['supper'], inDiary: ['supper']);
      expect(edited.rename(_extra('supper'), 'Supper', _usualNames), isNull);
      expect(edited.renames, {'supper': 'Supper'});
      expect(edited.rename(_extra('supper'), 'supper', _usualNames), isNull);
      expect(edited.renames, isEmpty, reason: 'back to what is stored');
    });

    test('does not mix a meal with the entries of a removed one', () {
      final edited = draft(['Late'], inDiary: ['Supper', 'Late']);
      expect(
        edited.rename(_extra('Late'), 'supper', _usualNames),
        ExtraMealNameProblem.inDiary,
      );
      expect(edited.renames, isEmpty);

      // The same when it was removed a moment ago.
      final other = draft(['Late', 'Supper'], inDiary: ['Supper'])
        ..remove(_extra('Supper'));
      expect(
        other.rename(_extra('Late'), 'Supper', _usualNames),
        ExtraMealNameProblem.inDiary,
      );
    });

    test('frees the name of a removed meal without entries', () {
      final edited = draft(['Late', 'Supper'])..remove(_extra('Supper'));
      expect(edited.rename(_extra('Late'), 'Supper', _usualNames), isNull);
      expect(edited.renames, {'late': 'Supper'});
    });

    test('two meals can swap their names', () {
      final edited = draft(['A', 'B'], inDiary: ['A', 'B']);
      expect(edited.rename(_extra('A'), 'C', _usualNames), isNull);
      expect(edited.rename(_extra('B'), 'A', _usualNames), isNull);
      expect(edited.rename(_extra('C'), 'B', _usualNames), isNull);
      expect(edited.renames, {'a': 'B', 'b': 'A'});
    });

    test('a meal renamed and then removed does not lend its name', () {
      final edited = draft(['A', 'B'], inDiary: ['A', 'B']);
      edited
        ..rename(_extra('B'), 'C', _usualNames)
        ..rename(_extra('A'), 'B', _usualNames)
        ..remove(_extra('C'));
      // Entries of B become C and do not end up with those of A.
      expect(edited.renames, {'a': 'B', 'b': 'C'});
      expect(edited.meals, mealsWith(['B']));
    });

    test('the old name can be used for a new meal, which starts empty', () {
      final edited = draft(['Supper'], inDiary: ['Supper']);
      edited.rename(_extra('Supper'), 'Late', _usualNames);
      expect(edited.add('Supper', _usualNames), isNull);
      expect(edited.renames, {'supper': 'Late'});
      // It is not the one the entries belong to any more.
      edited.rename(_extra('Supper'), 'Night', _usualNames);
      expect(edited.renames, {'supper': 'Late'});
    });

    test('a removed meal added again has its entries back', () {
      final edited = draft([], inDiary: ['Supper']);
      expect(edited.add('Supper', _usualNames), isNull);
      expect(edited.rename(_extra('Supper'), 'Late', _usualNames), isNull);
      expect(edited.renames, {'supper': 'Late'});
    });
  });
}
