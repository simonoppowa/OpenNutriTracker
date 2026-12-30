import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/diary_import/domain/diary_import_failure.dart';
import 'package:opennutritracker/features/diary_import/domain/nutrition_file_reader.dart';

import 'mfp_test_file.dart';

Uint8List _zip(Map<String, String> files) {
  final archive = Archive();
  for (final MapEntry(:key, :value) in files.entries) {
    archive.addFile(ArchiveFile.string(key, value));
  }
  return ZipEncoder().encodeBytes(archive);
}

Matcher _refuses(DiaryImportFailureReason reason) => throwsA(
  isA<DiaryImportFailure>().having((f) => f.reason, 'reason', reason),
);

void main() {
  const name = 'Nutrition-Summary-2024-03-04-to-2024-03-04.csv';
  final csv = mfpFile([mfpLine('2024-03-04', 'Lunch')]);

  test('finds the nutrition file in the zip among the others', () {
    final file = decodeNutritionFile(
      _zip({
        'Exercise-Summary-2024-03-04-to-2024-03-04.csv': 'Date,Exercise\n',
        'Measurement-Summary-2024-03-04-to-2024-03-04.csv': 'Date,Weight\n',
        'File-Export/$name': csv,
        '__MACOSX/File-Export/._$name': 'x',
      }),
    );
    expect(file.entries, hasLength(1));
  });

  test('reads the CSV itself', () {
    expect(decodeNutritionFile(utf8.encode(csv)).entries, hasLength(1));
  });

  test('refuses a zip without the nutrition file, or with two', () {
    expect(
      () => decodeNutritionFile(_zip({'user_intake.json': '[]'})),
      _refuses(DiaryImportFailureReason.noNutritionFile),
    );
    expect(
      () => decodeNutritionFile(_zip({name: csv, 'b/$name': csv})),
      _refuses(DiaryImportFailureReason.noNutritionFile),
    );
  });

  test('stops unpacking at the limit, whatever the zip states', () {
    final bomb = _zip({name: 'x' * 300000});
    expect(bomb.length, lessThan(2000));
    expect(
      () => decodeNutritionFile(bomb, maxBytes: 100000),
      _refuses(DiaryImportFailureReason.tooLarge),
    );
  });

  test('refuses a damaged zip', () {
    final cut = _zip({name: csv});
    expect(
      () => decodeNutritionFile(cut.sublist(0, cut.length ~/ 2)),
      throwsA(isA<DiaryImportFailure>()),
    );
    final flipped = Uint8List.fromList(_zip({name: csv}));
    final at = 30 + name.length + 40;
    flipped[at] = flipped[at] ^ 0xFF;
    expect(
      () => decodeNutritionFile(flipped),
      _refuses(DiaryImportFailureReason.unreadable),
    );
  });

  test('refuses text that is not UTF-8', () {
    expect(
      () => decodeNutritionFile(
        latin1.encode(mfpFile([mfpLine('2024-03-04', 'Frühstück')])),
      ),
      _refuses(DiaryImportFailureReason.wrongEncoding),
    );
  });

  test('refuses a missing file and one over the size limit', () {
    final dir = Directory.systemTemp.createTempSync('diary_import_reader');
    addTearDown(() => dir.deleteSync(recursive: true));
    expect(
      () => readNutritionFile('${dir.path}/missing.csv'),
      _refuses(DiaryImportFailureReason.unreadable),
    );
    final large = File('${dir.path}/large.csv')..createSync();
    final handle = large.openSync(mode: FileMode.write)
      ..truncateSync(maxDiaryImportBytes + 1);
    handle.closeSync();
    expect(
      () => readNutritionFile(large.path),
      _refuses(DiaryImportFailureReason.tooLarge),
    );
  });
}
