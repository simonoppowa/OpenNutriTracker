import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// A valid PNG that is one plain colour, small in bytes whatever its size.
Uint8List pngBytes({int width = 4, int height = 4}) => _png(
  width,
  height,
  const ZLibEncoder().encodeBytes(
    // Greyscale, 8 bits: a filter byte and then one byte per pixel.
    Uint8List((width + 1) * height),
  ),
);

/// A PNG whose header claims [width] x [height] with no picture to match, the
/// shape of a file made to exhaust the memory of whatever decodes it.
Uint8List hugePngBytes({required int width, required int height}) =>
    _png(width, height, const ZLibEncoder().encodeBytes(Uint8List(16)));

Uint8List _png(int width, int height, List<int> data) {
  final out = BytesBuilder()
    ..add(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
  void chunk(String type, List<int> body) {
    final typed = [...ascii.encode(type), ...body];
    out
      ..add(_uint32(body.length))
      ..add(typed)
      ..add(_uint32(getCrc32(typed)));
  }

  chunk('IHDR', [..._uint32(width), ..._uint32(height), 8, 0, 0, 0, 0]);
  chunk('IDAT', data);
  chunk('IEND', const []);
  return out.takeBytes();
}

Uint8List _uint32(int value) =>
    Uint8List(4)..buffer.asByteData().setUint32(0, value);
