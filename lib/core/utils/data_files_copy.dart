import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/utils/export_write_verifier.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/secure_app_storage_provider.dart';
import 'package:path_provider/path_provider.dart';

/// A saved copy: its size, and the files that are not in it.
typedef SavedDataFiles = ({int bytes, List<String> missing});

/// What Hive's own checksums say about a box file: [records] intact from the
/// start up to [intactBytes], then damage, then at least [recordsAfter]
/// intact ones that can be found by following the record lengths.
typedef BoxFileCheck = ({int records, int intactBytes, int recordsAfter});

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
  static final _cacheFiles = {
    for (final name in [
      HiveDBProvider.cachedOffMealBoxName,
      HiveDBProvider.cachedOffMealTimestampsBoxName,
    ])
      '${name.toLowerCase()}.hive',
  };

  static final _log = Logger('DataFilesCopy');

  /// Why the boxes could not be opened, for the report.
  final String errorCode;

  /// Reads and saves; tests replace them to fail.
  final Future<Uint8List> Function(File file) readFile;
  final Future<Uri?> Function(String fileName, Uint8List bytes) saveFile;

  /// The save dialog takes the whole file from memory and passes it to
  /// Android or iOS in one piece. Past the memory limit of an Android app
  /// that ends the process, so a larger copy is refused.
  final int maxBytes;

  final Future<Uint8List?> Function() _readKey;

  static Future<Uint8List> _readFile(File file) => file.readAsBytes();

  static Future<Uri?> _saveFile(String fileName, Uint8List bytes) =>
      FilePicker.saveFile(
        fileName: fileName,
        type: FileType.custom,
        allowedExtensions: ['zip'],
        bytes: bytes,
      );

  /// Null when the user closed the save dialog without saving.
  Future<SavedDataFiles?> save() async {
    final files = await _findFiles();
    if (files.isEmpty) {
      throw const DataFilesCopyException(DataFilesCopyFailure.noFiles);
    }

    final report = StringBuffer()
      ..writeln('OpenNutriTracker data files')
      ..writeln('Saved: ${DateTime.now().toUtc().toIso8601String()}')
      ..writeln('Error code: $errorCode');
    final missing = <String>[];
    if (_totalBytes(files) > maxBytes) {
      for (final name in _cacheFiles) {
        final file = files.remove(name);
        if (file == null) continue;
        missing.add(name);
        report.writeln(
          '$name: ${file.bytes} bytes, left out because of the size (only '
          'holds food data that can be downloaded again)',
        );
      }
      final bytes = _totalBytes(files);
      if (bytes > maxBytes) {
        throw DataFilesCopyException(
          DataFilesCopyFailure.tooLarge,
          bytes: bytes,
        );
      }
    }

    final keyCrc = await _readKeyCrc();
    final archive = Archive();
    for (final MapEntry(key: name, value: file) in files.entries) {
      final Uint8List bytes;
      try {
        bytes = await readFile(file.file);
      } on FileSystemException catch (error, stackTrace) {
        _log.warning('Could not read $name.', error, stackTrace);
        missing.add(name);
        final reason = error.osError?.message ?? error.message;
        report.writeln(
          '$name: ${file.bytes} bytes, could not be read ($reason)',
        );
        continue;
      }
      // Encrypted data does not get smaller, so it is stored as it is.
      archive.addFile(ArchiveFile.noCompress(name, bytes.length, bytes));
      report.writeln('$name: ${describe(bytes, keyCrc)}');
    }
    if (archive.isEmpty) {
      throw const DataFilesCopyException(DataFilesCopyFailure.unreadable);
    }
    archive.addFile(ArchiveFile.string(reportFileName, report.toString()));

    final zip = ZipEncoder().encodeBytes(archive);
    final day = DateTime.now().toIso8601String().split('T').first;
    final uri = await saveFile('opennutritracker-data-files-$day.zip', zip);
    if (uri == null) return null;
    ExportWriteVerifier.verify(uri, zip.length);
    return (bytes: zip.length, missing: missing);
  }

  /// Every box file by its path below the documents folder, sorted. `.hivec`
  /// is a box Hive was rewriting when the app stopped. Folders are searched
  /// too, for copies a repair kept.
  Future<Map<String, ({File file, int bytes})>> _findFiles() async {
    final root = await getApplicationDocumentsDirectory();
    if (!await root.exists()) return {};
    final files = <String, ({File file, int bytes})>{};
    final entities = root
        .list(recursive: true, followLinks: false)
        // One folder that cannot be listed must not stop the others.
        .handleError(
          (Object error) => _log.warning('Could not list a folder.', error),
          test: (e) => e is FileSystemException && e.path != root.path,
        );
    await for (final entity in entities) {
      if (entity is! File) continue;
      final name = entity.path.substring(root.path.length + 1);
      if (!name.endsWith('.hive') && !name.endsWith('.hivec')) continue;
      files[name] = (file: entity, bytes: (await entity.stat()).size);
    }
    return Map.fromEntries(
      files.entries.toList()..sort((a, b) => a.key.compareTo(b.key)),
    );
  }

  static int _totalBytes(Map<String, ({File file, int bytes})> files) =>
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

  /// One line for the report. Holds sizes and counts only, never a record's
  /// key or value.
  static String describe(Uint8List bytes, int? keyCrc) {
    final size = '${bytes.length} bytes';
    if (bytes.isEmpty) return '$size, empty';

    var zeros = 0;
    while (zeros < bytes.length && bytes[bytes.length - 1 - zeros] == 0) {
      zeros++;
    }
    final end = zeros < 8 ? '' : ', the last $zeros bytes are zeros';
    if (keyCrc == null) return '$size, not checked: no usable key$end';

    final check = checkBox(bytes, keyCrc);
    if (check.intactBytes == bytes.length) {
      return '$size, intact, ${check.records} records';
    }
    if (check.records == 0 && check.recordsAfter == 0) {
      return '$size, no record can be read with the key on this phone$end';
    }
    return '$size, damaged after ${check.records} records at byte '
        '${check.intactBytes}, at least ${check.recordsAfter} intact records '
        'after that$end';
  }

  /// Checks each record's checksum, which is seeded with the key. A record is
  /// its own length (uint32), its content and the checksum (uint32).
  static BoxFileCheck checkBox(Uint8List bytes, int keyCrc) {
    final data = ByteData.sublistView(bytes);
    var records = 0;
    var recordsAfter = 0;
    int? damagedAt;
    var offset = 0;
    while (offset + 8 <= bytes.length) {
      final length = data.getUint32(offset, Endian.little);
      if (length < 8 || length > bytes.length - offset) break;
      final crcAt = offset + length - 4;
      final crc = getCrc32(Uint8List.sublistView(bytes, offset, crcAt), keyCrc);
      if (crc != data.getUint32(crcAt, Endian.little)) {
        damagedAt ??= offset;
      } else if (damagedAt == null) {
        records++;
      } else {
        recordsAfter++;
      }
      offset += length;
    }
    return (
      records: records,
      intactBytes: damagedAt ?? offset,
      recordsAfter: recordsAfter,
    );
  }
}
