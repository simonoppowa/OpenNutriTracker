import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/settings/data/auto_export_folder.dart';
import 'package:opennutritracker/features/settings/domain/auto_export_file_writer.dart';
import 'package:opennutritracker/features/settings/domain/entity/auto_export_settings_entity.dart';

import 'fake_auto_export_folder.dart';

final _first = Uint8List.fromList([1, 1, 1]);
final _second = Uint8List.fromList([2, 2, 2]);
final _foreign = Uint8List.fromList([9]);

void main() {
  late FakeAutoExportFolder folder;
  late AutoExportFileWriter writer;

  setUp(() {
    folder = FakeAutoExportFolder()
      ..folders['f'] = {'holiday.zip': _foreign, 'other.zip.part': _foreign};
    writer = AutoExportFileWriter(folder);
  });

  Map<String, Uint8List> files() => folder.folders['f']!;

  Matcher holdsOnly(Uint8List content) => equals({
    'holiday.zip': _foreign,
    'other.zip.part': _foreign,
    'a.zip': content,
  });

  test(
    'creates the file, then replaces it, and touches nothing else',
    () async {
      await writer.replace('f', 'a.zip', _first);
      expect(files(), holdsOnly(_first));
      await writer.replace('f', 'a.zip', _second);
      expect(files(), holdsOnly(_second));
    },
  );

  test('a full storage keeps the last good file and leaves no part', () async {
    await writer.replace('f', 'a.zip', _first);
    folder.failures['create'] = AutoExportError.storageFull;
    await expectLater(
      writer.replace('f', 'a.zip', _second),
      throwsA(
        isA<AutoExportFolderException>().having(
          (e) => e.error,
          'error',
          AutoExportError.storageFull,
        ),
      ),
    );
    expect(files(), holdsOnly(_first));
  });

  test(
    'puts the last file back when the new one cannot take its place',
    () async {
      await writer.replace('f', 'a.zip', _first);
      folder.failures['rename a.zip.part'] = AutoExportError.writeFailed;
      await expectLater(
        writer.replace('f', 'a.zip', _second),
        throwsA(isA<AutoExportFolderException>()),
      );
      expect(files(), holdsOnly(_first));
    },
  );

  // The app waits two minutes for a step; iOS may suspend it for longer.
  test('a rename that is done after the app gave up on it leaves a file under '
      'the real name', () async {
    await writer.replace('f', 'a.zip', _first);
    folder.doneTooLate.add('rename a.zip a.zip.old');
    await expectLater(
      writer.replace('f', 'a.zip', _second),
      throwsA(isA<AutoExportFolderException>()),
    );
    expect(files(), holdsOnly(_first));

    folder.doneTooLate
      ..clear()
      ..add('rename a.zip.part a.zip');
    await expectLater(
      writer.replace('f', 'a.zip', _second),
      throwsA(isA<AutoExportFolderException>()),
    );
    expect(files()['a.zip'], _second);
  });

  test('killed after any step: never a broken file, and the next export '
      'recovers', () async {
    // list, create, rename, rename, delete.
    for (var steps = 0; steps <= 5; steps++) {
      files().removeWhere((name, _) => name.startsWith('a.zip'));
      await writer.replace('f', 'a.zip', _first);

      folder.stepsUntilKilled = steps;
      try {
        await writer.replace('f', 'a.zip', _second);
      } catch (_) {
        // Killed.
      }
      folder.stepsUntilKilled = null;

      final current = files()['a.zip'] ?? files()['a.zip.old'];
      expect(
        current,
        anyOf(equals(_first), equals(_second)),
        reason: 'after $steps steps',
      );

      // A failing next export must not lose it either.
      folder.failures['create'] = AutoExportError.storageFull;
      await expectLater(
        writer.replace('f', 'a.zip', _second),
        throwsA(isA<AutoExportFolderException>()),
      );
      folder.failures.clear();
      expect(files(), holdsOnly(current!), reason: 'after $steps steps');

      await writer.replace('f', 'a.zip', _second);
      expect(files(), holdsOnly(_second), reason: 'after $steps steps');
    }
  });

  group('PlatformAutoExportFolder', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('com.opennutritracker/auto_export');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const folder = PlatformAutoExportFolder();

    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('maps the codes of the platform side, unknown ones too', () async {
      for (final (code, error) in [
        ('access_lost', AutoExportError.accessLost),
        ('folder_missing', AutoExportError.folderMissing),
        ('storage_full', AutoExportError.storageFull),
        ('unsupported_folder', AutoExportError.unsupportedFolder),
        ('write_failed', AutoExportError.writeFailed),
        ('something_new', AutoExportError.writeFailed),
      ]) {
        messenger.setMockMethodCallHandler(
          channel,
          (_) async => throw PlatformException(code: code),
        );
        await expectLater(
          folder.delete('f', 'a'),
          throwsA(
            isA<AutoExportFolderException>().having(
              (e) => e.error,
              'error',
              error,
            ),
          ),
        );
      }
    });

    test('a cancelled picker is no folder', () async {
      messenger.setMockMethodCallHandler(channel, (_) async => null);
      expect(await folder.pick(), isNull);
    });

    test('a platform without the channel fails cleanly', () async {
      await expectLater(
        folder.list('f', {'a'}),
        throwsA(isA<AutoExportFolderException>()),
      );
    });
  });
}
