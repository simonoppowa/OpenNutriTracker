import 'dart:async';
import 'dart:convert';
import 'dart:io' show TlsException;
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:opennutritracker/core/utils/id_generator.dart';
import 'package:opennutritracker/core/utils/plaintext_destination_guard.dart';
import 'package:opennutritracker/features/settings/data/auto_export_folder.dart';
import 'package:opennutritracker/features/settings/data/web_dav_connection_storage.dart';
import 'package:opennutritracker/features/settings/domain/entity/auto_export_settings_entity.dart';

/// A folder on the user's own WebDAV server (#585), addressed by the handle
/// [WebDavConnectionStorage] gave it. `docs/automatic-export-webdav.md` lists
/// the requests.
///
/// Every request goes through [GuardedPlaintextClient]: `http` only to
/// private addresses, checked per request, and no redirect is followed, so
/// neither the file nor the login reaches a second host. Certificates are
/// checked by the system as always.
///
/// Every failure is an [AutoExportFolderException], which carries only the
/// reason: the error behind it can name the address.
class WebDavExportFolder implements AutoExportFolder {
  static const _maxReplyBytes = 64 * 1024;

  /// The slowest upload that is still waited for, in bytes per second.
  static const _slowestUpload = 32 * 1024;

  final WebDavConnectionStorage _connections;
  final http.Client Function() _newClient;
  final PlaintextDestinationGuard _guard;

  /// For one request, until the last byte of the reply. An upload gets more,
  /// by its size.
  final Duration timeout;

  /// The connections used since they were set up. An export that is replacing
  /// the file when the login is removed from the keystore can finish with
  /// these, instead of leaving the server without a file; [release] drops
  /// them after that.
  final _inUse = <String, WebDavConnection>{};

  WebDavExportFolder(
    this._connections, {
    http.Client Function()? newClient,
    PlaintextDestinationGuard? guard,
    this.timeout = const Duration(seconds: 30),
  }) : _newClient = newClient ?? http.Client.new,
       _guard = guard ?? PlaintextDestinationGuard();

  /// Nothing to pick: the user enters the address on a page of the app.
  @override
  Future<({String folder, String name})?> pick() async => null;

  /// Forgets the login in memory. The stored one is removed by whoever turns
  /// the export off, so that a failure to do so can be reported.
  @override
  Future<void> release(String folder) async => _inUse.remove(folder);

  /// Asks for each name alone. Listing the folder would send the names of
  /// files that are none of the app's business.
  @override
  Future<Set<String>> list(String folder, Set<String> names) =>
      _on(folder, (session) => session.list(names));

  @override
  Future<void> create(String folder, String name, Uint8List bytes) =>
      _on(folder, (session) => session.create(name, bytes));

  @override
  Future<void> rename(String folder, String from, String to) =>
      _on(folder, (session) => session.rename(from, to));

  @override
  Future<void> delete(String folder, String name) =>
      _on(folder, (session) => session.delete(name));

  /// Whether the app would send to [url] at all. A name that does not
  /// resolve counts as allowed: the server may be off, and every request is
  /// checked again.
  Future<bool> isAllowed(Uri url) async {
    try {
      await _guard.approve(url);
      return true;
    } on InsecureDestinationException {
      return false;
    } on Exception {
      return true;
    }
  }

  /// Does once what every export does: write, rename and delete a file, a
  /// small one of its own. Throws when one of them does not work.
  ///
  /// The first request goes without the login, so a mistyped address does not
  /// get to see it.
  Future<void> test(WebDavConnection connection) =>
      _session(connection, (session) async {
        await session.checkLoginIsAskedFor();
        await session.list(const {});
        final name =
            'opennutritracker-test-'
            '${IdGenerator.getUniqueID().substring(0, 8)}.txt';
        final part = '$name.part';
        try {
          await session.create(
            part,
            utf8.encode('OpenNutriTracker connection test'),
          );
          await session.rename(part, name);
          final found = await session.list({name, part});
          if (found.length != 1 || !found.contains(name)) {
            throw const AutoExportFolderException(
              AutoExportError.unsupportedFolder,
            );
          }
          await session.delete(name);
        } catch (_) {
          // The failure that matters is already on its way up, and a server
          // that does not answer may not hold it back for long.
          await _clearAway(session, [
            part,
            name,
          ]).timeout(const Duration(seconds: 5), onTimeout: () {});
          rethrow;
        }
      });

  Future<void> _clearAway(_Session session, List<String> names) async {
    for (final name in names) {
      try {
        await session.delete(name);
      } catch (_) {
        // See above.
      }
    }
  }

  Future<T> _on<T>(String folder, Future<T> Function(_Session) work) async {
    var connection = _inUse[folder];
    if (connection == null) {
      try {
        connection = await _connections.readByHandle(folder);
      } catch (_) {
        // Not bound: the error of a storage plugin may quote what it read.
        // A keystore that is locked right now may open later.
        throw const AutoExportFolderException(AutoExportError.writeFailed);
      }
      if (connection == null) {
        throw const AutoExportFolderException(AutoExportError.loginRefused);
      }
      _inUse[folder] = connection;
    }
    return _session(connection, work);
  }

  Future<T> _session<T>(
    WebDavConnection connection,
    Future<T> Function(_Session) work,
  ) async {
    // Closed at the end, which also drops a request that timed out.
    final client = GuardedPlaintextClient(_newClient(), guard: _guard);
    try {
      return await work(_Session(client, connection, timeout));
    } on AutoExportFolderException {
      rethrow;
    } on InsecureDestinationException {
      throw const AutoExportFolderException(
        AutoExportError.insecureDestination,
      );
    } on TimeoutException {
      throw const AutoExportFolderException(AutoExportError.timeout);
    } on TlsException {
      throw const AutoExportFolderException(AutoExportError.certificate);
    } on Exception {
      throw const AutoExportFolderException(AutoExportError.unreachable);
    } finally {
      client.close();
    }
  }
}

