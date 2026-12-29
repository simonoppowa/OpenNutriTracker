import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart' show getCrc32;
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:logging/logging.dart';

/// How a damaged box can be repaired.
enum HiveBoxRepair {
  /// Only the end is damaged: cut it off.
  cutEnd,

  /// Intact frames follow the damage: keep every intact frame.
  dropDamaged,

  /// Nothing is readable, but the box only holds downloaded data: empty it.
  reset,
}

/// A damaged box, and what its [repair] would keep: [keptBytes] of its
/// [totalBytes], holding [keptEntries] entries.
typedef DamagedHiveBox = ({
  String name,
  int keptBytes,
  int totalBytes,
  int keptEntries,
  HiveBoxRepair repair,
});

/// What is readable in a box file. Its first [keptBytes] hold only intact
/// frames, with [keptEntries] live entries. [intact] are the start and end of
/// every run of intact frames, also those behind damage, and together they
/// hold [intactEntries] live entries.
typedef HiveBoxScan = ({
  int keptBytes,
  int keptEntries,
  List<(int, int)> intact,
  int intactEntries,
});

/// What [HiveBoxRecovery.recoverDamagedBoxes] did: where the copies are and
/// which boxes it repaired.
typedef HiveRecoveryResult = ({String backupDirectory, List<String> boxNames});

/// Thrown when a repair failed after the copies were made: boxes may already
/// be changed, and [backupDirectory] holds every damaged file as it was.
class HiveRecoveryInterruptedException implements Exception {
  HiveRecoveryInterruptedException(this.backupDirectory, this.cause);

  final String backupDirectory;
  final Object cause;

  @override
  String toString() => '$cause';
}

/// Too much of a box looks like frames to tell which ones are intact.
class _TooDamagedToCheckException implements Exception {}

/// Finds damaged encrypted Hive boxes that still read with the current key
/// and repairs them, keeping a copy of the damaged files. Damage at the end
/// (a power cut after the file length reached disk but the data did not) is
/// cut off; damage anywhere else is taken out and the frames around it stay.
///
/// Reads the frames itself instead of letting Hive's crash recovery do it.
/// Hive cuts a box at its first bad frame whatever follows, so a box damaged
/// in the middle would lose good entries; and opened lazily it reserves as
/// much memory as a damaged frame claims to be long, up to 4 GB. The frames
/// are checked as Hive checks them, so both stop at the same one.
///
/// The checksums are seeded with the key, so with a wrong key no frame at all
/// is intact. Such a box is never changed, with one exception: a box in
/// [rebuildable] can be emptied once another box proves that the key is right.
class HiveBoxRecovery {
  HiveBoxRecovery(
    this.directory,
    this.cipher, {
    this.rebuildable = const {},
    @visibleForTesting this.copyFile = _copy,
  });

  /// The folder holding the `*.hive` files.
  final String directory;
  final HiveCipher cipher;

  /// Names (lower case, as on disk) of boxes that hold nothing the user
  /// entered, so that they can start over empty. They belong together: when
  /// one is repaired, all are copied, because the app may then drop the rest.
  final Set<String> rebuildable;

  /// Copies a box file to a path; tests replace it to fail or fall short.
  final Future<File> Function(File source, String path) copyFile;

  /// How the names of the folders start that repairs put their copies in.
  static const backupFolderPrefix = 'damaged-';

  static final _log = Logger('HiveBoxRecovery');

  static Future<File> _copy(File source, String path) => source.copy(path);

  /// Every closed box in [directory] that is damaged and can be repaired,
  /// sorted by name. Only reads the files, and needs no free space. A box that
  /// cannot be checked is left out, so it is never changed.
  Future<List<DamagedHiveBox>> findDamagedBoxes() async {
    final damaged = <DamagedHiveBox>[];
    for (final name in await _boxNames()) {
      if (Hive.isBoxOpen(name)) continue;
      try {
        final box = await _inspect(name);
        if (box != null) damaged.add(box);
      } catch (error, stackTrace) {
        _log.warning('Could not check box $name.', error, stackTrace);
      }
    }
    if (damaged.any((box) => box.repair == HiveBoxRepair.reset) &&
        !await _keyIsProven()) {
      damaged.removeWhere((box) => box.repair == HiveBoxRepair.reset);
    }
    return damaged;
  }

  Future<List<String>> _boxNames() async => [
    await for (final entity in Directory(directory).list(followLinks: false))
      if (entity is File && entity.path.endsWith('.hive'))
        entity.uri.pathSegments.last.replaceFirst(RegExp(r'\.hive$'), ''),
  ]..sort();

  /// True when any box, open ones included, holds a frame that reads with
  /// [cipher]. False for a wrong key.
  Future<bool> _keyIsProven() async {
    for (final name in await _boxNames()) {
      try {
        if ((await _scanBox(name)).$2.intact.isNotEmpty) return true;
      } catch (error, stackTrace) {
        _log.warning('Could not check box $name.', error, stackTrace);
      }
    }
    return false;
  }

