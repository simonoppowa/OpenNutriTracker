import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:opennutritracker/core/data/dbo/profile_dbo.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';

/// The check behind every use of an older copy of the Hive key (#809): a key
/// passes only if it opens all of the database, and trying it changes nothing.
void main() {
  final right = Uint8List.fromList(List.generate(32, (i) => i));
  final wrong = Uint8List.fromList(List.generate(32, (i) => 99 - i));
  late Directory docs;

  Future<void> writeBox(String name, Uint8List key, [Object? value]) async {
    final box = await Hive.openBox<dynamic>(
      name,
      path: docs.path,
      encryptionCipher: HiveAesCipher(key),
    );
    if (value != null) await box.put('k', value);
    await box.close();
  }

  Future<bool> opens(Uint8List key) =>
      HiveDBProvider.opensExistingBoxes(key, docs);

  setUp(() async => docs = await Directory.systemTemp.createTemp('ont-key-'));
  tearDown(() => docs.delete(recursive: true));

  test('accepts the key of the database and refuses another one, leaving '
      'every file as it was', () async {
    await writeBox('ConfigBox', right, 'v');
    await writeBox('IntakeBox_abc', right, 'v');
    Map<String, List<int>> files() => {
      for (final file in docs.listSync().whereType<File>())
        file.path: file.readAsBytesSync(),
    };
    final before = files();

    expect(await opens(wrong), isFalse);
    expect(await opens(right), isTrue);

    expect(files(), before);
  });

  test('reads boxes that hold app objects', () async {
    await opens(right); // registers the adapters
    await writeBox(
      'ProfileBox',
      right,
      ProfileDBO(id: 'id', name: 'n', createdAt: DateTime(2026), boxSuffix: ''),
    );

    expect(await opens(right), isTrue);
    expect(await opens(wrong), isFalse);
  });

  test('refuses a key that opens only some of the boxes', () async {
    await writeBox('ConfigBox', right, 'v');
    await writeBox('IntakeBox', wrong, 'v');

    expect(await opens(right), isFalse);
    expect(await opens(wrong), isFalse);
  });

  test('refuses any key when there is nothing to try it on', () async {
    expect(await opens(right), isFalse);
    await writeBox('ConfigBox', right);
    expect(await opens(right), isFalse, reason: 'an empty box proves nothing');
  });

  test('ignores files that are not boxes of the app', () async {
    await writeBox('ConfigBox', right, 'v');
    File('${docs.path}/other.hive').writeAsStringSync('not ours');

    expect(await opens(right), isTrue);
  });
}
