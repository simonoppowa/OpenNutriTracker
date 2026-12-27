import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:health/health.dart';
import 'package:opennutritracker/core/data/data_source/health/health_package_service.dart';
import 'package:opennutritracker/core/data/data_source/health/health_weight_store.dart';

import '../helpers/fake_health_plugin.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.opennutritracker/health_connect');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final time = DateTime(2026, 10, 14, 7, 30, 12, 345);

  late FakeHealthPlugin health;

  HealthPackageWeightStore store([
    HealthTargetPlatform platform = HealthTargetPlatform.ios,
  ]) => HealthPackageWeightStore(health: health, platform: platform);

  setUp(() => health = FakeHealthPlugin());
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('put replaces what this app has at that time', () async {
    await store().put(time, 80);
    await store().put(time, 81);

    expect(health.records, [(time: time, weightKg: 81.0)]);
    expect(health.units, {HealthDataUnit.KILOGRAM});
  });

  test('remove leaves records a second away alone', () async {
    final later = time.add(const Duration(seconds: 1));
    await store().put(time, 80);
    await store().put(later, 70);

    await store().remove(time);

    expect(health.records, [(time: later, weightKg: 70.0)]);
  });

  test('removing nothing is not an error', () async {
    await store().remove(time);
    expect(health.records, isEmpty);
  });

  test('a refusal the plugin only answers with false is an error', () async {
    health.refuses = true;

    await expectLater(store().put(time, 80), throwsStateError);
    await expectLater(store().remove(time), throwsStateError);
  });

  test('is not available on other platforms', () async {
    expect(await store(HealthTargetPlatform.unsupported).isAvailable(), false);
    expect(await store().isAvailable(), true);
    health.available = false;
    expect(await store().isAvailable(), false);
  });

  test('iOS: a sheet that was shown but refused is not access', () async {
    health.grantsRequest = false;
    expect(await store().requestPermission(), isFalse);
    health.grantsRequest = true;
    expect(await store().requestPermission(), isTrue);
  });

  test('iOS: an unknown answer counts as no access', () async {
    health.permitted = null;
    expect(await store().hasPermission(), isFalse);
  });

  test('Android: access is asked from the app, not the plugin', () async {
    // The plugin's own check can take the process down.
    final asked = <String>[];
    bool? answer = true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      asked.add(call.method);
      return answer;
    });
    health.permitted = false;
    final android = store(HealthTargetPlatform.android);

    expect(await android.hasPermission(), isTrue);
    answer = false;
    expect(await android.hasPermission(), isFalse);
    answer = null;
    expect(await android.hasPermission(), isFalse);
    expect(asked, everyElement('hasWeightWritePermission'));
  });
}
