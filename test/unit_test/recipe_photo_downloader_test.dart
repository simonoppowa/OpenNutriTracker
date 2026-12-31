import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:opennutritracker/core/utils/recipe_photo_downloader.dart';

import '../helpers/test_images.dart';

// #1140: what a link in an imported recipe file may and may not do. Every
// response here comes from a fake client and every address from a fake lookup.

typedef _Handler =
    FutureOr<http.StreamedResponse> Function(http.BaseRequest request);

http.StreamedResponse _ok(List<int> bytes, {Map<String, String>? headers}) =>
    http.StreamedResponse(
      Stream.value(bytes),
      200,
      headers: headers ?? const {},
    );

http.StreamedResponse _redirect(String location, {int status = 302}) =>
    http.StreamedResponse(
      const Stream.empty(),
      status,
      headers: {'location': location},
    );

class _ClosingClient extends http.BaseClient {
  _ClosingClient(this._handler);

  final _Handler _handler;
  bool closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async =>
      _handler(request);

  @override
  void close() => closed = true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final photo = Uri.parse('https://photos.example/cake.png');
  late List<http.BaseRequest> requests;
  late _ClosingClient client;

  setUp(() => requests = []);

  RecipePhotoDownloader downloader(
    _Handler handler, {
    Map<String, String> addresses = const {},
    Duration timeout = const Duration(seconds: 5),
  }) {
    client = _ClosingClient((request) {
      requests.add(request);
      return handler(request);
    });
    return RecipePhotoDownloader(
      newClient: () => client,
      lookup: (host) async => [InternetAddress(addresses[host] ?? '8.8.8.8')],
      timeout: timeout,
    );
  }

  Matcher failsWith(RecipePhotoProblem problem) => throwsA(
    isA<RecipePhotoException>().having((e) => e.problem, 'problem', problem),
  );

  group('parseUrl', () {
    test('takes a complete https address, whatever its case or padding', () {
      expect(
        RecipePhotoDownloader.parseUrl('  HTTPS://Photos.Example/a%20b.jpg '),
        Uri.parse('https://photos.example/a%20b.jpg'),
      );
    });

    test('takes the encoded form of an international host name', () {
      expect(
        RecipePhotoDownloader.parseUrl(
          'https://xn--ksekuchen-v2a.example/Käse.jpg',
        ),
        Uri.parse('https://xn--ksekuchen-v2a.example/K%C3%A4se.jpg'),
      );
    });

    for (final raw in [
      '',
      '   ',
      'cake.jpg',
      '/cake.jpg',
      '//photos.example/cake.jpg',
      'http://photos.example/cake.jpg',
      'file:///etc/passwd',
      'data:image/png;base64,AAAA',
      'ftp://photos.example/cake.jpg',
      'https://',
      'https:///cake.jpg',
      'https://user:secret@photos.example/cake.jpg',
      'https://[not-an-address/cake.jpg',
      // Dart turns these into percent signs, which no lookup understands.
      'https://käsekuchen.example/cake.jpg',
      'https://photos.example%20(checked)/cake.jpg',
    ]) {
      test('refuses "$raw"', () {
        expect(RecipePhotoDownloader.parseUrl(raw), isNull);
      });
    }
  });

  test('returns the bytes of a valid image and closes the client', () async {
    final bytes = pngBytes();
    final result = await downloader((_) => _ok(bytes)).download(photo);

    expect(result, bytes);
    expect(requests.single.url, photo);
    expect(client.closed, isTrue);
  });

  test('accepts a real JPEG', () async {
    final jpeg = Directory('assets/demo/meals')
        .listSync()
        .whereType<File>()
        .firstWhere((f) => f.path.endsWith('.jpg'))
        .readAsBytesSync();
    expect(await downloader((_) => _ok(jpeg)).download(photo), jpeg);
  });

  test('names the app but no version, platform, cookie or referrer', () async {
    await downloader((_) => _ok(pngBytes())).download(photo);

    expect(
      requests.single.headers.keys,
      unorderedEquals(['user-agent', 'accept']),
    );
    expect(
      requests.single.headers['user-agent'],
      'OpenNutriTracker (+https://github.com/simonoppowa/OpenNutriTracker)',
    );
    expect(requests.single.followRedirects, isFalse);
  });

  group('addresses', () {
    test(
      'sends nothing to a host that resolves to a private address',
      () async {
        final it = downloader(
          (_) => _ok(pngBytes()),
          addresses: {'photos.example': '192.168.1.1'},
        );
        await expectLater(
          it.download(photo),
          failsWith(RecipePhotoProblem.privateAddress),
        );
        expect(requests, isEmpty);
        expect(client.closed, isTrue);
      },
    );

    test('sends nothing to a literal local address', () async {
      for (final url in [
        'https://127.0.0.1/a.png',
        'https://[::1]/a.png',
        'https://10.0.0.138/a.png',
      ]) {
        await expectLater(
          downloader((_) => _ok(pngBytes())).download(Uri.parse(url)),
          failsWith(RecipePhotoProblem.privateAddress),
        );
      }
      expect(requests, isEmpty);
    });

    test('an unknown host fails without being called private', () {
      final it = RecipePhotoDownloader(
        newClient: () => MockClient((_) => fail('must not send')),
        lookup: (_) async => throw const SocketException('no such host'),
      );
      expect(it.download(photo), failsWith(RecipePhotoProblem.failed));
    });
  });

