import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/utils/export_write_verifier.dart';
import 'package:opennutritracker/core/utils/hive_box_recovery.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/secure_app_storage_provider.dart';
import 'package:path_provider/path_provider.dart';

/// A saved copy: its size, and the files that are not in it.
typedef SavedDataFiles = ({int bytes, List<String> missing});

typedef _DataFile = ({File file, int bytes});

/// The finished zip, and the files that could not be read for it.
typedef _Zip = ({Uint8List bytes, List<String> unreadable});

enum DataFilesCopyFailure { noFiles, unreadable, tooLarge }

class DataFilesCopyException implements Exception {
  const DataFilesCopyException(this.failure, {this.bytes = 0});

  final DataFilesCopyFailure failure;

  /// The size of the files, for [DataFilesCopyFailure.tooLarge].
  final int bytes;

  @override
  String toString() => 'DataFilesCopyException($failure, $bytes bytes)';
}

/// Saves the encrypted Hive files, byte for byte, to a place the user picks.
/// For the recovery screen, where the boxes are closed and the normal export
/// cannot run (#1628). It only reads the originals.
///
/// The encryption key never goes along: with it, whoever gets the file can
/// read all of the user's health data. A `report.txt` in the zip says which
/// files are damaged and where, so that a bug report needs no data at all.
class DataFilesCopy {
  DataFilesCopy({
    required this.errorCode,
    Future<Uint8List?> Function()? readKey,
    this.readFile = _readFile,
    this.saveFile = _saveFile,
    this.maxBytes = 64 * 1000 * 1000,
  }) : _readKey = readKey ?? SecureAppStorageProvider().readHiveEncryptionKey;

  static const reportFileName = 'report.txt';

  /// Boxes that only hold food data the app can download again.
  static final _cacheBoxes = {
    for (final name in HiveDBProvider.downloadedBoxNames) name.toLowerCase(),
  };

  static final _log = Logger('DataFilesCopy');

  /// Why the boxes could not be opened, for the report.
  final String errorCode;

  /// Reads and saves; tests replace them to fail. [readFile] runs in another
  /// isolate, so it must not refer to anything that cannot be sent there.
  final Uint8List Function(File file) readFile;
  final Future<Uri?> Function(String fileName, Uint8List bytes) saveFile;

  /// The save dialog takes the whole file from memory and passes it to
  /// Android or iOS in one piece. Past the memory limit of an Android app
  /// that ends the process, so a larger copy is refused.
  final int maxBytes;

  final Future<Uint8List?> Function() _readKey;

  static Uint8List _readFile(File file) => file.readAsBytesSync();

  static Future<Uri?> _saveFile(String fileName, Uint8List bytes) =>
      FilePicker.saveFile(
        fileName: fileName,
        type: FileType.custom,
        allowedExtensions: ['zip'],
        bytes: bytes,
      );

  /// Null when the user closed the save dialog without saving.
  Future<SavedDataFiles?> save() async {
    final (:files, :unlisted) = await _findFiles();
    if (files.isEmpty && unlisted.isEmpty) {
      throw const DataFilesCopyException(DataFilesCopyFailure.noFiles);
    }

    final report = StringBuffer()
      ..writeln('OpenNutriTracker data files')
      ..writeln('Saved: ${DateTime.now().toUtc().toIso8601String()}')
      ..writeln('Error code: $errorCode');
    final missing = [...unlisted];
    for (final name in unlisted) {
      report.writeln('$name: folder could not be read');
    }
    final leftOut = _leaveOut(files);
    missing.addAll(leftOut.keys);
    final bytes = _totalBytes(files);
    if (bytes > maxBytes) {
      throw DataFilesCopyException(DataFilesCopyFailure.tooLarge, bytes: bytes);
    }

    final zip = await _zip(
      files,
      leftOut,
      report.toString(),
      await _readKeyCrc(),
      readFile,
    );
    for (final name in zip.unreadable) {
      _log.warning('Could not read $name.');
      // A file that was left out is named already.
      if (files.containsKey(name)) missing.add(name);
    }
    final day = DateTime.now().toIso8601String().split('T').first;
    final uri = await saveFile(
      'opennutritracker-data-files-$day.zip',
      zip.bytes,
    );
    if (uri == null) return null;
    ExportWriteVerifier.verify(uri, zip.bytes.length);
    return (bytes: zip.bytes.length, missing: missing);
  }

  /// Takes files out of [files] until the rest fits [maxBytes], and returns
  /// them: the food cache first, then the copies repairs made, oldest first. A
  /// repaired box still holds every entry that could be read in its copy.
  Map<String, _DataFile> _leaveOut(Map<String, _DataFile> files) {
    final names = [
      ...files.keys.where(_isCache),
      ...files.keys.where((name) => !_isCache(name) && _isRepairCopy(name)),
    ];
    final leftOut = <String, _DataFile>{};
    for (final name in names) {
      if (_totalBytes(files) <= maxBytes) break;
      leftOut[name] = files.remove(name)!;
    }
    return leftOut;
  }

  static bool _isCache(String name) =>
      _cacheBoxes.contains(name.split('/').last.split('.').first);

  static bool _isRepairCopy(String name) =>
      name.contains('/') && name.startsWith(HiveBoxRecovery.backupFolderPrefix);

