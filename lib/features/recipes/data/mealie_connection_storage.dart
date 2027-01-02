import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:opennutritracker/core/utils/secure_app_storage_provider.dart';
import 'package:opennutritracker/features/settings/data/daily_totals_target_storage.dart';

/// The Mealie server one profile reads recipes from (#503).
class MealieConnection {
  /// Where Mealie itself lives, without a slash at the end.
  final Uri url;
  final String token;

  const MealieConnection({required this.url, required this.token});

  bool get isEncrypted => url.scheme == 'https';

  /// [typed] as the address of a server, or null. Held to the same rules as
  /// the address of the daily totals.
  ///
  /// Copied from a browser it names a page, `https://host/g/home/r/bread` or
  /// `https://host/user/profile/api-tokens`. Only the part before that is the
  /// server's.
  static Uri? parseUrl(String typed) {
    final url = DailyTotalsTarget.parseUrl(typed);
    if (url == null) return null;
    return Uri(
      scheme: url.scheme,
      host: url.host,
      port: url.hasPort ? url.port : null,
      path: url.path.replaceFirst(_page, ''),
    );
  }

  /// From the first folder of Mealie's own on, or only slashes at the end.
  static final _page = RegExp(
    r'(?:/(?:g|login|api|user|admin|household|group)(?:/.*)?|/+)$',
  );

  /// Names neither the address nor the token, so that neither reaches a log
  /// or a crash report through an interpolated string.
  @override
  String toString() => 'MealieConnection';
}

/// Keeps each profile's [MealieConnection] in the platform keystore. Not in
/// Hive, so nothing that exports or copies a config can carry it.
class MealieConnectionStorage {
  final FlutterSecureStorage _storage;
  final _changes = StreamController<String>.broadcast();

  MealieConnectionStorage([FlutterSecureStorage? storage])
    : _storage = storage ?? SecureAppStorageProvider.secureAppStorage;

  /// The profile whose connection was just stored or removed.
  Stream<String> get changes => _changes.stream;

  static String _tag(String profileId) => 'MealieConnectionTag.$profileId';

  /// Null when nothing usable is stored.
  Future<MealieConnection?> read(String profileId) async {
    final stored = await _storage.read(key: _tag(profileId));
    if (stored == null) return null;
    try {
      final json = jsonDecode(stored) as Map<String, dynamic>;
      final url = MealieConnection.parseUrl(json['url'] as String);
      final token = json['token'] as String;
      if (url == null || !DailyTotalsTarget.isValidSecret(token)) return null;
      return MealieConnection(url: url, token: token);
    } on Object {
      // Not bound: a FormatException quotes what it could not parse.
      return null;
    }
  }

  /// One value, so an address is never paired with another one's token.
  Future<void> write(String profileId, MealieConnection connection) async {
    await _storage.write(
      key: _tag(profileId),
      value: jsonEncode({
        'url': connection.url.toString(),
        'token': connection.token,
      }),
    );
    _changes.add(profileId);
  }

  Future<void> delete(String profileId) async {
    await _storage.delete(key: _tag(profileId));
    _changes.add(profileId);
  }
}