  /// Copies the files of [boxes] into a new `damaged-<timestamp>` folder in
  /// [directory], then repairs each box. [boxes] come from
  /// [findDamagedBoxes]; one that changed since (such as one an earlier,
  /// interrupted run already repaired) or is open now is left alone, and it
  /// throws when none is left.
  ///
  /// Every copy is on disk and the same as its original, and every rebuilt
  /// file is on disk too, before any box is changed. A failure up to there, a
  /// full disk included, changes nothing and the folder is removed.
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
        await _backUp(box.name, backup, box.totalBytes);
      }
      final names = {for (final box in pending) box.name};
      if (names.any(rebuildable.contains)) {
        for (final name in rebuildable.difference(names)) {
          final file = _hiveFile(name);
          if (!await file.exists()) continue;
          await _backUp(name, backup, await file.length());
        }
      }
      for (final box in pending) {
        if (box.repair == HiveBoxRepair.dropDamaged) {
          await _writeRepaired(box, backup);
        }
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
        if (box.repair == HiveBoxRepair.dropDamaged) {
          // Replaces the box in one step: it is either the old or the new one.
          await _repairedFile(box, backup).rename(_hiveFile(box.name).path);
        } else {
          await _cut(box);
        }
      }
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        HiveRecoveryInterruptedException(backup.path, error),
        stackTrace,
      );
    }
    final names = [for (final box in pending) box.name];
    _log.warning(
      'Repaired damaged Hive boxes $names; copies kept in ${backup.path}.',
    );
    return (backupDirectory: backup.path, boxNames: names);
  }

  /// Creates a folder that did not exist before: an earlier one may hold the
  /// only copy of a box that is repaired by now.
  Future<Directory> _createBackupDirectory() async {
    final stamp = DateTime.now()
        .toIso8601String()
        .split('.')
        .first
        .replaceAll(':', '-');
    var backup = Directory('$directory/$backupFolderPrefix$stamp');
    for (var i = 2; await backup.exists(); i++) {
      backup = Directory('$directory/$backupFolderPrefix$stamp-$i');
    }
    return backup.create();
  }

  /// Copies box [name] of [totalBytes] into [backup], waits until the copy is
  /// on disk, so a power cut right after the box is changed cannot lose both,
  /// and compares it with the original.
  Future<void> _backUp(String name, Directory backup, int totalBytes) async {
    final copy = await copyFile(_hiveFile(name), '${backup.path}/$name.hive');
    final raf = await copy.open(mode: FileMode.append);
    try {
      await raf.flush();
      final length = await raf.length();
      if (length != totalBytes) {
        throw FileSystemException(
          'Incomplete copy: $length of $totalBytes bytes',
          copy.path,
        );
      }
    } finally {
      await raf.close();
    }
    final original = _hiveFile(name).path;
    final copyPath = copy.path;
    if (!await Isolate.run(() => _sameContent(original, copyPath))) {
      throw FileSystemException('The copy differs from its original', copyPath);
    }
  }

  static bool _sameContent(String a, String b) => const ListEquality<int>()
      .equals(File(a).readAsBytesSync(), File(b).readAsBytesSync());

  /// The rebuilt file waits next to the copies, under a name that neither
  /// Hive nor [findDamagedBoxes] takes for a box.
  File _repairedFile(DamagedHiveBox box, Directory backup) =>
      File('${backup.path}/${box.name}.repaired');

  /// Writes the intact frames of [box], in their order, to [_repairedFile]
  /// and reads them back.
  Future<void> _writeRepaired(DamagedHiveBox box, Directory backup) async {
    final source = _hiveFile(box.name).path;
    final target = _repairedFile(box, backup).path;
    final keyCrc = cipher.calculateKeyCrc();
    await Isolate.run(() {
      final bytes = File(source).readAsBytesSync();
      final raf = File(target).openSync(mode: FileMode.write);
      try {
        for (final (start, end) in scan(bytes, keyCrc).intact) {
          raf.writeFromSync(bytes, start, end);
        }
        raf.flushSync();
      } finally {
        raf.closeSync();
      }
    });
    final (length, written) = await _scanFile(target, keyCrc);
    if (length != box.keptBytes ||
        written.keptBytes != box.keptBytes ||
        written.keptEntries != box.keptEntries) {
      throw FileSystemException('The repaired file is not intact', target);
    }
  }

  /// Names of the folders in [directory] that repairs put their copies in.
  static Future<List<String>> backupFolders(String directory) async {
    final names = [
      await for (final entity in Directory(directory).list(followLinks: false))
        if (entity is Directory) entity.path.split('/').last,
    ];
    return names.where((name) => name.startsWith(backupFolderPrefix)).toList()
      ..sort();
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

  /// How box [name] is damaged and what repairing it keeps. Null when it is
  /// intact, or when no entry is readable in data that may be the user's. A
  /// [HiveBoxRepair.reset] still needs a proof that the key is right.
  Future<DamagedHiveBox?> _inspect(String name) async {
    final canReset = rebuildable.contains(name);
    final int totalBytes;
    final HiveBoxScan scan;
    try {
      (totalBytes, scan) = await _scanBox(name);
    } on _TooDamagedToCheckException {
      if (!canReset) rethrow;
      return _reset(name, await _hiveFile(name).length());
    }
    if (scan.keptBytes == totalBytes) return null;
    final cutEnd = scan.keptBytes > 0 && scan.intact.length == 1;
    if (!cutEnd && scan.intactEntries == 0) {
      return canReset ? _reset(name, totalBytes) : null;
    }
    return (
      name: name,
      keptBytes: scan.intact.fold(0, (sum, run) => sum + run.$2 - run.$1),
      totalBytes: totalBytes,
      keptEntries: scan.intactEntries,
      repair: cutEnd ? HiveBoxRepair.cutEnd : HiveBoxRepair.dropDamaged,
    );
  }

  static DamagedHiveBox _reset(String name, int totalBytes) => (
    name: name,
    keptBytes: 0,
    totalBytes: totalBytes,
    keptEntries: 0,
    repair: HiveBoxRepair.reset,
  );

  Future<(int, HiveBoxScan)> _scanBox(String name) =>
      _scanFile(_hiveFile(name).path, cipher.calculateKeyCrc());

  /// In another isolate, so a large box does not freeze the screen.
  static Future<(int, HiveBoxScan)> _scanFile(String path, int keyCrc) =>
      Isolate.run(() {
        final bytes = File(path).readAsBytesSync();
        return (bytes.length, scan(bytes, keyCrc));
      });

  /// Reads the frames of a box file up to the first one Hive would refuse,
  /// then looks for the next intact one, and so on to the end. Throws an
  /// [Exception] when too much of it looks like frames to tell.
  static HiveBoxScan scan(Uint8List bytes, int keyCrc) {
    final keys = <Object>{};
    final intact = <(int, int)>[];
    final keptBytes = _readFrames(bytes, 0, keyCrc, keys);
    final keptEntries = keys.length;
    if (keptBytes > 0) intact.add((0, keptBytes));

    var budget = _checksumBudget;
    var end = keptBytes;
    while (end < bytes.length) {
      final int? start;
      (start, budget) = _nextIntactFrame(bytes, end + 1, keyCrc, budget);
      if (start == null) break;
      end = _readFrames(bytes, start, keyCrc, keys);
      intact.add((start, end));
    }
    return (
      keptBytes: keptBytes,
      keptEntries: keptEntries,
      intact: intact,
      intactEntries: keys.length,
    );
  }

  /// Reads frames from [offset] on, applies them to the live [keys], and
  /// returns where the first one starts that Hive would refuse: a length that
  /// is too short or runs past the end, or a wrong checksum.
  static int _readFrames(
    Uint8List bytes,
    int offset,
    int keyCrc,
    Set<Object> keys,
  ) {
    final data = ByteData.sublistView(bytes);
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
    return offset;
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

  /// The longest frame looked for behind damage, where any four bytes can look
  /// like a length. Real ones have a few KB: photos are files of their own.
  /// Without it, the search would get slower with the size of the box.
  static const _maxSearchedFrame = 4 << 20;

  /// How many bytes of checksums a search behind damage may take. Random
  /// damage needs about as many as it is long, so only a pattern that keeps
  /// looking like long frames uses this up.
  static const _checksumBudget = 512 << 20;

  /// Where the next intact encrypted frame at or after [start] begins, or
  /// null, and what is left of [budget]. Looks at every offset because a bad
  /// frame's own length cannot be trusted.
  ///
  /// A frame is its length (uint32), its key (type 0 and a uint32, or type 1,
  /// a byte count and the text), its value (nothing for a deleted key, else a
  /// 16-byte IV and at least one 16-byte AES block) and a CRC-32 seeded with
  /// [keyCrc]. Checking that shape first leaves almost no offset that needs
  /// the checksum, which is what keeps this fast on a large box.
  ///
  /// Throws when settling it takes more than [budget] bytes of checksums.
  static (int?, int) _nextIntactFrame(
    Uint8List bytes,
    int start,
    int keyCrc,
    int budget,
  ) {
    final data = ByteData.sublistView(bytes);
    // The shortest frame deletes a key of one character.
    for (; start + 11 <= bytes.length; start++) {
      final keyType = bytes[start + 4];
      if (keyType > 1) continue;
      final length = data.getUint32(start, Endian.little);
      if (length < 11 || length > _maxSearchedFrame) continue;
      if (length > bytes.length - start) continue;
      final keyLength = keyType == 0 ? 5 : 2 + bytes[start + 5];
      final valueLength = length - 8 - keyLength;
      if (valueLength != 0 && (valueLength < 32 || valueLength % 16 != 0)) {
        continue;
      }
      if ((budget -= length) < 0) throw _TooDamagedToCheckException();
      if (_checksumMatches(bytes, start, length, keyCrc)) {
        return (start, budget);
      }
    }
    return (null, budget);
  }
}
