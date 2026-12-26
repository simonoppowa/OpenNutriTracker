import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart' show getCrc32;
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:logging/logging.dart';

/// A box damaged only at its end, and what cutting it there would keep:
/// [keptBytes] of its [totalBytes], holding [keptEntries] entries.
typedef DamagedHiveBox = ({
  String name,
  int keptBytes,
  int totalBytes,
  int keptEntries,
});

/// Where a box file stops being readable: its first [keptBytes] hold only
/// intact frames, with [keptEntries] live entries. [intactAfterDamage] is
/// true when cutting it there could lose more than the damage.
typedef HiveBoxScan = ({
  int keptBytes,
  int keptEntries,
  bool intactAfterDamage,
});

/// What [HiveBoxRecovery.recoverDamagedBoxes] did: where the copies are and
/// which boxes it cut.
typedef HiveRecoveryResult = ({String backupDirectory, List<String> boxNames});

/// Thrown when a cut failed after the copies were made: boxes may already be
/// cut, and [backupDirectory] holds every damaged file as it was.
class HiveRecoveryInterruptedException implements Exception {
  HiveRecoveryInterruptedException(this.backupDirectory, this.cause);

  final String backupDirectory;
  final Object cause;

  @override
  String toString() => '$cause';
}

/// Finds encrypted Hive boxes that lost only their last writes (a power cut
/// after the file length reached disk but the data did not) and cuts them
/// back to their last intact frame, keeping a copy of the damaged files.
///
/// Reads the frames itself instead of letting Hive's crash recovery do it.
/// Hive cuts a box at its first bad frame whatever follows, so a box damaged
/// in the middle would lose good entries; and opened lazily it reserves as
/// much memory as a damaged frame claims to be long, up to 4 GB. The frames
/// are checked as Hive checks them, so both stop at the same one. A box whose
/// first frame does not read with the cipher, which is how a wrong key shows,
/// is never cut.
class HiveBoxRecovery {
  HiveBoxRecovery(
    this.directory,
    this.cipher, {
    @visibleForTesting this.copyFile = _copy,
  });

  /// The folder holding the `*.hive` files.
  final String directory;
  final HiveCipher cipher;

  /// Copies a box file to a path; tests replace it to fail or fall short.
  final Future<File> Function(File source, String path) copyFile;

  static final _log = Logger('HiveBoxRecovery');

  static Future<File> _copy(File source, String path) => source.copy(path);

  /// Every closed box in [directory] that is damaged at its end while its
  /// start reads with [cipher], sorted by name. Only reads the files, and
  /// needs no free space. A box that cannot be checked is left out, so it is
  /// never cut.
  Future<List<DamagedHiveBox>> findDamagedBoxes() async {
    final damaged = <DamagedHiveBox>[];
    await for (final entity in Directory(directory).list(followLinks: false)) {
      if (entity is! File || !entity.path.endsWith('.hive')) continue;
      final fileName = entity.uri.pathSegments.last;
      final name = fileName.substring(0, fileName.length - '.hive'.length);
      if (Hive.isBoxOpen(name)) continue;
      try {
        final box = await _inspect(name);
        if (box != null) damaged.add(box);
      } catch (error, stackTrace) {
        _log.warning('Could not check box $name.', error, stackTrace);
      }
    }
    return damaged..sort((a, b) => a.name.compareTo(b.name));
  }

