import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Locale;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_snapshot.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_writer.dart';
import 'package:opennutritracker/core/utils/widget/streak_widget_snapshot.dart';
import 'package:opennutritracker/features/trends/presentation/trends_calc.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// #533: what the Android streak widget is given to show.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('home_widget');
  const snapshotKey = StreakWidgetSnapshot.storageKey;
  const labelsKey = StreakWidgetSnapshot.labelsStorageKey;
  final english = lookupS(const Locale('en'));
  final german = lookupS(const Locale('de'));
  final today = DateTime(2026, 9, 23);

  late Map<String, Object?> stored;
  late List<Object?> updated;
  String? failOn;

  TrackedDayEntity day(int daysAgo, {double kcal = 2000}) => TrackedDayEntity(
    day: DateTime(today.year, today.month, today.day - daysAgo),
    calorieGoal: 2000,
    caloriesTracked: kcal,
  );

  StreakWidgetSnapshot snapshot(
    List<TrackedDayEntity> days, {
    DateTime? logicalDay,
    int offsetMinutes = 0,
    bool restDays = false,
  }) => StreakWidgetSnapshot.fromTrackedDays(
    days,
    restDays: restDays,
    logicalDay: logicalDay ?? today,
    offsetMinutes: offsetMinutes,
  );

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

  group('the streak', () {
    test('counts today once today is on track', () {
      final streak = snapshot([day(0), day(1), day(2)]);
      expect(streak.dayId, '2026-09-23');
      expect(streak.days.first, (streak: 3, counted: true));
    });

    test('never says that a day after midnight is done', () {
      final days = snapshot([day(0), day(1)]).days;
      expect(days, hasLength(3));
      expect(days.skip(1).map((day) => day.counted), everyElement(isFalse));
      expect(days.last.streak, 0, reason: 'a whole day was missed by then');
    });

    test('is what streakStats says for every day it holds', () {
      // Whatever Trends decides about an open day, the widget follows.
      final onTrack = {for (var i = 0; i < 4; i++) day(i).day};
      final days = snapshot([for (var i = 0; i < 4; i++) day(i)]).days;
      for (final (ahead, value) in days.indexed) {
        final shown = DateTime(today.year, today.month, today.day + ahead);
        expect(
          value.streak,
          streakStats(onTrack, DateTime(2026, 9, 1), shown).current,
        );
      }
    });

    test('breaks at a day off track and at a day not tracked', () {
      expect(
        snapshot([day(0), day(1, kcal: 5000), day(2)]).days.first.streak,
        1,
      );
      expect(snapshot([day(0), day(2)]).days.first.streak, 1);
    });

    test('is not counted while today is off track', () {
      expect(snapshot([day(0, kcal: 100)]).days.first.counted, isFalse);
    });

    test('is empty without any tracked day', () {
      expect(snapshot([]).days, everyElement((streak: 0, counted: false)));
    });

    test('keeps every day across both clock changes', () {
      final end = DateTime(2026, 12, 31);
      final days = [
        for (var i = 0; i < 400; i++)
          TrackedDayEntity(
            day: DateTime(end.year, end.month, end.day - i),
            calorieGoal: 2000,
            caloriesTracked: 2000,
          ),
      ];
      expect(snapshot(days, logicalDay: end).days.first.streak, 400);
    });

    group('with rest days', () {
      List<TrackedDayEntity> run(int first, int last, {int? missed}) => [
        for (var i = first; i >= last; i--)
          if (i != missed) day(i),
      ];

      test('is the number Trends shows, on every day it holds', () {
        for (final days in [
          <TrackedDayEntity>[],
          run(20, 0),
          run(20, 1),
          run(20, 0, missed: 3),
          run(8, 2),
          run(3, 0, missed: 1),
          [...run(20, 1), day(0, kcal: 5000)],
        ]) {
          for (final restDays in [true, false]) {
            final shown = snapshot(days, restDays: restDays).days;
            final trends = StreakHistory(days, restDays: restDays);
            // Two days past the last one it holds, which stands for them.
            for (var ahead = 0; ahead < shown.length + 2; ahead++) {
              final date = DateTime(today.year, today.month, today.day + ahead);
              final value = shown[ahead.clamp(0, shown.length - 1)];
              expect(value.streak, trends.on(date).current);
              expect(value.counted, trends.isOnTrack(date));
            }
          }
        }
      });

      test('follows food logged ahead, once its day is over', () {
        for (final planned in [
          [day(-1, kcal: 500)],
          [day(-1)],
          [day(-2, kcal: 5000)],
          [day(-1), day(-2), day(-3)],
          [day(-2), day(-9)],
          [for (var ahead = 1; ahead <= 14; ahead++) day(-ahead)],
        ]) {
          final days = [...run(13, 0), ...planned];
          final shown = snapshot(days, restDays: true).days;
          for (var ahead = 0; ahead < shown.length + 2; ahead++) {
            final date = DateTime(today.year, today.month, today.day + ahead);
            // What Trends says then, before its own day's food is looked at.
            final trends = StreakHistory([
              for (final d in days)
                if (ahead == 0 || d.day != date) d,
            ], restDays: true).on(date);
            final value = shown[ahead.clamp(0, shown.length - 1)];
            expect(value.streak, trends.current, reason: '$planned, $ahead');
            expect(value.counted, ahead == 0);
          }
        }
      });

      test('a day with food logged ahead that is off track uses none', () {
        final days = [...run(13, 0), day(-1, kcal: 500)];
        expect(snapshot(days, restDays: true).days.map((day) => day.streak), [
          14,
          14,
          0,
          0,
          0,
        ]);
      });

      test('food logged far ahead does not stretch what is stored', () {
        final days = [...run(13, 0), day(-15), day(-900)];
        expect(snapshot(days, restDays: true).days, hasLength(5));
      });

      test('food logged ahead changes nothing while they are off', () {
        expect(
          snapshot([...run(13, 0), day(-1), day(-2)]).days,
          snapshot(run(13, 0)).days,
        );
      });

      test('goes on for the saved days when the app stays closed, and then '
          'ends', () {
        final days = snapshot(run(13, 0), restDays: true).days;
        expect(days.map((day) => day.streak), [14, 14, 14, 14, 0]);
        expect(days.skip(1).map((day) => day.counted), everyElement(isFalse));
      });

      test('holds the same three days as before while they are off', () {
        expect(snapshot(run(13, 0)).days.map((day) => day.streak), [14, 14, 0]);
      });
    });

    test('ignores the time of day in stored days', () {
      final noon = TrackedDayEntity(
        day: DateTime(2026, 9, 23, 12, 30),
        calorieGoal: 2000,
        caloriesTracked: 2000,
      );
      expect(snapshot([noon]).days.first, (streak: 1, counted: true));
    });
  });

  group('the stored value', () {
    test('says in words when the day is not counted', () {
      const streak = StreakWidgetSnapshot(
        dayId: '2026-09-23',
        offsetMinutes: 240,
        days: [(streak: 2, counted: true), (streak: 1, counted: false)],
      );
      expect(jsonDecode(streak.encode(english)), {
        'day': '2026-09-23',
        'offsetMinutes': 240,
        'days': [
          {
            'streak': 2,
            'counted': true,
            'hint': '',
            'accessibility': 'Calorie goal streak: 2 days',
          },
          {
            'streak': 1,
            'counted': false,
            'hint': 'today not counted yet',
            'accessibility':
                'Calorie goal streak: 1 day, today not counted yet',
          },
        ],
      });
    });

    test('never carries an impossible boundary', () {
      expect(snapshot([], offsetMinutes: 1440).offsetMinutes, 0);
    });

    test('reads back, and anything else reads as nothing stored', () {
      final streak = snapshot([day(0), day(1)], offsetMinutes: 240);
      expect(
        StreakWidgetSnapshot.decode(streak.encode(german))!.encode(english),
        streak.encode(english),
      );
      for (final broken in [
        null,
        '',
        '{',
        '[]',
        '{}',
        '{"day":"2026-09-23","offsetMinutes":0}',
        '{"day":"2026-09-23","offsetMinutes":0,"days":[]}',
        '{"day":"2026-09-23","offsetMinutes":0,"days":[{"streak":"1"}]}',
        '{"day":1,"offsetMinutes":0,"days":[{"streak":1,"counted":true}]}',
      ]) {
        expect(StreakWidgetSnapshot.decode(broken), isNull, reason: '$broken');
      }
    });
  });

  group('the store', () {
    test('writes the streak and asks only its widget to redraw', () async {
      await newStore().writeStreak(snapshot([day(0)]), english);

      expect(stored, {
        labelsKey: jsonEncode({
          'title': 'day streak',
          'openApp': 'Open the app',
        }),
        snapshotKey: snapshot([day(0)]).encode(english),
      });
      expect(updated, [StreakWidgetSnapshot.androidWidgetQualifiedName]);
    });

    test('stores no streak while calories are hidden, and says so in every '
        'language (#1312)', () async {
      final store = newStore();
      await store.writeStreak(snapshot([day(0)]), english);

      await store.writeStreak(const StreakWidgetSnapshot.hidden(), english);
      expect(stored.keys, [labelsKey]);
      expect(
        (jsonDecode(stored[labelsKey]! as String) as Map)['openApp'],
        english.calorieWidgetHiddenHint,
      );

      await store.relabel(german);
      expect(stored.keys, isNot(contains(snapshotKey)));
      expect(
        (jsonDecode(stored[labelsKey]! as String) as Map)['openApp'],
        german.calorieWidgetHiddenHint,
      );

      await store.writeStreak(snapshot([day(0)]), english);
      expect(stored[labelsKey], StreakWidgetSnapshot.encodeLabels(english));
      expect(stored, contains(snapshotKey));
    });

    test('a clear removes the streak and keeps the labels', () async {
      final store = newStore();
      await store.writeStreak(snapshot([day(0)]), german);
      updated.clear();

      await store.clear();

      expect(stored, {labelsKey: StreakWidgetSnapshot.encodeLabels(german)});
      expect(
        updated,
        contains(StreakWidgetSnapshot.androidWidgetQualifiedName),
      );
    });

    test('a calorie clear that fails still removes the streak', () async {
      final store = newStore();
      await store.writeStreak(snapshot([day(0)]), english);
      failOn = CalorieWidgetSnapshot.storageKey;

      await expectLater(store.clear(), throwsA(isA<PlatformException>()));

      expect(stored.keys, isNot(contains(snapshotKey)));
    });

    test('a streak read before a clear is not written after it', () async {
      // A profile switch or a wipe while Home still reads the old profile.
      final store = newStore();
      final readAt = store.generation;
      await store.clear();

      await store.writeStreak(snapshot([]), english, generation: readAt);
      expect(stored, isEmpty);

      await store.writeStreak(
        snapshot([]),
        english,
        generation: store.generation,
      );
      expect(stored, contains(snapshotKey));
    });

    test('a language change rewrites the texts, never the numbers', () async {
      final store = newStore();
      await store.writeStreak(snapshot([day(0), day(1)]), english);

      await store.relabel(german);

      expect(stored[snapshotKey], snapshot([day(0), day(1)]).encode(german));
      expect(stored[labelsKey], StreakWidgetSnapshot.encodeLabels(german));
    });

    test('a language change with nothing or rubbish stored writes no '
        'streak', () async {
      final store = newStore();
      await store.relabel(german);
      expect(stored.keys, isNot(contains(snapshotKey)));

      stored[snapshotKey] = 'rubbish';
      await store.relabel(german);
      expect(stored[snapshotKey], 'rubbish');
    });

    test('stores no streak on iOS, where no widget reads it', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final store = newStore();

      await store.writeStreak(snapshot([day(0)]), english);
      await store.relabel(german);
      await store.clear();

      expect(stored.keys.where((key) => key.contains('streak')), isEmpty);
      expect(
        updated,
        isNot(contains(StreakWidgetSnapshot.androidWidgetQualifiedName)),
      );
    });
  });

  test('the Android side reads the names the app writes', () {
    // A name that differs fails silently: the widget just stays empty.
    const main = 'android/app/src/main';
    const package = 'com/opennutritracker/ont/opennutritracker';
    final provider = File(
      '$main/kotlin/$package/StreakWidgetProvider.kt',
    ).readAsStringSync();
    final manifest = File('$main/AndroidManifest.xml').readAsStringSync();

    final value = jsonDecode(snapshot([day(0)]).encode(english)) as Map;
    for (final name in [
      snapshotKey,
      labelsKey,
      'days',
      ...((value['days'] as List).first as Map).keys,
      ...(jsonDecode(StreakWidgetSnapshot.encodeLabels(english)) as Map).keys,
    ]) {
      expect(provider, contains('"$name"'));
    }
    expect(manifest, contains('android:name=".StreakWidgetProvider"'));
    expect(
      StreakWidgetSnapshot.androidWidgetQualifiedName,
      '${package.replaceAll('/', '.')}.StreakWidgetProvider',
    );
  });
}
