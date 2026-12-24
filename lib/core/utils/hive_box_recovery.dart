import 'dart:io';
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
/// Uses Hive's own crash recovery rather than parsing frames here: opened
/// with `crashRecovery: true`, Hive truncates a box at its first bad frame,
/// and still refuses a box whose first frame does not read with the cipher,
/// which is how a wrong key shows. Hive does not look past that first bad
/// frame, so this checks that nothing intact follows it: a box damaged in the
/// middle would lose good entries to the cut and is never offered one.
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
  /// start reads with [cipher], sorted by name. Works on copies: the original
  /// files are never modified. A box that cannot be checked is left out, so
  /// it is never cut.
  Future<List<DamagedHiveBox>> findDamagedBoxes() async {
    final damaged = <DamagedHiveBox>[];
    await for (final entity in Directory(directory).list(followLinks: false)) {
      if (entity is! File || !entity.path.endsWith('.hive')) continue;
      final fileName = entity.uri.pathSegments.last;
      final name = fileName.substring(0, fileName.length - '.hive'.length);
      if (Hive.isBoxOpen(name)) continue;
      try {
        final box = await _inspect(entity, name);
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
  /// interrupted run already cut) is left alone, and it throws when none is
  /// left.
  ///
  /// Every copy is on disk and as long as its original before any box is
  /// cut, so a failed copy changes nothing and its folder is removed.
  Future<HiveRecoveryResult> recoverDamagedBoxes(
    List<DamagedHiveBox> boxes,
  ) async {
    final pending = <DamagedHiveBox>[
      for (final box in boxes)
        if (await _hiveFile(box.name).length() == box.totalBytes) box,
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

    final names = [for (final box in pending) box.name];
    try {
      for (final name in names) {
        final box = await Hive.openLazyBox<dynamic>(
          name,
          encryptionCipher: cipher,
          path: directory,
        );
        await box.close();
      }
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        HiveRecoveryInterruptedException(backup.path, error),
        stackTrace,
      );
    }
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

  File _hiveFile(String name) => File('$directory/$name.hive');

  /// What cutting [file] at its first bad frame keeps, measured by Hive's
  /// crash recovery on a copy in a temp folder. Null when the box is intact,
  /// when not even its first frame reads, or when intact frames follow the
  /// bad one.
  Future<DamagedHiveBox?> _inspect(File file, String name) async {
    final temp = await Directory.systemTemp.createTemp('hive_probe_');
    // Hive keys open boxes by name, so each probe gets its own.
    final probe = 'hive_box_recovery_probe_$name';
    final int totalBytes, keptBytes, keptEntries;
    try {
      final copy = await file.copy('${temp.path}/$probe.hive');
      totalBytes = await copy.length();
      // Lazy: only keys and checksums are read, no value is decoded.
      final box = await Hive.openLazyBox<dynamic>(
        probe,
        encryptionCipher: cipher,
        path: temp.path,
      );
      keptEntries = box.length;
      await box.close();
      keptBytes = await copy.length();
    } on HiveError {
      return null;
    } finally {
      await temp.delete(recursive: true);
    }
    if (keptBytes == 0 || keptBytes >= totalBytes) return null;

    final Uint8List tail;
    final raf = await file.open();
    try {
      await raf.setPosition(keptBytes);
      tail = await raf.read(totalBytes - keptBytes);
    } finally {
      await raf.close();
    }
    if (holdsIntactFrame(tail, cipher.calculateKeyCrc())) return null;

    return (
      name: name,
      keptBytes: keptBytes,
      totalBytes: totalBytes,
      keptEntries: keptEntries,
    );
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
  @visibleForTesting
  static bool holdsIntactFrame(Uint8List tail, int keyCrc) {
    final data = ByteData.sublistView(tail);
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
      final crcStart = start + length - 4;
      final crc = getCrc32(
        Uint8List.sublistView(tail, start, crcStart),
        keyCrc,
      );
      if (crc == data.getUint32(crcStart, Endian.little)) return true;
    }
    return false;
  }
}
