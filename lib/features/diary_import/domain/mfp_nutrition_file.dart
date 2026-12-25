import 'package:opennutritracker/core/utils/id_generator.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/diary_import/domain/csv_records.dart';
import 'package:opennutritracker/features/diary_import/domain/diary_import_failure.dart';

/// What a line of the file turned out to be.
sealed class MfpLine {
  const MfpLine();
}

/// One meal of one day, as MyFitnessPal summed it up.
class MfpMealEntry extends MfpLine {
  /// The same line of a later export gets the same id, so an entry is
  /// recognised as imported already.
  final String id;

  /// The diary day as a label: midnight UTC, like a tapped calendar cell.
  final DateTime day;

  /// The meal's name in MyFitnessPal, which the user can choose there.
  final String mealName;

  /// The totals of the meal. Null where the file has an empty cell.
  final MealNutrimentsEntity totals;

  const MfpMealEntry({
    required this.id,
    required this.day,
    required this.mealName,
    required this.totals,
  });
}

enum MfpLineProblem {
  /// The first cell holds no date: often a further line of a diary note.
  noDate,

  /// A date written in another form, such as 03/04/2024.
  ambiguousDate,

  /// Written as year-month-day, but there is no such day.
  impossibleDate,
  noMeal,
  noCalories,

  /// Not a plain number, or one that can be read two ways, such as 1,234.
  unclearNumber,

  /// More or fewer cells than the header has.
  wrongCellCount,
}

/// A line that is left out, and why.
class MfpProblemLine extends MfpLine {
  final int line;
  final MfpLineProblem problem;

  /// The column [MfpLineProblem.unclearNumber] is about.
  final String? column;

  const MfpProblemLine(this.line, this.problem, {this.column});
}

/// MyFitnessPal's nutrition file, read by the names in its header.
///
/// The format and where each fact about it comes from are in
/// `docs/diary-import.md`. What does not fit is refused or listed in
/// [problems]; nothing is guessed.
class MfpNutritionFile {
  static const requiredColumns = [
    'Date',
    'Meal',
    'Calories',
    'Fat (g)',
    'Carbohydrates (g)',
    'Protein (g)',
  ];

  static const _maxLines = 100000;
  static const _maxMealNameLength = 100;

  final List<MfpMealEntry> entries;
  final List<MfpProblemLine> problems;

  /// The energy is about 4.2 times what the macros add up to, the factor
  /// between kilojoules and kilocalories, though the column says calories.
  final bool looksLikeKilojoules;

  const MfpNutritionFile({
    required this.entries,
    this.problems = const [],
    this.looksLikeKilojoules = false,
  });

  static final _isoDate = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');
  static final _otherDate = RegExp(
    r'^\d{1,4}\s*[-/.]\s*\d{1,2}\s*[-/.]\s*\d{1,4}\.?$',
  );
  static final _number = RegExp(r'^(\d{1,6})(?:([.,])(\d{1,6}))?$');

  factory MfpNutritionFile.parse(String text) {
    final content = text.startsWith('\uFEFF') ? text.substring(1) : text;
    final (:delimiter, :columns, :width) = _readHeader(content);
    final List<CsvRecord> records;
    try {
      records = readCsvRecords(
        content,
        delimiter: delimiter,
        maxRecords: _maxLines,
        startsRecord: RegExp(
          r'"?\d{4}-\d{2}-\d{2}"?' + RegExp.escape(delimiter),
        ),
      );
    } on CsvQuoteException catch (e) {
      throw DiaryImportFailure(
        DiaryImportFailureReason.damagedQuotes,
        line: e.line,
      );
    } on CsvTooManyRecordsException {
      throw const DiaryImportFailure(DiaryImportFailureReason.tooLarge);
    }

    final entries = <MfpMealEntry>[];
    final problems = <MfpProblemLine>[];
    final seen = <String, int>{};
    for (final record in records.skip(1)) {
      switch (_readLine(record, columns, width, seen)) {
        case final MfpMealEntry entry:
          entries.add(entry);
        case final MfpProblemLine problem:
          problems.add(problem);
      }
    }
    if (entries.isEmpty) {
      throw DiaryImportFailure(
        problems.any((p) => p.problem == MfpLineProblem.ambiguousDate)
            ? DiaryImportFailureReason.wrongDateFormat
            : DiaryImportFailureReason.noEntries,
      );
    }
    return MfpNutritionFile(
      entries: entries,
      problems: problems,
      looksLikeKilojoules: _looksLikeKilojoules(entries),
    );
  }

  /// Finds the separator that makes the header name every required column.
  /// MyFitnessPal writes commas; a spreadsheet may save the file with
  /// semicolons or tabs.
  static ({String delimiter, Map<String, int> columns, int width}) _readHeader(
    String content,
  ) {
    final header = content
        .trimLeft()
        .split(RegExp(r'[\r\n]'))
        .first
        .replaceAll('"', '');
    var missing = requiredColumns;
    for (final delimiter in const [',', ';', '\t']) {
      final names = [
        for (final name in header.split(delimiter)) name.trim().toLowerCase(),
      ];
      bool isMissing(String column) =>
          names.where((name) => name == column.toLowerCase()).length != 1;
      final missingHere = requiredColumns.where(isMissing).toList();
      if (missingHere.isEmpty) {
        return (
          delimiter: delimiter,
          columns: {for (final (i, name) in names.indexed) name: i},
          width: names.length,
        );
      }
      if (missingHere.length < missing.length) missing = missingHere;
    }
    throw DiaryImportFailure(
      DiaryImportFailureReason.wrongColumns,
      columns: missing,
    );
  }

