import 'dart:io';

import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:logging/logging.dart';

/// What [HiveBoxRecovery.recoverDamagedBoxes] did: where the copies are and
/// which boxes it cut.
typedef HiveRecoveryResult = ({String backupDirectory, List<String> boxNames});

/// Finds encrypted Hive boxes that lost only their last writes (a power cut
/// after the file length reached disk but the data did not) and cuts them
/// back to their last intact frame, keeping a copy of the damaged files.
///
/// Uses Hive's own crash recovery rather than parsing frames here: opened
/// with `crashRecovery: true`, Hive truncates a box at its first bad frame,
/// and still refuses a box whose first frame does not read with the cipher,
/// which is how a wrong key shows.
class HiveBoxRecovery {
  HiveBoxRecovery(this.directory, this.cipher);

  /// The folder holding the `*.hive` files.
  final String directory;
  final HiveCipher cipher;

  static final _log = Logger('HiveBoxRecovery');

  /// True when box [name] is damaged but its start reads with [cipher], so
  /// cutting the damaged end keeps the rest. Works on a copy: the original
  /// file is never modified.
  Future<bool> isDamagedAtEnd(String name) async {
    final file = _hiveFile(name.toLowerCase());
    if (!await file.exists()) return false;
    final length = await file.length();
    final readable = await _readableLength(file, name.toLowerCase());
    return readable > 0 && readable < length;
  }

  /// Copies every box damaged at its end (and its `.lock`) into a new
  /// `damaged-<timestamp>` folder in [directory], then cuts each box at its
  /// first bad frame. Boxes that are open, intact, or unreadable from the
  /// start are left alone. Throws when no such box is found.
  Future<HiveRecoveryResult> recoverDamagedBoxes() async {
    final damaged = <String>[];
    await for (final entity in Directory(directory).list(followLinks: false)) {
      if (entity is! File || !entity.path.endsWith('.hive')) continue;
      final fileName = entity.uri.pathSegments.last;
      final name = fileName.substring(0, fileName.length - '.hive'.length);
      if (Hive.isBoxOpen(name)) continue;
      if (await isDamagedAtEnd(name)) damaged.add(name);
    }
    if (damaged.isEmpty) {
      throw StateError('No box damaged at its end was found.');
    }
    damaged.sort();

    final stamp = DateTime.now()
        .toIso8601String()
        .split('.')
        .first
        .replaceAll(':', '-');
    final backup = await Directory(
      '$directory/damaged-$stamp',
    ).create(recursive: true);
    // Every copy is made before any box is cut, so a failed copy changes
    // nothing.
    for (final name in damaged) {
      await _hiveFile(name).copy('${backup.path}/$name.hive');
      final lock = File('$directory/$name.lock');
      if (await lock.exists()) await lock.copy('${backup.path}/$name.lock');
    }
    for (final name in damaged) {
      final box = await Hive.openLazyBox<dynamic>(
        name,
        encryptionCipher: cipher,
        path: directory,
      );
      await box.close();
    }
    _log.warning(
      'Cut damaged Hive boxes $damaged at their last intact frame; '
      'copies kept in ${backup.path}.',
    );
    return (backupDirectory: backup.path, boxNames: damaged);
  }

  File _hiveFile(String name) => File('$directory/$name.hive');

  /// The length [file] keeps after Hive's crash recovery, measured on a copy
  /// in a temp folder; 0 when not even the first frame reads.
  Future<int> _readableLength(File file, String name) async {
    final temp = await Directory.systemTemp.createTemp('hive_probe_');
    // Hive keys open boxes by name, so each probe gets its own.
    final probe = 'hive_box_recovery_probe_$name';
    try {
      final copy = await file.copy('${temp.path}/$probe.hive');
      // Lazy: only keys and checksums are read, no value is decoded.
      final box = await Hive.openLazyBox<dynamic>(
        probe,
        encryptionCipher: cipher,
        path: temp.path,
      );
      await box.close();
      return await copy.length();
    } on HiveError {
      return 0;
    } finally {
      await temp.delete(recursive: true);
    }
  }
}
