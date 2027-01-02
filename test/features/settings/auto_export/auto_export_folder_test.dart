import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/settings/data/auto_export_folder.dart';
import 'package:opennutritracker/features/settings/domain/entity/auto_export_settings_entity.dart';

void main() {
  const channel = MethodChannel('com.opennutritracker/auto_export');
  const folder = PlatformAutoExportFolder();

  void never(WidgetTester tester) {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) => Completer().future);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }

  // A cloud app may never answer. The export waits for it with the page on
  // "Exporting…" and every later export behind it.
  testWidgets('a folder app that never answers is a failure', (tester) async {
    never(tester);
    Object? error;
    unawaited(
      folder
          .list('sync', {'a.zip'})
          .then<void>((_) {}, onError: (Object e) => error = e),
    );
    await tester.pump(const Duration(seconds: 90));
    expect(error, isNull);
    await tester.pump(const Duration(minutes: 1));
    expect(
      error,
      isA<AutoExportFolderException>().having(
        (e) => e.error,
        'error',
        AutoExportError.writeFailed,
      ),
    );
  });

  testWidgets('the user may take their time to pick a folder', (tester) async {
    never(tester);
    var done = false;
    unawaited(folder.pick().whenComplete(() => done = true));
    await tester.pump(const Duration(hours: 1));
    expect(done, isFalse);
  });

  group('leaving the app during an export', () {
    final calls = <String>[];
    Object? failure;

    setUp(() {
      calls.clear();
      failure = null;
    });

    void record(WidgetTester tester) {
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (failure case final failure?) throw failure;
        return call.method == 'name' ? 'Renamed' : null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    }

    Future<void> work() async => calls.add('work');

    testWidgets('iOS is asked for time, and told when it is over', (
      tester,
    ) async {
      record(tester);
      await folder.keepRunning(work);
      expect(calls, ['keepRunning', 'work', 'stopRunning']);

      calls.clear();
      await expectLater(
        folder.keepRunning(() async => throw StateError('no')),
        throwsStateError,
      );
      expect(calls, ['keepRunning', 'stopRunning']);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('an export runs even if iOS refuses the time', (tester) async {
      record(tester);
      failure = PlatformException(code: 'x');
      await folder.keepRunning(work);
      expect(calls, ['keepRunning', 'work', 'stopRunning']);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('iOS names a folder that was renamed', (tester) async {
      record(tester);
      expect(await folder.currentName('id'), 'Renamed');
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    // Its channel has neither method.
    testWidgets('Android is asked for nothing', (tester) async {
      record(tester);
      await folder.keepRunning(work);
      expect(await folder.currentName('id'), isNull);
      expect(calls, ['work']);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  });
}
