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
          'source': 'content://files/1',
          'name': 'backup.zip',
          'path': '/cache/opened1.tmp',
          'problem': null,
        },
      );

      final file = await OpenedFileService.take();

      expect(file!.source, 'content://files/1');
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
      answerWith(() => {'source': 'content://a', 'problem': 'too_large'});
      expect(
        (await OpenedFileService.take())!.problem,
        OpenedFileProblem.tooLarge,
      );

      answerWith(() => {'source': 'content://a', 'problem': 'unreadable'});
      expect(
        (await OpenedFileService.take())!.problem,
        OpenedFileProblem.unreadable,
      );
    });

    test('a file without a path is unreadable, not usable', () async {
      answerWith(() => {'source': 'content://a', 'name': 'a.zip'});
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

  test('deleting a copy twice, or a missing one, is harmless', () {
    final dir = Directory.systemTemp.createTempSync('opened_file');
    addTearDown(() => dir.deleteSync(recursive: true));
    final copy = File('${dir.path}/copy')..writeAsStringSync('x');
    final file = OpenedFile(source: 's', path: copy.path);

    file.delete();
    expect(copy.existsSync(), isFalse);
    file.delete();
    const OpenedFile(source: 's').delete();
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

    List<String> values(String filter, String attribute) => RegExp(
      'android:$attribute="([^"]*)"',
    ).allMatches(filter).map((m) => m.group(1)!).toList();

    test('takes content:// only and no web links', () {
      expect(filters, hasLength(2));
      for (final filter in filters) {
        expect(values(filter, 'scheme'), ['content']);
        expect(filter, isNot(contains('BROWSABLE')));
      }
    });

    test('never registers for every file', () {
      final types = filters.expand((f) => values(f, 'mimeType'));
      expect(types.where((type) => type.contains('*')), isEmpty);
    });

    test('takes a generic type only with a matching ending', () {
      const generic = {'application/octet-stream', 'text/plain'};
      for (final filter in filters) {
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
