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

typedef _DataFile = ({File file, int bytes});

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

  /// The longest record looked for behind damage, where any four bytes can
  /// look like a length. Real ones are far shorter: photos are own files.
  static const _maxSearchedBytes = 1 << 20;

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
    if (_totalBytes(files) > maxBytes) {
      for (final name in files.keys.toList()) {
        if (!_cacheFiles.contains(name.split('/').last)) continue;
        final file = files.remove(name)!;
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

    var records = 0;
    var recordsAfter = 0;
    int? damagedAt;
    var offset = 0;
    while (offset < bytes.length) {
      final length = _recordLength(
        bytes,
        offset,
        keyCrc,
        maxLength: damagedAt == null ? bytes.length : _maxSearchedBytes,
      );
      if (length == null) {
        damagedAt ??= offset;
        // The length of a damaged record cannot be trusted, so the next intact
        // one is looked for at every byte.
        offset++;
        continue;
      }
      damagedAt == null ? records++ : recordsAfter++;
      offset += length;
    }

    if (damagedAt == null) return '$size, intact, $records records';
    if (records == 0 && recordsAfter == 0) {
      return '$size, no record can be read with the key on this phone$end';
    }
    final after = recordsAfter == 0
        ? 'no intact record found after that'
        : 'at least $recordsAfter intact records after that';
    return '$size, damaged after $records records at byte $damagedAt, '
        '$after$end';
  }

  /// The length of the intact record at [start], or null when there is none.
  ///
  /// A record is its own length (uint32), its key (type 0 and a uint32, or
  /// type 1, a byte count and the text), its value (nothing for a deletion,
  /// else a 16-byte IV and whole 16-byte AES blocks) and a checksum seeded
  /// with the key. Checking that shape first keeps a search fast: almost no
  /// other offset gets as far as the checksum.
  static int? _recordLength(
    Uint8List bytes,
    int start,
    int keyCrc, {
    required int maxLength,
  }) {
    // The shortest record deletes a key of one character.
    if (start + 11 > bytes.length) return null;
    final keyType = bytes[start + 4];
    if (keyType > 1) return null;
    final data = ByteData.sublistView(bytes);
    final length = data.getUint32(start, Endian.little);
    if (length < 11 || length > maxLength) return null;
    if (length > bytes.length - start) return null;
    final keyLength = keyType == 0 ? 5 : 2 + bytes[start + 5];
    final valueLength = length - 8 - keyLength;
    if (valueLength != 0 && (valueLength < 32 || valueLength % 16 != 0)) {
      return null;
    }
    final crcAt = start + length - 4;
    final crc = getCrc32(Uint8List.sublistView(bytes, start, crcAt), keyCrc);
    return crc == data.getUint32(crcAt, Endian.little) ? length : null;
  }
}
