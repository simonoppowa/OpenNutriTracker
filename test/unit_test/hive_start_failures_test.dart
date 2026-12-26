import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/hive_storage_integrity_exception.dart';
import 'package:opennutritracker/core/utils/secure_app_storage_provider.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

/// The ways a start can end on the recovery screen (#1628), on real encrypted
/// box files. What they share: the app never changes the damaged `.hive` file,
/// so what was readable in it before the start is readable after it. (Hive
/// does delete a `.hivec` left next to it by an interrupted compaction.)
class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.documentsPath);

  final String documentsPath;

  @override
  Future<String?> getApplicationDocumentsPath() async => documentsPath;
}

/// Adds [count] records to a box from an isolate of its own, the way a second
/// Flutter engine in the same app process does. Waits for [go] in between, so
/// both sides have the box open before either of them writes.
Future<void> _writeFromSecondIsolate(
  (String path, List<int> key, int count, SendPort opened) args,
) async {
  final (path, key, count, opened) = args;
  final box = await Hive.openBox<String>(
    'IntakeBox',
    encryptionCipher: HiveAesCipher(key),
    path: path,
    crashRecovery: false,
  );
  final go = ReceivePort();
  opened.send(go.sendPort);
  await go.first;
  for (var i = 0; i < count; i++) {
    await box.put('second$i', 'from the second engine $i');
  }
  // Not closed: that would delete the lock file the first engine closes later.
  await box.flush();
  opened.send('done');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final key = List<int>.generate(32, (i) => i);
  final otherKey = List<int>.generate(32, (i) => 255 - i);
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('ont_start_failures_test_');
    PathProviderPlatform.instance = _FakePathProvider(dir.path);
    FlutterSecureStorage.setMockInitialValues({});
  });

  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  File boxFile(String name) => File('${dir.path}/${name.toLowerCase()}.hive');

  Future<Uint8List> writeBox(String name, {List<int>? withKey}) async {
    final box = await Hive.openBox<String>(
      name,
      encryptionCipher: HiveAesCipher(withKey ?? key),
      path: dir.path,
    );
    for (var i = 0; i < 5; i++) {
      await box.put('k$i', 'value $i');
    }
    await box.close();
    return boxFile(name).readAsBytes();
  }

  Future<HiveStorageIntegrityException> startFails() async {
    try {
      await HiveDBProvider().initHiveDB(Uint8List.fromList(key));
    } on HiveStorageIntegrityException catch (error) {
      return error;
    }
    fail('the damaged box opened');
  }

  test('a key that is gone from secure storage stops the start and creates '
      'no new one', () async {
    final before = await writeBox('IntakeBox');

    await expectLater(
      SecureAppStorageProvider().getHiveEncryptionKey(),
      throwsA(
        isA<HiveStorageIntegrityException>().having(
          (e) => e.code,
          'code',
          'hive_encryption_key_missing_with_existing_data',
        ),
      ),
    );

    expect(await SecureAppStorageProvider.secureAppStorage.readAll(), isEmpty);
    expect(await boxFile('IntakeBox').readAsBytes(), before);
  });

  test('files that came with another key (a restored phone backup) are left '
      'as they were', () async {
    final before = await writeBox(
      HiveDBProvider.profileBoxName,
      withKey: otherKey,
    );

    expect((await startFails()).code, 'hive_wrong_key_or_corrupted');
    expect(await boxFile('ProfileBox').readAsBytes(), before);
  });

  test('one box damaged in the middle stops the start although every other '
      'box is intact, and again on Retry', () async {
    final bytes = await writeBox(HiveDBProvider.cachedOffMealTimestampsBoxName);
    bytes[bytes.length ~/ 5 + 14] ^= 1;
    final file = boxFile(HiveDBProvider.cachedOffMealTimestampsBoxName);
    await file.writeAsBytes(bytes);

    for (var start = 0; start < 3; start++) {
      expect((await startFails()).code, 'hive_wrong_key_or_corrupted');
    }
    expect(await file.readAsBytes(), bytes);
  });

  test('a box whose last write was lost to a power cut does not open and is '
      'left as it was', () async {
    final bytes = await writeBox(HiveDBProvider.recipeBoxName);
    bytes.fillRange(bytes.length - 20, bytes.length, 0);
    final file = boxFile(HiveDBProvider.recipeBoxName);
    await file.writeAsBytes(bytes);

    // The code differs once a box damaged at its end can be repaired.
    await startFails();
    expect(await file.readAsBytes(), bytes);
  });

  test('stray bytes after the last record leave a box that does not '
      'open', () async {
    final bytes = await writeBox(HiveDBProvider.recipeBoxName);
    // What a write that failed halfway, on a full disk, can leave behind:
    // Hive then goes back to the old end but does not cut the file.
    final file = boxFile(HiveDBProvider.recipeBoxName);
    final damaged = Uint8List.fromList([...bytes, ...List.filled(90, 0xAB)]);
    await file.writeAsBytes(damaged);

    // The code differs once a box damaged at its end can be repaired.
    await startFails();
    expect(await file.readAsBytes(), damaged);
  });

  test('a second Flutter engine in the same process gets past the lock of '
      'Hive and damages the box', () async {
    // POSIX file locks belong to the process, so they do not keep a second
    // isolate out. Each keeps its own idea of where the file ends.
    final messages = ReceivePort();
    final events = messages.asBroadcastStream();
    final first = await Hive.openBox<String>(
      'IntakeBox',
      encryptionCipher: HiveAesCipher(key),
      path: dir.path,
      crashRecovery: false,
    );
    await Isolate.spawn(_writeFromSecondIsolate, (
      dir.path,
      key,
      20,
      messages.sendPort,
    ));
    final go = await events.first as SendPort;
    final done = events.first;
    go.send(null);
    await done;
    for (var i = 0; i < 5; i++) {
      await first.put('first$i', 'from the first engine, a longer text $i');
    }
    await first.close();
    messages.close();

    await expectLater(
      Hive.openBox<String>(
        'IntakeBox',
        encryptionCipher: HiveAesCipher(key),
        path: dir.path,
        crashRecovery: false,
      ),
      throwsA(isA<HiveError>()),
    );
  });
}
