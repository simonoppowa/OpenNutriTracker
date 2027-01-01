import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_nutriments_dbo.dart';
import 'package:opennutritracker/core/data/dbo/physical_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/utils/calc/logged_time.dart';
import 'package:opennutritracker/core/utils/csv_row_parser.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/extra_meal_name.dart';
import 'package:opennutritracker/core/utils/web_url.dart';
import 'package:opennutritracker/core/utils/strict_import_values.dart';

/// Serializes the three exportable Hive datasets (intakes, user activities,
/// tracked days) to flat CSV alongside the existing JSON export. The same
/// utility offers a `parse...FromCsv` symmetry for each format so a round
/// trip (export -> import) lands at structurally-equal DBOs. The
/// `csv_meal_importer.dart` already in the codebase only knew how to
/// import *custom meals*; this module fills the missing leg for the
/// settings-screen export bundle.
///
/// Why CSV when JSON is already produced: see issues #40 and #132. A
/// plaintext column format is easier to inspect in a spreadsheet, easier
/// to diff under a Syncthing-style sync, and friendlier for the user
/// keeping a long-running backup outside the app's encrypted Hive box.
/// The JSON file remains the canonical export the app re-imports from;
/// the CSV sits next to it for human convenience and external tooling.
class CsvDataExporter {
  // Intake columns. Order matters for the generated CSV; the parser is
  // header-driven and tolerates re-ordering.
  static const intakeColumns = <String>[
    'id',
    'date_time',
    'type',
    'amount',
    'unit',
    'meal_code',
    'meal_name',
    'meal_brands',
    'meal_source',
    'meal_quantity',
    'meal_unit',
    'meal_serving_quantity',
    'meal_serving_unit',
    'meal_serving_size',
    'meal_thumbnail_url',
    'meal_main_image_url',
    'meal_url',
    'kcal_per_100g',
    'carbs_per_100g',
    'fat_per_100g',
    'protein_per_100g',
    'sugars_per_100g',
    'saturated_fat_per_100g',
    'fiber_per_100g',
    'monounsaturated_fat_per_100g',
    'polyunsaturated_fat_per_100g',
    'trans_fat_per_100g',
    'cholesterol_per_100g',
    'sodium_per_100g',
    'potassium_per_100g',
    'magnesium_per_100g',
    'calcium_per_100g',
    'iron_per_100g',
    'zinc_per_100g',
    'phosphorus_per_100g',
    'vitamin_a_per_100g',
    'vitamin_c_per_100g',
    'vitamin_d_per_100g',
    'vitamin_b6_per_100g',
    'vitamin_b12_per_100g',
    'niacin_per_100g',
    // Appended last so an older CSV still parses. Mirrors
    // `MealDBO.dataVersion`: a row with `meal_source` of `off` and no value
    // here was written before #775 and holds its micronutrients in raw
    // grams, which the importer scales into app units (#1152).
    'meal_data_version',
    // Mirrors `IntakeDBO.loggedUtcOffsetMinutes`: the zone `date_time` was
    // logged in. Absent from files of builds up to 2.7.0.
    'logged_utc_offset_minutes',
    // Where the food comes from: `MealDBO.detailed`, without which a
    // corrected Open Food Facts product is replaced by the original when
    // opened, `backendSource`, without which every other database is
    // credited to FoodData Central, and `machineTranslatedName`. Absent
    // from files of builds up to 2.7.0.
    'meal_detailed',
    'meal_backend_source',
    'meal_machine_translated_name',
    // Appended last for the same reason. The name of the extra meal the
    // entry is in (#1562); `type` is then `snack`, which is where a build
    // without this column lists it.
    'extra_meal',
    // Appended after them, so older files read the same. Mirrors
    // `MealDBO.fixedTotals` (#705): `true` on a Quick Add saved without a
    // weight, empty everywhere else.
    'meal_fixed_totals',
    // Appended last for the same reason (#1624).
    'thiamin_per_100g',
    'riboflavin_per_100g',
    'pantothenic_acid_per_100g',
    'folate_total_per_100g',
    'vitamin_e_per_100g',
    'vitamin_k_per_100g',
    'copper_per_100g',
    'manganese_per_100g',
    'selenium_per_100g',
  ];

  static const userActivityColumns = <String>[
    'id',
    'date',
    'duration',
    'burned_kcal',
    'activity_code',
    'specific_activity',
    'description',
    'mets',
    'tags',
    'type',
    // Appended after the original ten so an older CSV still parses: the
    // parser is header-driven and reads a missing column as null.
    'user_kcal',
    'external_id',
    'source_reported_kcal',
    'logged_utc_offset_minutes',
  ];

