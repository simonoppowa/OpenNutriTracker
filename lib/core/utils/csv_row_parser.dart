/// Minimal CSV reader shared between the meal-import, recipe-import and
/// backup flows. The food-label use case doesn't justify pulling in a
/// full CSV package: rows are short, headers are known, and the only
/// quoting subtlety worth handling here is `""` as the escape for an
/// embedded quote.
///
/// Decimal-comma payloads (a European user writing `1,5` for "one
/// point five") have to be wrapped in double quotes (`"1,5"`) before
/// they reach this splitter, because there is no ambiguity-free way
/// to tell `288,12,5` (288 followed by 12.5) apart from `288,12,5`
/// (three integers) without column-aware reasoning that the parser
/// doesn't have. The importers surface a hint about quoting in their
/// "too many columns" error path, and the in-app sample CSVs set the
/// expectation by example.
class CsvRowParser {
  /// The rows of [csv] without its blank lines. A quoted cell may hold line
  /// breaks, with `""` as the escape for an embedded quote, and comes back
  /// exactly as written. All other cells are trimmed.
  ///
  /// A row whose quotes do not pair up is null, and reading goes on with the
  /// line after the one it starts on. A missing quote can also pair up with
  /// one in a later row and take the rows between with it, so a row with a
  /// line break in a cell is held to more: its quotes stand only around
  /// whole cells, and it has as many cells as the first row. The latter also
  /// goes for a row that ends inside a quote opened in the middle of a cell.
  static List<List<String>?> splitRows(String csv) {
    final rows = <List<String>?>[];
    var start = 0;
    while (start < csv.length) {
      final row = _readRow(
        csv,
        start,
        rows.isEmpty ? null : rows.first?.length,
      );
      var end = row?.end ?? csv.indexOf('\n', start);
      if (end < 0) end = csv.length;
      if (csv.substring(start, end).trim().isNotEmpty) rows.add(row?.cells);
      start = end + 1;
    }
    return rows;
  }

  /// The row that begins at [start] and where its last line ends, or null
  /// when its quotes do not pair up.
  static ({List<String> cells, int end})? _readRow(
    String csv,
    int start,
    int? columns,
  ) {
    final cells = <String>[];
    final buf = StringBuffer();
    var inQuotes = false;
    // The cell is blank so far, so a quote here opens it.
    var atCellStart = true;
    // The cell is one pair of quotes, and [closedAt] is its length.
    var isQuoted = false;
    var closedAt = 0;
    var hasLineBreak = false;
    // A quote stands somewhere else than around a whole cell.
    var hasStrayQuote = false;

    for (var i = start; ; i++) {
      final ch = i < csv.length ? csv[i] : null;
      final isLineEnd = ch == null || ch == '\n';
      // A stray quote, as in `Pizza 12"`, only reaches to the end of its line.
      if (inQuotes && !(isLineEnd && hasStrayQuote)) {
        if (ch == null) return null;
        if (ch != '"') {
          hasLineBreak = hasLineBreak || ch == '\n';
          buf.write(ch);
        } else if (i + 1 < csv.length && csv[i + 1] == '"') {
          buf.write('"');
          i++;
        } else {
          inQuotes = false;
          closedAt = buf.length;
        }
      } else if (ch == '"') {
        inQuotes = true;
        if (atCellStart) {
          atCellStart = false;
          isQuoted = true;
          buf.clear();
        } else {
          isQuoted = false;
          hasStrayQuote = true;
        }
      } else if (isLineEnd || ch == ',') {
        final cell = buf.toString();
        cells.add(
          isQuoted && !inQuotes ? cell.substring(0, closedAt) : cell.trim(),
        );
        if (isLineEnd) {
          final isDoubtful = hasLineBreak || inQuotes;
          if (isDoubtful && cells.length != (columns ?? cells.length)) {
            return null;
          }
          return (cells: cells, end: i);
        }
        buf.clear();
        atCellStart = true;
        isQuoted = false;
      } else {
        if ((atCellStart || isQuoted) && ch.trim().isNotEmpty) {
          hasStrayQuote = hasStrayQuote || isQuoted;
          atCellStart = false;
          isQuoted = false;
        }
        buf.write(ch);
      }
      if (hasLineBreak && hasStrayQuote) return null;
    }
  }

  /// Parse [raw] as a double, accepting either `.` or `,` as the
  /// decimal mark. The comma-as-decimal acceptance applies to
  /// individual cell values *after* splitting, so a quoted
  /// decimal-comma cell (`"1,5"`) lands here as the string `1,5` and
  /// resolves to `1.5`. Returns null on empty or unparseable input.
  static double? parseDoubleOrNull(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    return double.tryParse(trimmed.replaceAll(',', '.'));
  }

  /// The first of [columns] whose cell in [row] is `NaN`, `Infinity` or a
  /// number too large for a double (`1e999`), or null when there is none.
  /// [parseDoubleOrNull] reads those as numbers, but nothing can be added
  /// up with them. A cell without any number in it is left to the caller.
  static String? firstNotFinite(
    Map<String, String> row,
    Iterable<String> columns,
  ) {
    for (final column in columns) {
      if (parseDoubleOrNull(row[column])?.isFinite == false) return column;
    }
    return null;
  }
}
