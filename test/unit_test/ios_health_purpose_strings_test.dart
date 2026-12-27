import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Pins the HealthKit purpose strings in `ios/Runner/Info.plist` (#956).
///
/// Nothing in CI catches a missing purpose string. `ios-build` runs with
/// `--no-codesign` and never uploads, `ios-package` only signs, and the first
/// thing that inspects the bundle is Apple's `altool` at the moment it
/// rejects the upload — which is how 2.1.0's first release attempt failed,
/// after every other job had passed.
///
/// **`NSHealthUpdateUsageDescription` is required whether or not the app
/// writes to Health.** Apple's check is static: the `health` plugin links
/// HealthKit's write APIs. Since #1639 the app does write one thing, body
/// weight, and only for a user who switched that on.
void main() {
  final infoPlist = File('ios/Runner/Info.plist').readAsStringSync();

  String? valueFor(String key) => RegExp(
        '<key>$key</key>\\s*<string>(.*?)</string>',
        dotAll: true,
      ).firstMatch(infoPlist)?.group(1);

  group('HealthKit purpose strings', () {
    test('the read string is present and says what is read', () {
      final share = valueFor('NSHealthShareUsageDescription');
      expect(share, isNotNull);
      expect(share, contains('workouts'));
    });

    // The one that was missing. Apple rejects the upload without it, and the
    // rejection arrives only after a full build, sign and package cycle.
    test('the write string is present', () {
      expect(
        valueFor('NSHealthUpdateUsageDescription'),
        isNotNull,
        reason: 'altool rejects the build with error 90683 without this key',
      );
    });

    test('the write string names weight, and that it is a choice', () {
      final update = valueFor('NSHealthUpdateUsageDescription')!;
      expect(update, contains('weight'));
      expect(update, contains('only if you turn on'));
    });

    test('neither string still says that nothing is written', () {
      for (final key in [
        'NSHealthShareUsageDescription',
        'NSHealthUpdateUsageDescription',
      ]) {
        final text = valueFor(key)!.toLowerCase();
        expect(text, isNot(contains('nothing is written')), reason: key);
        expect(text, isNot(contains('does not write')), reason: key);
      }
    });
  });
}