  static const trackedDayColumns = <String>[
    'day',
    'calorie_goal',
    'calories_tracked',
    'carbs_goal',
    'carbs_tracked',
    'fat_goal',
    'fat_tracked',
    'protein_goal',
    'protein_tracked',
    // Appended for #642, so older readers still find their columns.
    'macro_goals_in_grams',
  ];

  /// Build the intakes CSV string from a list of [IntakeDBO]. Each row
  /// flattens the embedded [MealDBO] and its nutriments so the file can
  /// be opened in a spreadsheet without further joins.
  ///
  /// The quantity and URL are cleaned the way the importer cleans them
  /// (#1476), so a row stored with `"137,0"` or a `javascript:` URL before
  /// 2.6.0 cannot carry either into a backup an older build restores.
  static String intakesToCsv(List<IntakeDBO> intakes) {
    final buf = StringBuffer();
    buf.writeln(intakeColumns.join(','));
    for (final intake in intakes) {
      final meal = intake.meal;
      final n = meal.nutriments;
      final cells = <String>[
        _cell(intake.id),
        _cell(
          LoggedTime.exportText(intake.dateTime, intake.loggedUtcOffsetMinutes),
        ),
        _cell(intake.type.name),
        _num(intake.amount),
        _cell(intake.unit),
        _cell(meal.code),
        _cell(meal.name),
        _cell(meal.brands),
        _cell(meal.source.name),
        _cell(meal.mealQuantity?.withDotDecimal()),
        _cell(meal.mealUnit),
        _num(meal.servingQuantity),
        _cell(meal.servingUnit),
        _cell(meal.servingSize),
        _cell(meal.thumbnailImageUrl),
        _cell(meal.mainImageUrl),
        _cell(normalizeWebUrl(meal.url)),
        _num(n.energyKcal100),
        _num(n.carbohydrates100),
        _num(n.fat100),
        _num(n.proteins100),
        _num(n.sugars100),
        _num(n.saturatedFat100),
        _num(n.fiber100),
        _num(n.monounsaturatedFat100),
        _num(n.polyunsaturatedFat100),
        _num(n.transFat100),
        _num(n.cholesterol100),
        _num(n.sodium100),
        _num(n.potassium100),
        _num(n.magnesium100),
        _num(n.calcium100),
        _num(n.iron100),
        _num(n.zinc100),
        _num(n.phosphorus100),
        _num(n.vitaminA100),
        _num(n.vitaminC100),
        _num(n.vitaminD100),
        _num(n.vitaminB6100),
        _num(n.vitaminB12100),
        _num(n.niacin100),
        _num(meal.dataVersion?.toDouble()),
        _offsetCell(intake.dateTime, intake.loggedUtcOffsetMinutes),
        _flag(meal.detailed),
        _cell(meal.backendSource),
        _flag(meal.machineTranslatedName),
        _cell(ExtraMealName.clean(intake.extraMeal)),
        _cell(meal.fixedTotals == true ? 'true' : null),
        _num(n.thiamin100),
        _num(n.riboflavin100),
        _num(n.pantothenicAcid100),
        _num(n.folateTotal100),
        _num(n.vitaminE100),
        _num(n.vitaminK100),
        _num(n.copper100),
        _num(n.manganese100),
        _num(n.selenium100),
      ];
      buf.writeln(cells.join(','));
    }
    return buf.toString();
  }

  /// Build the user_activities CSV string from a list of [UserActivityDBO].
  static String userActivitiesToCsv(List<UserActivityDBO> activities) {
    final buf = StringBuffer();
    buf.writeln(userActivityColumns.join(','));
    for (final activity in activities) {
      final pa = activity.physicalActivityDBO;
      // tags is a List<String>; serialize with a `|` separator so the
      // value sits inside a single CSV cell without needing nested
      // escaping. The parser splits on `|` and trims.
      final tagsCell = pa.tags.join('|');
      final cells = <String>[
        _cell(activity.id),
        _cell(
          LoggedTime.exportText(activity.date, activity.loggedUtcOffsetMinutes),
        ),
        _num(activity.duration),
        _num(activity.burnedKcal),
        _cell(pa.code),
        _cell(pa.specificActivity),
        _cell(pa.description),
        _num(pa.mets),
        _cell(tagsCell),
        _cell(pa.type.name),
        _num(activity.userKcal),
        _cell(activity.externalId),
        _num(activity.sourceReportedKcal),
        _offsetCell(activity.date, activity.loggedUtcOffsetMinutes),
      ];
      buf.writeln(cells.join(','));
    }
    return buf.toString();
  }

