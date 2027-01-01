import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/water_intake_data_source.dart';
import 'package:opennutritracker/core/data/dbo/profile_dbo.dart';
import 'package:opennutritracker/core/data/dbo/water_intake_dbo.dart';
import 'package:opennutritracker/core/data/repository/water_intake_repository.dart';
import 'package:opennutritracker/core/domain/entity/water_intake_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/book_queued_water_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_water_intake_usecase.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/core/utils/widget/water_widget_queue.dart';

import '../helpers/fake_hive_db_provider.dart';
import '../helpers/fake_water_widget_queue.dart';
import '../helpers/hive_test_setup.dart';

/// #532: water tapped on the widget is in the diary once, whatever happens
/// between the tap and the next start of the app.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  var boxTag = 0;
  late FakeWaterWidgetQueue queue;
  late _Db db;
  late Box<WaterIntakeDBO> mine;
  late Box<WaterIntakeDBO> theirs;
  late _AddWater addWater;
  late BookQueuedWaterUsecase usecase;

  setUpAll(registerHiveAdaptersOnce);

  /// As after a restart: nothing but the boxes and the queue is left.
  BookQueuedWaterUsecase newUsecase() =>
      BookQueuedWaterUsecase(WaterWidgetQueue(), addWater, db);

  setUp(() async {
    final tag = boxTag++;
    Future<Box<T>> box<T>(String name) =>
        Hive.openBox<T>('book_water_${name}_$tag', bytes: Uint8List(0));
    mine = await box('mine');
    theirs = await box('theirs');
    final profiles = await box<ProfileDBO>('profiles');
    for (final id in ['me', 'them']) {
      await profiles.put(
        id,
        ProfileDBO(id: id, name: id, createdAt: DateTime(2026), boxSuffix: id),
      );
    }
    db = _Db(mine, profileBox: profiles)..activeProfileId = 'me';
    addWater = _AddWater(WaterIntakeRepository(WaterIntakeDataSource(db)));
    usecase = newUsecase();
    queue = FakeWaterWidgetQueue()..install();
  });

  tearDown(() => queue.uninstall());

  Future<void> switchProfile(String id, {Future<void>? until}) =>
      withProfileSwitchLock(() async {
        db
          ..activeProfileId = id
          ..water = id == 'me' ? mine : theirs;
        await until;
      });

  Future<List<String>> idsOn(DateTime day, {int dayStart = 0}) async => [
    for (final entry in await GetWaterIntakeUsecase(
      WaterIntakeRepository(WaterIntakeDataSource(db)),
    ).getEntriesForDay(day, dayStartOffsetTotalMinutes: dayStart))
      entry.id,
  ];

  test('every quick tap becomes its own entry and leaves the queue', () async {
    final at = DateTime(2026, 9, 23, 14, 3);
    for (var i = 0; i < 5; i++) {
      queue.tap(
        'tap-$i',
        profile: 'me',
        at: at.add(Duration(milliseconds: i)),
      );
    }

    expect(await usecase.book(), isTrue);

    expect(mine.keys, [for (var i = 0; i < 5; i++) 'tap-$i']);
    expect(mine.values.map((entry) => entry.amountMl).toSet(), {250});
    expect(
      mine.get('tap-4')!.dateTime,
      at.add(const Duration(milliseconds: 4)),
    );
    expect(queue.values, isEmpty);
    expect(await usecase.book(), isFalse);
    expect(mine, hasLength(5));
  });

  test('an empty queue does not wait for the lock', () async {
    final release = Completer<void>();
    final held = withTrackedDayLock(() => release.future);
    expect(await usecase.book(), isFalse);
    release.complete();
    await held;
  });

  test('where there is no widget, nothing is queued', () async {
    queue.uninstall();
    expect(await usecase.book(), isFalse);
    await WaterWidgetQueue().removeProfile('me');
  });

  test('a value the widget did not write is not booked and does not stop the '
      'others', () async {
    queue.values.addAll({
      'text': 'rubbish',
      'number': 3,
      'list': '[]',
      'empty': '{}',
      'none': '{"ml":0,"at":1,"offsetMinutes":0,"profile":"me"}',
    });
    queue.tap('tap', profile: 'me');
    await usecase.book();
    expect(mine.keys, ['tap']);
  });

  group('the day', () {
    test('changes at the day start, by the time of the tap', () async {
      final boundary = DateTime(2026, 9, 23, 4);
      queue
        ..tap(
          'before',
          profile: 'me',
          at: boundary.subtract(const Duration(milliseconds: 1)),
        )
        ..tap('after', profile: 'me', at: boundary);

      // Booked long after both.
      await usecase.book();

      expect(await idsOn(DateTime(2026, 9, 22), dayStart: 240), ['before']);
      expect(await idsOn(DateTime(2026, 9, 23), dayStart: 240), ['after']);
    });

    test('is that of the zone the tap was made in', () async {
      // 23:30 on the 23rd, in zones far from each other: in any zone this
      // test runs in, at least one of them is another day by now.
      for (final offset in [-600, 0, 840]) {
        queue.tap(
          'at $offset',
          profile: 'me',
          at: DateTime.utc(
            2026,
            9,
            23,
            23,
            30,
          ).subtract(Duration(minutes: offset)),
          offsetMinutes: offset,
        );
      }

      await usecase.book();

      expect(
        await idsOn(DateTime(2026, 9, 23)),
        unorderedEquals(['at -600', 'at 0', 'at 840']),
      );
      final stored = mine.get('at 840')!;
      expect(stored.loggedUtcOffsetMinutes, 840);
      expect(
        stored.dateTime.isAtSameMomentAs(DateTime.utc(2026, 9, 23, 9, 30)),
        isTrue,
      );
    });

    test('stays when the clock was set back after the tap', () async {
      final ahead = DateTime.now().add(const Duration(days: 3));
      queue.tap('ahead', profile: 'me', at: ahead);
      await usecase.book();
      expect(await idsOn(ahead), ['ahead']);
    });
  });

  group('exactly once', () {
    test('when the app is closed after storing and before clearing', () async {
      queue
        ..tap('tap', profile: 'me')
        ..removeFails = true;
      await usecase.book();
      expect(queue.values.keys, ['tap']);

      queue.removeFails = false;
      await newUsecase().book();

      expect(mine.keys, ['tap']);
      expect(queue.values, isEmpty);
    });

    test('when two bookings run at the same time', () async {
      queue
        ..tap('a', profile: 'me')
        ..tap('b', profile: 'me');
      final results = await Future.wait([
        usecase.book(),
        usecase.book(),
        usecase.book(),
      ]);
      expect(results.where((changed) => changed), hasLength(1));
      expect(addWater.calls, unorderedEquals(['a', 'b']));
      expect(mine, hasLength(2));
    });

    test('when a write fails: that tap stays queued, the rest is '
        'booked', () async {
      final start = DateTime(2026, 9, 23, 12);
      for (final (minute, id) in ['a', 'b', 'c'].indexed) {
        queue.tap(
          id,
          profile: 'me',
          at: start.add(Duration(minutes: minute)),
        );
      }
      addWater.failing = {'b'};

      expect(await usecase.book(), isTrue);
      expect(mine.keys, unorderedEquals(['a', 'c']));
      expect(queue.values.keys, ['b']);

      // No change, so nobody reloads and tries again at once.
      expect(await usecase.book(), isFalse);

      addWater.failing = {};
      expect(await usecase.book(), isTrue);
      expect(mine.keys, unorderedEquals(['a', 'b', 'c']));
      expect(queue.values, isEmpty);
    });

    test('a tap that could not be cleared does not return after an '
        'undo', () async {
      queue
        ..tap('tap', profile: 'me')
        ..removeFails = true;
      expect(await usecase.book(), isTrue);
      await mine.delete('tap');

      expect(await usecase.book(), isFalse);
      queue.removeFails = false;
      expect(await usecase.book(), isFalse);

      expect(mine, isEmpty);
      expect(queue.values, isEmpty);
    });

    test('a tap during a booking waits for the next one', () async {
      queue.tap('first', profile: 'me');
      var reads = 0;
      queue.onRead = () {
        if (++reads == 2) queue.tap('during', profile: 'me');
      };
      await usecase.book();
      expect(mine.keys, ['first']);
      expect(queue.values.keys, ['during']);

      await usecase.book();
      expect(mine.keys, unorderedEquals(['first', 'during']));
    });

    test('when a restored backup already holds the entry', () async {
      final at = DateTime(2026, 9, 23, 14);
      queue.tap('tap', profile: 'me', at: at);
      await mine.put(
        'tap',
        WaterIntakeDBO(
          id: 'tap',
          dateTime: at,
          amountMl: 250,
          loggedUtcOffsetMinutes: at.timeZoneOffset.inMinutes,
        ),
      );
      await usecase.book();
      expect(mine, hasLength(1));
      expect(mine.get('tap')!.amountMl, 250);
    });
  });

  group('profiles', () {
    test('a tap waits until its own profile is active again', () async {
      queue
        ..tap('mine', profile: 'me')
        ..tap('theirs', profile: 'them');
      await switchProfile('them');

      await usecase.book();
      expect(theirs.keys, ['theirs']);
      expect(mine, isEmpty);
      expect(queue.values.keys, ['mine']);

      await switchProfile('me');
      await usecase.book();
      expect(mine.keys, ['mine']);
      expect(theirs, hasLength(1));
      expect(queue.values, isEmpty);
    });

    test('a switch that overtakes the booking leaves the tap queued', () async {
      queue.tap('mine', profile: 'me');
      final finish = Completer<void>();
      final switching = switchProfile('them', until: finish.future);
      final booking = usecase.book();
      finish.complete();
      await switching;

      expect(await booking, isFalse);
      expect(mine, isEmpty);
      expect(theirs, isEmpty);
      expect(queue.values.keys, ['mine']);
    });

    test('a tap for a deleted profile is dropped', () async {
      queue.tap('theirs', profile: 'them');
      await db.profileBox.delete('them');
      expect(await usecase.book(), isFalse);
      expect(mine, isEmpty);
      expect(queue.values, isEmpty);
    });

    test('clearing one profile keeps the taps of the others', () async {
      queue
        ..tap('mine', profile: 'me')
        ..tap('theirs', profile: 'them');
      await WaterWidgetQueue().removeProfile('me');
      expect(queue.values.keys, ['theirs']);
    });
  });

  test('a queue that cannot be reached is reported to the caller', () async {
    queue.onRead = () => throw PlatformException(code: 'broken');
    await expectLater(usecase.book(), throwsA(isA<PlatformException>()));
  });

  test('the Android side uses the names Dart reads', () {
    // Nothing compiles the two together: a renamed key would lose the water.
    final source = File(
      'android/app/src/main/kotlin/com/opennutritracker/ont/opennutritracker/'
      'WaterWidgetQueue.kt',
    ).readAsStringSync();
    for (final key in ['ml', 'at', 'offsetMinutes', 'profile']) {
      expect(source, contains('.put("$key", '));
    }
    for (final name in [
      'com.opennutritracker/water_widget_queue',
      'read',
      'remove',
    ]) {
      expect(source, contains('"$name"'));
    }
    expect(
      File(
        'android/app/src/main/kotlin/com/opennutritracker/ont/'
        'opennutritracker/MainActivity.kt',
      ).readAsStringSync(),
      contains('WaterWidgetQueue.register('),
    );
  });
}

class _Db extends FakeHiveDBProvider {
  Box<WaterIntakeDBO> water;

  _Db(this.water, {super.profileBox});

  @override
  Box<WaterIntakeDBO> get waterIntakeBox => water;
}

class _AddWater extends AddWaterIntakeUsecase {
  final calls = <String>[];
  Set<String> failing = {};

  _AddWater(super.waterIntakeRepository);

  @override
  Future<void> addEntry(WaterIntakeEntity entry) async {
    calls.add(entry.id);
    await Future<void>.delayed(Duration.zero);
    if (failing.contains(entry.id)) throw StateError('disk full');
    await super.addEntry(entry);
  }
}