  static MfpLine _readLine(
    CsvRecord record,
    Map<String, int> columns,
    int width,
    Map<String, int> seen,
  ) {
    final cells = record.cells;
    MfpProblemLine problem(MfpLineProblem problem, {String? column}) =>
        MfpProblemLine(record.line, problem, column: column);
    String cell(String column) {
      final index = columns[column.toLowerCase()];
      return index == null || index >= cells.length ? '' : cells[index].trim();
    }

    final date = cell('Date');
    final iso = _isoDate.firstMatch(date);
    if (iso == null) {
      return problem(
        _otherDate.hasMatch(date)
            ? MfpLineProblem.ambiguousDate
            : MfpLineProblem.noDate,
      );
    }
    final [year, month, dayOfMonth] = [
      for (var group = 1; group <= 3; group++) int.parse(iso.group(group)!),
    ];
    final day = DateTime.utc(year, month, dayOfMonth);
    // DateTime turns the 30th of February into the 1st of March.
    if (day.month != month ||
        day.day != dayOfMonth ||
        year < 2000 ||
        year > 2100) {
      return problem(MfpLineProblem.impossibleDate);
    }

    if (cells.length != width && !_isUnquotedNote(cells, columns, width)) {
      return problem(MfpLineProblem.wrongCellCount);
    }

    final meal = _cleanName(cell('Meal'));
    if (meal.isEmpty) return problem(MfpLineProblem.noMeal);

    final values = <String, double?>{};
    for (final column in _numberColumns) {
      final raw = cell(column);
      if (raw.isEmpty) continue;
      final value = _parseNumber(raw);
      if (value == null) {
        return problem(MfpLineProblem.unclearNumber, column: column);
      }
      values[column] = value;
    }
    if (values['Calories'] == null) return problem(MfpLineProblem.noCalories);

    // Two groups of foods logged at different times are two lines of one
    // meal; lines without a time are told apart by their order.
    final identity = [date, meal.toLowerCase(), cell('Time')].join('|');
    final occurrence = seen[identity] = (seen[identity] ?? 0) + 1;
    return MfpMealEntry(
      id: IdGenerator.getContentID('myfitnesspal|$identity|$occurrence'),
      day: day,
      mealName: meal,
      // Vitamin A, Vitamin C, Calcium and Iron are left out: the header
      // names no unit, and the values look like percentages of a daily need.
      totals: MealNutrimentsEntity(
        energyKcal100: values['Calories'],
        carbohydrates100: values['Carbohydrates (g)'],
        fat100: values['Fat (g)'],
        proteins100: values['Protein (g)'],
        sugars100: values['Sugar'],
        saturatedFat100: values['Saturated Fat'],
        fiber100: values['Fiber'],
        monounsaturatedFat100: values['Monounsaturated Fat'],
        polyunsaturatedFat100: values['Polyunsaturated Fat'],
        transFat100: values['Trans Fat'],
        cholesterol100: values['Cholesterol'],
        sodium100: values['Sodium (mg)'],
        potassium100: values['Potassium'],
      ),
    );
  }

  static const _numberColumns = [
    'Calories',
    'Fat (g)',
    'Saturated Fat',
    'Polyunsaturated Fat',
    'Monounsaturated Fat',
    'Trans Fat',
    'Cholesterol',
    'Sodium (mg)',
    'Potassium',
    'Carbohydrates (g)',
    'Fiber',
    'Sugar',
    'Protein (g)',
  ];

  /// Whether the cells past the header's [width] are the commas of a note.
  /// Older exports write the note, the last column, without quotes.
  ///
  /// Numbers with a decimal comma and no quotes also give too many cells,
  /// and would shift every value one column on. MyFitnessPal writes each
  /// number with a decimal point, and split numbers have none.
  static bool _isUnquotedNote(
    List<String> cells,
    Map<String, int> columns,
    int width,
  ) =>
      cells.length > width &&
      columns['note'] == width - 1 &&
      _numberColumns.every((column) {
        final index = columns[column.toLowerCase()];
        return index == null ||
            cells[index].trim().isEmpty ||
            cells[index].contains('.');
      });

  /// The number in [raw], or null when it is not one, is negative, or could
  /// be read two ways: 1,234 and 1.234 are a thousand and more in one
  /// country, and a little over one in another.
  static double? _parseNumber(String raw) {
    final match = _number.firstMatch(raw);
    if (match == null) return null;
    final whole = match.group(1)!;
    final fraction = match.group(3);
    if (fraction == null) return double.parse(whole);
    if (fraction.length == 3 && whole.length <= 3 && int.parse(whole) != 0) {
      return null;
    }
    return double.parse('$whole.$fraction');
  }

  static String _cleanName(String raw) {
    final name = raw.replaceAll(RegExp(r'[\s\x00-\x1f\x7f]+'), ' ').trim();
    if (name.length <= _maxMealNameLength) return name;
    return String.fromCharCodes(name.runes.take(_maxMealNameLength)).trim();
  }

  static bool _looksLikeKilojoules(List<MfpMealEntry> entries) {
    final ratios = <double>[];
    for (final entry in entries) {
      final totals = entry.totals;
      final fromMacros =
          4 * (totals.carbohydrates100 ?? 0) +
          4 * (totals.proteins100 ?? 0) +
          9 * (totals.fat100 ?? 0);
      if (fromMacros >= 50) ratios.add(totals.energyKcal100! / fromMacros);
    }
    if (ratios.isEmpty) return false;
    ratios.sort();
    final median = ratios[ratios.length ~/ 2];
    return median > 3.6 && median < 4.8;
  }
}