  /// Build the tracked_days CSV string from a list of [TrackedDayDBO].
  static String trackedDaysToCsv(List<TrackedDayDBO> days) {
    final buf = StringBuffer();
    buf.writeln(trackedDayColumns.join(','));
    for (final d in days) {
      final cells = <String>[
        _cell(d.calendarDay.toIso8601String()),
        _num(d.calorieGoal),
        _num(d.caloriesTracked),
        _num(d.carbsGoal),
        _num(d.carbsTracked),
        _num(d.fatGoal),
        _num(d.fatTracked),
        _num(d.proteinGoal),
        _num(d.proteinTracked),
        _flag(d.macroGoalsInGrams),
      ];
      buf.writeln(cells.join(','));
    }
    return buf.toString();
  }

  /// Parse an intakes CSV back into [IntakeDBO]s. Header-driven so column
  /// re-ordering is tolerated. Returns an empty list for an empty input.
  static List<IntakeDBO> parseIntakesFromCsv(String csv) {
    final rows = _parseRows(csv);
    if (rows.isEmpty) return const [];
    final header = rows.first;
    final out = <IntakeDBO>[];
    for (var i = 1; i < rows.length; i++) {
      final row = _zip(header, rows[i]);
      final nutriments = MealNutrimentsDBO(
        energyKcal100: _double(row['kcal_per_100g']),
        carbohydrates100: _double(row['carbs_per_100g']),
        fat100: _double(row['fat_per_100g']),
        proteins100: _double(row['protein_per_100g']),
        sugars100: _double(row['sugars_per_100g']),
        saturatedFat100: _double(row['saturated_fat_per_100g']),
        fiber100: _double(row['fiber_per_100g']),
        monounsaturatedFat100: _double(row['monounsaturated_fat_per_100g']),
        polyunsaturatedFat100: _double(row['polyunsaturated_fat_per_100g']),
        transFat100: _double(row['trans_fat_per_100g']),
        cholesterol100: _double(row['cholesterol_per_100g']),
        sodium100: _double(row['sodium_per_100g']),
        potassium100: _double(row['potassium_per_100g']),
        magnesium100: _double(row['magnesium_per_100g']),
        calcium100: _double(row['calcium_per_100g']),
        iron100: _double(row['iron_per_100g']),
        zinc100: _double(row['zinc_per_100g']),
        phosphorus100: _double(row['phosphorus_per_100g']),
        vitaminA100: _double(row['vitamin_a_per_100g']),
        vitaminC100: _double(row['vitamin_c_per_100g']),
        vitaminD100: _double(row['vitamin_d_per_100g']),
        vitaminB6100: _double(row['vitamin_b6_per_100g']),
        vitaminB12100: _double(row['vitamin_b12_per_100g']),
        niacin100: _double(row['niacin_per_100g']),
        thiamin100: _double(row['thiamin_per_100g']),
        riboflavin100: _double(row['riboflavin_per_100g']),
        pantothenicAcid100: _double(row['pantothenic_acid_per_100g']),
        folateTotal100: _double(row['folate_total_per_100g']),
        vitaminE100: _double(row['vitamin_e_per_100g']),
        vitaminK100: _double(row['vitamin_k_per_100g']),
        copper100: _double(row['copper_per_100g']),
        manganese100: _double(row['manganese_per_100g']),
        selenium100: _double(row['selenium_per_100g']),
      );
      final meal = MealDBO(
        code: _nullable(row['meal_code']),
        name: _nullable(row['meal_name']),
        brands: _nullable(row['meal_brands']),
        thumbnailImageUrl: _nullable(row['meal_thumbnail_url']),
        mainImageUrl: _nullable(row['meal_main_image_url']),
        url: normalizeWebUrl(row['meal_url']),
        mealQuantity: _nullable(row['meal_quantity'])?.withDotDecimal(),
        mealUnit: _nullable(row['meal_unit']),
        servingQuantity: _double(row['meal_serving_quantity']),
        servingUnit: _nullable(row['meal_serving_unit']),
        servingSize: _nullable(row['meal_serving_size']),
        source: _parseMealSource(row['meal_source']),
        detailed: _parseFlag(row['meal_detailed']),
        backendSource: _nullable(row['meal_backend_source']),
        machineTranslatedName: _parseFlag(row['meal_machine_translated_name']),
        nutriments: nutriments,
        dataVersion: _double(row['meal_data_version'])?.toInt(),
        fixedTotals: row['meal_fixed_totals']?.trim() == 'true' ? true : null,
      );
      _checkDate(row, 'date_time');
      final loggedAt = _loggedAt(row, 'date_time');
      out.add(
        IntakeDBO(
          id: row['id'] ?? '',
          unit: row['unit'] ?? '',
          amount: _double(row['amount']) ?? 0,
          type: _parseIntakeType(row['type']),
          meal: meal,
          dateTime: LoggedTime.momentOfText(loggedAt),
          loggedUtcOffsetMinutes: LoggedTime.offsetOfText(loggedAt),
          extraMeal: ExtraMealName.clean(row['extra_meal']),
        ),
      );
    }
    return out;
  }