  group('redirects', () {
    test('follows one to another public https host', () async {
      final bytes = pngBytes();
      final it = downloader(
        (request) => request.url.host == 'photos.example'
            ? _redirect('https://cdn.example/real.png')
            : _ok(bytes),
      );
      expect(await it.download(photo), bytes);
      expect(requests.map((r) => '${r.url}'), [
        'https://photos.example/cake.png',
        'https://cdn.example/real.png',
      ]);
    });

    test('follows a relative one', () async {
      final it = downloader(
        (request) => request.url.path == '/cake.png'
            ? _redirect('v2/c.png')
            : _ok(pngBytes()),
      );
      await it.download(photo);
      expect(requests.last.url, Uri.parse('https://photos.example/v2/c.png'));
    });

    test('does not follow one to a private address', () async {
      for (final status in [301, 302, 303, 307, 308]) {
        requests.clear();
        final it = downloader(
          (_) => _redirect('https://router.example/', status: status),
          addresses: {'router.example': '192.168.1.1'},
        );
        await expectLater(
          it.download(photo),
          failsWith(RecipePhotoProblem.privateAddress),
        );
        expect(requests, hasLength(1), reason: '$status');
      }
    });

    test('does not follow one to plain http', () async {
      final it = downloader((_) => _redirect('http://photos.example/c.png'));
      await expectLater(
        it.download(photo),
        failsWith(RecipePhotoProblem.invalidUrl),
      );
      expect(requests, hasLength(1));
    });

    test('gives up on a loop', () async {
      final it = downloader((_) => _redirect('/cake.png'));
      await expectLater(
        it.download(photo),
        failsWith(RecipePhotoProblem.failed),
      );
      expect(requests, hasLength(RecipePhotoDownloader.maxRedirects + 1));
    });

    test('one without a target fails', () {
      final it = downloader(
        (_) => http.StreamedResponse(const Stream.empty(), 302),
      );
      expect(it.download(photo), failsWith(RecipePhotoProblem.failed));
    });
  });

  group('size', () {
    test('refuses a declared size over the limit without reading', () async {
      var read = false;
      final it = downloader(
        (_) => http.StreamedResponse(
          Stream.fromFuture(Future(() => read = true).then((_) => [0])),
          200,
          contentLength: RecipePhotoDownloader.maxBytes + 1,
        ),
      );
      await expectLater(
        it.download(photo),
        failsWith(RecipePhotoProblem.tooLarge),
      );
      expect(read, isFalse);
    });

    test('stops reading an undeclared size at the limit', () async {
      var sent = 0;
      Stream<List<int>> endless() async* {
        while (true) {
          sent++;
          yield Uint8List(1024 * 1024);
        }
      }

      final it = downloader((_) => http.StreamedResponse(endless(), 200));
      await expectLater(
        it.download(photo),
        failsWith(RecipePhotoProblem.tooLarge),
      );
      expect(sent, lessThan(13));
    });

    test('refuses a small file that unpacks to a huge picture', () {
      final bomb = hugePngBytes(width: 30000, height: 30000);
      expect(bomb.length, lessThan(200));
      expect(
        downloader((_) => _ok(bomb)).download(photo),
        failsWith(RecipePhotoProblem.tooLarge),
      );
    });

    test('a one-pixel-wide strip is not enlarged to check it', () async {
      final strip = pngBytes(width: 1, height: 20000);
      expect(await downloader((_) => _ok(strip)).download(photo), strip);
    });
  });

  group('content', () {
    test('refuses a web page, even one declared as an image', () {
      expect(
        downloader(
          (_) => _ok(
            '<!doctype html><html></html>'.codeUnits,
            headers: {'content-type': 'image/png'},
          ),
        ).download(photo),
        failsWith(RecipePhotoProblem.notAnImage),
      );
    });

    test('refuses an empty answer', () {
      expect(
        downloader((_) => _ok(const [])).download(photo),
        failsWith(RecipePhotoProblem.notAnImage),
      );
    });

    test('refuses bytes that only start like an image', () {
      expect(
        downloader(
          (_) => _ok([...pngBytes().take(8), ...List.filled(500, 7)]),
        ).download(photo),
        failsWith(RecipePhotoProblem.notAnImage),
      );
    });

    test('refuses SVG', () {
      expect(
        downloader(
          (_) => _ok('<svg xmlns="http://www.w3.org/2000/svg"/>'.codeUnits),
        ).download(photo),
        failsWith(RecipePhotoProblem.notAnImage),
      );
    });

    test('an HTTP error is a failed download, whatever its body', () {
      expect(
        downloader(
          (_) => http.StreamedResponse(Stream.value(pngBytes()), 404),
        ).download(photo),
        failsWith(RecipePhotoProblem.failed),
      );
    });

    test('a dropped connection is a failed download', () {
      expect(
        downloader(
          (_) => http.StreamedResponse(
            Stream.error(http.ClientException('Connection closed')),
            200,
          ),
        ).download(photo),
        failsWith(RecipePhotoProblem.failed),
      );
    });
  });

  group('time', () {
    test('a server that never answers times out and is closed', () async {
      final it = downloader(
        (_) => Completer<http.StreamedResponse>().future,
        timeout: const Duration(milliseconds: 50),
      );
      await expectLater(
        it.download(photo),
        failsWith(RecipePhotoProblem.timedOut),
      );
      expect(client.closed, isTrue);
    });

    test('a server that drips bytes times out as well', () {
      final it = downloader(
        (_) => http.StreamedResponse(
          Stream.periodic(const Duration(milliseconds: 5), (_) => [0]),
          200,
        ),
        timeout: const Duration(milliseconds: 60),
      );
      expect(it.download(photo), failsWith(RecipePhotoProblem.timedOut));
    });

    test('a shorter remaining budget wins over the limit per photo', () {
      final it = downloader((_) => Completer<http.StreamedResponse>().future);
      expect(
        it.download(photo, within: const Duration(milliseconds: 30)),
        failsWith(RecipePhotoProblem.timedOut),
      );
    });
  });
}
