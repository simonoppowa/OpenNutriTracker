import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/core/utils/secure_app_storage_provider.dart';

/// Where one profile sends its daily totals (#1674): an address, and
/// optionally a secret the server asks for.
class DailyTotalsTarget {
  final Uri url;
  final String? secret;

  const DailyTotalsTarget({required this.url, this.secret});

  /// The host, and the port if one was typed. Never the path: the path of a
  /// webhook is often its only protection.
  String get host =>
      AiCredentialStorage.displayHost(url.toString()) ?? url.host;

  bool get isEncrypted => url.scheme == 'https';

  /// [typed] as an address the app can send to, or null.
  ///
  /// Needs an `http`/`https` scheme and a host, like the address of the AI
  /// features' own server. A user name or password inside the address is
  /// refused: `dart:io` would send it by itself, next to [secret], and it
  /// would be readable in the field.
  static Uri? parseUrl(String typed) {
    final url = Uri.tryParse(typed.trim());
    if (url == null || url.host.isEmpty || url.userInfo.isNotEmpty) return null;
    if (url.scheme != 'http' && url.scheme != 'https') return null;
    return url.removeFragment();
  }

  /// Whether [secret] can stand in a header: visible ASCII, no spaces. The
  /// request would throw on a line break, and a pasted one is invisible in
  /// the field.
  static bool isValidSecret(String secret) =>
      RegExp(r'^[\x21-\x7E]+$').hasMatch(secret);

  /// Names neither the address nor the secret, so that neither reaches a
  /// log or a crash report through an interpolated string.
  @override
  String toString() => 'DailyTotalsTarget';
}

/// Keeps each profile's [DailyTotalsTarget] in the platform keystore, next to
/// the AI keys. Not in Hive, so nothing that exports or copies a config can
/// carry it.
class DailyTotalsTargetStorage {
  final FlutterSecureStorage _storage;

  DailyTotalsTargetStorage([FlutterSecureStorage? storage])
    : _storage = storage ?? SecureAppStorageProvider.secureAppStorage;

  static String _tag(String profileId) => 'DailyTotalsTargetTag.$profileId';

  /// Null when nothing usable is stored.
  Future<DailyTotalsTarget?> read(String profileId) async {
    final stored = await _storage.read(key: _tag(profileId));
    if (stored == null) return null;
    try {
      final json = jsonDecode(stored) as Map<String, dynamic>;
      final url = DailyTotalsTarget.parseUrl(json['url'] as String);
      if (url == null) return null;
      return DailyTotalsTarget(url: url, secret: json['secret'] as String?);
    } on Object {
      // Not bound: a FormatException quotes what it could not parse.
      return null;
    }
  }

  /// One value, so an address is never paired with another one's secret.
  Future<void> write(String profileId, DailyTotalsTarget target) =>
      _storage.write(
        key: _tag(profileId),
        value: jsonEncode({
          'url': target.url.toString(),
          'secret': ?target.secret,
        }),
      );

  Future<void> delete(String profileId) =>
      _storage.delete(key: _tag(profileId));
}
