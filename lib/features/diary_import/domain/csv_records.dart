/// One record of a CSV file and the line of the file it starts on.
class CsvRecord {
  final int line;
  final List<String> cells;

  const CsvRecord(this.line, this.cells);
}

/// A quoted cell is never closed or holds what looks like a record, so where
/// one record ends and the next begins cannot be told. [line] is where the
/// open quote stands.
class CsvQuoteException implements Exception {
  final int line;

  const CsvQuoteException(this.line);
}

/// The file has more records than the reader accepts.
class CsvTooManyRecordsException implements Exception {
  const CsvTooManyRecordsException();
}

/// Splits [text] into records.
///
/// Unlike `CsvRowParser`, which takes one line at a time, a quoted cell may
/// hold line breaks here: MyFitnessPal quotes a diary note that way. A quote
/// opens a cell only at its very start; anywhere else it is text.
///
/// A stray quote swallows everything up to the next one, whole entries
/// included. [startsRecord] recognises the start of a line that has to be a
/// record of its own; finding one inside quotes throws, as does a quote that
/// is never closed, so entries are never lost silently.
List<CsvRecord> readCsvRecords(
  String text, {
  required String delimiter,
  required int maxRecords,
  RegExp? startsRecord,
}) {
  final records = <CsvRecord>[];
  var cells = <String>[];
  final cell = StringBuffer();
  var line = 1;
  var recordLine = 1;
  var quoteLine = 0;
  var inQuotes = false;
  var atCellStart = true;

  void endCell() {
    cells.add(cell.toString());
    cell.clear();
    atCellStart = true;
  }

  void endRecord() {
    endCell();
    if (cells.any((value) => value.trim().isNotEmpty)) {
      if (records.length >= maxRecords) {
        throw const CsvTooManyRecordsException();
      }
      records.add(CsvRecord(recordLine, cells));
    }
    cells = <String>[];
  }

  for (var i = 0; i < text.length; i++) {
    final char = text[i];
    final isBreak = char == '\n' || char == '\r';
    if (isBreak && char == '\r' && i + 1 < text.length && text[i + 1] == '\n') {
      i++;
    }
    if (inQuotes) {
      if (char == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          inQuotes = false;
        }
      } else if (isBreak) {
        cell.write('\n');
        line++;
        if (startsRecord?.matchAsPrefix(text, i + 1) != null) {
          throw CsvQuoteException(quoteLine);
        }
      } else {
        cell.write(char);
      }
    } else if (isBreak) {
      endRecord();
      line++;
      recordLine = line;
    } else if (char == delimiter) {
      endCell();
    } else if (char == '"' && atCellStart) {
      inQuotes = true;
      quoteLine = line;
      atCellStart = false;
    } else {
      cell.write(char);
      atCellStart = false;
    }
  }
  if (inQuotes) throw CsvQuoteException(quoteLine);
  endRecord();
  return records;
}
