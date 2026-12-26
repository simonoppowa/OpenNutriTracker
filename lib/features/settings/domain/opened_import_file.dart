import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:archive/archive_io.dart';
import 'package:opennutritracker/core/utils/opened_file_service.dart';

/// Which import a file opened from another app belongs to.
enum OpenedImportKind { appDataJson, appDataCsv, foodDataJson }

/// What [OpenedImportInspector] made of an opened file (#621).
sealed class OpenedImportResult {
  const OpenedImportResult();
}

class OpenedImportRefusal extends OpenedImportResult {
  final OpenedFileProblem problem;

  const OpenedImportRefusal(this.problem);
}

/// An opened file that looks like something the app can import.
class OpenedImportFile extends OpenedImportResult {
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

  /// All entries of a zip together. A small zip can unpack to more than the
  /// memory holds.
  static const maxUnpackedBytes = 200 * 1024 * 1024;

  static const _chunkBytes = 64 * 1024;
  static const _maxNameLength = 80;

  /// Control characters, and the marks that change the reading direction,
  /// which can make `gpj.zip` read as `piz.jpg`.
  static final _unsafeInName = RegExp(
    '[\u0000-\u001f\u007f-\u009f\u061c\u200e\u200f\u2028-\u202e\u2066-\u2069]',
  );

  static OpenedImportResult inspect(OpenedFile opened) {
    final path = opened.path;
    if (opened.problem != null || path == null) {
      return OpenedImportRefusal(
        opened.problem ?? OpenedFileProblem.unreadable,
      );
    }
    try {
      final OpenedImportKind kind;
      final start = _readStart(path);
      if (start.length >= 2 && start[0] == 0x50 && start[1] == 0x4b) {
        final names = _readZipNames(path);
        if (names == null) {
          return const OpenedImportRefusal(OpenedFileProblem.tooLarge);
        }
        kind =
            names.contains('user_intake.csv') &&
                !names.contains('user_intake.json')
            ? OpenedImportKind.appDataCsv
            : OpenedImportKind.appDataJson;
      } else if (_startsLikeJson(start)) {
        if (File(path).lengthSync() > maxJsonBytes) {
          return const OpenedImportRefusal(OpenedFileProblem.tooLarge);
        }
        kind = OpenedImportKind.foodDataJson;
      } else {
        return const OpenedImportRefusal(OpenedFileProblem.unreadable);
      }
      return OpenedImportFile(
        path: path,
        displayName: _displayName(opened.name, kind),
        kind: kind,
      );
    } catch (_) {
      // Bytes from outside can break the zip reader in more ways than
      // exceptions: a negative length is a RangeError.
      return const OpenedImportRefusal(OpenedFileProblem.unreadable);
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

  /// The names of the entries, or null when they unpack to more than
  /// [maxUnpackedBytes]. Counts what really comes out, since the size a zip
  /// declares can be anything, and keeps none of it.
  static Set<String>? _readZipNames(String path) {
    final input = InputFileStream(path);
    try {
      final directory = ZipDirectory()..read(input);
      var left = maxUnpackedBytes;
      for (final header in directory.fileHeaders) {
        left -= _unpackedSize(header.file!, left);
        if (left < 0) return null;
      }
      return {for (final header in directory.fileHeaders) header.filename};
    } finally {
      input.closeSync();
    }
  }

  /// Stops counting soon after [limit].
  static int _unpackedSize(ZipFile entry, int limit) {
    final packed = entry.getRawContent();
    if (entry.compressionMethod == CompressionType.none) return packed.length;
    if (entry.compressionMethod != CompressionType.deflate) {
      throw const FormatException('Exports are stored or deflated');
    }
    final filter = RawZLibFilter.inflateFilter(raw: true);
    var size = 0;
    for (var start = 0; start < packed.length; start += _chunkBytes) {
      filter.process(packed, start, min(start + _chunkBytes, packed.length));
      while (true) {
        final chunk = filter.processed(flush: false);
        if (chunk == null) break;
        size += chunk.length;
        if (size > limit) return size;
      }
    }
    return size;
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
