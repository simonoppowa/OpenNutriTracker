import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/diary_import/domain/diary_import_failure.dart';
import 'package:opennutritracker/features/diary_import/domain/mfp_nutrition_file.dart';

import 'mfp_test_file.dart';

Matcher _refuses(
  DiaryImportFailureReason reason, {
  Object? columns = anything,
  Object? line = anything,
}) => throwsA(
  isA<DiaryImportFailure>()
      .having((f) => f.reason, 'reason', reason)
      .having((f) => f.columns, 'columns', columns)
      .having((f) => f.line, 'line', line),
);

void main() {
  MfpNutritionFile parse(List<String> lines) =>
      MfpNutritionFile.parse(mfpFile(lines));

  /// The one problem of a file that also holds a good line.
  MfpProblemLine problemOf(String line) {
    final file = parse([line, mfpLine('2024-01-31', 'Lunch')]);
    expect(file.entries, hasLength(1));
    return file.problems.single;
  }

  group('columns', () {
    test('are read by name, with the units of the header', () {
      final entry = parse([
        mfpLine('2024-03-04', 'Breakfast', time: '9:05 AM'),
      ]).entries.single;

      expect(entry.day, DateTime.utc(2024, 3, 4));
      expect(entry.mealName, 'Breakfast');
      final totals = entry.totals;
      expect(totals.energyKcal100, 500);
      expect(totals.fat100, 10);
      expect(totals.saturatedFat100, 1);
      expect(totals.polyunsaturatedFat100, 2);
      expect(totals.monounsaturatedFat100, 3);
      expect(totals.transFat100, 0.5);
      expect(totals.cholesterol100, 20);
      expect(totals.sodium100, 300);
      expect(totals.potassium100, 400);
      expect(totals.carbohydrates100, 60);
      expect(totals.fiber100, 5);
      expect(totals.sugars100, 6);
      expect(totals.proteins100, 40);
    });

    test('without a unit in the header and in percent are left out', () {
      final totals = parse([
        mfpLine('2024-03-04', 'Breakfast'),
      ]).entries.single.totals;
      expect(totals.vitaminA100, isNull);
      expect(totals.vitaminC100, isNull);
      expect(totals.calcium100, isNull);
      expect(totals.iron100, isNull);
    });

    test('may stand in another order, and optional ones may be missing', () {
      final file = MfpNutritionFile.parse(
        'Protein (g),Carbohydrates (g),Fat (g),Calories,Meal,Date\n'
        '1.0,2.0,3.0,40.0,Lunch,2024-03-04\n',
      );
      final totals = file.entries.single.totals;
      expect(totals.proteins100, 1);
      expect(totals.carbohydrates100, 2);
      expect(totals.fat100, 3);
      expect(totals.energyKcal100, 40);
      expect(totals.sodium100, isNull);
    });

    test('that do not fit refuse the file and are named', () {
      expect(
        () => MfpNutritionFile.parse('Date,Exercise,Type\n2024-03-04,Run,x'),
        _refuses(
          DiaryImportFailureReason.wrongColumns,
          columns: [
            'Meal',
            'Calories',
            'Fat (g)',
            'Carbohydrates (g)',
            'Protein (g)',
          ],
        ),
      );
      // Energy of an unknown unit is not calories.
      expect(
        () => MfpNutritionFile.parse(
          mfpFile([]).replaceFirst('Calories', 'Energy'),
        ),
        _refuses(DiaryImportFailureReason.wrongColumns, columns: ['Calories']),
      );
      expect(
        () => MfpNutritionFile.parse(
          mfpFile([]).replaceFirst('Sugar', 'Calories'),
        ),
        _refuses(DiaryImportFailureReason.wrongColumns, columns: ['Calories']),
      );
      expect(
        () => MfpNutritionFile.parse(''),
        _refuses(DiaryImportFailureReason.wrongColumns),
      );
    });
  });

  group('values', () {
    test('an empty cell is unknown, a zero is zero', () {
      final totals = parse([
        mfpLine('2024-03-04', 'Lunch', fat: '', carbs: '0.0', sodium: ''),
      ]).entries.single.totals;
      expect(totals.fat100, isNull);
      expect(totals.sodium100, isNull);
      expect(totals.carbohydrates100, 0);
    });

    test('a line without calories is a problem, zero calories are not', () {
      expect(
        problemOf(mfpLine('2024-03-04', 'Lunch', kcal: '')).problem,
        MfpLineProblem.noCalories,
      );
      expect(
        parse([
          mfpLine('2024-03-04', 'Lunch', kcal: '0.0'),
        ]).entries.single.totals.energyKcal100,
        0,
      );
    });

    test('numbers that are unclear are problems, not guesses', () {
      for (final value in [
        '1.234',
        '"1,234"',
        '"1,234.5"',
        '1 234.0',
        '-5.0',
        '1e3',
        'NaN',
        'Infinity',
        '1234567.0',
        '12 g',
      ]) {
        final problem = problemOf(mfpLine('2024-03-04', 'Lunch', fat: value));
        expect(problem.problem, MfpLineProblem.unclearNumber, reason: value);
        expect(problem.column, 'Fat (g)');
        expect(problem.line, 2);
      }
    });

    test('decimal commas count in a file with semicolons or quotes', () {
      final semicolons = MfpNutritionFile.parse(
        'Date;Meal;Calories;Fat (g);Carbohydrates (g);Protein (g)\n'
        '2024-03-04;Lunch;518,5;10,25;0,125;40\n',
      ).entries.single.totals;
      expect(semicolons.energyKcal100, 518.5);
      expect(semicolons.fat100, 10.25);
      expect(semicolons.carbohydrates100, 0.125);
      expect(semicolons.proteins100, 40);
      expect(
        parse([
          mfpLine('2024-03-04', 'Lunch', fat: '"10,5"'),
        ]).entries.single.totals.fat100,
        10.5,
      );
    });

    test('unquoted decimal commas do not shift values into other columns', () {
      const header =
          'Date,Meal,Calories,Fat (g),Carbohydrates (g),Protein (g),Note\n';
      final file = MfpNutritionFile.parse(
        '$header'
        '2024-03-04,Lunch,518,5,10,5,60,5,40,5,a note\n'
        '2024-03-05,Lunch,518.0,10.0,60.0,40.0,\n',
      );
      expect(file.entries.single.day.day, 5);
      expect(file.problems.single.problem, MfpLineProblem.wrongCellCount);
    });

    test('energy that looks like kilojoules is pointed out', () {
      final kilojoules = List.generate(
        3,
        (i) => mfpLine('2024-03-0${i + 1}', 'Lunch', kcal: '2050.0'),
      );
      expect(parse(kilojoules).looksLikeKilojoules, isTrue);
      expect(
        parse([mfpLine('2024-03-04', 'Lunch')]).looksLikeKilojoules,
        isFalse,
      );
      // Only calories typed in: there is nothing to compare them with.
      expect(
        parse([
          mfpLine('2024-03-04', 'Lunch', fat: '0.0', carbs: '', protein: '0.0'),
        ]).looksLikeKilojoules,
        isFalse,
      );
    });
  });

  group('dates', () {
    test('in another form are never guessed', () {
      for (final date in ['03/04/2024', '3.4.2024', '2024/03/04', '25-12-24']) {
        expect(
          problemOf(mfpLine(date, 'Lunch')).problem,
          MfpLineProblem.ambiguousDate,
          reason: date,
        );
      }
      expect(
        () => parse([mfpLine('03/04/2024', 'Lunch')]),
        _refuses(DiaryImportFailureReason.wrongDateFormat),
      );
    });

    test('that do not exist are problems', () {
      for (final date in [
        '2024-02-30',
        '2024-13-01',
        '2024-00-10',
        '0001-01-01',
      ]) {
        expect(
          problemOf(mfpLine(date, 'Lunch')).problem,
          MfpLineProblem.impossibleDate,
          reason: date,
        );
      }
      expect(parse([mfpLine('2024-02-29', 'Lunch')]).entries, hasLength(1));
    });
  });

  group('lines', () {
    test('a byte order mark, bare line feeds and blank lines are fine', () {
      final text = mfpFile([
        mfpLine('2024-03-04', 'Lunch'),
        '',
        mfpLine('2024-03-05', 'Lunch'),
      ]);
      for (final variant in [
        '\uFEFF$text',
        text.replaceAll('\r\n', '\n'),
        text.replaceAll('\r\n', '\r'),
        text.trimRight(),
      ]) {
        final file = MfpNutritionFile.parse(variant);
        expect(file.entries, hasLength(2));
        expect(file.problems, isEmpty);
      }
    });

    test('a quoted note may hold commas, quotes and line breaks', () {
      final file = parse([
        mfpLine('2024-03-04', 'Lunch', note: '"felt ""fine"",\nslept well"'),
        mfpLine('2024-03-05', 'Lunch'),
      ]);
      expect(file.entries, hasLength(2));
      expect(file.problems, isEmpty);
    });

    test('an unquoted note leaves its further lines as problems', () {
      final file = parse([
        mfpLine('2024-03-04', 'Lunch', note: 'tired, hungry'),
        'and cold, too',
        mfpLine('2024-03-05', 'Lunch'),
      ]);
      expect(file.entries, hasLength(2));
      expect(file.problems.single.problem, MfpLineProblem.noDate);
      expect(file.problems.single.line, 3);
    });

    test('a stray quote never swallows entries', () {
      expect(
        () => parse([
          mfpLine('2024-03-04', 'Lunch', note: '"never closed'),
          mfpLine('2024-03-05', 'Lunch'),
          mfpLine('2024-03-06', 'Lunch', note: 'end"'),
        ]),
        _refuses(DiaryImportFailureReason.damagedQuotes, line: 2),
      );
      expect(
        () => parse([mfpLine('2024-03-04', 'Lunch', note: '"open')]),
        _refuses(DiaryImportFailureReason.damagedQuotes, line: 2),
      );
    });

    test('nor does it where every cell is quoted', () {
      String quoted(String day, String note) =>
          '"$day","Lunch","500.0","1.0","2.0","3.0",$note';
      for (final note in ['"pan 5""', '"never closed']) {
        expect(
          () => MfpNutritionFile.parse(
            [
              '"Date","Meal","Calories","Fat (g)","Carbohydrates (g)",'
                  '"Protein (g)","Note"',
              quoted('2024-03-04', note),
              quoted('2024-03-05', '""'),
              quoted('2024-03-06', '""'),
            ].join('\n'),
          ),
          _refuses(DiaryImportFailureReason.damagedQuotes, line: 2),
          reason: note,
        );
      }
    });

    test('a line cut short is a problem', () {
      final cut = mfpLine('2024-03-04', 'Lunch').substring(0, 30);
      expect(problemOf(cut).problem, MfpLineProblem.wrongCellCount);
    });

    test('a line without a meal is a problem', () {
      expect(
        problemOf(mfpLine('2024-03-04', ' ')).problem,
        MfpLineProblem.noMeal,
      );
    });

    test('a file without a usable line is refused', () {
      expect(() => parse([]), _refuses(DiaryImportFailureReason.noEntries));
    });

    test('more lines than any diary has are refused', () {
      expect(
        () => parse(List.filled(100001, mfpLine('2024-03-04', 'Lunch'))),
        _refuses(DiaryImportFailureReason.tooLarge),
      );
    });

    test('a meal name is cut to a sane length and stripped of controls', () {
      final name = parse([
        mfpLine('2024-03-04', '\u0007 Second\t breakfast ${'x' * 500}'),
      ]).entries.single.mealName;
      expect(name, startsWith('Second breakfast x'));
      expect(name, hasLength(100));
    });
  });

  group('ids', () {
    test('are the same for the same line in another file', () {
      final line = mfpLine('2024-03-04', 'Lunch', time: '1:00 PM');
      expect(
        parse([line]).entries.single.id,
        parse([mfpLine('2024-03-03', 'Lunch'), line]).entries.last.id,
      );
    });

    test('tell apart two lines of one meal', () {
      final entries = parse([
        mfpLine('2024-03-04', 'Lunch', time: '1:00 PM'),
        mfpLine('2024-03-04', 'Lunch', time: '2:00 PM'),
        mfpLine('2024-03-04', 'Lunch'),
        mfpLine('2024-03-04', 'Lunch'),
      ]).entries;
      expect({for (final entry in entries) entry.id}, hasLength(4));
    });
  });
}
