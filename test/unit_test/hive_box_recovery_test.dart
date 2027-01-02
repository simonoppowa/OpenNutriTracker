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

  /// What Hive reads from the box, refusing it if any of it is damaged.
  Future<Map<dynamic, String>> contents(String name) async {
    await entriesLeft(name);
    return Hive.box<String>(name).toMap();
  }

  group('damaged boxes', () {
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
          repair: HiveBoxRepair.cutEnd,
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

      test('one flipped bit in the third frame of 1000 loses that entry only '
          '($keys keys)', () async {
        final bytes = await writeBox('abox', 1000, intKeys: intKeys);
        final offsets = frameOffsets(bytes);
        bytes[offsets[2] + 14] ^= 1;
        await boxFile('abox').writeAsBytes(bytes);

        final recovery = HiveBoxRecovery(dir.path, cipher);
        final damaged = await recovery.findDamagedBoxes();
        expect(damaged, [
          (
            name: 'abox',
            keptBytes: bytes.length - (offsets[3] - offsets[2]),
            totalBytes: bytes.length,
            keptEntries: 999,
            repair: HiveBoxRepair.dropDamaged,
          ),
        ]);
        expect(await boxFile('abox').readAsBytes(), bytes);

        final result = await recovery.recoverDamagedBoxes(damaged);
        expect(
          File('${result.backupDirectory}/abox.hive').readAsBytesSync(),
          bytes,
        );
        expect(Directory(result.backupDirectory).listSync(), hasLength(1));
        expect(await contents('abox'), {
          for (var i = 0; i < 1000; i++)
            if (i != 2) (intKeys ? i : 'k$i'): 'value $i',
        });
      });

      test('a zeroed 4 KB block with entries after it loses that block only '
          '($keys keys)', () async {
        final bytes = await writeBox('abox', 1000, intKeys: intKeys);
        final offsets = [...frameOffsets(bytes), bytes.length];
        bytes.fillRange(4096, 8192, 0);
        await boxFile('abox').writeAsBytes(bytes);

        final recovery = HiveBoxRecovery(dir.path, cipher);
        await recovery.recoverDamagedBoxes(await recovery.findDamagedBoxes());

        expect(await contents('abox'), {
          for (var i = 0; i < 1000; i++)
            if (offsets[i + 1] <= 4096 || offsets[i] >= 8192)
              (intKeys ? i : 'k$i'): 'value $i',
        });
      });
    }

    test('a damaged first record does not take the others with it', () async {
      final bytes = await writeBox('abox', 5);
      bytes.fillRange(0, 20, 0);
      await boxFile('abox').writeAsBytes(bytes);

      final recovery = HiveBoxRecovery(dir.path, cipher);
      final damaged = await recovery.findDamagedBoxes();
      expect(damaged.single.repair, HiveBoxRepair.dropDamaged);
      await recovery.recoverDamagedBoxes(damaged);
      expect((await contents('abox')).keys, ['k1', 'k2', 'k3', 'k4']);
    });

    test('damage in several places and at the end is taken out at '
        'once', () async {
      final bytes = await writeBox('abox', 50);
      final offsets = frameOffsets(bytes);
      for (final i in [0, 7, 8, 30, 49]) {
        bytes[offsets[i] + 14] ^= 1;
      }
      await boxFile('abox').writeAsBytes(bytes);

      final recovery = HiveBoxRecovery(dir.path, cipher);
      await recovery.recoverDamagedBoxes(await recovery.findDamagedBoxes());

      expect((await contents('abox')).keys.toSet(), {
        for (var i = 0; i < 50; i++)
          if (![0, 7, 8, 30, 49].contains(i)) 'k$i',
      });
    });

    test('megabytes of random damage in a large box do not hide the entries '
        'behind it', () async {
      final box = await Hive.openBox<String>(
        'abox',
        encryptionCipher: cipher,
        path: dir.path,
      );
      await box.put('k', 'v' * 16000);
      await box.close();
      final frame = await boxFile('abox').readAsBytes();
      final count = (48 << 20) ~/ frame.length;
      final bytes = Uint8List(count * frame.length);
      for (var i = 0; i < count; i++) {
        bytes.setAll(i * frame.length, frame);
      }
      final random = Random(1628);
      const damagedFrom = 1 << 20;
      const damagedTo = 9 << 20;
      final words = Uint32List.sublistView(bytes, damagedFrom, damagedTo);
      for (var i = 0; i < words.length; i++) {
        words[i] = random.nextInt(1 << 32);
      }

      final scan = HiveBoxRecovery.scan(bytes, cipher.calculateKeyCrc());

      expect(scan.intact, [
        (0, damagedFrom ~/ frame.length * frame.length),
        ((damagedTo / frame.length).ceil() * frame.length, bytes.length),
      ]);
    });

    test('a deletion after the damage still deletes', () async {
      final box = await Hive.openBox<String>(
        'abox',
        encryptionCipher: cipher,
        path: dir.path,
      );
      await box.putAll({'a': 'one', 'b': 'two', 'c': 'three'});
      await box.delete('a');
      await box.close();
      final bytes = await boxFile('abox').readAsBytes();
      bytes[frameOffsets(bytes)[1] + 14] ^= 1;
      await boxFile('abox').writeAsBytes(bytes);

      final recovery = HiveBoxRecovery(dir.path, cipher);
      await recovery.recoverDamagedBoxes(await recovery.findDamagedBoxes());

      expect(await contents('abox'), {'c': 'three'});
    });

    test('a box of which only a deletion is left is not emptied', () async {
      final box = await Hive.openBox<String>(
        'abox',
        encryptionCipher: cipher,
        path: dir.path,
      );
      await box.putAll({'a': 'one', 'b': 'two'});
      await box.delete('a');
      await box.close();
      final bytes = await boxFile('abox').readAsBytes();
      bytes.fillRange(0, frameOffsets(bytes)[2], 0);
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
        await recovery.recoverDamagedBoxes(await recovery.findDamagedBoxes());
        expect(await entriesLeft('abox'), 199);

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

      /// The longest time this thread was held up, as a share of the check.
      Future<double> longestHoldUp() async {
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
        return longestGap.inMicroseconds / last.inMicroseconds;
      }

      // A busy machine can hold this thread up as well, but not every time. A
      // check that runs on this thread does.
      var holdUp = await longestHoldUp();
      for (var retry = 0; retry < 4 && holdUp >= 0.5; retry++) {
        holdUp = await longestHoldUp();
      }
      expect(holdUp, lessThan(0.5));
    });
  });

  test('keeps what survived and stops where Hive stops, on many differently '
      'damaged files', () async {
    final otherKey = HiveAesCipher(List<int>.generate(32, (i) => 255 - i));
    final random = Random(1704);
    for (var round = 0; round < _rounds; round++) {
      final name = 'box$round';
      final box = await Hive.openBox<String>(
        name,
        encryptionCipher: cipher,
        path: dir.path,
      );
      // What each frame in the file did: a null value deletes its key.
      final writes = <(Object, String?)>[];
      for (var i = 0; i < 1 + random.nextInt(40); i++) {
        final Object key = random.nextBool()
            ? random.nextInt(12)
            : 'kä${random.nextInt(12)}';
        if (random.nextInt(4) == 0) {
          // Deleting a key that is not there writes nothing.
          if (box.containsKey(key)) writes.add((key, null));
          await box.delete(key);
        } else {
          final value = '$i ${'v' * random.nextInt(200)}';
          writes.add((key, value));
          await box.put(key, value);
        }
      }
      await box.close();
      final original = await boxFile(name).readAsBytes();
      if (original.isEmpty) continue;
      final offsets = frameOffsets(original);
      expect(offsets, hasLength(writes.length));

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

      // Everything that survived, and nothing else, is found.
      expect(
        [
          for (final (start, end) in scan.intact)
            for (final offset in offsets)
              if (offset >= start && offset < end) offset,
        ],
        [
          for (final (index, offset) in offsets.indexed)
            if (intact(index)) offset,
        ],
        reason: reason,
      );
      final survived = <Object, String>{};
      for (final (index, (key, value)) in writes.indexed) {
        if (!intact(index)) continue;
        value == null ? survived.remove(key) : survived[key] = value;
      }
      expect(scan.intactEntries, survived.length, reason: reason);
      // Not every round: a repair waits for the disk several times.
      if (round % 5 == 0) {
        final recovery = HiveBoxRecovery(dir.path, cipher);
        final damaged = await recovery.findDamagedBoxes();
        if (damaged.isNotEmpty) {
          await recovery.recoverDamagedBoxes(damaged);
          expect(await contents(name), survived, reason: reason);
          await Hive.close();
        } else if (survived.isNotEmpty) {
          expect(bytes, original, reason: reason);
        }
      }
      await boxFile(name).writeAsBytes(bytes);

      expect(
        HiveBoxRecovery.scan(bytes, otherKey.calculateKeyCrc()).intact,
        isEmpty,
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

  group('a box of downloaded data that cannot be read', () {
    HiveBoxRecovery recoveryOf(HiveCipher cipher) =>
        HiveBoxRecovery(dir.path, cipher, rebuildable: {'cache'});

    Future<Uint8List> writeUnreadableCache() async {
      final bytes = await writeBox('cache', 5);
      bytes.fillRange(0, bytes.length, 0);
      await boxFile('cache').writeAsBytes(bytes);
      return bytes;
    }

    test('is emptied after a copy, and nothing else is touched', () async {
      final diary = await writeBox('diary', 5);
      final bytes = await writeUnreadableCache();

      final recovery = recoveryOf(cipher);
      final damaged = await recovery.findDamagedBoxes();
      expect(damaged, [
        (
          name: 'cache',
          keptBytes: 0,
          totalBytes: bytes.length,
          keptEntries: 0,
          repair: HiveBoxRepair.reset,
        ),
      ]);
      expect(await boxFile('cache').readAsBytes(), bytes);

      final result = await recovery.recoverDamagedBoxes(damaged);
      expect(
        File('${result.backupDirectory}/cache.hive').readAsBytesSync(),
        bytes,
      );
      expect(await entriesLeft('cache'), 0);
      expect(await boxFile('diary').readAsBytes(), diary);
    });

    test('is emptied when the box that proves the key is open', () async {
      await writeBox('diary', 5);
      await writeUnreadableCache();
      await entriesLeft('diary');
      expect(Hive.isBoxOpen('diary'), isTrue);

      final damaged = await recoveryOf(cipher).findDamagedBoxes();
      expect(damaged.single.repair, HiveBoxRepair.reset);
    });

    test('keeps its readable entries when there are any', () async {
      final bytes = await writeBox('cache', 5);
      bytes[14] ^= 1;
      await boxFile('cache').writeAsBytes(bytes);

      final damaged = await recoveryOf(cipher).findDamagedBoxes();
      expect(damaged.single.repair, HiveBoxRepair.dropDamaged);
      expect(damaged.single.keptEntries, 4);
    });

    test('is copied too when only its dates are repaired, because the app then '
        'clears it', () async {
      final results = await writeBox('cache', 5);
      final dates = await writeBox('dates', 5);
      dates[14] ^= 1;
      await boxFile('dates').writeAsBytes(dates);
      // As at start, where the cache opens before its dates.
      await entriesLeft('cache');

      final recovery = HiveBoxRecovery(
        dir.path,
        cipher,
        rebuildable: {'cache', 'dates', 'missing'},
      );
      final result = await recovery.recoverDamagedBoxes(
        await recovery.findDamagedBoxes(),
      );

      expect(result.boxNames, ['dates']);
      File copy(String name) => File('${result.backupDirectory}/$name.hive');
      expect(copy('dates').readAsBytesSync(), dates);
      expect(copy('cache').readAsBytesSync(), results);
      expect(Directory(result.backupDirectory).listSync(), hasLength(2));
      expect(await boxFile('cache').readAsBytes(), results);
    });

    test('stays as it is with a wrong key', () async {
      await writeBox('diary', 5);
      await writeBox('cache', 5);

      final otherKey = HiveAesCipher(List<int>.generate(32, (i) => 255 - i));
      expect(await recoveryOf(otherKey).findDamagedBoxes(), []);
    });

    test('stays as it is while nothing proves the key', () async {
      await writeUnreadableCache();
      await boxFile('diary').writeAsBytes([]);

      expect(await recoveryOf(cipher).findDamagedBoxes(), []);
    });

    test('a box with data of the user is never emptied', () async {
      await writeBox('cache', 5);
      final bytes = await writeBox('diary', 5);
      bytes.fillRange(0, bytes.length, 0);
      await boxFile('diary').writeAsBytes(bytes);

      expect(await recoveryOf(cipher).findDamagedBoxes(), []);
      expect(await boxFile('diary').readAsBytes(), bytes);
    });

    test('is emptied when it is too damaged to be searched, where any other '
        'box is left out', () async {
      final intact = await writeBox('diary', 5);
      // One place in 64 bytes claims a frame of the right shape and 4 MB, so
      // that each one needs a long checksum.
      final garbage = Uint8List(8 << 20);
      final data = ByteData.sublistView(garbage);
      for (var i = 0; i + 64 < garbage.length; i += 64) {
        data.setUint32(i, (4 << 20) - 3, Endian.little);
      }
      await boxFile('cache').writeAsBytes(garbage);
      await boxFile('other').writeAsBytes([...intact, ...garbage]);

      final damaged = await recoveryOf(cipher).findDamagedBoxes();
      expect(damaged.map((box) => (box.name, box.repair)), [
        ('cache', HiveBoxRepair.reset),
      ]);
    });
  });

  group('several damaged boxes', () {
    /// One box for each kind of repair, and an intact one.
    Future<Map<String, Uint8List>> writeAll() async {
      final middle = await writeBox('middle', 5);
      middle[frameOffsets(middle)[1] + 14] ^= 1;
      await boxFile('middle').writeAsBytes(middle);
      final cache = await writeBox('cache', 5);
      cache.fillRange(0, cache.length, 0);
      await boxFile('cache').writeAsBytes(cache);
      return {
        'cache': cache,
        'end': await writeTornBox('end'),
        'intact': await writeBox('intact', 5),
        'middle': middle,
      };
    }

    Future<void> expectUnchanged(Map<String, Uint8List> files) async {
      for (final MapEntry(key: name, value: bytes) in files.entries) {
        expect(await boxFile(name).readAsBytes(), bytes, reason: name);
      }
    }

    test('are all repaired at once, each its own way', () async {
      final files = await writeAll();
      final recovery = HiveBoxRecovery(
        dir.path,
        cipher,
        rebuildable: {'cache'},
      );

      final damaged = await recovery.findDamagedBoxes();
      expect(damaged.map((box) => (box.name, box.repair)), [
        ('cache', HiveBoxRepair.reset),
        ('end', HiveBoxRepair.cutEnd),
        ('middle', HiveBoxRepair.dropDamaged),
      ]);
      final result = await recovery.recoverDamagedBoxes(damaged);

      expect(await entriesLeft('cache'), 0);
      expect(await entriesLeft('end'), 4);
      expect((await contents('middle')).keys, ['k0', 'k2', 'k3', 'k4']);
      expect(await boxFile('intact').readAsBytes(), files.remove('intact'));
      for (final MapEntry(key: name, value: bytes) in files.entries) {
        expect(
          File('${result.backupDirectory}/$name.hive').readAsBytesSync(),
          bytes,
          reason: name,
        );
      }
      await Hive.close();
      expect(await recovery.findDamagedBoxes(), []);
    });

    test('stay as they are when a rebuilt file cannot be written', () async {
      final files = await writeAll();
      final recovery = HiveBoxRecovery(
        dir.path,
        cipher,
        rebuildable: {'cache'},
        copyFile: (source, path) {
          // Something is in the way of the rebuilt file.
          Directory(
            path.replaceFirst(RegExp(r'\w+\.hive$'), 'middle.repaired'),
          ).createSync();
          return source.copy(path);
        },
      );

      await expectLater(
        recovery.recoverDamagedBoxes(await recovery.findDamagedBoxes()),
        throwsA(isA<FileSystemException>()),
      );

      await expectUnchanged(files);
      expect(backups(), isEmpty);
    });

    test('stay as they are when a copy has the right length but other '
        'bytes', () async {
      final files = await writeAll();
      final recovery = HiveBoxRecovery(
        dir.path,
        cipher,
        rebuildable: {'cache'},
        copyFile: (source, path) async {
          final bytes = await source.readAsBytes();
          bytes[bytes.length ~/ 2] ^= 1;
          return File(path).writeAsBytes(bytes);
        },
      );

      await expectLater(
        recovery.recoverDamagedBoxes(await recovery.findDamagedBoxes()),
        throwsA(
          isA<FileSystemException>().having(
            (e) => e.message,
            'message',
            'The copy differs from its original',
          ),
        ),
      );

      await expectUnchanged(files);
      expect(backups(), isEmpty);
    });

    test('an app killed before the boxes were replaced can repair them on the '
        'next start', () async {
      final files = await writeAll();
      // What a kill leaves behind: copies, and a rebuilt file cut short.
      final left = Directory('${dir.path}/damaged-before')..createSync();
      File('${left.path}/middle.hive').writeAsBytesSync(files['middle']!);
      File('${left.path}/middle.repaired').writeAsBytesSync([1, 2, 3]);

      final recovery = HiveBoxRecovery(
        dir.path,
        cipher,
        rebuildable: {'cache'},
      );
      final damaged = await recovery.findDamagedBoxes();
      expect(damaged, hasLength(3));
      await recovery.recoverDamagedBoxes(damaged);

      expect(await entriesLeft('middle'), 4);
      expect(
        File('${left.path}/middle.hive').readAsBytesSync(),
        files['middle'],
      );
    });

    test('a failure after the first change names the backup and leaves the '
        'rest for a second run', () async {
      final files = await writeAll();
      final recovery = HiveBoxRecovery(
        dir.path,
        cipher,
        rebuildable: {'cache'},
      );
      final damaged = await recovery.findDamagedBoxes();
      // Emptying `cache` works, then `end` cannot be written.
      final blocked = HiveBoxRecovery(
        dir.path,
        cipher,
        rebuildable: {'cache'},
        copyFile: (source, path) async {
          final copy = await source.copy(path);
          if (path.endsWith('end.hive')) {
            await Process.run('chmod', ['400', source.path]);
          }
          return copy;
        },
      );

      late final HiveRecoveryInterruptedException error;
      try {
        await blocked.recoverDamagedBoxes(damaged);
        fail('the second repair should have failed');
      } on HiveRecoveryInterruptedException catch (e) {
        error = e;
      }
      await Process.run('chmod', ['600', boxFile('end').path]);

      expect(await boxFile('cache').length(), 0);
      expect(await boxFile('end').readAsBytes(), files['end']);
      expect(await boxFile('middle').readAsBytes(), files['middle']);
      for (final name in ['cache', 'end', 'middle']) {
        expect(
          File('${error.backupDirectory}/$name.hive').readAsBytesSync(),
          files[name],
        );
      }

      final result = await recovery.recoverDamagedBoxes(damaged);
      expect(result.boxNames, ['end', 'middle']);
      expect(result.backupDirectory, isNot(error.backupDirectory));
      expect(await entriesLeft('end'), 4);
      expect(await entriesLeft('middle'), 4);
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
