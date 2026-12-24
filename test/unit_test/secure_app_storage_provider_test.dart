import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/hive_storage_integrity_exception.dart';
import 'package:opennutritracker/core/utils/secure_app_storage_provider.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

const _legacyName = 'SharedPrefs';
const _namespace = 'OpenNutriTracker';
const _hiveTag = 'HiveEncryptionTag';
const _profileTag = 'ActiveProfileTag';

/// Stands in for the Android plugin, which keeps one store per
/// `storageNamespace` (or, for pre-bridge builds, per `sharedPreferencesName`).
/// Every call is recorded with the options it carried, so a test can assert
/// both what ended up where and which store was even touched.
class _StoresByNamePlatform extends FlutterSecureStoragePlatform {
  final stores = <String, Map<String, String>>{};
  final calls = <({String method, Map<String, String> options})>[];

  /// Set when a namespace's read-back should come back altered, to simulate
  /// a copy that did not land.
  String? corruptReadsIn;

  /// Set to make the n-th write into the namespace throw (1-based), to
  /// simulate the process dying part-way through the copy.
  int? failNamespaceWriteAt;
  int _namespaceWrites = 0;

  /// Set to make the n-th delete in the namespace throw (1-based), to
  /// simulate the process dying part-way through a rollback.
  int? failNamespaceDeleteAt;
  int _namespaceDeletes = 0;

  /// Set to alter only this key on a namespace read-back.
  String? corruptKeyInNamespace;

  /// Set to make a namespace `readAll` throw, as a keystore or decrypt
  /// failure does on device.
  bool throwOnNamespaceReadAll = false;

  /// Set to make a namespace `read` throw, as an unreadable entry does.
  bool throwOnNamespaceRead = false;

  /// Set to make a namespace `containsKey` throw, as the plugin does when it
  /// cannot initialise the store.
  bool throwOnNamespaceContainsKey = false;

  /// Set to make the legacy `readAll` throw, as one unreadable entry does.
  bool throwOnLegacyReadAll = false;

  /// Set to make the n-th delete in the legacy store throw (1-based), to
  /// simulate the process dying part-way through the trim.
  int? failLegacyDeleteAt;
  int _legacyDeletes = 0;

  /// Keys deleted from the namespace, in order.
  final namespaceDeletes = <String>[];

  Map<String, String> _store(Map<String, String> options) {
    final namespace = options['storageNamespace'] ?? '';
    final name = namespace.isNotEmpty
        ? namespace
        : (options['sharedPreferencesName'] ?? '');
    return stores.putIfAbsent(name, () => {});
  }

  void _record(String method, Map<String, String> options) =>
      calls.add((method: method, options: options));

  @override
  Future<bool> containsKey({
    required String key,
    required Map<String, String> options,
  }) async {
    _record('containsKey', options);
    if (throwOnNamespaceContainsKey &&
        (options['storageNamespace'] ?? '').isNotEmpty) {
      throw Exception('Migration failed after algorithm change');
    }
    return _store(options).containsKey(key);
  }

  @override
  Future<String?> read({
    required String key,
    required Map<String, String> options,
  }) async {
    _record('read', options);
    if (throwOnNamespaceRead &&
        (options['storageNamespace'] ?? '').isNotEmpty) {
      throw Exception('BadPaddingException: decrypt failed');
    }
    return _store(options)[key];
  }

  @override
  Future<Map<String, String>> readAll({
    required Map<String, String> options,
  }) async {
    _record('readAll', options);
    final inNamespace = (options['storageNamespace'] ?? '').isNotEmpty;
    if (!inNamespace && throwOnLegacyReadAll) {
      throw Exception('BadPaddingException: decrypt failed');
    }
    if (inNamespace && throwOnNamespaceReadAll) {
      throw Exception('BadPaddingException: decrypt failed');
    }
    final store = Map<String, String>.of(_store(options));
    final corruptKey = corruptKeyInNamespace;
    if (inNamespace && corruptKey != null && store.containsKey(corruptKey)) {
      store[corruptKey] = '${store[corruptKey]}-corrupt';
    }
    if (corruptReadsIn == options['storageNamespace']) {
      return store.map((k, v) => MapEntry(k, '$v-corrupt'));
    }
    return store;
  }

  @override
  Future<void> write({
    required String key,
    required String value,
    required Map<String, String> options,
  }) async {
    _record('write', options);
    if ((options['storageNamespace'] ?? '').isNotEmpty &&
        ++_namespaceWrites == failNamespaceWriteAt) {
      throw StateError('killed during write #$_namespaceWrites');
    }
    _store(options)[key] = value;
  }

