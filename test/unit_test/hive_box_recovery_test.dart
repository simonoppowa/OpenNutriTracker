import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:opennutritracker/core/utils/hive_box_recovery.dart';

void main() {
  final cipher = HiveAesCipher(List<int>.generate(32, (i) => i));
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('ont_box_recovery_test_');
  });

  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  File boxFile(String name) => File('${dir.path}/$name.hive');

  Future<Uint8List> writeBox(
    String name,
    int entries, {
    bool intKeys = false,
  }) async {
    final box = await Hive.openBox<String>(
      name,
      encryptionCipher: cipher,
      path: dir.path,
    );
    for (var i = 0; i < entries; i++) {
      await box.put(intKeys ? i : 'k$i', 'value $i');
    }
    await box.close();
    return boxFile(name).readAsBytes();
  }

  /// A box of five entries whose last one reads as zeros.
  Future<Uint8List> writeTornBox(String name) async {
    final bytes = await writeBox(name, 5);
    bytes.fillRange(bytes.length - 20, bytes.length, 0);
    await boxFile(name).writeAsBytes(bytes);
    return bytes;
  }

  /// Where each frame starts; a frame opens with its own length.
  List<int> frameOffsets(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    final offsets = <int>[];
    for (
      var offset = 0;
      offset < bytes.length;
      offset += data.getUint32(offset, Endian.little)
    ) {
      offsets.add(offset);
    }
    return offsets;
  }

  List<Directory> backups() => dir
      .listSync()
      .whereType<Directory>()
      .where((d) => d.path.split('/').last.startsWith('damaged-'))
      .toList();

  Future<int> entriesLeft(String name) async {
    final box = await Hive.openBox<String>(
      name,
      encryptionCipher: cipher,
      path: dir.path,
      crashRecovery: false,
    );
    return box.length;
  }

  group('damage that may be cut', () {
    test('an intact box is not damaged', () async {
      await writeBox('abox', 5);
      expect(await HiveBoxRecovery(dir.path, cipher).findDamagedBoxes(), []);
    });

    test('zeros over the last entries report what is kept', () async {
      final bytes = await writeBox('abox', 1000);
      final cut = frameOffsets(bytes)[990];
      bytes.fillRange(cut + 6, bytes.length, 0);
      await boxFile('abox').writeAsBytes(bytes);

      expect(await HiveBoxRecovery(dir.path, cipher).findDamagedBoxes(), [
        (
          name: 'abox',
          keptBytes: cut,
          totalBytes: bytes.length,
          keptEntries: 990,
        ),
      ]);
    });

    test('a last frame that is cut off is repaired', () async {
      final bytes = await writeBox('abox', 5);
      await boxFile(
        'abox',
      ).writeAsBytes(bytes.sublist(0, bytes.length - 7), flush: true);

      final recovery = HiveBoxRecovery(dir.path, cipher);
      final damaged = await recovery.findDamagedBoxes();
      expect(damaged.single.keptEntries, 4);
      await recovery.recoverDamagedBoxes(damaged);
      expect(await entriesLeft('abox'), 4);
    });

    for (final intKeys in [false, true]) {
      final keys = intKeys ? 'int' : 'string';

      test('one flipped bit in the third frame of 1000 gets no cut '
          '($keys keys)', () async {
        final bytes = await writeBox('abox', 1000, intKeys: intKeys);
        bytes[frameOffsets(bytes)[2] + 14] ^= 1;
        await boxFile('abox').writeAsBytes(bytes);

        expect(await HiveBoxRecovery(dir.path, cipher).findDamagedBoxes(), []);
        expect(await boxFile('abox').readAsBytes(), bytes);
      });

      test('a zeroed 4 KB block with entries after it gets no cut '
          '($keys keys)', () async {
        final bytes = await writeBox('abox', 1000, intKeys: intKeys);
        bytes.fillRange(4096, 8192, 0);
        await boxFile('abox').writeAsBytes(bytes);

        expect(await HiveBoxRecovery(dir.path, cipher).findDamagedBoxes(), []);
      });
    }

    test('a single deletion after the damage is an intact frame', () async {
      final box = await Hive.openBox<String>(
        'abox',
        encryptionCipher: cipher,
        path: dir.path,
      );
      await box.putAll({'a': 'one', 'b': 'two'});
      await box.delete('a');
      await box.close();
      final bytes = await boxFile('abox').readAsBytes();
      bytes[frameOffsets(bytes)[1] + 14] ^= 1;
      await boxFile('abox').writeAsBytes(bytes);

      expect(await HiveBoxRecovery(dir.path, cipher).findDamagedBoxes(), []);
    });

    test('a box that cannot be checked is left out', () async {
      await writeTornBox('abox');
      await writeTornBox('bbox');
      await Process.run('chmod', ['000', boxFile('bbox').path]);

      final damaged = await HiveBoxRecovery(
        dir.path,
        cipher,
      ).findDamagedBoxes();
      expect(damaged.map((box) => box.name), ['abox']);
    });

    test('scanning 16 MB of damage stays fast', () {
      final random = Random(1);
      final tail = Uint8List(16 << 20);
      for (var i = 0; i < tail.length; i++) {
        tail[i] = random.nextInt(256);
      }
      final watch = Stopwatch()..start();
      expect(
        HiveBoxRecovery.holdsIntactFrame(tail, cipher.calculateKeyCrc()),
        isFalse,
      );
      expect(watch.elapsed, lessThan(const Duration(seconds: 10)));
    });
  });

  group('copies', () {
    test('a failed second copy cuts nothing and leaves no folder', () async {
      final a = await writeTornBox('abox');
      final b = await writeTornBox('bbox');
      var copies = 0;
      final recovery = HiveBoxRecovery(
        dir.path,
        cipher,
        copyFile: (source, path) async {
          if (++copies == 2) {
            await File(path).writeAsBytes([1, 2, 3]);
            throw const FileSystemException('No space left on device');
          }
          return source.copy(path);
        },
      );

      await expectLater(
        recovery.recoverDamagedBoxes(await recovery.findDamagedBoxes()),
        throwsA(isA<FileSystemException>()),
      );

      expect(copies, 2);
      expect(await boxFile('abox').readAsBytes(), a);
      expect(await boxFile('bbox').readAsBytes(), b);
      expect(backups(), isEmpty);
    });

    test('a copy shorter than its original cuts nothing', () async {
      final a = await writeTornBox('abox');
      final recovery = HiveBoxRecovery(
        dir.path,
        cipher,
        copyFile: (source, path) => File(path).writeAsBytes(a.sublist(1)),
      );

      await expectLater(
        recovery.recoverDamagedBoxes(await recovery.findDamagedBoxes()),
        throwsA(
          isA<FileSystemException>().having(
            (e) => e.message,
            'message',
            'Incomplete copy: ${a.length - 1} of ${a.length} bytes',
          ),
        ),
      );

      expect(await boxFile('abox').readAsBytes(), a);
      expect(backups(), isEmpty);
    });

    test('a leftover lock file is not copied, so it cannot fail the '
        'copies', () async {
      await writeTornBox('abox');
      await File('${dir.path}/abox.lock').writeAsString('{}');
      final copied = <String>[];
      final recovery = HiveBoxRecovery(
        dir.path,
        cipher,
        copyFile: (source, path) {
          copied.add(path.split('/').last);
          return source.copy(path);
        },
      );

      final result = await recovery.recoverDamagedBoxes(
        await recovery.findDamagedBoxes(),
      );

      expect(copied, ['abox.hive']);
      expect(result.boxNames, ['abox']);
      expect(await entriesLeft('abox'), 4);
    });
  });

  test('a cut that fails after another box was cut names the backup, and a '
      'second run keeps it and cuts only the rest', () async {
    final a = await writeTornBox('abox');
    final b = await writeTornBox('bbox');
    final recovery = HiveBoxRecovery(dir.path, cipher);
    final damaged = await recovery.findDamagedBoxes();
    // Hive cannot open its lock file here, so the second cut fails.
    final blocker = await Directory('${dir.path}/bbox.lock').create();

    late final HiveRecoveryInterruptedException error;
    try {
      await recovery.recoverDamagedBoxes(damaged);
      fail('the second cut should have failed');
    } on HiveRecoveryInterruptedException catch (e) {
      error = e;
    }

    expect(await boxFile('abox').length(), damaged.first.keptBytes);
    expect(await boxFile('bbox').readAsBytes(), b);
    expect(File('${error.backupDirectory}/abox.hive').readAsBytesSync(), a);
    expect(File('${error.backupDirectory}/bbox.hive').readAsBytesSync(), b);

    await blocker.delete();
    final result = await recovery.recoverDamagedBoxes(damaged);

    expect(result.boxNames, ['bbox']);
    expect(result.backupDirectory, isNot(error.backupDirectory));
    expect(File('${error.backupDirectory}/abox.hive').readAsBytesSync(), a);
    expect(await entriesLeft('abox'), 4);
    expect(await entriesLeft('bbox'), 4);

    await expectLater(
      recovery.recoverDamagedBoxes(damaged),
      throwsA(isA<StateError>()),
    );
  });
}
