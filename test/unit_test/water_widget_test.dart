import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Locale;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/water_entry_request_service.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_snapshot.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_writer.dart';
import 'package:opennutritracker/core/utils/widget/water_widget_snapshot.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// #532: what the Android water widget is given to show.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('home_widget');
  const snapshotKey = WaterWidgetSnapshot.storageKey;
  const labelsKey = WaterWidgetSnapshot.labelsStorageKey;
  final english = lookupS(const Locale('en'));
  final german = lookupS(const Locale('de'));

  late Map<String, Object?> stored;
  late List<Object?> updated;
  String? failOn;

  WaterWidgetSnapshot snapshot({
    int intakeMl = 750,
    int goalMl = 2000,
    int offsetMinutes = 0,
    bool usesFluidOunces = false,
  }) => WaterWidgetSnapshot.fromHome(
    intakeMl: intakeMl,
    goalMl: goalMl,
    offsetMinutes: offsetMinutes,
    logicalDay: DateTime(2026, 9, 23),
    usesFluidOunces: usesFluidOunces,
  );

  Map<String, Object?> json(WaterWidgetSnapshot water, S s) =>
      jsonDecode(water.encode(s)) as Map<String, Object?>;

  HomeWidgetCalorieStore newStore() =>
      HomeWidgetCalorieStore(bundleId: () async => 'app');

  setUp(() {
    stored = {};
    updated = [];
    failOn = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          final args = call.arguments as Map<Object?, Object?>?;
          switch (call.method) {
            case 'saveWidgetData':
              final id = args!['id'] as String;
              if (id == failOn) throw PlatformException(code: 'write-failed');
              args['data'] == null
                  ? stored.remove(id)
                  : stored[id] = args['data'];
            case 'getWidgetData':
              return stored[args!['id']];
            case 'updateWidget':
              updated.add(args!['qualifiedAndroidName']);
          }
          return true;
        });
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  group('the stored value', () {
    test('holds the figures and the texts for today and for an empty day', () {
      expect(json(snapshot(), english), {
        'day': '2026-09-23',
        'offsetMinutes': 0,
        'ml': 750,
        'goalMl': 2000,
        'flOz': false,
        'texts': {
          'amount': '750 ml',
          'goal': 'of 2000 ml',
          'accessibility': 'Water: 750 ml of 2000 ml',
        },
        'nextDayTexts': {
          'amount': '0 ml',
          'goal': 'of 2000 ml',
          'accessibility': 'Water: 0 ml of 2000 ml',
        },
      });
    });

    test('is written in fluid ounces, rounded as on Home', () {
      final value = json(snapshot(usesFluidOunces: true), english);

      expect(value['ml'], 750, reason: 'the bar still measures millilitres');
      expect(value['texts'], {
        'amount': '25 fl.oz',
        'goal': 'of 68 fl.oz',
        'accessibility': 'Water: 25 fl.oz of 68 fl.oz',
      });
      expect((value['nextDayTexts'] as Map)['amount'], '0 fl.oz');
    });

    test('names no goal when there is none', () {
      for (final goal in [0, -5]) {
        final value = json(snapshot(goalMl: goal), english);
        expect(value['goalMl'], 0);
        expect(value['texts'], {
          'amount': '750 ml',
          'goal': '',
          'accessibility': 'Water: 750 ml',
        });
      }
    });

    test('never carries a negative amount or an impossible boundary', () {
      final value = json(snapshot(intakeMl: -1, offsetMinutes: 1440), english);
      expect(value['ml'], 0);
      expect(value['offsetMinutes'], 0);
    });

    test('reads back, and anything else reads as nothing stored', () {
      final water = snapshot(offsetMinutes: 240, usesFluidOunces: true);
      expect(
        WaterWidgetSnapshot.decode(water.encode(german))!.encode(english),
        water.encode(english),
      );
      for (final broken in [
        null,
        '',
        '{',
        '[]',
        '{}',
        '{"day":"2026-09-23"}',
        '{"day":1,"offsetMinutes":0,"ml":1,"goalMl":1,"flOz":false}',
      ]) {
        expect(WaterWidgetSnapshot.decode(broken), isNull, reason: '$broken');
      }
    });
  });

  group('the store', () {
    test('writes the water and asks only its widget to redraw', () async {
      await newStore().writeWater(snapshot(), english);

      expect(stored, {
        labelsKey: jsonEncode({'title': 'Water', 'openApp': 'Open the app'}),
        snapshotKey: snapshot().encode(english),
      });
      expect(updated, [WaterWidgetSnapshot.androidWidgetQualifiedName]);
    });

    test('a clear removes the water and keeps the translated labels', () async {
      final store = newStore();
      await store.writeWater(snapshot(), german);
      updated.clear();

      await store.clear();

      expect(stored, {labelsKey: WaterWidgetSnapshot.encodeLabels(german)});
      expect(updated.last, WaterWidgetSnapshot.androidWidgetQualifiedName);
    });

    test('a calorie clear that fails still removes the water', () async {
      final store = newStore();
      await store.writeWater(snapshot(), english);
      failOn = CalorieWidgetSnapshot.storageKey;

      await expectLater(store.clear(), throwsA(isA<PlatformException>()));

      expect(stored.keys, isNot(contains(snapshotKey)));
    });

    test('water read before a clear is not written after it', () async {
      // A profile switch or a wipe while Home still reads the old profile.
      final store = newStore();
      final readAt = store.generation;
      await store.clear();

      await store.writeWater(snapshot(), english, generation: readAt);
      expect(stored, isEmpty);

      await store.writeWater(snapshot(), english, generation: store.generation);
      expect(stored, contains(snapshotKey));
    });

    test('a language change rewrites the texts around the figures', () async {
      final store = newStore();
      await store.writeWater(snapshot(usesFluidOunces: true), english);

      await store.relabel(german);

      expect(
        stored[snapshotKey],
        snapshot(usesFluidOunces: true).encode(german),
      );
      expect(stored[labelsKey], WaterWidgetSnapshot.encodeLabels(german));
    });

    test('a language change with nothing or rubbish stored writes no '
        'figures', () async {
      final store = newStore();
      await store.relabel(german);
      expect(stored.keys, isNot(contains(snapshotKey)));

      stored[snapshotKey] = 'rubbish';
      await store.relabel(german);
      expect(stored[snapshotKey], 'rubbish');
    });

    test('stores no water on iOS, where no widget reads it', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final store = newStore();

      await store.writeWater(snapshot(), english);
      await store.relabel(german);
      await store.clear();

      expect(stored.keys.where((key) => key.contains('water')), isEmpty);
      expect(
        updated,
        isNot(contains(WaterWidgetSnapshot.androidWidgetQualifiedName)),
      );
    });
  });

  group('a tap on the widget', () {
    const entry = MethodChannel('com.opennutritracker/water_entry');
    void answer(Future<Object?> Function(MethodCall call)? handler) =>
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(entry, handler);
    tearDown(() => answer(null));

    test('is read from the platform', () async {
      answer((call) async => call.method == 'consumePendingRequest');
      expect(await WaterEntryRequestService.consumePendingRequest(), isTrue);
    });

    test('is a no when the platform fails or has no such channel', () async {
      expect(await WaterEntryRequestService.consumePendingRequest(), isFalse);
      answer((_) async => null);
      expect(await WaterEntryRequestService.consumePendingRequest(), isFalse);
      answer((_) async => throw PlatformException(code: 'x'));
      expect(await WaterEntryRequestService.consumePendingRequest(), isFalse);
    });
  });

  test('the Android side reads the names the app writes', () {
    // A name that differs fails silently: the widget just stays empty.
    const main = 'android/app/src/main';
    const package = 'com/opennutritracker/ont/opennutritracker';
    final provider = File(
      '$main/kotlin/$package/WaterWidgetProvider.kt',
    ).readAsStringSync();
    final activity = File(
      '$main/kotlin/$package/MainActivity.kt',
    ).readAsStringSync();
    final manifest = File('$main/AndroidManifest.xml').readAsStringSync();

    final value = json(snapshot(), english);
    for (final name in [
      snapshotKey,
      labelsKey,
      'texts',
      'nextDayTexts',
      ...(value['texts']! as Map).keys,
      ...(jsonDecode(WaterWidgetSnapshot.encodeLabels(english)) as Map).keys,
      'ml',
      'goalMl',
    ]) {
      expect(provider, contains('"$name"'));
    }
    expect(activity, contains('"com.opennutritracker/water_entry"'));
    expect(manifest, contains('android:name=".WaterWidgetProvider"'));
    expect(
      WaterWidgetSnapshot.androidWidgetQualifiedName,
      '${package.replaceAll('/', '.')}.WaterWidgetProvider',
    );
  });
}
