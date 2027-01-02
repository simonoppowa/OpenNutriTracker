import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/custom_tracker_data_source.dart';
import 'package:opennutritracker/core/data/dbo/custom_tracker_dbo.dart';
import 'package:opennutritracker/core/data/dbo/custom_tracker_event_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/custom_tracker_repository.dart';
import 'package:opennutritracker/core/domain/entity/custom_tracker_entity.dart';
import 'package:opennutritracker/core/domain/usecase/custom_tracker_event_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_custom_tracker_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_custom_trackers_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/save_custom_tracker_usecase.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.root);

  final String root;

  @override
  Future<String?> getApplicationDocumentsPath() async => root;
}

/// The custom trackers (#1304) on the app's real, encrypted box-set.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late PathProviderPlatform originalPathProvider;
  late HiveDBProvider db;
  late ConfigDataSource config;
  late CustomTrackerRepository repository;
  late GetCustomTrackersUsecase getTrackers;
  late SaveCustomTrackerUsecase saveTracker;
  late CustomTrackerEventUsecase events;
  late DateTime now;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('custom_tracker_test');
    originalPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _FakePathProvider(dir.path);
    db = HiveDBProvider();
    await db.initHiveDB(Uint8List.fromList(List.filled(32, 7)));
    await db.openProfileBoxes('a', '');
    config = ConfigDataSource(db);
    await config.initializeConfig();
    repository = CustomTrackerRepository(CustomTrackerDataSource(db));
    getTrackers = GetCustomTrackersUsecase(
      repository,
      ConfigRepository(config),
    );
    saveTracker = SaveCustomTrackerUsecase(repository);
    now = DateTime(2026, 6, 10, 12);
    events = CustomTrackerEventUsecase(
      repository,
      ConfigRepository(config),
      now: () => now,
    );
  });

  tearDown(() async {
    await Hive.close();
    PathProviderPlatform.instance = originalPathProvider;
    dir.deleteSync(recursive: true);
  });

  Future<CustomTrackerEntity> create(String name) async {
    expect(
      await saveTracker.save(name: name, icon: CustomTrackerIcon.cup),
      SaveCustomTrackerResult.saved,
    );
    return repository.getTrackers().singleWhere((t) => t.name == name.trim());
  }

  Future<void> logAt(CustomTrackerEntity tracker, DateTime moment) async {
    now = moment;
    await events.log(tracker);
  }

  /// The times listed on June [day], as "HH:mm".
  Future<List<String>> timesOn(int day) async => [
    for (final entry in await getTrackers.getDay(DateTime(2026, 6, day)))
      for (final event in entry.events)
        '${'${event.loggedAt.hour}'.padLeft(2, '0')}:'
            '${'${event.loggedAt.minute}'.padLeft(2, '0')}',
  ];

  List<String> names() => [for (final t in repository.getTrackers()) t.name];

  group('names', () {
    test('an empty or blank one is refused', () async {
      for (final name in ['', '   ', '\n\t']) {
        expect(
          await saveTracker.save(name: name, icon: CustomTrackerIcon.star),
          SaveCustomTrackerResult.nameMissing,
        );
      }
      expect(names(), isEmpty);
    });

    test('one in use is refused, whatever its case and spaces', () async {
      await create('Tea');
      for (final name in ['Tea', 'tea', ' TEA ']) {
        expect(
          await saveTracker.save(name: name, icon: CustomTrackerIcon.star),
          SaveCustomTrackerResult.nameTaken,
        );
      }
      expect(names(), ['Tea']);
    });

    test('a very long one and spaces around one', () async {
      final long = 'Rückenschmerzen 🏔️ ' * 200;
      await create(long);
      await create('  Tea ');
      expect(names(), [long.trim(), 'Tea']);
    });

    test('a rename keeps the entries, the place in the list and the id, and '
        'may change only the case', () async {
      final tea = await create('Tea');
      await create('Coffee');
      await logAt(tea, now);

      Future<SaveCustomTrackerResult> rename(String name) => saveTracker.save(
        name: name,
        icon: CustomTrackerIcon.moon,
        existing: tea,
      );
      expect(await rename('coffee'), SaveCustomTrackerResult.nameTaken);
      expect(await rename(' '), SaveCustomTrackerResult.nameMissing);
      expect(names(), ['Tea', 'Coffee']);

      expect(await rename('TEA'), SaveCustomTrackerResult.saved);
      expect(await rename('Green tea'), SaveCustomTrackerResult.saved);

      expect(names(), ['Green tea', 'Coffee']);
      final renamed = repository.getTrackers().first;
      expect((renamed.id, renamed.icon), (tea.id, CustomTrackerIcon.moon));
      expect(repository.eventCounts(), {tea.id: 1});
    });
  });

  test('deleting a tracker takes its entries and no others', () async {
    final tea = await create('Tea');
    final coffee = await create('Coffee');
    await logAt(tea, DateTime(2026, 6, 9, 8));
    await logAt(tea, DateTime(2026, 6, 10, 8));
    await logAt(coffee, DateTime(2026, 6, 10, 9));

    await DeleteCustomTrackerUsecase(repository).delete(tea);

    expect(names(), ['Coffee']);
    expect(db.customTrackerEventBox.values.single.trackerId, coffee.id);

    // A tap that was already on its way does not bring an entry back.
    await events.log(tea);
    expect(db.customTrackerEventBox, hasLength(1));
  });

  test('a day lists every tracker, and its entries in order', () async {
    final tea = await create('Tea');
    await create('Coffee');
    await logAt(tea, DateTime(2026, 6, 10, 15, 30));
    await logAt(tea, DateTime(2026, 6, 10, 8, 5));
    await logAt(tea, DateTime(2026, 6, 10, 8, 5));

    final day = await getTrackers.getDay(DateTime(2026, 6, 10));
    expect(
      [for (final entry in day) (entry.tracker.name, entry.events.length)],
      [('Tea', 3), ('Coffee', 0)],
    );
    expect(await timesOn(10), ['08:05', '08:05', '15:30']);
    expect(await timesOn(9), isEmpty);
    // The calendar hands days out as UTC midnights.
    final utcDay = await getTrackers.getDay(DateTime.utc(2026, 6, 10));
    expect(utcDay.first.events, hasLength(3));
  });

  group('"Day starts at" 04:30', () {
    setUp(() => config.setConfigDayStartOffset(4, 30));

    test('an entry before it is on the day before, 00:00 sharp too', () async {
      final tea = await create('Tea');
      now = DateTime(2026, 6, 10, 4, 29);
      expect(await events.log(tea), DateTime(2026, 6, 9));
      now = DateTime(2026, 6, 10, 4, 30);
      expect(await events.log(tea), DateTime(2026, 6, 10));
      await logAt(tea, DateTime(2026, 6, 10));

      expect(await timesOn(9), ['00:00', '04:29']);
      expect(await timesOn(10), ['04:30']);
    });

    test('correcting a time across it moves the entry', () async {
      final tea = await create('Tea');
      await logAt(tea, DateTime(2026, 6, 10, 5));
      final event = (await getTrackers.getDay(
        DateTime(2026, 6, 10),
      )).single.events.single;

      expect(await events.move(event, DateTime(2026, 6, 10, 2)), isTrue);
      expect(await timesOn(10), isEmpty);
      expect(await timesOn(9), ['02:00']);
    });
  });

  group('the counts of every day', () {
    /// By the name of the tracker.
    Future<Map<String, Map<String, int>>> counts() async => {
      for (final counts in await getTrackers.getDayCounts())
        counts.tracker.name: counts.countByDay,
    };

    setUp(() => config.setConfigCustomTrackersEnabled(true));

    test('name each day with an entry, and no 0 for the others', () async {
      final tea = await create('Tea');
      await create('Coffee');
      for (final day in [8, 10, 10, 10]) {
        await logAt(tea, DateTime(2026, 6, day, 8));
      }

      expect(await counts(), {
        'Tea': {'2026-06-08': 1, '2026-06-10': 3},
        'Coffee': isEmpty,
      });
    });

    test('are empty while the trackers are switched off', () async {
      await logAt(await create('Tea'), DateTime(2026, 6, 10, 8));

      await config.setConfigCustomTrackersEnabled(false);
      expect(await getTrackers.getDayCounts(), isEmpty);

      await config.setConfigCustomTrackersEnabled(true);
      expect(await counts(), {
        'Tea': {'2026-06-10': 1},
      });
    });

    test('follow a rename and lose a deleted tracker', () async {
      final tea = await create('Tea');
      final coffee = await create('Coffee');
      await logAt(tea, DateTime(2026, 6, 10, 8));
      await logAt(coffee, DateTime(2026, 6, 10, 9));

      await saveTracker.save(
        name: 'Green tea',
        icon: CustomTrackerIcon.cup,
        existing: tea,
      );
      await DeleteCustomTrackerUsecase(repository).delete(coffee);

      expect(await counts(), {
        'Green tea': {'2026-06-10': 1},
      });
    });

    test('put an entry on the day the Diary lists it on, with "Day starts '
        'at" 04:30', () async {
      await config.setConfigDayStartOffset(4, 30);
      final tea = await create('Tea');
      await logAt(tea, DateTime(2026, 6, 10));
      await logAt(tea, DateTime(2026, 6, 10, 4, 29));
      await logAt(tea, DateTime(2026, 6, 10, 4, 30));

      expect(await counts(), {
        'Tea': {'2026-06-09': 2, '2026-06-10': 1},
      });
      expect(await timesOn(9), hasLength(2));
      expect(await timesOn(10), hasLength(1));
    });

    // Berlin's clock changes; in another zone these are ordinary nights.
    test('keep every entry of a night with a clock change', () async {
      await config.setConfigDayStartOffset(4, 0);
      final tea = await create('Tea');
      for (final (month, day) in [(3, 29), (10, 25)]) {
        await logAt(tea, DateTime(2026, month, day, 1, 30));
        await logAt(tea, DateTime(2026, month, day, 3, 30));
        await logAt(tea, DateTime(2026, month, day, 4));
        await logAt(tea, DateTime(2026, month, day, 23, 30));
      }

      expect(await counts(), {
        'Tea': {
          '2026-03-28': 2,
          '2026-03-29': 2,
          '2026-10-24': 2,
          '2026-10-25': 2,
        },
      });
    });
  });

  group('correcting an entry', () {
    test('a time that has not come is refused, now is not', () async {
      final tea = await create('Tea');
      await logAt(tea, DateTime(2026, 6, 10, 8));
      final event = (await getTrackers.getDay(now)).single.events.single;

      expect(await events.move(event, DateTime(2026, 6, 10, 8, 1)), isFalse);
      expect(await timesOn(10), ['08:00']);
      expect(await events.move(event, DateTime(2026, 6, 10, 8)), isTrue);
    });

    test('one deleted meanwhile stays deleted', () async {
      final tea = await create('Tea');
      await logAt(tea, now);
      final event = (await getTrackers.getDay(now)).single.events.single;
      await events.delete(event);
      await events.delete(event);

      await events.move(event, DateTime(2026, 6, 10, 7));
      expect(db.customTrackerEventBox, isEmpty);
    });
  });

  group('after travelling', () {
    // `TZ` cannot change inside a process, so the events are stored as a
    // phone set to another zone would have, see
    // time_zone_travel_day_keys_test.dart. No zone is at UTC+13:45 in June.
    const offset = 13 * 60 + 45;

    Future<CustomTrackerEntity> logAbroad(List<DateTime> clocks) async {
      final tea = await create('Tea');
      for (final clock in clocks) {
        final id = 'event-${clock.hour}-${clock.minute}';
        await db.customTrackerEventBox.put(
          id,
          CustomTrackerEventDBO(
            id: id,
            trackerId: tea.id,
            dateTime: clock.subtract(const Duration(minutes: offset)).toLocal(),
            loggedUtcOffsetMinutes: offset,
          ),
        );
      }
      return tea;
    }

    test('an entry stays on its day and shows its own clock', () async {
      await logAbroad([
        DateTime.utc(2026, 6, 10, 0, 5),
        DateTime.utc(2026, 6, 10, 23, 55),
      ]);
      expect(await timesOn(10), ['00:05', '23:55']);
      expect(await timesOn(9), isEmpty);
      expect(await timesOn(11), isEmpty);

      await config.setConfigCustomTrackersEnabled(true);
      final counts = await getTrackers.getDayCounts();
      expect(counts.single.countByDay, {'2026-06-10': 2});
    });

    test('a corrected one stays on its day and keeps its zone', () async {
      await logAbroad([DateTime.utc(2026, 6, 10, 0, 5)]);
      final event = (await getTrackers.getDay(
        DateTime(2026, 6, 10),
      )).single.events.single;
      now = DateTime(2026, 6, 20);

      expect(await events.move(event, DateTime(2026, 6, 10, 0, 1)), isTrue);

      expect(await timesOn(10), ['00:01']);
      final stored = db.customTrackerEventBox.values.single;
      expect(stored.loggedUtcOffsetMinutes, offset);
      expect(stored.dateTime.toUtc(), DateTime.utc(2026, 6, 9, 10, 16));
    });

    test('whether a time has come is judged by the zone it was logged in', () {
      final event = CustomTrackerEventDBO(
        id: 'e',
        trackerId: 't',
        dateTime: DateTime.utc(2026, 6, 9, 10, 20).toLocal(),
        loggedUtcOffsetMinutes: offset,
      );
      expect(
        event.withClock(DateTime(2026, 6, 10, 0, 30)).dateTime.toUtc(),
        DateTime.utc(2026, 6, 9, 10, 45),
      );
    });
  });

  test('trackers and their switch belong to a profile, survive a switch of '
      'profile and go with the profile', () async {
    final tea = await create('Tea');
    await logAt(tea, DateTime(2026, 6, 10, 8));
    await config.setConfigCustomTrackersEnabled(true);

    await db.switchProfile('b', 'b');
    await config.initializeConfig();
    expect(names(), isEmpty);
    expect((await config.getConfig()).customTrackersEnabled, isNull);
    // The same name is free here.
    await logAt(await create('Tea'), DateTime(2026, 6, 10, 9));
    expect(await getTrackers.getDayCounts(), isEmpty);

    await db.switchProfile('a', '');
    expect(await timesOn(10), ['08:00']);
    expect((await config.getConfig()).customTrackersEnabled, isTrue);
    expect((await getTrackers.getDayCounts()).single.countByDay, {
      '2026-06-10': 1,
    });

    await db.deleteProfileBoxes('b');
    await db.switchProfile('b', 'b');
    expect(names(), isEmpty);
    expect(db.customTrackerEventBox, isEmpty);
  });

  test('off by default, and switching off keeps the data', () async {
    final configs = ConfigRepository(config);
    expect((await configs.getConfig()).customTrackersEnabled, isFalse);
    await configs.setConfigCustomTrackersEnabled(true);
    await logAt(await create('Tea'), DateTime(2026, 6, 10, 8));

    await configs.setConfigCustomTrackersEnabled(false);
    // Any other setting written afterwards leaves it alone.
    await configs.setConfigDefaultToRawFoodUnits(true);

    expect((await configs.getConfig()).customTrackersEnabled, isFalse);
    expect(await timesOn(10), ['08:00']);
  });

  test('an icon this build does not have shows as the default one', () async {
    await db.customTrackerBox.put(
      't',
      CustomTrackerDBO(
        id: 't',
        name: 'Tea',
        icon: 'teapot',
        createdAt: DateTime(2026, 6, 10),
      ),
    );
    expect(repository.getTrackers().single.icon, CustomTrackerIcon.star);
  });
}