  /// Copies the files of [boxes] into a new `damaged-<timestamp>` folder in
  /// [directory], then cuts each box at its first bad frame. [boxes] come
  /// from [findDamagedBoxes]; one that changed since (such as one an earlier,
  /// interrupted run already cut) or is open now is left alone, and it throws
  /// when none is left.
  ///
  /// Every copy is on disk and as long as its original before any box is
  /// cut, so a failed copy changes nothing and its folder is removed.
  Future<HiveRecoveryResult> recoverDamagedBoxes(
    List<DamagedHiveBox> boxes,
  ) async {
    final pending = <DamagedHiveBox>[
      for (final box in boxes)
        if (!Hive.isBoxOpen(box.name) && await _inspect(box.name) == box) box,
    ];
    if (pending.isEmpty) {
      throw StateError('The damaged boxes changed since they were checked.');
    }

    final backup = await _createBackupDirectory();
    try {
      for (final box in pending) {
        await _backUp(box, backup);
      }
    } catch (_) {
      try {
        await backup.delete(recursive: true);
      } catch (error, stackTrace) {
        _log.warning('Could not remove ${backup.path}.', error, stackTrace);
      }
      rethrow;
    }

    try {
      for (final box in pending) {
        await _cut(box);
      }
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        HiveRecoveryInterruptedException(backup.path, error),
        stackTrace,
      );
    }
    final names = [for (final box in pending) box.name];
    _log.warning(
      'Cut damaged Hive boxes $names at their last intact frame; '
      'copies kept in ${backup.path}.',
    );
    return (backupDirectory: backup.path, boxNames: names);
  }

  /// Creates a folder that did not exist before: an earlier one may hold the
  /// only copy of a box that is cut by now.
  Future<Directory> _createBackupDirectory() async {
    final stamp = DateTime.now()
        .toIso8601String()
        .split('.')
        .first
        .replaceAll(':', '-');
    var backup = Directory('$directory/damaged-$stamp');
    for (var i = 2; await backup.exists(); i++) {
      backup = Directory('$directory/damaged-$stamp-$i');
    }
    return backup.create();
  }

  /// Copies [box] into [backup] and waits until the copy is on disk, so a
  /// power cut right after the box is cut cannot lose both.
  Future<void> _backUp(DamagedHiveBox box, Directory backup) async {
    final copy = await copyFile(
      _hiveFile(box.name),
      '${backup.path}/${box.name}.hive',
    );
    final raf = await copy.open(mode: FileMode.append);
    try {
      await raf.flush();
      final length = await raf.length();
      if (length != box.totalBytes) {
        throw FileSystemException(
          'Incomplete copy: $length of ${box.totalBytes} bytes',
          copy.path,
        );
      }
    } finally {
      await raf.close();
    }
  }

  /// Names of the folders in [directory] that repairs put their copies in.
  static Future<List<String>> backupFolders(String directory) async {
    final names = [
      await for (final entity in Directory(directory).list(followLinks: false))
        if (entity is Directory) entity.path.split('/').last,
    ];
    return names.where((name) => name.startsWith('damaged-')).toList()..sort();
  }

  File _hiveFile(String name) => File('$directory/$name.hive');

  Future<void> _cut(DamagedHiveBox box) async {
    // Append mode opens the file for writing without emptying it.
    final raf = await _hiveFile(box.name).open(mode: FileMode.append);
    try {
      await raf.truncate(box.keptBytes);
      await raf.flush();
    } finally {
      await raf.close();
    }
  }

  /// What cutting box [name] at its first bad frame keeps. Null when the box
  /// is intact, when not even its first frame reads, or when intact frames
  /// follow the bad one.
  Future<DamagedHiveBox?> _inspect(String name) async {
    final path = _hiveFile(name).path;
    final keyCrc = cipher.calculateKeyCrc();
    // Another isolate, so a large box does not freeze the screen.
    final (totalBytes, scan) = await Isolate.run(() => _scanFile(path, keyCrc));
    if (scan.keptBytes == 0 ||
        scan.keptBytes == totalBytes ||
        scan.intactAfterDamage) {
      return null;
    }
    return (
      name: name,
      keptBytes: scan.keptBytes,
      totalBytes: totalBytes,
      keptEntries: scan.keptEntries,
    );
  }

  static (int, HiveBoxScan) _scanFile(String path, int keyCrc) {
    final bytes = File(path).readAsBytesSync();
    return (bytes.length, scan(bytes, keyCrc));
  }

  /// Reads the frames of a box file up to the first one Hive would refuse: a
  /// length that is too short or runs past the end, or a wrong checksum.
  @visibleForTesting
  static HiveBoxScan scan(Uint8List bytes, int keyCrc) {
    final data = ByteData.sublistView(bytes);
    final keys = <Object>{};
    var offset = 0;
    while (offset + 4 <= bytes.length) {
      final length = data.getUint32(offset, Endian.little);
      if (length < 8 || length > bytes.length - offset) break;
      if (!_checksumMatches(bytes, offset, length, keyCrc)) break;

      final Object key;
      final int keyLength;
      if (bytes[offset + 4] == 0) {
        keyLength = 5;
        key = data.getUint32(offset + 5, Endian.little);
      } else if (bytes[offset + 4] == 1) {
        keyLength = 2 + bytes[offset + 5];
        key = utf8.decode(
          Uint8List.sublistView(bytes, offset + 6, offset + 4 + keyLength),
        );
      } else {
        throw FormatException('Unknown key type', bytes[offset + 4], offset);
      }
      // A frame without a value deletes its key.
      length == keyLength + 8 ? keys.remove(key) : keys.add(key);
      offset += length;
    }
    return (
      keptBytes: offset,
      keptEntries: keys.length,
      intactAfterDamage: holdsIntactFrame(
        Uint8List.sublistView(bytes, offset),
        keyCrc,
      ),
    );
  }

  static bool _checksumMatches(
    Uint8List bytes,
    int start,
    int length,
    int keyCrc,
  ) {
    final end = start + length - 4;
    return getCrc32(Uint8List.sublistView(bytes, start, end), keyCrc) ==
        ByteData.sublistView(bytes).getUint32(end, Endian.little);
  }

  /// True when an intact encrypted frame starts anywhere in [tail] after its
  /// first byte, where the bad frame starts. Looks at every offset because
  /// the bad frame's own length cannot be trusted.
  ///
  /// A frame is its length (uint32), its key (type 0 and a uint32, or type 1,
  /// a byte count and the text), its value (nothing for a deleted key, else a
  /// 16-byte IV and at least one 16-byte AES block) and a CRC-32 seeded with
  /// [keyCrc]. Checking that shape first leaves almost no offset that needs
  /// the checksum, which is what keeps this fast on a large box.
  ///
  /// Also true when that many offsets still look like a frame that settling it
  /// would take [checksumBudget] bytes of checksums, which takes tens of
  /// megabytes of random damage: a box that is not known to be safe to cut is
  /// not cut.
  @visibleForTesting
  static bool holdsIntactFrame(
    Uint8List tail,
    int keyCrc, {
    int checksumBudget = 512 << 20,
  }) {
    final data = ByteData.sublistView(tail);
    var budget = checksumBudget;
    // The shortest frame deletes a key of one character.
    for (var start = 1; start + 11 <= tail.length; start++) {
      final keyType = tail[start + 4];
      if (keyType > 1) continue;
      final length = data.getUint32(start, Endian.little);
      if (length < 11 || length > tail.length - start) continue;
      final keyLength = keyType == 0 ? 5 : 2 + tail[start + 5];
      final valueLength = length - 8 - keyLength;
      if (valueLength != 0 && (valueLength < 32 || valueLength % 16 != 0)) {
        continue;
      }
      if ((budget -= length) < 0) return true;
      if (_checksumMatches(tail, start, length, keyCrc)) return true;
    }
    return false;
  }
}
