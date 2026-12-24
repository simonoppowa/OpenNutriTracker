import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/hive_storage_integrity_exception.dart';
import 'package:path_provider/path_provider.dart';

class SecureAppStorageProvider {
  // The SharedPreferences file every release up to 2.3.0 wrote to, under
  // flutter_secure_storage's deprecated `sharedPreferencesName`.
  static const _legacySharedPrefsName = "SharedPrefs";

  // The namespace the app writes to from the bridge release on. It must
  // differ from [_legacySharedPrefsName]: the plugin treats a namespace that
  // matches an old preferences name as the same store and runs its own
  // key-relocation and re-encryption over it, and that path deleted the
  // entries without re-encrypting them when it was tried (10.3.4, storage
  // cipher change only). A distinct name keeps the two stores independent
  // so the copy below is the only thing that touches either.
  static const _storageNamespace = "OpenNutriTracker";
  static const _hiveEncryptionTag = "HiveEncryptionTag";

  // Written once the legacy store holds nothing but the Hive key, so later
  // launches never initialise the legacy instance again.
  static const _legacyTrimmedTag = "LegacyStoreTrimmed";

  // Set once this process has copied the legacy entries. Their read-back
  // only proves them in memory: the plugin writes with
  // SharedPreferences.apply(), which reaches the disk later. So the legacy
  // copy is trimmed on a later launch, where the namespaced entries have
  // survived a restart and are on disk. Static rather than per instance:
  // the recovery screen's Retry builds a new provider in the same process.
  static bool _copiedThisProcess = false;

  /// Forgets that this process copied the legacy entries, as a restart
  /// would. Tests only.
  @visibleForTesting
  static void debugSimulateRestart() => _copiedThisProcess = false;

  // Pointer to the profile whose box-set is currently active. Lives in
  // secure storage (not a Hive box) because it has to be read at the very
  // start of boot, before any per-profile box is open, to decide which
  // boxes to open in the first place.
  static const _activeProfileTag = "ActiveProfileTag";

  // Flutter Secure Storage defaults resetOnError to true, which permanently
  // wipes every stored secret after a decrypt / keystore failure. Combined
  // with Hive crash recovery, that mints a new AES key over existing
  // encrypted boxes and silently truncates them to empty — the user sees a
  // "factory reset" into onboarding.
  //
  // Never add `migrateWithBackup` here. With it the plugin does not write
  // cipher markers on a fresh store, and with or without markers it answers
  // one failed keystore call at start-up with a "migration" that decrypts
  // nothing, deletes every entry including the Hive key, and reports success
  // (10.3.3 and 10.3.4). Without it the same failure leaves the entries
  // alone. The price is a caught SecurityException in the log each start,
  // from the plugin probing for Jetpack EncryptedSharedPreferences data.
  static const _androidOptions = AndroidOptions(
    storageNamespace: _storageNamespace,
    resetOnError: false,
  );

  // Exactly the configuration every release up to 2.3.0 used, kept so the
  // bridge can still read what those releases wrote. flutter_secure_storage
  // 11 removes both the AES-CBC cipher and `sharedPreferencesName`, so this
  // instance — and [_migrateLegacyAndroidEntries] with it — can only exist
  // on a 10.x build; the v11 bump has to wait until this bridge has shipped.
  // Nothing may change here: any difference from the shipped options makes
  // the plugin start a migration of its own over the legacy store.
  static const _legacyAndroidOptions = AndroidOptions(
    // ignore: deprecated_member_use
    storageCipherAlgorithm: StorageCipherAlgorithm.AES_CBC_PKCS7Padding,
    // ignore: deprecated_member_use
    sharedPreferencesName: _legacySharedPrefsName,
    resetOnError: false,
  );
  static const _iOSOptions = IOSOptions();

  static const FlutterSecureStorage secureAppStorage = FlutterSecureStorage(
    iOptions: _iOSOptions,
    aOptions: _androidOptions,
  );

  final _secureStorage = const FlutterSecureStorage(
    aOptions: _androidOptions,
    iOptions: _iOSOptions,
  );

  final _legacySecureStorage = const FlutterSecureStorage(
    aOptions: _legacyAndroidOptions,
    iOptions: _iOSOptions,
  );