  /// Checks every file for the report and packs [files]. In another isolate,
  /// so a large box does not freeze the screen.
  static Future<_Zip> _zip(
    Map<String, _DataFile> files,
    Map<String, _DataFile> leftOut,
    String reportStart,
    int? keyCrc,
    Uint8List Function(File file) readFile,
  ) => Isolate.run(() {
    final report = StringBuffer(reportStart);
    final unreadable = <String>[];

    /// The bytes of a file, or null after noting why it cannot be read.
    Uint8List? read(String name, _DataFile file) {
      try {
        return readFile(file.file);
      } on FileSystemException catch (error) {
        unreadable.add(name);
        final reason = error.osError?.message ?? error.message;
        report.writeln(
          '$name: ${file.bytes} bytes, could not be read ($reason)',
        );
        return null;
      }
    }

    // First, while no other file is held in memory.
    for (final MapEntry(key: name, value: file) in leftOut.entries) {
      final bytes = read(name, file);
      if (bytes == null) continue;
      final reason = _isCache(name)
          ? 'only holds food data that can be downloaded again'
          : 'copy made by a repair';
      report.writeln(
        '$name: ${describe(bytes, keyCrc)}, left out because of the size '
        '($reason)',
      );
    }

    final archive = Archive();
    for (final MapEntry(key: name, value: file) in files.entries) {
      final bytes = read(name, file);
      if (bytes == null) continue;
      // Encrypted data does not get smaller, so it is stored as it is.
      archive.addFile(ArchiveFile.noCompress(name, bytes.length, bytes));
      report.writeln('$name: ${describe(bytes, keyCrc)}');
    }
    if (archive.isEmpty) {
      throw const DataFilesCopyException(DataFilesCopyFailure.unreadable);
    }
    archive.addFile(ArchiveFile.string(reportFileName, report.toString()));
    return (bytes: ZipEncoder().encodeBytes(archive), unreadable: unreadable);
  });

  /// Every box file by its path below the documents folder, sorted, and the
  /// folders that could not be listed. `.hivec` is a box Hive was rewriting
  /// when the app stopped. Folders are searched too, for copies a repair kept.
  Future<({Map<String, _DataFile> files, List<String> unlisted})>
  _findFiles() async {
    final root = await getApplicationDocumentsDirectory();
    final files = <String, _DataFile>{};
    final unlisted = <String>[];
    if (!await root.exists()) return (files: files, unlisted: unlisted);
    String nameOf(String path) => path.substring(root.path.length + 1);
    final entities = root
        .list(recursive: true, followLinks: false)
        // One folder that cannot be listed must not stop the others.
        .handleError(
          (Object error) {
            _log.warning('Could not list a folder.', error);
            unlisted.add(nameOf((error as FileSystemException).path!));
          },
          test: (e) =>
              e is FileSystemException &&
              (e.path?.startsWith('${root.path}/') ?? false),
        );
    await for (final entity in entities) {
      if (entity is! File) continue;
      final name = nameOf(entity.path);
      if (!name.endsWith('.hive') && !name.endsWith('.hivec')) continue;
      files[name] = (file: entity, bytes: (await entity.stat()).size);
    }
    return (
      files: Map.fromEntries(
        files.entries.toList()..sort((a, b) => a.key.compareTo(b.key)),
      ),
      unlisted: unlisted..sort(),
    );
  }

  static int _totalBytes(Map<String, _DataFile> files) =>
      files.values.fold(0, (sum, file) => sum + file.bytes);

  /// Null when there is no usable key; the files are then saved unchecked.
  Future<int?> _readKeyCrc() async {
    try {
      final key = await _readKey();
      return key == null ? null : HiveAesCipher(key).calculateKeyCrc();
    } catch (error, stackTrace) {
      _log.warning('Could not read the key.', error, stackTrace);
      return null;
    }
  }

  /// One line for the report. Holds sizes and counts only, never an entry's
  /// key or value. Uses the scan of the repair, so that both say the same.
  static String describe(Uint8List bytes, int? keyCrc) {
    final size = '${bytes.length} bytes';
    if (bytes.isEmpty) return '$size, empty';

    var zeros = 0;
    while (zeros < bytes.length && bytes[bytes.length - 1 - zeros] == 0) {
      zeros++;
    }
    final end = zeros < 8 ? '' : ', the last $zeros bytes are zeros';
    if (keyCrc == null) return '$size, not checked: no usable key$end';

    final HiveBoxScan scan;
    try {
      scan = HiveBoxRecovery.scan(bytes, keyCrc);
    } on Exception {
      return '$size, too damaged to check$end';
    }
    if (scan.keptBytes == bytes.length) {
      return '$size, intact, ${scan.keptEntries} entries';
    }
    if (scan.intact.isEmpty) {
      return '$size, no entry can be read with the key on this phone$end';
    }
    final readableAfter = scan.intact.last.$2 > scan.keptBytes;
    final after = readableAfter
        ? '${scan.intactEntries} entries readable in all'
        : 'nothing readable after that';
    return '$size, damaged after ${scan.keptEntries} entries at byte '
        '${scan.keptBytes}, $after$end';
  }
}
