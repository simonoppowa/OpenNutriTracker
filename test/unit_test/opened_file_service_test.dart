import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/opened_file_service.dart';

// #621: the Dart half of "Open with", and the parts of the Android half that
// no compiler checks.

const _channel = MethodChannel('com.opennutritracker/opened_file');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  void answerWith(Object? Function() answer) =>
      messenger.setMockMethodCallHandler(_channel, (call) async {
        expect(call.method, 'takeOpenedFile');
        return answer();
      });

  Future<void> announce() => messenger.handlePlatformMessage(
    _channel.name,
    const StandardMethodCodec().encodeMethodCall(
      const MethodCall('openedFileArrived'),
    ),
    (_) {},
  );

  tearDown(() => messenger.setMockMethodCallHandler(_channel, null));

  group('take', () {
    test('hands over the waiting file', () async {
      answerWith(
        () => {
          'name': 'backup.zip',
          'path': '/cache/opened1.tmp',
          'digest': 'abc',
          'problem': null,
        },
      );

      final file = await OpenedFileService.take();

      expect(file!.digest, 'abc');
      expect(file.name, 'backup.zip');
      expect(file.path, '/cache/opened1.tmp');
      expect(file.problem, isNull);
    });

    test('is null on an ordinary start', () async {
      answerWith(() => null);
      expect(await OpenedFileService.take(), isNull);
    });

    test('is null on a platform with no native side', () async {
      expect(await OpenedFileService.take(), isNull);
    });

    test('is null when the platform side fails', () async {
      answerWith(() => throw PlatformException(code: 'error'));
      expect(await OpenedFileService.take(), isNull);
    });

    test('keeps the reason a file could not be copied', () async {
      answerWith(() => {'problem': 'too_large'});
      expect(
        (await OpenedFileService.take())!.problem,
        OpenedFileProblem.tooLarge,
      );

      answerWith(() => {'problem': 'unreadable'});
      expect(
        (await OpenedFileService.take())!.problem,
        OpenedFileProblem.unreadable,
      );
    });

    test('a file without a path is unreadable, not usable', () async {
      answerWith(() => {'name': 'a.zip'});
      expect(
        (await OpenedFileService.take())!.problem,
        OpenedFileProblem.unreadable,
      );
    });
  });

  group('listen', () {
    test('a replaced listener that stops late keeps the new one', () async {
      final heard = <String>[];
      void first() => heard.add('first');
      void second() => heard.add('second');

      OpenedFileService.listen(first);
      OpenedFileService.listen(second);
      OpenedFileService.stopListening(first);
      await announce();
      expect(heard, ['second']);

      OpenedFileService.stopListening(second);
      await announce();
      expect(heard, ['second']);
    });
  });

  test('a repeat has the same contents or the same problem', () {
    const file = OpenedFile(path: '1', digest: 'a');
    expect(file.isRepeatedBy(const OpenedFile(path: '2', digest: 'a')), true);
    expect(file.isRepeatedBy(const OpenedFile(path: '2', digest: 'b')), false);

    const failed = OpenedFile(problem: OpenedFileProblem.unreadable);
    expect(failed.isRepeatedBy(failed), true);
    expect(failed.isRepeatedBy(file), false);
    expect(file.isRepeatedBy(failed), false);
    // Without a digest nothing is known, so nothing is dropped.
    const unknown = OpenedFile(path: '1');
    expect(unknown.isRepeatedBy(unknown), false);
  });

  // Building the real main screen needs every bloc of its four tabs, so its
  // side of the wiring is read instead.
  test('the main screen starts and stops the opened-file dialogs', () {
    final screen = File(
      'lib/core/presentation/main_screen.dart',
    ).readAsStringSync();
    expect(screen, contains('_openedFileDialogs.start();'));
    expect(screen, contains('_openedFileDialogs.stop();'));
  });

  test('deleting a copy twice, or a missing one, is harmless', () {
    final dir = Directory.systemTemp.createTempSync('opened_file');
    addTearDown(() => dir.deleteSync(recursive: true));
    final copy = File('${dir.path}/copy')..writeAsStringSync('x');
    final file = OpenedFile(path: copy.path);

    file.delete();
    expect(copy.existsSync(), isFalse);
    file.delete();
    const OpenedFile().delete();
  });

  group('the Android manifest', () {
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    final activity = RegExp(
      r'<activity\s+android:name="\.OpenFileActivity".*?</activity>',
      dotAll: true,
    ).firstMatch(manifest)!.group(0)!;
    final filters = RegExp(
      r'<intent-filter>.*?</intent-filter>',
      dotAll: true,
    ).allMatches(activity).map((m) => m.group(0)!).toList();

    final openFilters = filters.where((f) => f.contains('action.VIEW"'));

    List<String> values(String filter, String attribute) => RegExp(
      'android:$attribute="([^"]*)"',
    ).allMatches(filter).map((m) => m.group(1)!).toList();

    test('takes content:// only and no web links', () {
      expect(openFilters, hasLength(2));
      for (final filter in openFilters) {
        expect(values(filter, 'scheme'), ['content']);
      }
      for (final filter in filters) {
        expect(filter, isNot(contains('BROWSABLE')));
      }
    });

    // A share carries no address to match, so this filter has no scheme or
    // path; OpenFileActivity checks what comes in (#587).
    test('takes one shared text or JSON file, and nothing else', () {
      final others = filters.where((f) => !openFilters.contains(f));
      final share = others.single;
      expect(values(share, 'name'), [
        'android.intent.action.SEND',
        'android.intent.category.DEFAULT',
      ]);
      expect(values(share, 'mimeType'), ['text/plain', 'application/json']);
    });

    test('never registers for every file', () {
      final types = filters.expand((f) => values(f, 'mimeType'));
      expect(types.where((type) => type.contains('*')), isEmpty);
    });

    test('takes a generic type only with a matching ending', () {
      const generic = {'application/octet-stream', 'text/plain'};
      for (final filter in openFilters) {
        if (!values(filter, 'mimeType').any(generic.contains)) continue;
        final patterns = values(filter, 'pathPattern');
        expect(patterns, isNotEmpty);
        // Without a host Android ignores the path and takes every file.
        expect(values(filter, 'host'), ['*']);
        expect(
          patterns.where(
            (p) => !p.endsWith(r'.*\\.zip') && !p.endsWith(r'.*\\.json'),
          ),
          isEmpty,
        );
      }
    });

    test('MainActivity itself takes no files', () {
      final main = RegExp(
        r'<activity\s+android:name="\.MainActivity".*?</activity>',
        dotAll: true,
      ).firstMatch(manifest)!.group(0)!;
      expect(main, isNot(contains('android.intent.action.VIEW"')));
    });
  });
}
