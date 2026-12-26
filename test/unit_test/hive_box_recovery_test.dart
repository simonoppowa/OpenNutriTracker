import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:opennutritracker/core/utils/hive_box_recovery.dart';

/// Raise this to compare more files by hand.
const _rounds = 100;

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

    for (final high in [0x10, 0x40, 0x80, 0xff]) {
      final claimed = '0x${high.toRadixString(16)}000000';

      test('a garbled length ($claimed) takes no memory for bytes the file '
          'does not have', () async {
        final bytes = await writeBox('abox', 200);
        final offsets = frameOffsets(bytes);
        final rss = ProcessInfo.maxRss;

        // In the last entry: the damaged end can be cut.
        final end = Uint8List.fromList(bytes);
        end[offsets.last + 3] = high;
        await boxFile('abox').writeAsBytes(end);
        final recovery = HiveBoxRecovery(dir.path, cipher);
        final damaged = await recovery.findDamagedBoxes();
        expect(damaged.single.keptBytes, offsets.last);
        expect(damaged.single.keptEntries, 199);
        await recovery.recoverDamagedBoxes(damaged);
        expect(await entriesLeft('abox'), 199);

        // In the fourth: intact entries follow it.
        final middle = Uint8List.fromList(bytes);
        middle[offsets[3] + 3] = high;
        await Hive.close();
        await boxFile('abox').writeAsBytes(middle);
        expect(await recovery.findDamagedBoxes(), []);

        expect(ProcessInfo.maxRss - rss, lessThan(200 << 20));
      });
    }

    test('the check needs no temp folder, which a full disk cannot give '
        'it', () async {
      await writeTornBox('abox');

      final damaged = await IOOverrides.runZoned(
        HiveBoxRecovery(dir.path, cipher).findDamagedBoxes,
        getSystemTempDirectory: () => Directory('${dir.path}/missing'),
      );

      expect(damaged.single.name, 'abox');
    });

    test('a long check leaves the UI thread free', () async {
      final intact = await writeBox('abox', 5);
      final random = Random(1);
      final garbage = Uint32List.fromList([
        for (var i = 0; i < 6 << 20; i++) random.nextInt(1 << 32),
      ]);
      await boxFile(
        'abox',
      ).writeAsBytes([...intact, ...Uint8List.sublistView(garbage)]);

      var longestGap = Duration.zero;
      var last = Duration.zero;
      final watch = Stopwatch()..start();
      void tick() {
        final now = watch.elapsed;
        if (now - last > longestGap) longestGap = now - last;
        last = now;
      }

      final timer = Timer.periodic(
        const Duration(milliseconds: 5),
        (_) => tick(),
      );
      final damaged = await HiveBoxRecovery(
        dir.path,
        cipher,
      ).findDamagedBoxes();
      tick();
      timer.cancel();

      expect(damaged.single.keptEntries, 5);
      expect(longestGap, lessThan(watch.elapsed * 0.5));
    });
  });

  test('stops where Hive stops, on many differently damaged files', () async {
    final otherKey = HiveAesCipher(List<int>.generate(32, (i) => 255 - i));
    final random = Random(1704);
    for (var round = 0; round < _rounds; round++) {
      final name = 'box$round';
      final box = await Hive.openBox<String>(
        name,
        encryptionCipher: cipher,
        path: dir.path,
      );
      for (var i = 0; i < 1 + random.nextInt(40); i++) {
        final Object key = random.nextBool()
            ? random.nextInt(12)
            : 'kä${random.nextInt(12)}';
        random.nextInt(4) == 0
            ? await box.delete(key)
            : await box.put(key, 'v' * random.nextInt(200));
      }
      await box.close();
      final original = await boxFile(name).readAsBytes();
      if (original.isEmpty) continue;
      final offsets = frameOffsets(original);

      var bytes = Uint8List.fromList(original);
      final at = random.nextInt(bytes.length);
      final end = min(bytes.length, at + 1 + random.nextInt(600));
      final damage = random.nextInt(7);
      switch (damage) {
        case 0:
          bytes[at] ^= 1 << random.nextInt(8);
        case 1:
          bytes = bytes.sublist(0, at);
        case 2:
          bytes.fillRange(at, bytes.length, 0);
        case 3:
          bytes.fillRange(at, end, 0);
        case 4:
          for (var i = at; i < end; i++) {
            bytes[i] = random.nextInt(256);
          }
        case 5:
          // Any length but one of gigabytes, which Hive would try to read.
          ByteData.sublistView(bytes).setUint32(
            offsets[random.nextInt(offsets.length)],
            random.nextInt(4000),
            Endian.little,
          );
        case 6:
          bytes = Uint8List.fromList([
            ...bytes,
            for (var i = 0; i < 1 + random.nextInt(60); i++)
              random.nextInt(256),
          ]);
      }
      await boxFile(name).writeAsBytes(bytes);

      final scan = HiveBoxRecovery.scan(bytes, cipher.calculateKeyCrc());
      final reason = 'round $round, damage $damage at $at';

      // Every frame that still holds its original bytes is intact.
      bool intact(int index) {
        final start = offsets[index];
        final stop = index + 1 < offsets.length
            ? offsets[index + 1]
            : original.length;
        if (stop > bytes.length) return false;
        for (var i = start; i < stop; i++) {
          if (bytes[i] != original[i]) return false;
        }
        return true;
      }

      expect(
        scan.intactAfterDamage,
        [
          for (final (index, offset) in offsets.indexed)
            if (offset > scan.keptBytes && intact(index)) offset,
        ].isNotEmpty,
        reason: reason,
      );
      expect(
        HiveBoxRecovery.scan(bytes, otherKey.calculateKeyCrc()).keptBytes,
        0,
        reason: reason,
      );

      try {
        final repaired = await Hive.openBox<String>(
          name,
          encryptionCipher: cipher,
          path: dir.path,
        );
        expect(scan.keptEntries, repaired.length, reason: reason);
        await repaired.close();
        expect(scan.keptBytes, await boxFile(name).length(), reason: reason);
      } on HiveError {
        // Hive refuses a box whose first frame it cannot read.
        expect(scan.keptBytes, 0, reason: reason);
      }
      await boxFile(name).delete();
    }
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

    test('every copy is flushed before the first box is cut', () async {
      final a = await writeTornBox('abox');
      final b = await writeTornBox('bbox');
      final flushed = <String>[];
      final recovery = HiveBoxRecovery(
        dir.path,
        cipher,
        copyFile: (source, path) async => _FlushSpy(
          await source.copy(path),
          onFlush: () {
            flushed.add(path.split('/').last);
            expect(boxFile('abox').readAsBytesSync(), a);
            expect(boxFile('bbox').readAsBytesSync(), b);
          },
        ),
      );

      await recovery.recoverDamagedBoxes(await recovery.findDamagedBoxes());

      expect(flushed, ['abox.hive', 'bbox.hive']);
      expect(await entriesLeft('abox'), 4);
      expect(await entriesLeft('bbox'), 4);
    });

    test('a copy that cannot be flushed cuts nothing', () async {
      final a = await writeTornBox('abox');
      final recovery = HiveBoxRecovery(
        dir.path,
        cipher,
        copyFile: (source, path) async => _FlushSpy(
          await source.copy(path),
          onFlush: () => throw const FileSystemException('flush failed'),
        ),
      );

      await expectLater(
        recovery.recoverDamagedBoxes(await recovery.findDamagedBoxes()),
        throwsA(isA<FileSystemException>()),
      );

      expect(await boxFile('abox').readAsBytes(), a);
      expect(backups(), isEmpty);
    });

    test('a leftover lock file is not copied, so it cannot fail the '
        'copies', () async {
      await writeTornBox('abox');
      await File('${dir.path}/abox.lock').writeAsString('{}');
      final recovery = HiveBoxRecovery(dir.path, cipher);

      final result = await recovery.recoverDamagedBoxes(
        await recovery.findDamagedBoxes(),
      );

      expect(
        Directory(
          result.backupDirectory,
        ).listSync().map((file) => file.path.split('/').last),
        ['abox.hive'],
      );
      expect(result.boxNames, ['abox']);
      expect(await entriesLeft('abox'), 4);
    });
  });

  test('a cut that fails after another box was cut names the backup, and a '
      'second run keeps it and cuts only the rest', () async {
    final a = await writeTornBox('abox');
    final b = await writeTornBox('bbox');
    // Once copied, bbox can no longer be written, so its cut fails.
    var blocked = true;
    final recovery = HiveBoxRecovery(
      dir.path,
      cipher,
      copyFile: (source, path) async {
        final copy = await source.copy(path);
        if (blocked && source.path.endsWith('bbox.hive')) {
          await Process.run('chmod', ['400', source.path]);
        }
        return copy;
      },
    );
    final damaged = await recovery.findDamagedBoxes();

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

    blocked = false;
    await Process.run('chmod', ['600', boxFile('bbox').path]);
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

/// A copy that reports when it is flushed; everything else is the real file.
class _FlushSpy extends Fake implements File {
  _FlushSpy(this._file, {required this.onFlush});

  final File _file;
  final void Function() onFlush;

  @override
  String get path => _file.path;

  @override
  Future<RandomAccessFile> open({FileMode mode = FileMode.read}) async =>
      _FlushSpyHandle(await _file.open(mode: mode), onFlush);
}

class _FlushSpyHandle extends Fake implements RandomAccessFile {
  _FlushSpyHandle(this._handle, this._onFlush);

  final RandomAccessFile _handle;
  final void Function() _onFlush;

  @override
  Future<RandomAccessFile> flush() async {
    _onFlush();
    return _handle.flush();
  }

  @override
  Future<int> length() => _handle.length();

  @override
  Future<void> close() => _handle.close();
}
