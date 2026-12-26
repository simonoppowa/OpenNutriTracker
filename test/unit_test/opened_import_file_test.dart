import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/opened_file_service.dart';
import 'package:opennutritracker/features/settings/domain/opened_import_file.dart';

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('opened_import'));
  tearDown(() => dir.deleteSync(recursive: true));

  OpenedFile opened(List<int> bytes, {String? name}) {
    final file = File('${dir.path}/copy')..writeAsBytesSync(bytes);
    return OpenedFile(name: name, path: file.path);
  }

  List<int> zip(List<String> entries) {
    final archive = Archive();
    for (final entry in entries) {
      archive.addFile(ArchiveFile.string(entry, '[]'));
    }
    return ZipEncoder().encode(archive);
  }

  OpenedImportKind? kindIn(OpenedImportResult result) =>
      result is OpenedImportFile ? result.kind : null;

  OpenedFileProblem? problemIn(OpenedImportResult result) =>
      result is OpenedImportRefusal ? result.problem : null;

  OpenedImportKind? kindOf(List<int> bytes, {String? name}) =>
      kindIn(OpenedImportInspector.inspect(opened(bytes, name: name)));

  OpenedFileProblem? problemOf(List<int> bytes) =>
      problemIn(OpenedImportInspector.inspect(opened(bytes)));

  group('kind', () {
    test('a JSON backup and a CSV backup are told apart', () {
      expect(kindOf(zip(['user_intake.json'])), OpenedImportKind.appDataJson);
      expect(kindOf(zip(['user_intake.csv'])), OpenedImportKind.appDataCsv);
    });

    test('some other zip is left to the import to refuse', () {
      expect(kindOf(zip(['holiday.jpg'])), OpenedImportKind.appDataJson);
    });

    test('JSON is food data, also after a byte order mark and blanks', () {
      expect(kindOf(utf8.encode('[]')), OpenedImportKind.foodDataJson);
      expect(kindOf(utf8.encode(' \n{"a":1}')), OpenedImportKind.foodDataJson);
      expect(
        kindOf([0xef, 0xbb, 0xbf, ...utf8.encode('[]')]),
        OpenedImportKind.foodDataJson,
      );
    });

    test('the content decides, not the name', () {
      expect(
        kindOf(zip(['user_intake.json']), name: 'meals.json'),
        OpenedImportKind.appDataJson,
      );
      expect(
        kindOf(utf8.encode('[]'), name: 'backup.zip'),
        OpenedImportKind.foodDataJson,
      );
    });
  });

  group('problems', () {
    test('an empty file, blanks and other content are unreadable', () {
      for (final bytes in [
        <int>[],
        utf8.encode('  \n '),
        utf8.encode('name,kcal'),
        [0xff, 0xd8, 0xff, 0xe0],
      ]) {
        expect(problemOf(bytes), OpenedFileProblem.unreadable);
      }
    });

    test('a zip with a broken directory does not throw', () {
      final bytes = Uint8List.fromList(zip(['user_intake.json']));
      // Cut at every length, and each byte of the end record overwritten.
      for (var cut = 2; cut < bytes.length; cut++) {
        OpenedImportInspector.inspect(opened(bytes.sublist(0, cut)));
      }
      for (var i = bytes.length - 22; i < bytes.length; i++) {
        OpenedImportInspector.inspect(
          opened(Uint8List.fromList(bytes)..[i] = 0xff),
        );
      }
    });

    test('a missing copy is unreadable', () {
      final result = OpenedImportInspector.inspect(
        OpenedFile(path: '${dir.path}/gone'),
      );
      expect(problemIn(result), OpenedFileProblem.unreadable);
    });

    test('the problem Android reported is kept', () {
      final result = OpenedImportInspector.inspect(
        const OpenedFile(problem: OpenedFileProblem.tooLarge),
      );
      expect(problemIn(result), OpenedFileProblem.tooLarge);
    });

    test('JSON is refused above its limit and taken at it', () {
      List<int> json(int length) =>
          List.filled(length, 0x20)..[0] = '['.codeUnitAt(0);
      const limit = OpenedImportInspector.maxJsonBytes;
      expect(kindOf(json(limit)), OpenedImportKind.foodDataJson);
      expect(problemOf(json(limit + 1)), OpenedFileProblem.tooLarge);
    });

    test('a zip may unpack to the limit and not a byte more', () {
      List<int> zeros(int length, {required int declared}) {
        final data = ByteData.sublistView(
          Uint8List.fromList(
            ZipEncoder().encode(
              Archive()..addFile(
                ArchiveFile.bytes('user_intake.json', Uint8List(length)),
              ),
            ),
          ),
        );
        // The unpacked size stands 24 bytes into the directory entry and 22
        // into the local one. Nothing makes a zip tell the truth there.
        for (var i = 0; i < data.lengthInBytes - 28; i++) {
          final signature = data.getUint32(i, Endian.little);
          if (signature == 0x02014b50) {
            data.setUint32(i + 24, declared, Endian.little);
          } else if (signature == 0x04034b50) {
            data.setUint32(i + 22, declared, Endian.little);
          }
        }
        return data.buffer.asUint8List();
      }

      const limit = OpenedImportInspector.maxUnpackedBytes;
      expect(
        kindOf(zeros(limit, declared: limit)),
        OpenedImportKind.appDataJson,
      );
      expect(
        problemOf(zeros(limit + 1, declared: 10)),
        OpenedFileProblem.tooLarge,
      );
    });

    test('a damaged entry is unreadable', () {
      final bytes = Uint8List.fromList(
        ZipEncoder().encode(
          Archive()..addFile(
            ArchiveFile.string('user_intake.json', 'many words ' * 50),
          ),
        ),
      );
      // The packed content follows the 30-byte header and the name.
      const start = 30 + 'user_intake.json'.length;
      bytes.fillRange(start, start + 8, 0xff);
      expect(problemOf(bytes), OpenedFileProblem.unreadable);
    });
  });

  group('shown name', () {
    String nameOf(String? name) =>
        (OpenedImportInspector.inspect(opened(utf8.encode('[]'), name: name))
                as OpenedImportFile)
            .displayName;

    test('loses line breaks and direction marks', () {
      expect(nameOf('a\n\u202egpj.json\u0000'), 'agpj.json');
    });

    test('is cut without splitting a character', () {
      final shown = nameOf('🍎' * 200);
      expect(shown, '${'🍎' * 80}…');
    });

    test('falls back to the kind of file', () {
      expect(nameOf(null), 'JSON');
      expect(nameOf(' \n'), 'JSON');
    });
  });
}