  /// Copies everything a pre-bridge release stored under the legacy Android
  /// options into the namespaced store, once. Bootstrap reads the Hive key
  /// before anything else touches secure storage, so by the time
  /// [secureAppStorage] is used for AI credentials the copy has happened.
  ///
  /// Order of operations is what makes this safe to interrupt at any point:
  ///
  /// 1. If the namespaced store already holds the Hive key, nothing to do.
  ///    This is the marker; no separate flag that could disagree with it.
  /// 2. Read every legacy entry. An empty result is a fresh install.
  /// 3. Write every entry except the Hive key to the namespaced store and
  ///    read it back; each must come back byte-identical.
  /// 4. Write the Hive key last and read it back the same way. Only now is
  ///    the marker there, so it cannot appear before the rest has landed.
  /// 5. Remove the legacy entries other than the Hive key on a later
  ///    launch, not this one, and only after the database has opened with
  ///    the copied key ([trimLegacyCopyOnceVerified]): a read-back proves
  ///    the copy in memory, surviving a restart proves it on disk, and
  ///    opening the boxes proves it is the right key.
  ///
  /// A kill before 4 leaves no marker, and the next launch copies again
  /// from the untouched legacy store (same values, so a repeat is
  /// harmless). After 4, the legacy Hive key stays as a fallback for the
  /// whole bridge period: if the namespaced store ever loses its entries,
  /// 1 finds no marker and the key is copied again. It is copied only when
  /// the namespace holds no key, so it can never replace a newer one.
  ///
  /// A verification failure, including a read-back that throws, removes the
  /// partial copy (marker first). That and any other plugin error on the way
  /// surface as a typed integrity error, so the legacy entries stay
  /// untouched and the user sees the recovery screen with Retry instead of
  /// a wiped diary or an app that never starts.
  Future<void> _migrateLegacyAndroidEntries() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _copyLegacyEntries();
    } on HiveStorageIntegrityException {
      rethrow;
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        HiveStorageIntegrityException.legacyCopyFailed(error),
        stackTrace,
      );
    }
  }

  Future<void> _copyLegacyEntries() async {
    // This read is also what initialises the namespaced store, and it has to
    // happen while the store is still empty. Installs that began on 2.0.2
    // carry the plugin's global config file, which a namespace without
    // markers of its own falls back to; its AES-CBC markers make the plugin
    // run a "migration" over the new store on first use. Over an empty store
    // that is a no-op that writes the namespace's own markers (verified on
    // device); over a store that already held the copied entries it would
    // try to read them with the wrong cipher.
    if (await _secureStorage.containsKey(key: _hiveEncryptionTag)) return;

    final legacy = await _legacySecureStorage.readAll();
    if (legacy.isEmpty) return;

    // The marker goes last: written with the others, a kill right after it
    // would end the migration with the profile pointer or AI keys still
    // only in the legacy store, which v11 can no longer read.
    final others = Map.of(legacy)..remove(_hiveEncryptionTag);
    for (final entry in others.entries) {
      await _secureStorage.write(key: entry.key, value: entry.value);
    }
    await _verifyCopy(legacy, others.keys);

    final hiveKey = legacy[_hiveEncryptionTag];
    if (hiveKey != null) {
      await _secureStorage.write(key: _hiveEncryptionTag, value: hiveKey);
      await _verifyCopy(legacy, const [_hiveEncryptionTag]);
    }
    _copiedThisProcess = true;
  }

  /// Removes every legacy entry except the Hive key once the namespaced copy
  /// has proven itself. The key stays as the fallback described on
  /// [_migrateLegacyAndroidEntries]; the rest must go, or a credential the
  /// user deletes in the app would live on in the legacy store.
  ///
  /// Bootstrap calls this after the database has opened with the key from
  /// [getHiveEncryptionKey], so the copied key is known to be readable and
  /// right, not merely present.
  ///
  /// It also waits for a launch after the one that copied (a read-back only
  /// proves the copy in memory; surviving a restart proves it on disk), and
  /// keeps the legacy store whenever its Hive key differs from the one in
  /// use. Once only; anything unexpected leaves both copies for the next
  /// launch to try again.
  Future<void> trimLegacyCopyOnceVerified() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    if (_copiedThisProcess) return;
    try {
      if (await _secureStorage.containsKey(key: _legacyTrimmedTag)) return;
      final inUse = await _secureStorage.read(key: _hiveEncryptionTag);
      if (inUse == null || inUse.isEmpty) return;
      final legacy = await _legacySecureStorage.readAll();
      final legacyKey = legacy[_hiveEncryptionTag];
      if (legacyKey != null && legacyKey != inUse) return;
      for (final key in legacy.keys) {
        if (key == _hiveEncryptionTag) continue;
        await _legacySecureStorage.delete(key: key);
      }
      await _secureStorage.write(key: _legacyTrimmedTag, value: 'true');
    } catch (_) {
      // Whatever is left stays; the next launch tries again.
    }
  }

  /// Reads the namespaced store back and checks [keys] against [legacy].
  /// On a mismatch, or a read-back that throws (a keystore or decrypt
  /// failure), removes everything copied so far and throws, leaving the
  /// legacy entries as they were.
  Future<void> _verifyCopy(
    Map<String, String> legacy,
    Iterable<String> keys,
  ) async {
    final Map<String, String> copied;
    try {
      copied = await _secureStorage.readAll();
    } catch (error, stackTrace) {
      await _rollBackCopy(legacy);
      Error.throwWithStackTrace(
        HiveStorageIntegrityException.legacyCopyMismatch(
          keys.toList(growable: false),
          cause: error,
        ),
        stackTrace,
      );
    }
    final mismatched = keys
        .where((key) => copied[key] != legacy[key])
        .toList(growable: false);
    if (mismatched.isEmpty) return;
    await _rollBackCopy(legacy);
    throw HiveStorageIntegrityException.legacyCopyMismatch(mismatched);
  }

  /// Removes the partial copy, the Hive key first: it is the marker, and a
  /// rollback interrupted after it is gone simply copies again next launch,
  /// whereas one interrupted before it would skip the copy with entries
  /// missing.
  Future<void> _rollBackCopy(Map<String, String> legacy) async {
    await _secureStorage.delete(key: _hiveEncryptionTag);
    for (final key in legacy.keys) {
      if (key == _hiveEncryptionTag) continue;
      await _secureStorage.delete(key: key);
    }
  }

  Future<Uint8List> getHiveEncryptionKey() async {
    await _migrateLegacyAndroidEntries();

    if (await _secureStorage.containsKey(key: _hiveEncryptionTag)) {
      final raw = await _secureStorage.read(key: _hiveEncryptionTag);
      if (raw == null || raw.isEmpty) {
        throw HiveStorageIntegrityException.emptyKey();
      }
      final Uint8List key;
      try {
        key = base64Url.decode(raw);
      } on FormatException catch (error, stackTrace) {
        // Malformed/partial secure-storage values must not bypass the typed
        // integrity path and crash bootstrap as an unrelated FormatException.
        Error.throwWithStackTrace(
          HiveStorageIntegrityException.malformedKey(error),
          stackTrace,
        );
      }
      // HiveAesCipher requires exactly 32 bytes; a truncated/corrupted
      // value would otherwise surface later as an untyped ArgumentError
      // or HiveError and bypass the bootstrap integrity path.
      if (key.length != 32) {
        throw HiveStorageIntegrityException.malformedKey(
          FormatException('expected 32 bytes, got ${key.length}'),
        );
      }
      return key;
    }

    // Key missing. Only mint a fresh key on a true first install. If any
    // encrypted Hive files already exist on disk, creating a new key would
    // open them under the wrong cipher; Hive's default crashRecovery then
    // truncates frames whose CRC no longer matches and the app boots into
    // onboarding with zeroed user data.
    if (await _hasExistingEncryptedHiveData()) {
      throw HiveStorageIntegrityException.missingKeyWithExistingData();
    }

    final newKeyList = HiveDBProvider.generateNewHiveEncryptionKey();
    final encryptionKey = Uint8List.fromList(newKeyList);
    await _secureStorage.write(
      key: _hiveEncryptionTag,
      value: base64UrlEncode(newKeyList),
    );
    return encryptionKey;
  }

  /// True when the app documents directory already has at least one
  /// non-empty `*.hive` file. Used to distinguish first install from a
  /// partial secure-storage loss.
  Future<bool> _hasExistingEncryptedHiveData() async {
    final directory = await getApplicationDocumentsDirectory();
    if (!await directory.exists()) return false;

    await for (final entity in directory.list(followLinks: false)) {
      if (entity is! File) continue;
      if (!entity.path.toLowerCase().endsWith('.hive')) continue;
      if (await entity.length() > 0) return true;
    }
    return false;
  }

  Future<String?> getActiveProfileId() async {
    await _migrateLegacyAndroidEntries();
    return _secureStorage.read(key: _activeProfileTag);
  }

  Future<void> setActiveProfileId(String profileId) async {
    await _migrateLegacyAndroidEntries();
    await _secureStorage.write(key: _activeProfileTag, value: profileId);
  }
}
