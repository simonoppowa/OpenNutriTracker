import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/app_settings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const device = MethodChannel('com.opennutritracker/device');
  const launcher = MethodChannel('plugins.flutter.io/url_launcher');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];

  void answerWith(MethodChannel channel, Object? Function() answer) =>
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return answer();
      });

  setUp(calls.clear);
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(device, null);
    messenger.setMockMethodCallHandler(launcher, null);
  });

  group('on Android', () {
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.android);

    for (final opened in [true, false]) {
      test('MainActivity is asked, and its $opened is passed on', () async {
        answerWith(device, () => opened);

        expect(await openAppSettings(), opened);
        expect(calls.single.method, 'openAppSettings');
      });
    }

    test('no answer counts as not opened', () async {
      answerWith(device, () => null);
      expect(await openAppSettings(), isFalse);
    });

    test('a platform error counts as not opened', () async {
      answerWith(device, () => throw PlatformException(code: 'error'));
      expect(await openAppSettings(), isFalse);
    });

    test('a missing handler counts as not opened', () async {
      expect(await openAppSettings(), isFalse);
    });
  });

  group('on iOS', () {
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.iOS);

    test('the settings link is opened', () async {
      answerWith(launcher, () => true);

      expect(await openAppSettings(), isTrue);
      expect((calls.single.arguments as Map)['url'], 'app-settings:');
    });

    test('a refused link counts as not opened', () async {
      answerWith(launcher, () => false);
      expect(await openAppSettings(), isFalse);
    });

    test('a missing plugin counts as not opened', () async {
      expect(await openAppSettings(), isFalse);
    });
  });
}