  /// Parse a user_activities CSV back into [UserActivityDBO]s.
  static List<UserActivityDBO> parseUserActivitiesFromCsv(String csv) {
    final rows = _parseRows(csv);
    if (rows.isEmpty) return const [];
    final header = rows.first;
    final out = <UserActivityDBO>[];
    for (var i = 1; i < rows.length; i++) {
      final row = _zip(header, rows[i]);
      final rawTags = row['tags'] ?? '';
      final tags = rawTags.isEmpty
          ? <String>[]
          : rawTags.split('|').map((t) => t.trim()).where((t) => t.isNotEmpty).toList();
      final pa = PhysicalActivityDBO(
        row['activity_code'] ?? '',
        row['specific_activity'] ?? '',
        row['description'] ?? '',
        _double(row['mets']) ?? 0,
        tags,
        _parsePhysicalActivityType(row['type']),
      );
      _checkDate(row, 'date');
      final loggedAt = _loggedAt(row, 'date');
      out.add(
        UserActivityDBO(
          row['id'] ?? '',
          _double(row['duration']) ?? 0,
          _double(row['burned_kcal']) ?? 0,
          LoggedTime.momentOfText(loggedAt),
          pa,
          userKcal: _double(row['user_kcal']),
          externalId: _nullable(row['external_id']),
          sourceReportedKcal: _double(row['source_reported_kcal']),
          loggedUtcOffsetMinutes: LoggedTime.offsetOfText(loggedAt),
        ),
      );
    }
    return out;
  }

  /// Parse a tracked_days CSV back into [TrackedDayDBO]s.
  static List<TrackedDayDBO> parseTrackedDaysFromCsv(String csv) {
    final rows = _parseRows(csv);
    if (rows.isEmpty) return const [];
    final header = rows.first;
    final out = <TrackedDayDBO>[];
    for (var i = 1; i < rows.length; i++) {
      final row = _zip(header, rows[i]);
      _checkDate(row, 'day');
      out.add(
        TrackedDayDBO(
          day: DateTime.parse((row['day'] ?? '').trim()),
          calorieGoal: _double(row['calorie_goal']) ?? 0,
          caloriesTracked: _double(row['calories_tracked']) ?? 0,
          carbsGoal: _double(row['carbs_goal']),
          carbsTracked: _double(row['carbs_tracked']),
          fatGoal: _double(row['fat_goal']),
          fatTracked: _double(row['fat_tracked']),
          proteinGoal: _double(row['protein_goal']),
          proteinTracked: _double(row['protein_tracked']),
          macroGoalsInGrams: _parseFlag(row['macro_goals_in_grams']),
        ),
      );
    }
    return out;
  }

  // --- Internals -----------------------------------------------------------

  /// Throws a [FormatException] for a row whose quotes do not pair up: the
  /// rows after it may be part of it.
  static List<List<String>> _parseRows(String csv) => [
    for (final row in CsvRowParser.splitRows(csv))
      row ?? (throw const FormatException('Quotes do not pair up')),
  ];

  static String _offsetCell(DateTime stored, int? loggedOffsetMinutes) =>
      '${LoggedTime.exportOffset(stored, loggedOffsetMinutes) ?? ''}';

  /// The time in [column] with the row's offset, for [LoggedTime].
  static String _loggedAt(Map<String, String> row, String column) =>
      LoggedTime.withOffset(
        (row[column] ?? '').trim(),
        _double(row['logged_utc_offset_minutes']),
      );

