import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/notification_service.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../helpers/fake_notification_platform.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(tzdata.initializeTimeZones);

  test(
    'initialize uses the native timezone identifier and initializes notifications',
    () async {
      const timezoneChannel = MethodChannel('flutter_timezone');
      const notificationsChannel = MethodChannel(
        'dexterous.com/flutter/local_notifications',
      );
      final notificationCalls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      FlutterLocalNotificationsPlatform.instance =
          AndroidFlutterLocalNotificationsPlugin();
      messenger.setMockMethodCallHandler(timezoneChannel, (call) async {
        expect(call.method, 'getLocalTimezone');
        return <String, Object>{'identifier': 'Europe/Berlin'};
      });
      messenger.setMockMethodCallHandler(notificationsChannel, (call) async {
        notificationCalls.add(call);
        return true;
      });

      try {
        await NotificationService().initialize();

        expect(tz.local.name, 'Europe/Berlin');
        expect(notificationCalls.map((call) => call.method), ['initialize']);
      } finally {
        messenger.setMockMethodCallHandler(timezoneChannel, null);
        messenger.setMockMethodCallHandler(notificationsChannel, null);
        debugDefaultTargetPlatformOverride = null;
        tz.setLocalLocation(tz.UTC);
      }
    },
  );

  group('areNotificationsBlocked', () {
    late FakeNotificationPlatform platform;

    setUp(() => platform = FakeNotificationPlatform());
    tearDown(() => platform.uninstall());

    for (final target in [TargetPlatform.android, TargetPlatform.iOS]) {
      Future<bool> blocked(bool? Function() answer) {
        platform
          ..install(platform: target)
          ..permissionCheck = answer;
        return NotificationService().areNotificationsBlocked();
      }

      test('follows the answer of ${target.name}, without asking', () async {
        expect(await blocked(() => true), isFalse);
        expect(await blocked(() => false), isTrue);
        expect(platform.permissionRequests, 0);
      });

      test('is false when ${target.name} has no answer or fails', () async {
        expect(await blocked(() => null), isFalse);
        expect(
          await blocked(() => throw PlatformException(code: 'unavailable')),
          isFalse,
        );
      });
    }

    test('is false on a platform the plugin does not cover', () async {
      platform
        ..install()
        ..permissionGranted = false;
      debugDefaultTargetPlatformOverride = TargetPlatform.fuchsia;

      expect(await NotificationService().areNotificationsBlocked(), isFalse);
      expect(platform.calls, isEmpty);
    });
  });

  group('the fasting alarm, which every profile shares', () {
    const timezoneChannel = MethodChannel('flutter_timezone');
    const notificationsChannel = MethodChannel(
      'dexterous.com/flutter/local_notifications',
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    // What the OS holds, by notification id.
    late Map<int, Map<Object?, Object?>> pending;

    setUp(() {
      pending = {};
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      FlutterLocalNotificationsPlatform.instance =
          AndroidFlutterLocalNotificationsPlugin();
      messenger.setMockMethodCallHandler(
        timezoneChannel,
        (_) async => <String, Object>{'identifier': 'Europe/Berlin'},
      );
      messenger.setMockMethodCallHandler(notificationsChannel, (call) async {
        switch (call.method) {
          case 'zonedSchedule':
            final request = call.arguments as Map<Object?, Object?>;
            pending[request['id'] as int] = request;
            return null;
          case 'cancel':
            pending.remove((call.arguments as Map<Object?, Object?>)['id']);
            return null;
          case 'pendingNotificationRequests':
            return pending.values.toList();
        }
        return true;
      });
    });

    tearDown(() {
      messenger.setMockMethodCallHandler(timezoneChannel, null);
      messenger.setMockMethodCallHandler(notificationsChannel, null);
      debugDefaultTargetPlatformOverride = null;
      tz.setLocalLocation(tz.UTC);
    });

    Future<NotificationService> withFast(String sessionId) async {
      final service = NotificationService();
      await service.scheduleDailyReminder((
        hour: 8,
        minute: 0,
        title: 'title',
        body: 'body',
        channelName: 'name',
        channelDescription: 'description',
      ));
      await service.scheduleFastingComplete(
        sessionId: sessionId,
        when: DateTime.now().add(const Duration(hours: 1)),
        title: 'title',
        body: 'body',
        channelName: 'name',
        channelDescription: 'description',
      );
      expect(pending.keys, {0, 1}, reason: 'setup');
      return service;
    }

    test('is cancelled for a fast it was set for', () async {
      final service = await withFast('mine');
      await service.cancelFastingCompleteOf({'older', 'mine'});
      expect(pending.keys, {0});
    });

    test("stays when it is for another profile's fast", () async {
      final service = await withFast('theirs');
      await service.cancelFastingCompleteOf({'mine'});
      await service.cancelFastingCompleteOf({});
      expect(pending.keys, {0, 1});
    });

    test('stays when an older version set it, without a fast', () async {
      final service = await withFast('mine');
      pending[1]!['payload'] = '';
      await service.cancelFastingCompleteOf({'mine'});
      expect(pending.keys, {0, 1});
    });

    test('nothing pending is not an error', () async {
      await NotificationService().cancelFastingCompleteOf({'mine'});
      expect(pending, isEmpty);
    });
  });

  group('NotificationService.computeNextOccurrence', () {
    test('returns today when the slot is later today', () {
      final ny = tz.getLocation('America/New_York');
      final now = tz.TZDateTime(ny, 2026, 6, 15, 8, 0); // 08:00
      final next = NotificationService.computeNextOccurrence(now, 20, 30);

      expect(next.year, equals(2026));
      expect(next.month, equals(6));
      expect(next.day, equals(15));
      expect(next.hour, equals(20));
      expect(next.minute, equals(30));
      expect(next.location.name, equals('America/New_York'));
    });

    test('rolls forward to tomorrow when the slot has already passed', () {
      final ny = tz.getLocation('America/New_York');
      final now = tz.TZDateTime(ny, 2026, 6, 15, 21, 0); // 21:00
      final next = NotificationService.computeNextOccurrence(now, 20, 30);

      expect(next.day, equals(16), reason: 'past slot should roll to next day');
      expect(next.hour, equals(20));
      expect(next.minute, equals(30));
    });

    test('rolls forward when the slot matches now exactly', () {
      // Equality counts as past — we never want to schedule "now" because
      // the OS scheduler treats that as fire-immediately.
      final ny = tz.getLocation('America/New_York');
      final now = tz.TZDateTime(ny, 2026, 6, 15, 20, 30);
      final next = NotificationService.computeNextOccurrence(now, 20, 30);

      expect(next.day, equals(16));
    });

    test('handles month boundary correctly (last day → next month)', () {
      final ny = tz.getLocation('America/New_York');
      final now = tz.TZDateTime(ny, 2026, 6, 30, 21, 0);
      final next = NotificationService.computeNextOccurrence(now, 8, 0);

      expect(next.year, equals(2026));
      expect(next.month, equals(7));
      expect(next.day, equals(1));
      expect(next.hour, equals(8));
    });

    test('handles year boundary correctly', () {
      final ny = tz.getLocation('America/New_York');
      final now = tz.TZDateTime(ny, 2026, 12, 31, 23, 0);
      final next = NotificationService.computeNextOccurrence(now, 8, 0);

      expect(next.year, equals(2027));
      expect(next.month, equals(1));
      expect(next.day, equals(1));
    });

    test('preserves the supplied timezone (London)', () {
      final london = tz.getLocation('Europe/London');
      final now = tz.TZDateTime(london, 2026, 6, 15, 8, 0);
      final next = NotificationService.computeNextOccurrence(now, 20, 30);

      expect(next.location.name, equals('Europe/London'));
    });

    test('preserves the supplied timezone (Tokyo)', () {
      final tokyo = tz.getLocation('Asia/Tokyo');
      final now = tz.TZDateTime(tokyo, 2026, 6, 15, 8, 0);
      final next = NotificationService.computeNextOccurrence(now, 20, 30);

      expect(next.location.name, equals('Asia/Tokyo'));
    });

    test('DST spring-forward: 02:30 in US/Eastern does not exist on '
        '2026-03-08, slot rolls to next day', () {
      // 2026-03-08 in America/New_York: clocks jump 02:00 → 03:00, so 02:30
      // is a non-existent local time. The TZDateTime constructor turns it
      // into 01:30 EST, which the plugin would then repeat every day.
      final ny = tz.getLocation('America/New_York');
      final beforeJump = tz.TZDateTime(
        ny,
        2026,
        3,
        8,
        1,
        0,
      ); // 01:00, well before the gap
      final next = NotificationService.computeNextOccurrence(beforeJump, 2, 30);

      expect(next, equals(tz.TZDateTime(ny, 2026, 3, 9, 2, 30)));
    });

    test('DST fall-back: 01:30 occurs twice on 2026-11-01 in US/Eastern; '
        'helper still produces a strictly future occurrence', () {
      final ny = tz.getLocation('America/New_York');
      final after = tz.TZDateTime(ny, 2026, 11, 1, 3, 0);
      final next = NotificationService.computeNextOccurrence(after, 1, 30);

      expect(
        next.isAfter(after),
        isTrue,
        reason: 'must always return a future timestamp even across DST',
      );
      expect(
        next.day,
        equals(2),
        reason: 'past slot should roll to next day across DST boundary',
      );
    });

    test('handles midnight (00:00) slot', () {
      final ny = tz.getLocation('America/New_York');
      final now = tz.TZDateTime(ny, 2026, 6, 15, 23, 0);
      final next = NotificationService.computeNextOccurrence(now, 0, 0);

      expect(next.day, equals(16));
      expect(next.hour, equals(0));
      expect(next.minute, equals(0));
    });

    test('handles end-of-day (23:59) slot earlier in the day', () {
      final ny = tz.getLocation('America/New_York');
      final now = tz.TZDateTime(ny, 2026, 6, 15, 8, 0);
      final next = NotificationService.computeNextOccurrence(now, 23, 59);

      expect(next.day, equals(15));
      expect(next.hour, equals(23));
      expect(next.minute, equals(59));
    });

    // The plugin repeats the reminder at the hour and minute it is handed, so
    // these compare the whole local time: an hour off here is an hour off
    // every day until the reminder is scheduled again.
    group('across a clock change', () {
      void expectNext(
        String zone, {
        required List<int> now,
        required List<int> next,
      }) {
        final location = tz.getLocation(zone);
        tz.TZDateTime at(List<int> t) =>
            tz.TZDateTime(location, t[0], t[1], t[2], t[3], t[4]);

        final result = NotificationService.computeNextOccurrence(
          at(now),
          next[3],
          next[4],
        );

        expect(result, equals(at(next)));
        expect([result.hour, result.minute], equals([next[3], next[4]]));
        expect(result.isAfter(at(now)), isTrue);
      }

      test('keeps the time when the clocks go forward overnight', () {
        expectNext(
          'Europe/Berlin',
          now: [2026, 3, 28, 20, 0],
          next: [2026, 3, 29, 8, 0],
        );
      });

      test('keeps the time when the clocks go back overnight', () {
        expectNext(
          'Europe/Berlin',
          now: [2026, 10, 24, 20, 0],
          next: [2026, 10, 25, 8, 0],
        );
      });

      test('keeps a late-evening time when the clocks go forward', () {
        expectNext(
          'Europe/Berlin',
          now: [2026, 3, 28, 23, 45],
          next: [2026, 3, 29, 23, 30],
        );
      });

      test('keeps a late-evening time when the clocks go back', () {
        expectNext(
          'Europe/Berlin',
          now: [2026, 10, 24, 23, 45],
          next: [2026, 10, 25, 23, 30],
        );
      });

      test('keeps the time over the end of a month', () {
        // Clocks went forward on Sunday 31 March 2024.
        expectNext(
          'Europe/Berlin',
          now: [2024, 3, 30, 20, 0],
          next: [2024, 3, 31, 8, 0],
        );
        expectNext(
          'Europe/Berlin',
          now: [2024, 3, 31, 20, 0],
          next: [2024, 4, 1, 8, 0],
        );
      });

      test('keeps the time over the end of a year', () {
        expectNext(
          'Europe/Berlin',
          now: [2026, 12, 31, 20, 0],
          next: [2027, 1, 1, 8, 0],
        );
      });

      test('keeps the time when the clocks go forward at midnight', () {
        expectNext(
          'Africa/Cairo',
          now: [2026, 4, 23, 20, 0],
          next: [2026, 4, 24, 8, 0],
        );
      });

      // A time that the change skips would come back as another one, and the
      // plugin would repeat that: an hour late east of UTC, an hour early
      // west of it.
      test('hands out no other time when tomorrow skips it', () {
        expectNext(
          'Europe/Berlin',
          now: [2026, 3, 28, 20, 0],
          next: [2026, 3, 30, 2, 30],
        );
        expectNext(
          'America/New_York',
          now: [2026, 3, 7, 20, 0],
          next: [2026, 3, 9, 2, 30],
        );
        expectNext(
          'Africa/Cairo',
          now: [2026, 4, 23, 20, 0],
          next: [2026, 4, 25, 0, 30],
        );
      });

      test('hands out no other time when today skips it', () {
        expectNext(
          'Europe/Berlin',
          now: [2026, 3, 29, 1, 0],
          next: [2026, 3, 30, 2, 30],
        );
      });

      test('stays in the future when tomorrow skips midnight in the west', () {
        // 00:30 on 6 September 2026 does not exist in Santiago and resolves
        // to 23:30 on the 5th, which is over by 23:45.
        expectNext(
          'America/Santiago',
          now: [2026, 9, 5, 23, 45],
          next: [2026, 9, 7, 0, 30],
        );
      });

      test('still returns a future time for an hour no day has', () {
        final now = tz.TZDateTime(
          tz.getLocation('Europe/Berlin'),
          2026,
          6,
          15,
          20,
        );
        final next = NotificationService.computeNextOccurrence(now, 24, 0);

        expect(next.isAfter(now), isTrue);
      });
    });
  });
}
