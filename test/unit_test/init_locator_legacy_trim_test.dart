import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:opennutritracker/core/utils/hive_storage_integrity_exception.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/secure_app_storage_provider.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class _TwoStores extends FlutterSecureStoragePlatform {
  final namespaced = <String, String>{};
  final legacy = <String, String>{};

  Map<String, String> _store(Map<String, String> options) =>
      (options['storageNamespace'] ?? '').isNotEmpty ? namespaced : legacy;

  @override
  Future<bool> containsKey({
    required String key,
    required Map<String, String> options,
  }) async => _store(options).containsKey(key);

  @override
  Future<String?> read({
    required String key,
    required Map<String, String> options,
  }) async => _store(options)[key];

  @override
  Future<Map<String, String>> readAll({
    required Map<String, String> options,
  }) async => Map.of(_store(options));

  @override
  Future<void> write({
    required String key,
    required String value,
    required Map<String, String> options,
  }) async => _store(options)[key] = value;

  @override
  Future<void> delete({
    required String key,
    required Map<String, String> options,
  }) async => _store(options).remove(key);

  @override
  Future<void> deleteAll({required Map<String, String> options}) async =>
      _store(options).clear();
}

class _Docs extends PathProviderPlatform with MockPlatformInterfaceMixin {
  _Docs(this.path);
  final String path;

  @override
  Future<String?> getApplicationDocumentsPath() async => path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
  @override
  Future<String?> getTemporaryPath() async => path;
}

/// `initLocator()` has to trim the legacy secure-storage copy (#809), and only
/// once the database has opened with the copied key.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final key = base64UrlEncode(List<int>.generate(32, (i) => i));
  final entries = {'HiveEncryptionTag': key, 'AiApiKeyTag.openai': 'sk'};
  late _TwoStores stores;
  late Directory docs;

  setUp(() async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    SecureAppStorageProvider.debugSimulateRestart();
    // Supabase, further down in initLocator(), looks for a stored session.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/shared_preferences'),
          (call) async => call.method == 'getAll' ? <String, Object>{} : true,
        );
    docs = await Directory.systemTemp.createTemp('ont-locator-');
    PathProviderPlatform.instance = _Docs(docs.path);
    stores = _TwoStores()
      ..namespaced.addAll(entries)
      ..legacy.addAll(entries);
    FlutterSecureStoragePlatform.instance = stores;
  });

  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    await locator.reset();
    await Hive.close();
    await docs.delete(recursive: true);
  });

  test('a launch that opens the database trims the legacy copy', () async {
    await initLocator();

    expect(stores.legacy, {'HiveEncryptionTag': key});
    expect(stores.namespaced['AiApiKeyTag.openai'], 'sk');
  });

  test('a launch that cannot open the database trims nothing', () async {
    // A box only the last bootstrap step opens, under another key.
    final box = await Hive.openBox<dynamic>(
      'FavouriteMealBox',
      path: docs.path,
      encryptionCipher: HiveAesCipher(List.filled(32, 9)),
    );
    await box.put('k', 'v');
    await box.close();

    await expectLater(
      initLocator(),
      throwsA(isA<HiveStorageIntegrityException>()),
    );

    expect(stores.legacy, entries);
  });
}
