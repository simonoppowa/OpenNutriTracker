import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:opennutritracker/core/utils/hive_box_recovery.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/hive_storage_integrity_exception.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.documentsPath);

  final String documentsPath;

  @override
  Future<String?> getApplicationDocumentsPath() async => documentsPath;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final key = List<int>.generate(32, (i) => i);
  final otherKey = List<int>.generate(32, (i) => 255 - i);
  late Directory hiveDir;
  late File profileBoxFile;

  // ProfileBox is the first box initHiveDB opens, so its failure is the one
  // the provider reports.
  Future<void> writeProfileBox(List<int> withKey) async {
    final box = await Hive.openBox<String>(
      HiveDBProvider.profileBoxName,
      encryptionCipher: HiveAesCipher(withKey),
      path: hiveDir.path,
    );
    for (var i = 0; i < 5; i++) {
      await box.put('k$i', 'value $i');
    }
    await box.close();
  }

  Future<HiveStorageIntegrityException> openFails(List<int> withKey) async {
    try {
      await HiveDBProvider().initHiveDB(Uint8List.fromList(withKey));
    } on HiveStorageIntegrityException catch (error) {
      return error;
    }
    fail('initHiveDB opened a damaged box');
  }

  setUp(() async {
    hiveDir = await Directory.systemTemp.createTemp('ont_torn_box_test_');
    PathProviderPlatform.instance = _FakePathProvider(hiveDir.path);
    profileBoxFile = File('${hiveDir.path}/profilebox.hive');
  });

  tearDown(() async {
    await Hive.close();
    await hiveDir.delete(recursive: true);
  });

  test('a box whose last write was lost is classified as damaged at the end '
      'and recovery keeps the entries before it', () async {
    await writeProfileBox(key);
    // A power cut after the length reached disk but the data did not: the
    // file keeps its size, its last bytes read as zeros.
    final length = await profileBoxFile.length();
    final raf = await profileBoxFile.open(mode: FileMode.append);
    await raf.setPosition(length - 20);
    await raf.writeFrom(List<int>.filled(20, 0));
    await raf.close();
    final damagedBytes = await profileBoxFile.readAsBytes();

    final error = await openFails(key);

    expect(error.code, 'hive_box_damaged_at_end');
    expect(error.recover, isNotNull);
    expect(error.damagedBoxes.single.name, 'profilebox');
    expect(error.damagedBoxes.single.keptEntries, 4);
    // Classifying must not touch the original file.
    expect(await profileBoxFile.readAsBytes(), damagedBytes);

    final result = await error.recover!();

    expect(result.boxNames, ['profilebox']);
    final copies = hiveDir
        .listSync()
        .whereType<Directory>()
        .where((dir) => dir.path.split('/').last.startsWith('damaged-'))
        .toList();
    expect(copies, hasLength(1));
    expect(result.backupDirectory, copies.single.path);
    expect(
      File('${copies.single.path}/profilebox.hive').readAsBytesSync(),
      damagedBytes,
    );

    final repaired = await Hive.openBox<String>(
      HiveDBProvider.profileBoxName,
      encryptionCipher: HiveAesCipher(key),
      path: hiveDir.path,
      crashRecovery: false,
    );
    expect(repaired.toMap(), {
      'k0': 'value 0',
      'k1': 'value 1',
      'k2': 'value 2',
      'k3': 'value 3',
    });
  });

  test('a box damaged in the middle can be repaired, and then opens without '
      'the damaged entry', () async {
    await writeProfileBox(key);
    final bytes = await profileBoxFile.readAsBytes();
    // Inside the second of five frames of equal length.
    bytes[bytes.length ~/ 5 + 14] ^= 1;
    await profileBoxFile.writeAsBytes(bytes);

    final error = await openFails(key);

    expect(error.code, 'hive_box_damaged');
    expect(error.damagedBoxes.single.keptEntries, 4);
    expect(await profileBoxFile.readAsBytes(), bytes);

    final result = await error.recover!();

    expect(
      File('${result.backupDirectory}/profilebox.hive').readAsBytesSync(),
      bytes,
    );
    final repaired = await Hive.openBox<String>(
      HiveDBProvider.profileBoxName,
      encryptionCipher: HiveAesCipher(key),
      path: hiveDir.path,
      crashRecovery: false,
    );
    expect(repaired.keys, ['k0', 'k2', 'k3', 'k4']);
  });

  for (final leftover in [
    List.filled(30, 0xff),
    [0, 0, 0, 0x80, 1, 2, 3, 4, 5],
  ]) {
    test('leftover bytes that read as a length above 2 GB are cut off '
        '(${leftover.length} bytes)', () async {
      await writeProfileBox(key);
      final intact = await profileBoxFile.readAsBytes();
      await profileBoxFile.writeAsBytes([...intact, ...leftover]);

      final error = await openFails(key);

      expect(error.code, 'hive_box_damaged_at_end');
      expect(error.damagedBoxes.single.keptEntries, 5);
      await error.recover!();
      expect(await profileBoxFile.readAsBytes(), intact);
    });
  }

  for (final name in HiveDBProvider.downloadedBoxNames) {
    test('an unreadable $name no longer keeps the app from opening once the '
        'user has it cleared', () async {
      // Proves the key, as the diary of any user does.
      final diary = await Hive.openBox<String>(
        HiveDBProvider.intakeBoxName,
        encryptionCipher: HiveAesCipher(key),
        path: hiveDir.path,
      );
      await diary.put('k', 'lunch');
      await diary.close();
      final cache = File('${hiveDir.path}/${name.toLowerCase()}.hive');
      final bytes = List.filled(500, 0);
      await cache.writeAsBytes(bytes);

      // Trying again changes nothing, and nothing happens without the user.
      for (var i = 0; i < 2; i++) {
        final error = await openFails(key);
        expect(error.code, 'hive_box_damaged');
        expect(error.damagedBoxes.single.repair, HiveBoxRepair.reset);
        expect(await cache.readAsBytes(), bytes);
        await Hive.close();
      }

      await (await openFails(key)).recover!();
      await Hive.close();
      await HiveDBProvider().initHiveDB(Uint8List.fromList(key));
    });
  }

  test('an unreadable box with data of the user is never offered to be '
      'emptied', () async {
    await writeProfileBox(key);
    final recipes = File('${hiveDir.path}/recipebox.hive');
    await recipes.writeAsBytes(List.filled(500, 0));
    // ProfileBox would not decode as profiles; only its key matters here.
    await profileBoxFile.rename('${hiveDir.path}/intakebox.hive');

    final error = await openFails(key);

    expect(error.code, 'hive_wrong_key_or_corrupted');
    expect(error.recover, isNull);
    expect(await recipes.readAsBytes(), List.filled(500, 0));
  });

  test('a box opened with the wrong key keeps the wrong-key code, offers no '
      'recovery and is left unchanged', () async {
    await writeProfileBox(otherKey);
    final bytes = await profileBoxFile.readAsBytes();

    final error = await openFails(key);

    expect(error.code, 'hive_wrong_key_or_corrupted');
    expect(error.recover, isNull);
    expect(await profileBoxFile.readAsBytes(), bytes);
    expect(
      hiveDir.listSync().whereType<Directory>().where(
        (dir) => dir.path.split('/').last.startsWith('damaged-'),
      ),
      isEmpty,
    );
  });
}
