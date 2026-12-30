import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_nutriments_dbo.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/web_url.dart';

/// The `user_intake.csv` reader of release 2.7.0, copied from its
/// `csv_data_exporter.dart` and `csv_row_parser.dart`. It shows what that
/// release makes of a file written today, so do not change it along with the
/// app.
class ReleasedCsvReader {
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
        nutriments: nutriments,
        dataVersion: _double(row['meal_data_version'])?.toInt(),
      );
      out.add(
        IntakeDBO(
          id: row['id'] ?? '',
          unit: row['unit'] ?? '',
          amount: _double(row['amount']) ?? 0,
          type: _parseIntakeType(row['type']),
          meal: meal,
          dateTime: DateTime.parse(row['date_time'] ?? ''),
        ),
      );
    }
    return out;
  }

  static List<List<String>> _parseRows(String csv) {
    final lines = csv.split(RegExp(r'\r?\n')).where((l) => l.trim().isNotEmpty);
    return lines
        .map((l) => _splitRow(l).map((c) => c.trim()).toList())
        .toList();
  }

  static Map<String, String> _zip(List<String> header, List<String> row) {
    final map = <String, String>{};
    for (var i = 0; i < header.length && i < row.length; i++) {
      map[header[i].toLowerCase()] = row[i];
    }
    return map;
  }

  static double? _double(String? raw) {
    final value = _parseDoubleOrNull(raw);
    if (value != null && !value.isFinite) {
      throw FormatException('Not a finite number', raw);
    }
    return value;
  }

  static String? _nullable(String? cell) {
    if (cell == null) return null;
    if (cell.isEmpty) return null;
    return cell;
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
      if (s.name == name) return s;
    }
    return MealSourceDBO.unknown;
  }

  static List<String> _splitRow(String line) {
    final cells = <String>[];
    final buf = StringBuffer();
    var inQuotes = false;

    for (var i = 0; i < line.length; i++) {
      final ch = line[i];
      if (ch == '"') {
        if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
          buf.write('"');
          i++;
        } else {
          inQuotes = !inQuotes;
        }
      } else if (ch == ',' && !inQuotes) {
        cells.add(buf.toString());
        buf.clear();
      } else {
        buf.write(ch);
      }
    }
    cells.add(buf.toString());
    return cells;
  }

  static double? _parseDoubleOrNull(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    return double.tryParse(trimmed.replaceAll(',', '.'));
  }
}
