import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/liquid_glass_support.dart';

void main() {
  tearDown(() => LiquidGlassSupport.debugIosMajorVersion = null);

  group('parseMajorVersion', () {
    test('reads the iOS format', () {
      expect(
        LiquidGlassSupport.parseMajorVersion('Version 26.0 (Build 23A343)'),
        26,
      );
      expect(
        LiquidGlassSupport.parseMajorVersion('Version 18.7.2 (Build 22H124)'),
        18,
      );
      expect(LiquidGlassSupport.parseMajorVersion('27.2'), 27);
    });

    test('gives null when there is no number', () {
      expect(LiquidGlassSupport.parseMajorVersion(''), isNull);
      expect(LiquidGlassSupport.parseMajorVersion('Version'), isNull);
    });
  });

  group('isSupported', () {
    test('is off on anything that is not iOS, such as this test host', () {
      expect(LiquidGlassSupport.isSupported, isFalse);
    });

    test('starts at iOS 26', () {
      for (final (version, expected) in [
        (15, false),
        (18, false),
        (25, false),
        (26, true),
        (27, true),
      ]) {
        LiquidGlassSupport.debugIosMajorVersion = version;
        expect(
          LiquidGlassSupport.isSupported,
          expected,
          reason: 'iOS $version',
        );
      }
    });
  });

  group('initialize', () {
    test('compiles nothing where there is no glass', () async {
      var calls = 0;
      Future<void> warmUp() async => calls++;

      await LiquidGlassSupport.initialize(warmUp: warmUp);
      LiquidGlassSupport.debugIosMajorVersion = 18;
      await LiquidGlassSupport.initialize(warmUp: warmUp);
      expect(calls, 0);

      LiquidGlassSupport.debugIosMajorVersion = 26;
      await LiquidGlassSupport.initialize(warmUp: warmUp);
      expect(calls, 1);
    });

    test('a failed warm-up does not keep the app from starting', () async {
      LiquidGlassSupport.debugIosMajorVersion = 26;
      await expectLater(
        LiquidGlassSupport.initialize(
          warmUp: () async => throw Exception('no shader'),
        ),
        completes,
      );
    });
  });
}
