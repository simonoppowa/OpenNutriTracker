/// Why a picked file cannot be imported at all.
enum DiaryImportFailureReason {
  /// The file could not be opened, or is a zip that does not decode.
  unreadable,

  /// Larger than the import accepts, packed or unpacked.
  tooLarge,

  /// A zip without a nutrition file in it.
  noNutritionFile,

  /// Not UTF-8, which is what MyFitnessPal writes.
  wrongEncoding,

  /// The header lacks columns the import needs, or names one twice.
  wrongColumns,

  /// Its quotes do not pair up.
  damagedQuotes,

  /// Every date is written in another form than `2024-03-04`.
  wrongDateFormat,

  /// The header fits, but no line holds an entry.
  noEntries,
}

/// The file was refused before anything was saved.
class DiaryImportFailure implements Exception {
  final DiaryImportFailureReason reason;

  /// The columns to name for [DiaryImportFailureReason.wrongColumns].
  final List<String> columns;

  /// The line to name for [DiaryImportFailureReason.damagedQuotes].
  final int? line;

  const DiaryImportFailure(this.reason, {this.columns = const [], this.line});

  // Names no content of the file: this text reaches the log.
  @override
  String toString() => 'DiaryImportFailure(${reason.name}, line: $line)';
}
