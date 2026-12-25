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
    return OpenedFile(source: 's', name: name, path: file.path);
  }

  List<int> zip(List<String> entries) {
    final archive = Archive();
    for (final entry in entries) {
      archive.addFile(ArchiveFile.string(entry, '[]'));
    }
    return ZipEncoder().encode(archive);
  }

  OpenedImportKind? kindOf(List<int> bytes, {String? name}) =>
      OpenedImportInspector.inspect(opened(bytes, name: name)).file?.kind;

  OpenedFileProblem? problemOf(List<int> bytes) =>
      OpenedImportInspector.inspect(opened(bytes)).problem;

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
      // Every cut, and every directory offset byte set to its maximum.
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
        OpenedFile(source: 's', path: '${dir.path}/gone'),
      );
      expect(result.problem, OpenedFileProblem.unreadable);
    });

    test('the problem Android reported is kept', () {
      final result = OpenedImportInspector.inspect(
        const OpenedFile(source: 's', problem: OpenedFileProblem.tooLarge),
      );
      expect(result.problem, OpenedFileProblem.tooLarge);
      expect(result.file, isNull);
    });

    test('JSON is refused above its limit and taken at it', () {
      List<int> json(int length) =>
          List.filled(length, 0x20)..[0] = '['.codeUnitAt(0);
      const limit = OpenedImportInspector.maxJsonBytes;
      expect(kindOf(json(limit)), OpenedImportKind.foodDataJson);
      expect(problemOf(json(limit + 1)), OpenedFileProblem.tooLarge);
    });

    test('a small zip that unpacks to too much is refused', () {
      final bytes = Uint8List.fromList(zip(['user_intake.json']));
      // The directory entry declares its unpacked size 24 bytes in.
      final entry = bytes.lastIndexWhereSignature([0x50, 0x4b, 0x01, 0x02]);
      ByteData.sublistView(bytes).setUint32(
        entry + 24,
        OpenedImportInspector.maxUnpackedBytes + 1,
        Endian.little,
      );
      expect(problemOf(bytes), OpenedFileProblem.tooLarge);
    });
  });

  group('shown name', () {
    String nameOf(String? name) => OpenedImportInspector.inspect(
      opened(utf8.encode('[]'), name: name),
    ).file!.displayName;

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

extension on Uint8List {
  int lastIndexWhereSignature(List<int> signature) {
    for (var i = length - signature.length; i >= 0; i--) {
      if (List.generate(signature.length, (j) => this[i + j]).join(',') ==
          signature.join(',')) {
        return i;
      }
    }
    throw StateError('no signature');
  }
}
