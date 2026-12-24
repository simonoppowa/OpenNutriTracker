import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:http/http.dart' as http;
import 'package:opennutritracker/core/utils/app_const.dart';
import 'package:opennutritracker/core/utils/public_destination_guard.dart';

/// Why a recipe was imported without the photo its file links to (#1140).
enum RecipePhotoProblem {
  /// Not an address that [RecipePhotoDownloader.parseUrl] takes, or a redirect
  /// to one that is not.
  invalidUrl,

  /// The address, or a redirect, leads into a private or local network.
  privateAddress,

  /// More than [RecipePhotoDownloader.maxBytes] or
  /// [RecipePhotoDownloader.maxPixels].
  tooLarge,

  /// The bytes are not a JPEG, PNG, WebP or GIF that decodes.
  notAnImage,

  timedOut,

  /// Anything else: offline, unknown host, bad certificate, an HTTP error,
  /// too many redirects, or the photo could not be stored.
  failed,
}

class RecipePhotoException implements Exception {
  final RecipePhotoProblem problem;

  const RecipePhotoException(this.problem);

  @override
  String toString() => 'RecipePhotoException(${problem.name})';
}

/// Fetches the photo an imported recipe links to.
///
/// The link was written by whoever made the file, so nothing about it is
/// trusted: see [parseUrl] for the address, [publicHttpsClient] for where it
/// may lead, and [download] for what may come back.
class RecipePhotoDownloader {
  static const maxBytes = 10 * 1024 * 1024;

  /// Checked before anything decodes the picture at full size. A few hundred
  /// kilobytes of PNG can unpack to gigabytes.
  static const maxPixels = 25 * 1000 * 1000;

  static const maxRedirects = 5;

  /// Names the app, so servers that refuse anonymous clients answer, but not
  /// its version or the platform: a stranger's server needs neither.
  static const _userAgent =
      '${AppConst.userAgentAppName} (+${AppConst.sourceCodeUrl})';

  final http.Client Function() _newClient;
  final HostLookup _lookup;
  final Duration timeout;

  RecipePhotoDownloader({
    http.Client Function() newClient = publicHttpsClient,
    HostLookup lookup = InternetAddress.lookup,
    this.timeout = const Duration(seconds: 15),
  }) : _newClient = newClient,
       _lookup = lookup;

  /// [raw] as an address the app is willing to ask for, or null. User names
  /// and passwords in a link are refused rather than sent. So is a server name
  /// that is not plain ASCII, which `Uri` percent-encodes and no lookup finds;
  /// its `xn--` form works.
  static Uri? parseUrl(String raw) {
    final url = Uri.tryParse(raw.trim());
    if (url == null || !url.isScheme('https')) return null;
    if (url.host.isEmpty || url.userInfo.isNotEmpty) return null;
    if (url.host.contains('%')) return null;
    return url;
  }

  /// The picture behind [url], or a [RecipePhotoException]. Never throws
  /// anything else.
  ///
  /// [timeout], or [within] when that is shorter, covers the whole exchange
  /// including redirects, so a server that sends one byte a second does not
  /// hold the import up.
  Future<Uint8List> download(Uri url, {Duration? within}) async {
    final limit = within != null && within < timeout ? within : timeout;
    // One client per photo: closing it is what stops a transfer that ran out
    // of time or grew too large.
    final client = _newClient();
    try {
      final bytes = await _fetch(client, url).timeout(limit);
      await _requireImage(bytes);
      return bytes;
    } on RecipePhotoException {
      rethrow;
    } on TimeoutException {
      throw const RecipePhotoException(RecipePhotoProblem.timedOut);
    } on PrivateDestinationException {
      throw const RecipePhotoException(RecipePhotoProblem.privateAddress);
    } catch (_) {
      throw const RecipePhotoException(RecipePhotoProblem.failed);
    } finally {
      client.close();
    }
  }

  Future<Uint8List> _fetch(http.Client client, Uri start) async {
    var url = start;
    for (var hop = 0; hop <= maxRedirects; hop++) {
      await resolvePublicAddresses(url.host, lookup: _lookup);

      // Redirects are followed here, one at a time, so each new address goes
      // through the same checks as the first.
      final request = http.Request('GET', url)
        ..followRedirects = false
        ..persistentConnection = false
        ..headers['user-agent'] = _userAgent
        ..headers['accept'] = 'image/jpeg,image/png,image/webp,image/gif';
      final response = await client.send(request);

      final location = response.headers['location'];
      if (_isRedirect(response.statusCode) && location != null) {
        final next = parseUrl(url.resolve(location).toString());
        if (next == null) {
          throw const RecipePhotoException(RecipePhotoProblem.invalidUrl);
        }
        url = next;
        continue;
      }
      if (response.statusCode != HttpStatus.ok) break;
      return _readBounded(response);
    }
    throw const RecipePhotoException(RecipePhotoProblem.failed);
  }

  static bool _isRedirect(int status) =>
      const {301, 302, 303, 307, 308}.contains(status);

  /// Counts what arrives instead of trusting `content-length`, which a server
  /// can leave out or get wrong.
  static Future<Uint8List> _readBounded(http.StreamedResponse response) async {
    const tooLarge = RecipePhotoException(RecipePhotoProblem.tooLarge);
    if ((response.contentLength ?? 0) > maxBytes) throw tooLarge;
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.stream) {
      if (bytes.length + chunk.length > maxBytes) throw tooLarge;
      bytes.add(chunk);
    }
    return bytes.takeBytes();
  }

  /// Decodes the picture small, to be sure that it is one. The declared
  /// content type is not evidence, and `UserImageStorage.importFrom` stores
  /// bytes it cannot compress as they are.
  static Future<void> _requireImage(Uint8List bytes) async {
    const notAnImage = RecipePhotoException(RecipePhotoProblem.notAnImage);
    if (!_hasImageSignature(bytes)) throw notAnImage;

    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    try {
      buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      if (descriptor.width * descriptor.height > maxPixels) {
        throw const RecipePhotoException(RecipePhotoProblem.tooLarge);
      }
      // Only ever smaller: 64 px wide is an enlargement for a one-pixel-wide
      // strip, and its height would grow by as much.
      codec = await descriptor.instantiateCodec(
        targetWidth: descriptor.width > 64 ? 64 : null,
      );
      (await codec.getNextFrame()).image.dispose();
    } on RecipePhotoException {
      rethrow;
    } catch (_) {
      throw notAnImage;
    } finally {
      codec?.dispose();
      descriptor?.dispose();
      buffer?.dispose();
    }
  }

  static bool _hasImageSignature(Uint8List bytes) {
    bool at(int offset, List<int> signature) {
      if (bytes.length < offset + signature.length) return false;
      for (var i = 0; i < signature.length; i++) {
        if (bytes[offset + i] != signature[i]) return false;
      }
      return true;
    }

    return at(0, const [0xFF, 0xD8, 0xFF]) || // JPEG
        at(0, const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) || // PNG
        at(0, 'GIF8'.codeUnits) ||
        (at(0, 'RIFF'.codeUnits) && at(8, 'WEBP'.codeUnits));
  }
}
