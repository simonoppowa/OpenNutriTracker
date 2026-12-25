import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:opennutritracker/core/utils/opened_file_service.dart';

/// Which import a file opened from another app belongs to.
enum OpenedImportKind { appDataJson, appDataCsv, foodDataJson }

/// An opened file that looks like something the app can import (#621).
class OpenedImportFile {
  final String path;
  final String displayName;
  final OpenedImportKind kind;

  const OpenedImportFile({
    required this.path,
    required this.displayName,
    required this.kind,
  });
}

/// Sorts opened files by their content; the name and type the other app
/// reports are not trusted.
///
/// This only picks the dialog. Whether the content is valid is decided by
/// the import itself, with the checks every picked file goes through.
class OpenedImportInspector {
  /// JSON is decoded in one piece, so far less than a zip may be.
  static const maxJsonBytes = 10 * 1024 * 1024;

  /// The unpacked size a zip declares. A small zip can unpack to more than
  /// the memory holds.
  static const maxUnpackedBytes = 500 * 1024 * 1024;

  static const _maxNameLength = 80;

  /// Control characters, and the marks that change the reading direction,
  /// which can make `gpj.zip` read as `piz.jpg`.
  static final _unsafeInName = RegExp(
    '[\u0000-\u001f\u007f-\u009f\u061c\u200e\u200f\u2028-\u202e\u2066-\u2069]',
  );

  /// Either the file to import or the problem with it.
  static ({OpenedImportFile? file, OpenedFileProblem? problem}) inspect(
    OpenedFile opened,
  ) {
    final path = opened.path;
    if (opened.problem != null || path == null) {
      return (
        file: null,
        problem: opened.problem ?? OpenedFileProblem.unreadable,
      );
    }
    try {
      final OpenedImportKind kind;
      final start = _readStart(path);
      if (start.length >= 2 && start[0] == 0x50 && start[1] == 0x4b) {
        final entries = _readZipEntries(path);
        final unpacked = entries.fold<int>(0, (sum, e) => sum + e.size);
        if (unpacked > maxUnpackedBytes) {
          return (file: null, problem: OpenedFileProblem.tooLarge);
        }
        final names = {for (final entry in entries) entry.name};
        kind =
            names.contains('user_intake.csv') &&
                !names.contains('user_intake.json')
            ? OpenedImportKind.appDataCsv
            : OpenedImportKind.appDataJson;
      } else if (_startsLikeJson(start)) {
        if (File(path).lengthSync() > maxJsonBytes) {
          return (file: null, problem: OpenedFileProblem.tooLarge);
        }
        kind = OpenedImportKind.foodDataJson;
      } else {
        return (file: null, problem: OpenedFileProblem.unreadable);
      }
      return (
        file: OpenedImportFile(
          path: path,
          displayName: _displayName(opened.name, kind),
          kind: kind,
        ),
        problem: null,
      );
    } catch (_) {
      // Bytes from outside can break the zip reader in more ways than
      // exceptions: a negative length is a RangeError.
      return (file: null, problem: OpenedFileProblem.unreadable);
    }
  }

  static List<int> _readStart(String path) {
    final file = File(path).openSync();
    try {
      return file.readSync(1024);
    } finally {
      file.closeSync();
    }
  }

  /// Reads the list of entries only and unpacks nothing.
  static List<({String name, int size})> _readZipEntries(String path) {
    final input = InputFileStream(path);
    try {
      final directory = ZipDirectory()..read(input);
      return [
        for (final header in directory.fileHeaders)
          (name: header.filename, size: header.uncompressedSize),
      ];
    } finally {
      input.closeSync();
    }
  }

  static bool _startsLikeJson(List<int> start) {
    final text = utf8.decode(start, allowMalformed: true).trimLeft();
    return text.startsWith('{') || text.startsWith('[');
  }

  static String _displayName(String? name, OpenedImportKind kind) {
    final clean = (name ?? '').replaceAll(_unsafeInName, '').trim();
    if (clean.isEmpty) {
      return kind == OpenedImportKind.foodDataJson ? 'JSON' : 'ZIP';
    }
    final characters = clean.runes;
    if (characters.length <= _maxNameLength) return clean;
    return '${String.fromCharCodes(characters.take(_maxNameLength))}…';
  }
}