  static Map<String, String> _zip(List<String> header, List<String> row) {
    final map = <String, String>{};
    for (var i = 0; i < header.length && i < row.length; i++) {
      map[header[i].trim().toLowerCase()] = row[i];
    }
    return map;
  }

  /// Quote a cell when it contains a character that would break naive CSV
  /// parsing (`,`, `"`, `\n`, or `\r`), or has whitespace around it, which
  /// is only kept inside quotes. Embedded quotes are escaped by
  /// doubling, matching the convention `CsvRowParser` already understands.
  /// Null values render as an empty cell.
  static String _cell(String? value) {
    if (value == null || value.isEmpty) return '';
    final needsQuoting = value.contains(',') ||
        value.contains('"') ||
        value.contains('\n') ||
        value.contains('\r') ||
        value != value.trim();
    if (!needsQuoting) return value;
    final escaped = value.replaceAll('"', '""');
    return '"$escaped"';
  }

  /// Render a nullable numeric cell. Null and non-finite values (NaN, and
  /// an infinity a build before [_double] could store) become empty, so
  /// the importer reads them back as null instead of refusing the file.
  static String _num(double? value) {
    if (value == null || !value.isFinite) return '';
    // Drop trailing `.0` for whole numbers so the CSV is easier to read
    // in a spreadsheet — `1.0` becomes `1` — without losing precision
    // (parseDoubleOrNull happily accepts either form).
    if (value == value.truncateToDouble() && value.abs() < 1e16) {
      return value.toInt().toString();
    }
    return value.toString();
  }

  /// [CsvRowParser.parseDoubleOrNull], but a value that parses to a
  /// non-finite number (`1e999`, `NaN`) is an error rather than a
  /// number: Dart parses those, yet no export writes them, and
  /// stored on the device one would make the next JSON export throw. The
  /// import rejects the whole archive for it, before writing anything.
  ///
  /// `Infinity` is the exception. Builds up to 2.4.0 wrote that word for an
  /// infinite value they had stored, and their backups must import in full,
  /// so it reads as the empty cell [_num] writes for one today.
  static double? _double(String? raw) {
    if (raw == 'Infinity' || raw == '-Infinity') return null;
    final value = CsvRowParser.parseDoubleOrNull(raw);
    if (value != null && !value.isFinite) {
      throw FormatException('Not a finite number', raw);
    }
    return value;
  }

  /// A nullable flag as `1` or `0`: a spreadsheet rewrites `true` in its own
  /// language (`WAHR`), but leaves a number alone.
  static String _flag(bool? value) => switch (value) {
    null => '',
    true => '1',
    false => '0',
  };

  /// Reads [_flag] back, and `true` or `false` from other tools. Null when
  /// the column or its value is missing.
  static bool? _parseFlag(String? raw) => switch (raw?.trim().toLowerCase()) {
    'true' => true,
    'false' => false,
    final value => switch (_double(value)) {
      null => null,
      final number => number != 0,
    },
  };

  static String? _nullable(String? cell) {
    if (cell == null) return null;
    if (cell.isEmpty) return null;
    return cell;
  }

  /// Throws a [FormatException] when [column] holds no date, or one that
  /// does not exist: `DateTime.parse` reads 2026-02-30 as 2 March. Rejects
  /// the archive, like [_double].
  static void _checkDate(Map<String, String> row, String column) {
    final text = (row[column] ?? '').trim();
    if (StrictImportValues.tryParseDate(text) == null) {
      throw FormatException('Not an existing date', text);
    }
  }

  static IntakeTypeDBO _parseIntakeType(String? raw) {
    final name = (raw ?? '').toLowerCase().trim();
    for (final t in IntakeTypeDBO.values) {
      if (t.name == name) return t;
    }
    return IntakeTypeDBO.snack;
  }

  static MealSourceDBO _parseMealSource(String? raw) {
    final name = (raw ?? '').toLowerCase().trim();
    for (final s in MealSourceDBO.values) {
      if (s.name.toLowerCase() == name) return s;
    }
    return MealSourceDBO.unknown;
  }

  static PhysicalActivityTypeDBO _parsePhysicalActivityType(String? raw) {
    final name = (raw ?? '').toLowerCase().trim();
    for (final t in PhysicalActivityTypeDBO.values) {
      if (t.name == name) return t;
    }
    return PhysicalActivityTypeDBO.sport;
  }
}