/// The requests of one step, over one client.
class _Session {
  final http.Client _client;
  final WebDavConnection _connection;
  final Duration _timeout;

  _Session(this._client, this._connection, this._timeout);

  Uri _file(String name) => _connection.folder.resolve(name);

  /// Throws unless a WebDAV server answers that takes a user name and a
  /// password, or needs neither.
  Future<void> checkLoginIsAskedFor() async {
    final reply = await _propfind(_connection.folder, login: false);
    if (reply.status == 401) {
      // Digest and the like, which the app does not speak. Without this the
      // user would be told that the password is wrong.
      final offered = reply.headers['www-authenticate']?.toLowerCase();
      if (offered != null && !offered.contains('basic')) {
        throw const AutoExportFolderException(
          AutoExportError.loginNotSupported,
        );
      }
      return;
    }
    _requireFolder(reply);
  }

  Future<Set<String>> list(Set<String> names) async {
    // First, since the files of a missing folder are only "not found".
    _requireFolder(await _propfind(_connection.folder));
    return {
      for (final name in names)
        if (await _find(name) != null) name,
    };
  }

  Future<void> create(String name, Uint8List bytes) async {
    final reply = await _send(
      'PUT',
      _file(name),
      headers: {'content-type': 'application/octet-stream'},
      body: bytes,
      timeout:
          _timeout +
          Duration(seconds: bytes.length ~/ WebDavExportFolder._slowestUpload),
    );
    if (reply.status == 404 || reply.status == 409) {
      throw const AutoExportFolderException(AutoExportError.folderMissing);
    }
    _requireDone(reply);
    // A server that stored only a part of it may still have said yes. One
    // that does not tell the size is taken at its word.
    final stored = await _find(name);
    if (stored == null || (stored.size ?? bytes.length) != bytes.length) {
      throw const AutoExportFolderException(AutoExportError.writeFailed);
    }
  }

  Future<void> rename(String from, String to) async {
    final reply = await _send(
      'MOVE',
      _file(from),
      headers: {'destination': '${_file(to)}', 'overwrite': 'F'},
    );
    // 502 is what a server says that takes the destination for another
    // server's, usually behind a proxy that hides its own address from it.
    if (const {405, 501, 502}.contains(reply.status)) {
      throw const AutoExportFolderException(AutoExportError.unsupportedFolder);
    }
    _requireDone(reply);
  }

  Future<void> delete(String name) async {
    final reply = await _send('DELETE', _file(name));
    if (reply.status != 404) _requireDone(reply);
  }

  /// Null when there is no such file.
  Future<({int? size})?> _find(String name) async {
    final reply = await _propfind(_file(name));
    if (reply.status == 404) return null;
    _requireFolder(reply);
    final size = RegExp(
      r'getcontentlength(?:\s[^>]*)?>\s*(\d{1,15})\s*<',
    ).firstMatch(reply.body)?[1];
    return (size: size == null ? null : int.parse(size));
  }

  Future<_Reply> _propfind(Uri url, {bool login = true}) => _send(
    'PROPFIND',
    url,
    login: login,
    headers: {'depth': '0', 'content-type': 'application/xml; charset=utf-8'},
    body: utf8.encode(
      '<?xml version="1.0" encoding="utf-8"?>'
      '<d:propfind xmlns:d="DAV:"><d:prop>'
      '<d:resourcetype/><d:getcontentlength/>'
      '</d:prop></d:propfind>',
    ),
  );

  /// Only WebDAV answers a PROPFIND with 207. A web page or the login page
  /// of a public network says 200.
  void _requireFolder(_Reply reply) {
    if (reply.status == 207) return;
    throw AutoExportFolderException(switch (reply.status) {
      404 => AutoExportError.folderMissing,
      200 || 400 || 405 || 501 => AutoExportError.notWebDav,
      _ => _errorFor(reply.status),
    });
  }

  void _requireDone(_Reply reply) {
    // Not 207, which lists what did not work.
    if (const {200, 201, 204}.contains(reply.status)) return;
    throw AutoExportFolderException(_errorFor(reply.status));
  }

  static AutoExportError _errorFor(int status) => switch (status) {
    >= 300 && < 400 => AutoExportError.redirected,
    401 => AutoExportError.loginRefused,
    403 => AutoExportError.accessLost,
    413 => AutoExportError.fileTooLarge,
    507 => AutoExportError.storageFull,
    408 || 429 || >= 500 => AutoExportError.serverError,
    _ => AutoExportError.writeFailed,
  };

  Future<_Reply> _send(
    String method,
    Uri url, {
    Map<String, String> headers = const {},
    Uint8List? body,
    bool login = true,
    Duration? timeout,
  }) {
    final request = http.Request(method, url)..headers.addAll(headers);
    if (login) {
      final pair = '${_connection.user}:${_connection.password}';
      request.headers['authorization'] =
          'Basic ${base64Encode(utf8.encode(pair))}';
    }
    if (body != null) request.bodyBytes = body;
    return _read(request).timeout(timeout ?? _timeout);
  }

  Future<_Reply> _read(http.Request request) async {
    final response = await _client.send(request);
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.stream) {
      bytes.add(chunk);
      // More than any reply the app has a use for.
      if (bytes.length > WebDavExportFolder._maxReplyBytes) break;
    }
    return _Reply(
      response.statusCode,
      response.headers,
      utf8.decode(bytes.takeBytes(), allowMalformed: true),
    );
  }
}

class _Reply {
  final int status;
  final Map<String, String> headers;
  final String body;

  const _Reply(this.status, this.headers, this.body);
}
