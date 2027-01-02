import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// A small WebDAV server on this machine: one folder, one user, and the
/// three ways real servers go wrong that matter here. They say no, they do
/// half of it, or they stop answering.
class FakeWebDavServer {
  static const user = 'anna';
  static const password = 'app-pass-wörd';
  static const path = '/remote.php/dav/files/anna/Backup/';

  final HttpServer _server;

  final files = <String, Uint8List>{};

  /// Method, file name and whether a login came along, in order.
  final log = <String>[];
  final authorizations = <String?>[];
  final hosts = <String?>[];

  bool folderExists = true;
  String challenge = 'Basic realm="fake", charset="UTF-8"';
  String accepted = password;

  /// Answers every request of a method, or of `METHOD suffix`, with this.
  final answers = <String, int>{};

  /// What a 3xx answer points to.
  String? location;

  /// The largest upload taken. A bigger one is refused before it is read.
  int? maxUpload;

  /// Says yes to an upload but keeps only this many bytes.
  int? keepsOnly;
  bool tellsSize = true;

  /// Cuts the connection on every request after this many more.
  int? requestsUntilGone;

  /// The same, but after the request was carried out: only the answer is
  /// lost.
  String? losesAnswerTo;

  /// Requests of this method get no answer until [release].
  String? holds;
  final _released = Completer<void>();

  FakeWebDavServer._(this._server) {
    _server.listen((request) async {
      try {
        await _answer(request);
      } on Exception {
        // The app hung up first.
      }
    });
  }

  static Future<FakeWebDavServer> start([SecurityContext? tls]) async {
    final loopback = InternetAddress.loopbackIPv4;
    return FakeWebDavServer._(
      tls == null
          ? await HttpServer.bind(loopback, 0)
          : await HttpServer.bindSecure(loopback, 0, tls),
    );
  }

  int get port => _server.port;
  Uri get folder => Uri.parse('http://127.0.0.1:$port$path');

  void release() {
    if (!_released.isCompleted) _released.complete();
  }

  Future<void> stop() {
    release();
    return _server.close(force: true);
  }

  Future<void> _gone(HttpRequest request) async =>
      (await request.response.detachSocket(writeHeaders: false)).destroy();

  Future<void> _answer(HttpRequest request) async {
    final name = request.uri.path.startsWith(path)
        ? request.uri.path.substring(path.length)
        : request.uri.path;
    final method = request.method;
    final login = request.headers.value('authorization');
    log.add('$method $name'.trim());
    authorizations.add(login);
    hosts.add(request.headers.value('host'));

    if (requestsUntilGone case final left?) {
      if (left <= 0) return _gone(request);
      requestsUntilGone = left - 1;
    }

    final max = maxUpload;
    if (method == 'PUT' && max != null && request.contentLength > max) {
      request.response.statusCode = 413;
      await request.response.close();
      return;
    }
    final body = BytesBuilder(copy: false);
    await request.forEach(body.add);

    if (holds == method) await _released.future;

    final (status, reply) = _handle(
      request,
      method,
      name,
      login,
      body.takeBytes(),
    );
    if (losesAnswerTo == method) return _gone(request);
    request.response.statusCode = status;
    if (status == 401) {
      request.response.headers.set('www-authenticate', challenge);
    }
    if (status >= 300 && status < 400) {
      request.response.headers.set('location', location!);
    }
    request.response.write(reply);
    await request.response.close();
  }

  (int, String) _handle(
    HttpRequest request,
    String method,
    String name,
    String? login,
    Uint8List body,
  ) {
    for (final MapEntry(:key, :value) in answers.entries) {
      if ('$method $name'.startsWith(key)) return (value, '');
    }
    final expected = base64Encode(utf8.encode('$user:$accepted'));
    if (login != 'Basic $expected') return (401, '');
    if (!request.uri.path.startsWith(path)) return (404, '');

    switch (method) {
      case 'PROPFIND':
        if (request.headers.value('depth') != '0') return (403, '');
        if (!folderExists) return (404, '');
        final file = files[name];
        if (name.isNotEmpty && file == null) return (404, '');
        final size = file == null || !tellsSize
            ? '<d:getcontentlength/>'
            : '<d:getcontentlength>${file.length}</d:getcontentlength>';
        return (
          207,
          '<?xml version="1.0"?><d:multistatus xmlns:d="DAV:"><d:response>'
              '<d:href>${request.uri.path}</d:href><d:propstat><d:prop>'
              '$size</d:prop><d:status>HTTP/1.1 200 OK</d:status>'
              '</d:propstat></d:response></d:multistatus>',
        );
      case 'PUT':
        if (!folderExists) return (409, '');
        files[name] = body.sublist(0, keepsOnly ?? body.length);
        return (201, '');
      case 'MOVE':
        final to = Uri.parse(request.headers.value('destination')!);
        // Behind a name, the destination has to name the same host.
        final authority = to.hasPort ? '${to.host}:${to.port}' : to.host;
        if (authority != request.headers.value('host')) return (502, '');
        final target = to.path.substring(path.length);
        if (!files.containsKey(name)) return (404, '');
        if (files.containsKey(target)) {
          if (request.headers.value('overwrite') == 'F') return (412, '');
        }
        files[target] = files.remove(name)!;
        return (201, '');
      case 'DELETE':
        return files.remove(name) == null ? (404, '') : (204, '');
    }
    return (405, '');
  }
}
