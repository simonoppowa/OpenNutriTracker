import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

/// A file on disk, as the system file picker hands it over.
final class PickedFile extends PlatformFile {
  PickedFile(this.name, this.uri);

  @override
  final String name;

  @override
  final Uri uri;

  // `Never` keeps the abstract member satisfied without importing
  // `cross_file`, which is not a direct dependency of the app.
  @override
  Never get xFile => throw UnimplementedError();

  @override
  int? lengthSync() => null;

  @override
  Future<int> length() => File(path!).length();

  @override
  Future<Uint8List> readAsBytes() => File(path!).readAsBytes();

  @override
  Stream<Uint8List> readAsByteStream() => File(path!).openRead().cast();
}
