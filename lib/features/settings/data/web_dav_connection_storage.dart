import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/core/utils/id_generator.dart';
import 'package:opennutritracker/core/utils/secure_app_storage_provider.dart';
import 'package:opennutritracker/features/settings/data/daily_totals_target_storage.dart';

/// A folder on the user's own WebDAV server, and the login for it (#585).
class WebDavConnection {
  /// Ends with a slash, so that a file name resolves to a file inside it.
  final Uri folder;
  final String user;

  /// Meant to be an app password, which the user can revoke on its own.
  final String password;

  const WebDavConnection({
    required this.folder,
    required this.user,
    required this.password,
  });

  /// The host, and the port if one was typed. Never the path, which often
  /// holds the user name.
  String get host =>
      AiCredentialStorage.displayHost(folder.toString()) ?? folder.host;

  bool get isEncrypted => folder.scheme == 'https';

  /// [typed] as the address of a folder, or null. Held to the same rules as
  /// the address of the daily totals; without a scheme it is `https`.
  static Uri? parseFolder(String typed) {
    final text = typed.trim();
    final url = DailyTotalsTarget.parseUrl(
      text.contains('://') ? text : 'https://$text',
    );
    if (url == null || url.port > 65535) return null;
    return Uri(
      scheme: url.scheme,
      host: url.host,
      port: url.hasPort ? url.port : null,
      path: url.path.endsWith('/') ? url.path : '${url.path}/',
    );
  }

  /// Whether the login scheme can carry [user]: everything up to the first
  /// colon is the user name there.
  static bool isValidUser(String user) =>
      user.isNotEmpty && !user.contains(':') && !_control.hasMatch(user);

  static bool isValidPassword(String password) =>
      password.isNotEmpty && !_control.hasMatch(password);

  static final _control = RegExp(r'[\x00-\x1F\x7F]');

  /// Names neither the address nor the login, so that neither reaches a log
  /// or a crash report through an interpolated string.
  @override
  String toString() => 'WebDavConnection';
}

/// Keeps each profile's [WebDavConnection] in the platform keystore. Not in
/// Hive, so nothing that exports or copies a config can carry it: the config
/// only holds the handle [write] returns.
class WebDavConnectionStorage {
  final FlutterSecureStorage _storage;

  WebDavConnectionStorage([FlutterSecureStorage? storage])
    : _storage = storage ?? SecureAppStorageProvider.secureAppStorage;

  static String _tag(String profileId) => 'AutoExportServerTag.$profileId';

  /// The connection [profileId] has now. Null when nothing usable is stored.
  Future<WebDavConnection?> read(String profileId) async =>
      (await _read(profileId))?.connection;

  /// The connection [handle] stands for. Null once it was replaced or
  /// deleted.
  Future<WebDavConnection?> readByHandle(String handle) async {
    final split = handle.lastIndexOf(':');
    if (split < 0) return null;
    final stored = await _read(handle.substring(0, split));
    return stored?.id == handle.substring(split + 1)
        ? stored!.connection
        : null;
  }

  /// Replaces the connection of [profileId] and returns a new handle for it.
  /// One value, so an address is never paired with another one's password.
  Future<String> write(String profileId, WebDavConnection connection) async {
    final id = IdGenerator.getUniqueID();
    await _storage.write(
      key: _tag(profileId),
      value: jsonEncode({
        'id': id,
        'folder': connection.folder.toString(),
        'user': connection.user,
        'password': connection.password,
      }),
    );
    return '$profileId:$id';
  }

  Future<void> delete(String profileId) =>
      _storage.delete(key: _tag(profileId));

  Future<({String id, WebDavConnection connection})?> _read(
    String profileId,
  ) async {
    final stored = await _storage.read(key: _tag(profileId));
    if (stored == null) return null;
    try {
      final json = jsonDecode(stored) as Map<String, dynamic>;
      final folder = WebDavConnection.parseFolder(json['folder'] as String);
      if (folder == null) return null;
      return (
        id: json['id'] as String,
        connection: WebDavConnection(
          folder: folder,
          user: json['user'] as String,
          password: json['password'] as String,
        ),
      );
    } on Object {
      // Not bound: a FormatException quotes what it could not parse.
      return null;
    }
  }
}
