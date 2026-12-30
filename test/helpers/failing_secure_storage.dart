import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Secure storage over [store] whose reads fail the way the platform's do:
/// with a [PlatformException].
///
/// Every write and delete is recorded, so a test can say that a failed read
/// left the stored key alone.
class FailingSecureStorage implements FlutterSecureStorage {
  FailingSecureStorage(Map<String, String> stored, {this.failingReads = 0})
    : store = {...stored};

  final Map<String, String> store;

  /// How many more reads throw. Negative: all of them.
  int failingReads;

  /// Only reads of this key fail, or of any key when null.
  String? failingKey;

  /// Holds every read open until completed.
  Completer<void>? gate;

  /// Holds every write open until completed.
  Completer<void>? writeGate;

  final changes = <String>[];

  /// Put in the exception, to check that none of it is logged.
  static const errorText = 'keystore error naming sk-test';

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    await gate?.future;
    if (failingReads != 0 && (failingKey == null || failingKey == key)) {
      if (failingReads > 0) failingReads--;
      throw PlatformException(code: 'read failed', message: errorText);
    }
    return store[key];
  }

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    await writeGate?.future;
    changes.add('write $key');
    value == null ? store.remove(key) : store[key] = value;
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    changes.add('delete $key');
    store.remove(key);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A key for Anthropic, agreed to and switched on.
const storedAnthropicKey = {
  'AiApiKeyTag.anthropic': 'sk-test',
  'AiAssistEnabledTag': 'true',
  'AiTermsAcceptedTag': 'true',
};
