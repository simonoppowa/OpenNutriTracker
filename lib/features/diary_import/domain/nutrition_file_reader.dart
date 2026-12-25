import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:opennutritracker/features/diary_import/domain/diary_import_failure.dart';
import 'package:opennutritracker/features/diary_import/domain/mfp_nutrition_file.dart';

/// The most the import accepts, for the picked file and for the CSV inside a
/// zip. Ten years of MyFitnessPal history are about 1 MB.
const maxDiaryImportBytes = 20 * 1024 * 1024;

/// Reads the picked file at [path]: the zip MyFitnessPal mails, or the
/// nutrition CSV taken out of it. Meant for `compute`, so the screen stays
/// responsive. Throws a [DiaryImportFailure] for a file it refuses.
MfpNutritionFile readNutritionFile(String path) {
  final Uint8List bytes;
  try {
    final file = File(path);
    if (file.lengthSync() > maxDiaryImportBytes) {
      throw const DiaryImportFailure(DiaryImportFailureReason.tooLarge);
    }
    bytes = file.readAsBytesSync();
  } on FileSystemException {
    throw const DiaryImportFailure(DiaryImportFailureReason.unreadable);
  }
  return decodeNutritionFile(bytes);
}

/// [readNutritionFile] for content already in memory.
MfpNutritionFile decodeNutritionFile(
  Uint8List bytes, {
  int maxBytes = maxDiaryImportBytes,
}) {
  final isZip =
      bytes.length >= 4 &&
      bytes[0] == 0x50 &&
      bytes[1] == 0x4B &&
      (bytes[2] == 0x03 || bytes[2] == 0x05);
  final csv = isZip ? _nutritionCsvIn(bytes, maxBytes) : bytes;
  if (csv.length > maxBytes) {
    throw const DiaryImportFailure(DiaryImportFailureReason.tooLarge);
  }
  final String text;
  try {
    text = utf8.decode(csv);
  } on FormatException {
    throw const DiaryImportFailure(DiaryImportFailureReason.wrongEncoding);
  }
  return MfpNutritionFile.parse(text);
}

/// The one CSV in the zip whose name says nutrition. MyFitnessPal calls it
/// `Nutrition-Summary-<from>-to-<to>.csv`.
///
/// Reads the zip's directory itself rather than through `ZipDecoder`, which
/// unpacks symbolic links while listing, whatever their size.
Uint8List _nutritionCsvIn(Uint8List bytes, int maxBytes) {
  final matches = <ZipFileHeader>[];
  try {
    final directory = ZipDirectory()..read(InputMemoryStream(bytes));
    for (final header in directory.fileHeaders) {
      final name = header.filename.split('/').last.toLowerCase();
      if (name.startsWith('.') || header.filename.startsWith('__MACOSX')) {
        continue;
      }
      if (name.contains('nutrition') && name.endsWith('.csv')) {
        matches.add(header);
      }
    }
  } catch (_) {
    throw const DiaryImportFailure(DiaryImportFailureReason.unreadable);
  }
  if (matches.length != 1) {
    throw const DiaryImportFailure(DiaryImportFailureReason.noNutritionFile);
  }
  final file = matches.single.file;
  final isEncrypted = matches.single.generalPurposeBitFlag & 1 != 0;
  final method = matches.single.compressionMethod;
  if (file == null || isEncrypted || (method != 0 && method != 8)) {
    throw const DiaryImportFailure(DiaryImportFailureReason.unreadable);
  }
  final packed = file.getRawContent();
  final csv = method == 0 ? packed : _inflate(packed, maxBytes);
  // A download that was cut short or damaged would import in part.
  if (getCrc32(csv) != matches.single.crc32) {
    throw const DiaryImportFailure(DiaryImportFailureReason.unreadable);
  }
  return csv;
}

/// Unpacks [packed] and stops at [maxBytes], whatever size the zip states.
Uint8List _inflate(Uint8List packed, int maxBytes) {
  final out = BytesBuilder(copy: false);
  try {
    final filter = RawZLibFilter.inflateFilter(raw: true)
      ..process(packed, 0, packed.length);
    for (
      var chunk = filter.processed(end: true);
      chunk != null;
      chunk = filter.processed(end: true)
    ) {
      out.add(chunk);
      if (out.length > maxBytes) {
        throw const DiaryImportFailure(DiaryImportFailureReason.tooLarge);
      }
    }
  } on FormatException {
    throw const DiaryImportFailure(DiaryImportFailureReason.unreadable);
  }
  return out.takeBytes();
}
