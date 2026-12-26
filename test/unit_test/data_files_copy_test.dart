import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:opennutritracker/core/utils/data_files_copy.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.documentsPath);

  final String documentsPath;

  @override
  Future<String?> getApplicationDocumentsPath() async => documentsPath;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final key = Uint8List.fromList(List.generate(32, (i) => i * 7 % 256));
  final otherKey = Uint8List.fromList(List.generate(32, (i) => 255 - i));
  late Directory dir;
  String? savedName;
  Uint8List? savedZip;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('ont_data_files_copy_test_');
    PathProviderPlatform.instance = _FakePathProvider(dir.path);
    FlutterSecureStorage.setMockInitialValues({
      'HiveEncryptionTag': base64UrlEncode(key),
    });
    savedName = null;
    savedZip = null;
  });

  tearDown(() async {
    await Hive.close();
    await Process.run('chmod', ['-R', 'u+rwX', dir.path]);
    await dir.delete(recursive: true);
  });

  File file(String name) => File('${dir.path}/$name');

  /// Five records of the same length, keyed by day as the diary's totals are.
  Future<Uint8List> writeBox(String name) async {
    final box = await Hive.openBox<String>(
      name,
      encryptionCipher: HiveAesCipher(key),
      path: dir.path,
    );
    for (var i = 1; i <= 5; i++) {
      await box.put('2026-12-0$i', 'secret value $i');
    }
    await box.close();
    return file('$name.hive').readAsBytes();
  }

  DataFilesCopy copy({
    Future<Uint8List> Function(File)? readFile,
    Future<Uri?> Function(String, Uint8List)? saveFile,
    int? maxBytes,
  }) {
    Future<Uri?> keep(String name, Uint8List bytes) async {
      savedName = name;
      savedZip = bytes;
      // What Android gives back: a document, not a file dart:io can check.
      return Uri.parse('/document/primary:Download/$name');
    }

    return DataFilesCopy(
      errorCode: 'hive_wrong_key_or_corrupted',
      readFile: readFile ?? (file) => file.readAsBytes(),
      saveFile: saveFile ?? keep,
      maxBytes: maxBytes ?? 64 * 1000 * 1000,
    );
  }

  Map<String, Uint8List> unzip() => {
    for (final entry in ZipDecoder().decodeBytes(savedZip!))
      entry.name: entry.readBytes()!,
  };

  String report() => utf8.decode(unzip()['report.txt']!);

  bool holds(Uint8List bytes, List<int> part) =>
      latin1.decode(bytes).contains(latin1.decode(part));

  Matcher failsWith(DataFilesCopyFailure failure) => throwsA(
    isA<DataFilesCopyException>().having((e) => e.failure, 'failure', failure),
  );

  test('saves every box file byte for byte and leaves the originals '
      'alone', () async {
    final intake = await writeBox('intakebox');
    final damaged = await writeBox('userbox');
    damaged[damaged.length ~/ 5 + 14] ^= 1;
    await file('userbox.hive').writeAsBytes(damaged);
    await file('recipebox.hivec').writeAsBytes([1, 2, 3]);
    await file('intakebox.lock').writeAsString('{}');
    await file('photo.webp').writeAsBytes([4]);
    // Boxes opened before the damaged one stay open on the recovery screen.
    await Hive.openBox<String>(
      'intakebox',
      encryptionCipher: HiveAesCipher(key),
      path: dir.path,
    );

    final result = await copy().save();

    expect(result!.missing, isEmpty);
    expect(result.bytes, savedZip!.length);
    expect(
      savedName,
      matches(RegExp(r'^opennutritracker-data-files-\d{4}-\d\d-\d\d\.zip$')),
    );
    final entries = unzip();
    expect(entries.keys, [
      'intakebox.hive',
      'recipebox.hivec',
      'userbox.hive',
      'report.txt',
    ]);
    expect(entries['intakebox.hive'], intake);
    expect(entries['userbox.hive'], damaged);
    expect(entries['recipebox.hivec'], [1, 2, 3]);
    expect(await file('intakebox.hive').readAsBytes(), intake);
    expect(await file('userbox.hive').readAsBytes(), damaged);
    expect(await file('recipebox.hivec').readAsBytes(), [1, 2, 3]);
  });

  test('holds copies a repair kept in a folder', () async {
    await writeBox('intakebox');
    await Directory('${dir.path}/damaged-1').create();
    await file('damaged-1/userbox.hive').writeAsBytes([9]);

    await copy().save();

    expect(unzip()['damaged-1/userbox.hive'], [9]);
  });

  test('the key is in no part of the copy, and the report holds neither '
      'record keys nor values', () async {
    await writeBox('intakebox');

    await copy().save();

    final box = unzip()['intakebox.hive']!;
    expect(holds(savedZip!, key), isFalse);
    expect(holds(savedZip!, utf8.encode(base64UrlEncode(key))), isFalse);
    expect(holds(box, utf8.encode('secret value')), isFalse);
    // Hive does not encrypt record keys, which the dialog warns about.
    expect(holds(box, utf8.encode('2026-12-01')), isTrue);
    expect(report(), isNot(contains('2026-12-01')));
    expect(report(), contains('Error code: hive_wrong_key_or_corrupted'));
  });

  group('the report', () {
    late Uint8List bytes;
    late int frame;
    late int keyCrc;

    setUp(() async {
      bytes = await writeBox('intakebox');
      frame = bytes.length ~/ 5;
      keyCrc = HiveAesCipher(key).calculateKeyCrc();
    });

    String describe() => DataFilesCopy.describe(bytes, keyCrc);

    test('an intact box', () {
      expect(describe(), '${bytes.length} bytes, intact, 5 records');
    });

    test('damage in the middle, with what follows it', () {
      bytes[frame * 2 + 14] ^= 1;
      expect(
        describe(),
        '${bytes.length} bytes, damaged after 2 records at byte ${frame * 2}, '
        'at least 2 intact records after that',
      );
    });

    test('damage in the first record is told apart from a wrong key', () {
      bytes[14] ^= 1;
      expect(
        describe(),
        '${bytes.length} bytes, damaged after 0 records at byte 0, at least 4 '
        'intact records after that',
      );
    });

    for (final (what, damage) in <(String, void Function(int))>[
      ('one flipped bit', (at) => bytes[at + 3] ^= 0x40),
      ('zeros', (at) => bytes.fillRange(at, at + 4, 0)),
      (
        'zeros over the whole record',
        (at) {
          bytes.fillRange(at, at + frame, 0);
        },
      ),
    ]) {
      test('a damaged record length ($what) hides neither the records after '
          'it nor that the key fits', () {
        damage(frame * 2);
        expect(
          describe(),
          '${bytes.length} bytes, damaged after 2 records at byte '
          '${frame * 2}, at least 2 intact records after that',
        );
        damage(0);
        expect(
          describe(),
          '${bytes.length} bytes, damaged after 0 records at byte 0, at least '
          '3 intact records after that',
        );
      });
    }

    test('a record above the search limit is not called damaged', () async {
      final box = await Hive.openBox<String>(
        'long',
        encryptionCipher: HiveAesCipher(key),
        path: dir.path,
      );
      await box.put('k', 'x' * (2 << 20));
      await box.close();

      expect(
        DataFilesCopy.describe(await file('long.hive').readAsBytes(), keyCrc),
        endsWith('intact, 1 records'),
      );
    });

    test('finds deletions and numbered records after the damage', () async {
      final box = await Hive.openBox<String>(
        'numbered',
        encryptionCipher: HiveAesCipher(key),
        path: dir.path,
      );
      await box.addAll(['a', 'b']);
      await box.delete(0);
      await box.close();
      final numbered = await file('numbered.hive').readAsBytes();
      numbered.fillRange(0, 4, 0);

      expect(
        DataFilesCopy.describe(numbered, keyCrc),
        endsWith('at least 2 intact records after that'),
      );
    });

    test('a large file with another key is checked fast', () {
      final random = Random(1);
      final large = Uint8List.fromList(
        List.generate(32 << 20, (_) => random.nextInt(256)),
      );
      final watch = Stopwatch()..start();
      expect(
        DataFilesCopy.describe(large, keyCrc),
        contains('no record can be read'),
      );
      expect(watch.elapsed, lessThan(const Duration(seconds: 10)));
    });

    test('writes lost at the end', () {
      bytes.fillRange(frame * 4 + 6, bytes.length, 0);
      expect(
        describe(),
        '${bytes.length} bytes, damaged after 4 records at byte ${frame * 4}, '
        'no intact record found after that, the last ${frame - 6} bytes are '
        'zeros',
      );
    });

    test('a last record that was cut off', () {
      final cut = Uint8List.sublistView(bytes, 0, bytes.length - 7);
      expect(
        DataFilesCopy.describe(cut, keyCrc),
        '${cut.length} bytes, damaged after 4 records at byte ${frame * 4}, '
        'no intact record found after that',
      );
    });

    test('a few stray bytes after the last record', () {
      final longer = Uint8List.fromList([...bytes, 1, 2, 3]);
      expect(
        DataFilesCopy.describe(longer, keyCrc),
        startsWith('${longer.length} bytes, damaged after 5 records'),
      );
    });

    test('another key', () {
      expect(
        DataFilesCopy.describe(
          bytes,
          HiveAesCipher(otherKey).calculateKeyCrc(),
        ),
        '${bytes.length} bytes, no record can be read with the key on this '
        'phone',
      );
    });

    test('a file of nothing but zeros, and an empty one', () {
      expect(
        DataFilesCopy.describe(Uint8List(100), keyCrc),
        '100 bytes, no record can be read with the key on this phone, the '
        'last 100 bytes are zeros',
      );
      expect(DataFilesCopy.describe(Uint8List(0), keyCrc), '0 bytes, empty');
    });
  });

  for (final (what, stored) in [
    ('missing', <String, String>{}),
    ('empty', {'HiveEncryptionTag': ''}),
    ('malformed', {'HiveEncryptionTag': '%%%'}),
  ]) {
    test('a $what key does not stop the copy, and none is created', () async {
      final bytes = await writeBox('intakebox');
      FlutterSecureStorage.setMockInitialValues(stored);

      await copy().save();

      expect(unzip()['intakebox.hive'], bytes);
      expect(report(), contains('not checked: no usable key'));
      expect(await const FlutterSecureStorage().readAll(), stored);
    });
  }

  test('without any data files nothing is saved', () async {
    await expectLater(copy().save(), failsWith(DataFilesCopyFailure.noFiles));
    expect(savedZip, isNull);
  });

  test('a locked file is named, and the others are saved', () async {
    final bytes = await writeBox('intakebox');
    await writeBox('userbox');
    await Process.run('chmod', ['000', file('userbox.hive').path]);

    final result = await copy().save();

    expect(result!.missing, ['userbox.hive']);
    expect(unzip().keys, ['intakebox.hive', 'report.txt']);
    expect(unzip()['intakebox.hive'], bytes);
    expect(report(), contains('userbox.hive: ${bytes.length} bytes, could '));
  });

  test('a folder that cannot be listed is named', () async {
    await writeBox('intakebox');
    final folder = await Directory('${dir.path}/damaged-1').create();
    await Process.run('chmod', ['000', folder.path]);

    final result = await copy().save();

    expect(result!.missing, ['damaged-1']);
    expect(report(), contains('damaged-1: folder could not be read'));
  });

  test('a file that disappears before it is read is named', () async {
    await writeBox('intakebox');
    await writeBox('userbox');

    final result = await copy(
      readFile: (source) async {
        if (source.path.endsWith('userbox.hive')) await source.delete();
        return source.readAsBytes();
      },
    ).save();

    expect(result!.missing, ['userbox.hive']);
  });

  test('when no file can be read nothing is saved', () async {
    await writeBox('intakebox');
    await Process.run('chmod', ['000', file('intakebox.hive').path]);

    await expectLater(
      copy().save(),
      failsWith(DataFilesCopyFailure.unreadable),
    );
    expect(savedZip, isNull);
  });

  test('too large with the food cache: the cache is left out and '
      'named', () async {
    final bytes = await writeBox('intakebox');
    await writeBox('cachedoffmealbox');
    await writeBox('cachedoffmealtimestampsbox');
    await Directory('${dir.path}/damaged-1').create();
    await file('damaged-1/cachedoffmealbox.hive').writeAsBytes(bytes);

    final result = await copy(maxBytes: bytes.length).save();

    expect(result!.missing, [
      'cachedoffmealbox.hive',
      'cachedoffmealtimestampsbox.hive',
      'damaged-1/cachedoffmealbox.hive',
    ]);
    expect(unzip().keys, ['intakebox.hive', 'report.txt']);
    expect(report(), contains('left out because of the size'));
  });

  test('a huge file is refused before it is read', () async {
    final raf = await file('intakebox.hive').open(mode: FileMode.write);
    await raf.truncate(65 * 1000 * 1000);
    await raf.close();
    var reads = 0;

    await expectLater(
      copy(
        readFile: (source) {
          reads++;
          return source.readAsBytes();
        },
      ).save(),
      throwsA(
        isA<DataFilesCopyException>()
            .having((e) => e.failure, 'failure', DataFilesCopyFailure.tooLarge)
            .having((e) => e.bytes, 'bytes', 65 * 1000 * 1000),
      ),
    );
    expect(reads, 0);
  });

  test('a cancelled save dialog is not a saved copy', () async {
    await writeBox('intakebox');
    expect(await copy(saveFile: (_, _) async => null).save(), isNull);
  });

  test('a failed save is reported and changes no file', () async {
    final bytes = await writeBox('intakebox');

    await expectLater(
      copy(
        saveFile: (_, _) async => throw PlatformException(
          code: 'Error while saving file',
          message: 'No space left on device',
        ),
      ).save(),
      throwsA(isA<PlatformException>()),
    );
    expect(await file('intakebox.hive').readAsBytes(), bytes);
  });

  test('a save that wrote less than it should is a failure', () async {
    await writeBox('intakebox');
    final target = file('short.zip');

    await expectLater(
      copy(
        saveFile: (_, bytes) async {
          await target.writeAsBytes(bytes.sublist(1));
          return target.uri;
        },
      ).save(),
      throwsA(isA<StateError>()),
    );
  });
}