  @override
  Future<void> delete({
    required String key,
    required Map<String, String> options,
  }) async {
    _record('delete', options);
    if ((options['storageNamespace'] ?? '').isNotEmpty) {
      if (++_namespaceDeletes == failNamespaceDeleteAt) {
        throw StateError('killed during delete #$_namespaceDeletes');
      }
      namespaceDeletes.add(key);
    } else if (++_legacyDeletes == failLegacyDeleteAt) {
      throw StateError('killed during legacy delete #$_legacyDeletes');
    }
    _store(options).remove(key);
  }

  @override
  Future<void> deleteAll({required Map<String, String> options}) async {
    _record('deleteAll', options);
    _store(options).clear();
  }
}

/// Points the documents directory at an empty temp dir so the "existing
/// Hive files" check sees a fresh install.
class _EmptyDocsPathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _EmptyDocsPathProvider(this.path);
  final String path;

  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}

void main() {
  late _StoresByNamePlatform platform;
  final validKey = base64UrlEncode(List<int>.generate(32, (i) => i));

  Map<String, String> legacyStore() => platform.stores[_legacyName] ?? {};
  Map<String, String> namespacedStore() => platform.stores[_namespace] ?? {};
  Iterable<String> storesTouched() => platform.calls.map((c) {
    final ns = c.options['storageNamespace'] ?? '';
    return ns.isNotEmpty ? ns : (c.options['sharedPreferencesName'] ?? '');
  }).toSet();

  /// One launch as `initLocator()` runs it: read the key, then, with the
  /// boxes open, trim the legacy copy.
  Future<Uint8List> launch() async {
    SecureAppStorageProvider.debugSimulateRestart();
    final provider = SecureAppStorageProvider();
    final key = await provider.getHiveEncryptionKey();
    await provider.trimLegacyCopyOnceVerified();
    return key;
  }

  Matcher throwsIntegrityError(String code) => throwsA(
    isA<HiveStorageIntegrityException>()
        .having((e) => e.code, 'code', code)
        .having((e) => e.cause, 'cause', isNotNull),
  );

  setUp(() {
    platform = _StoresByNamePlatform();
    FlutterSecureStoragePlatform.instance = platform;
    SecureAppStorageProvider.debugSimulateRestart();
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
  });

  // Every release up to 2.3.0 stored the Hive key AES-CBC-encrypted under
  // `sharedPreferencesName: "SharedPrefs"`; flutter_secure_storage 11 removes
  // both. The bridge copies those entries into a separately named namespace
  // on first launch. These pin the copy and the two option sets it depends
  // on, so a later edit cannot quietly strand the key.
  group('Android options', () {
    test(
      'the namespaced store is not the legacy name and never resets',
      () async {
        platform.stores[_namespace] = {_hiveTag: validKey};

        await SecureAppStorageProvider().getActiveProfileId();

        final options = platform.calls.last.options;
        expect(options['storageNamespace'], _namespace);
        expect(
          options['storageNamespace'],
          isNot(_legacyName),
          reason:
              'a namespace matching the old name makes the plugin run '
              'its own migration over the legacy store',
        );
        expect(options['sharedPreferencesName'], isEmpty);
        expect(options['resetOnError'], 'false');
        expect(
          options['migrateWithBackup'],
          'false',
          reason:
              'with it, one failed keystore call at start-up makes the '
              'plugin delete every entry in the namespace',
        );
      },
    );

    test(
      'the legacy store is read with exactly the pre-bridge options',
      () async {
        platform.stores[_legacyName] = {_hiveTag: validKey};

        await SecureAppStorageProvider().getActiveProfileId();

        final legacyRead = platform.calls.firstWhere(
          (c) => c.method == 'readAll' && c.options['storageNamespace'] == '',
        );
        expect(legacyRead.options['sharedPreferencesName'], _legacyName);
        expect(
          legacyRead.options['storageCipherAlgorithm'],
          'AES_CBC_PKCS7Padding',
        );
        expect(legacyRead.options['resetOnError'], 'false');
      },
    );

    // 10.3.4 cannot open what app 1.1.0 and older (plugin 9.2.3) stored: the
    // legacy read fails on every launch. Nothing else in CI would notice.
    test('the plugin stays on the version that can read 1.1.0 installs', () {
      final lock = File('pubspec.lock').readAsStringSync();
      final version = RegExp(
        r'^  flutter_secure_storage:\n(?:    .*\n)*?    version: "([^"]+)"',
        multiLine: true,
      ).firstMatch(lock)?.group(1);

      expect(version, '10.3.3');
    });

    test('the shared static instance writes to the namespaced store', () async {
      await SecureAppStorageProvider.secureAppStorage.write(
        key: 'k',
        value: 'v',
      );

      expect(namespacedStore(), {'k': 'v'});
      expect(legacyStore(), isEmpty);
    });
  });

  group('legacy copy', () {
    // The Hive key is the marker that the copy finished, so a launch that
    // dies part-way must leave it out of the namespace until every other
    // entry has landed, whatever order the legacy store lists them in.
    for (final failAt in [1, 2, 3]) {
      test('a launch killed at namespace write $failAt is finished by the '
          'next one', () async {
        platform.stores[_legacyName] = {
          _hiveTag: validKey,
          _profileTag: 'profile-1',
          'ai_api_key_openai': 'sk-secret',
        };
        platform.failNamespaceWriteAt = failAt;
        await expectLater(
          SecureAppStorageProvider().getHiveEncryptionKey(),
          throwsIntegrityError('secure_storage_legacy_copy_failed'),
        );
        expect(legacyStore(), hasLength(3), reason: 'nothing is cleared yet');
        expect(namespacedStore().containsKey(_hiveTag), isFalse);

        platform.failNamespaceWriteAt = null;
        final key = await SecureAppStorageProvider().getHiveEncryptionKey();

        expect(key, base64Url.decode(validKey));
        expect(namespacedStore(), {
          _hiveTag: validKey,
          _profileTag: 'profile-1',
          'ai_api_key_openai': 'sk-secret',
        });
        expect(legacyStore(), hasLength(3), reason: 'trimmed after a restart');

        await launch();
        expect(legacyStore(), {_hiveTag: validKey});
      });
    }

    test(
      'moves every legacy entry into the namespace and returns the key',
      () async {
        platform.stores[_legacyName] = {
          _hiveTag: validKey,
          _profileTag: 'profile-1',
          'ai_api_key_openai': 'sk-secret',
        };

        final key = await SecureAppStorageProvider().getHiveEncryptionKey();

        expect(key, base64Url.decode(validKey));
        expect(namespacedStore(), {
          _hiveTag: validKey,
          _profileTag: 'profile-1',
          'ai_api_key_openai': 'sk-secret',
        });
        // The read-back only proves the copy in memory (the plugin writes
        // with SharedPreferences.apply()); the legacy copy stays until a
        // later launch, where the namespaced entries survived a restart.
        // Bootstrap's call once the boxes opened; not in the copying process.
        await SecureAppStorageProvider().trimLegacyCopyOnceVerified();
        expect(legacyStore(), hasLength(3), reason: 'not in the same process');

        SecureAppStorageProvider.debugSimulateRestart();
        final second = SecureAppStorageProvider();
        await second.getHiveEncryptionKey();
        expect(legacyStore(), hasLength(3), reason: 'not before boxes open');
        await second.trimLegacyCopyOnceVerified();
        expect(
          legacyStore(),
          {_hiveTag: validKey},
          reason: 'the key stays as the fallback, nothing else does',
        );
        expect(namespacedStore()['LegacyStoreTrimmed'], 'true');

        platform.calls.clear();
        await launch();
        expect(
          storesTouched(),
          [_namespace],
          reason: 'once trimmed, the legacy instance is never touched again',
        );
      },
    );

    test('is a no-op once copied and the legacy store trimmed', () async {
      platform.stores[_namespace] = {
        _hiveTag: validKey,
        'LegacyStoreTrimmed': 'true',
      };
      platform.stores[_legacyName] = {_hiveTag: 'stale', _profileTag: 'p'};

      await SecureAppStorageProvider().getHiveEncryptionKey();

      expect(
        storesTouched(),
        [_namespace],
        reason: 'the legacy instance must not even be initialised',
      );
      expect(legacyStore(), {_hiveTag: 'stale', _profileTag: 'p'});
    });

    test(
      'a second launch after an interrupted copy finishes cleanly',
      () async {
        // Both copies exist: the app died between the copy and the trim.
        platform.stores[_namespace] = {_hiveTag: validKey, _profileTag: 'p'};
        platform.stores[_legacyName] = {_hiveTag: validKey, _profileTag: 'p'};

        final provider = SecureAppStorageProvider();
        final key = await provider.getHiveEncryptionKey();
        await provider.trimLegacyCopyOnceVerified();

        expect(key, base64Url.decode(validKey));
        expect(namespacedStore(), {
          _hiveTag: validKey,
          _profileTag: 'p',
          'LegacyStoreTrimmed': 'true',
        });
        expect(legacyStore(), {
          _hiveTag: validKey,
        }, reason: 'a later launch trims it');
      },
    );

    test('a copied key that does not read back valid keeps the legacy '
        'copy: bootstrap fails before cleanup', () async {
      platform.stores[_namespace] = {_hiveTag: 'not a key', _profileTag: 'p'};
      platform.stores[_legacyName] = {_hiveTag: validKey, _profileTag: 'p'};

      await expectLater(
        SecureAppStorageProvider().getHiveEncryptionKey(),
        throwsA(isA<HiveStorageIntegrityException>()),
      );

      expect(legacyStore(), {_hiveTag: validKey, _profileTag: 'p'});
      expect(
        platform.calls.where((c) => c.method == 'deleteAll'),
        isEmpty,
      );
    });

    test('cleanup keeps the legacy copy when its key is not the one in use, '
        'or the one in use cannot be read', () async {
      platform.stores[_namespace] = {_hiveTag: validKey};
      platform.stores[_legacyName] = {_hiveTag: 'a different key'};
      await SecureAppStorageProvider().trimLegacyCopyOnceVerified();
      expect(legacyStore(), {_hiveTag: 'a different key'});

      platform.stores[_legacyName] = {_hiveTag: validKey};
      platform.throwOnNamespaceRead = true;
      await SecureAppStorageProvider().trimLegacyCopyOnceVerified();
      expect(legacyStore(), {_hiveTag: validKey});
      expect(namespacedStore().containsKey('LegacyStoreTrimmed'), isFalse);
    });

    test('a failed final key check rolls back the marker first, so an '
        'interrupted rollback is finished by the next launch', () async {
      // Listed with the key last, so a rollback in this order would delete
      // the profile pointer before the marker.
      platform.stores[_legacyName] = {
        _profileTag: 'p',
        'ai_api_key_openai': 'sk-secret',
        _hiveTag: validKey,
      };
      platform
        ..corruptKeyInNamespace = _hiveTag
        ..failNamespaceDeleteAt = 2;

      await expectLater(
        SecureAppStorageProvider().getHiveEncryptionKey(),
        throwsIntegrityError('secure_storage_legacy_copy_failed'),
      );
      expect(platform.namespaceDeletes, [_hiveTag]);

      platform
        ..corruptKeyInNamespace = null
        ..failNamespaceDeleteAt = null;
      final key = await SecureAppStorageProvider().getHiveEncryptionKey();

      expect(key, base64Url.decode(validKey));
      expect(namespacedStore(), {
        _profileTag: 'p',
        'ai_api_key_openai': 'sk-secret',
        _hiveTag: validKey,
      });
    });

    test('a read-back that throws is rolled back and reported as the '
        'typed integrity error, leaving the legacy entries intact', () async {
      platform.stores[_legacyName] = {_hiveTag: validKey, _profileTag: 'p'};
      platform.throwOnNamespaceReadAll = true;

      await expectLater(
        SecureAppStorageProvider().getHiveEncryptionKey(),
        throwsA(
          isA<HiveStorageIntegrityException>()
              .having(
                (e) => e.code,
                'code',
                'secure_storage_legacy_copy_mismatch',
              )
              .having((e) => e.cause, 'cause', isNotNull),
        ),
      );

      expect(legacyStore(), {_hiveTag: validKey, _profileTag: 'p'});
      expect(namespacedStore(), isEmpty);
    });

    test('a copy that does not read back identically is rolled back and '
        'reported, leaving the legacy entries intact', () async {
      platform.stores[_legacyName] = {_hiveTag: validKey, _profileTag: 'p'};
      platform.corruptReadsIn = _namespace;

      await expectLater(
        SecureAppStorageProvider().getHiveEncryptionKey(),
        throwsA(
          isA<HiveStorageIntegrityException>().having(
            (e) => e.code,
            'code',
            'secure_storage_legacy_copy_mismatch',
          ),
        ),
      );

      expect(legacyStore(), {_hiveTag: validKey, _profileTag: 'p'});
      expect(namespacedStore(), isEmpty);
      expect(
        platform.calls.where((c) => c.method == 'deleteAll'),
        isEmpty,
        reason: 'nothing may be cleared when the copy did not verify',
      );
    });

    test('a legacy store that cannot be read is reported as the typed '
        'error and Retry finishes the copy', () async {
      platform.stores[_legacyName] = {_hiveTag: validKey, _profileTag: 'p'};
      platform.throwOnLegacyReadAll = true;

      await expectLater(
        SecureAppStorageProvider().getHiveEncryptionKey(),
        throwsIntegrityError('secure_storage_legacy_copy_failed'),
      );
      expect(legacyStore(), {_hiveTag: validKey, _profileTag: 'p'});
      expect(namespacedStore(), isEmpty, reason: 'no new key is minted');

      // Retry builds a new provider in the same process.
      platform.throwOnLegacyReadAll = false;
      expect(
        await SecureAppStorageProvider().getHiveEncryptionKey(),
        base64Url.decode(validKey),
      );
      expect(namespacedStore(), {_hiveTag: validKey, _profileTag: 'p'});
    });

    test('a namespace that cannot be initialised is reported as the typed '
        'error, with both stores untouched', () async {
      platform.stores[_namespace] = {_hiveTag: validKey};
      platform.stores[_legacyName] = {_hiveTag: validKey};
      platform.throwOnNamespaceContainsKey = true;

      await expectLater(
        SecureAppStorageProvider().getHiveEncryptionKey(),
        throwsIntegrityError('secure_storage_legacy_copy_failed'),
      );

      expect(namespacedStore(), {_hiveTag: validKey});
      expect(legacyStore(), {_hiveTag: validKey});
    });

    // Three entries besides the key, so a kill can land before, between and
    // after the deletes that matter.
    for (final failAt in [1, 2, 3]) {
      test('a trim killed at legacy delete $failAt keeps the key and is '
          'finished by the next launch', () async {
        final entries = {
          _profileTag: 'p',
          'ai_api_key_openai': 'sk-1',
          _hiveTag: validKey,
          'ai_api_key_other': 'sk-2',
        };
        platform.stores[_legacyName] = Map.of(entries);
        platform.stores[_namespace] = Map.of(entries);
        platform.failLegacyDeleteAt = failAt;

        expect(await launch(), base64Url.decode(validKey));
        expect(legacyStore(), hasLength(entries.length - failAt + 1));
        expect(legacyStore()[_hiveTag], validKey);
        expect(namespacedStore(), entries, reason: 'not marked as trimmed');

        platform.failLegacyDeleteAt = null;
        await launch();
        expect(legacyStore(), {_hiveTag: validKey});
        expect(namespacedStore()['LegacyStoreTrimmed'], 'true');
      });
    }

    test('a trim killed before it is marked done runs again', () async {
      platform.stores[_legacyName] = {_hiveTag: validKey, _profileTag: 'p'};
      platform.stores[_namespace] = {_hiveTag: validKey, _profileTag: 'p'};
      platform.failNamespaceWriteAt = 1;

      await launch();
      expect(legacyStore(), {_hiveTag: validKey});
      expect(namespacedStore().containsKey('LegacyStoreTrimmed'), isFalse);

      await launch();
      expect(legacyStore(), {_hiveTag: validKey});
      expect(namespacedStore()['LegacyStoreTrimmed'], 'true');
    });

    test('a kept legacy key never replaces a different key in the '
        'namespace', () async {
      final newerKey = base64UrlEncode(List<int>.generate(32, (i) => 99 - i));
      platform.stores[_namespace] = {_hiveTag: newerKey, _profileTag: 'new'};
      platform.stores[_legacyName] = {_hiveTag: validKey, _profileTag: 'old'};

      for (var i = 0; i < 3; i++) {
        expect(await launch(), base64Url.decode(newerKey));
      }

      expect(namespacedStore()[_hiveTag], newerKey);
      expect(namespacedStore()[_profileTag], 'new');
    });

    test('a namespace that lost its entries gets the key back from the '
        'legacy store, but no credential removed since', () async {
      platform.stores[_legacyName] = {
        _hiveTag: validKey,
        'ai_api_key_openai': 'sk-secret',
      };
      await launch();
      await launch();
      platform.stores[_namespace]!.clear();

      expect(await launch(), base64Url.decode(validKey));
      expect(namespacedStore(), {_hiveTag: validKey});
    });

    test('a fresh install mints the key straight into the namespace', () async {
      final docs = await Directory.systemTemp.createTemp('ont-docs-');
      addTearDown(() => docs.delete(recursive: true));
      PathProviderPlatform.instance = _EmptyDocsPathProvider(docs.path);

      final key = await SecureAppStorageProvider().getHiveEncryptionKey();

      expect(key, hasLength(32));
      expect(namespacedStore().keys, [_hiveTag]);
      expect(legacyStore(), isEmpty);
    });

    test('does nothing off Android', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      platform.stores[''] = {_hiveTag: validKey};

      await SecureAppStorageProvider().getHiveEncryptionKey();

      expect(
        platform.calls.where((c) => c.method == 'readAll'),
        isEmpty,
        reason: 'the copy is an Android-only concern; iOS uses the Keychain',
      );
    });
  });
}
