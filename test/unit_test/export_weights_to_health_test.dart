import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/health/health_export_records.dart';
import 'package:opennutritracker/core/data/data_source/health/health_service.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_data_source.dart';
import 'package:opennutritracker/core/data/data_source/water_intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/weight_log_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/weight_log_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/health_export_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/data/repository/water_intake_repository.dart';
import 'package:opennutritracker/core/data/repository/weight_log_repository.dart';
import 'package:opennutritracker/core/domain/entity/water_intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_weight_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_weight_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/export_diary_to_health_usecase.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';

import '../fixture/user_entity_fixtures.dart';
import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

/// Keeps weights and water as the real store does: a window is cleared first
/// and then written.
class _FakeHealthService extends Fake implements HealthService {
  final weights = <ExportedWeight>[];
  final water = <ExportedWater>[];
  int replaceCalls = 0;
  bool permitted = true;
  bool refuse = false;

  @override
  Future<bool> hasExportPermissions() async => permitted;

  @override
  Future<Set<ExportedNutrient>> writableNutrients() async =>
      ExportedNutrient.values.toSet();

  @override
  Future<void> replaceExportedDay({
    required DateTime from,
    required DateTime to,
    required List<ExportedMeal> meals,
    required List<ExportedWater> water,
    required List<ExportedWeight> weights,
  }) async {
    replaceCalls++;
    bool inWindow(DateTime time) => !time.isBefore(from) && time.isBefore(to);
    this.weights.removeWhere((weight) => inWindow(weight.time));
    this.water.removeWhere((drink) => inWindow(drink.time));
    if (refuse) throw StateError('refused after the clear');
    for (final weight in weights) {
      if (weight.kilograms < 0 || weight.kilograms > 1000) {
        throw StateError('${weight.kilograms} kg is out of range');
      }
    }
    this.weights.addAll(weights);
    this.water.addAll(water);
  }

  @override
  Future<void> clearExported({required DateTime from, required DateTime to}) =>
      replaceExportedDay(
        from: from,
        to: to,
        meals: const [],
        water: const [],
        weights: const [],
      );

  Map<DateTime, double> get held => {
    for (final weight in weights) weight.time: weight.kilograms,
  };
}

/// The weight part of the export (#1639). How days are mirrored in general is
/// in export_diary_to_health_usecase_test.dart.
void main() {
  // Today on the real clock too: the use cases tell today by that.
  final real = DateTime.now();
  final today = DateTime(real.year, real.month, real.day);
  final yesterday = DateTime(real.year, real.month, real.day - 1);
  final now = today.add(const Duration(hours: 14, minutes: 5));
  final yesterdayNoon = DateTime(real.year, real.month, real.day - 1, 12);

  late FakeHiveDBProvider provider;
  late ConfigDataSource config;
  late WeightLogRepository log;
  late WaterIntakeRepository water;
  late _FakeHealthService store;
  late ExportDiaryToHealthUsecase export;
  late AddWeightLogUsecase add;
  late DeleteWeightLogUsecase delete;
  var tag = 0;

  ExportDiaryToHealthUsecase newExport() => ExportDiaryToHealthUsecase(
    HealthExportRepository(store),
    ConfigRepository(config),
    IntakeRepository(IntakeDataSource(provider)),
    water,
    log,
    provider,
  );

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    registerHiveAdaptersOnce();
    tag++;
    Future<Box<T>> open<T>(String name) =>
        Hive.openBox<T>('weight_export_${name}_$tag', bytes: Uint8List(0));
    provider = FakeHiveDBProvider(
      configBox: await open('config'),
      intakeBox: await open('intake'),
      waterIntakeBox: await open('water'),
      weightLogBox: await open('weight'),
      userBox: await open('user'),
    );
    config = ConfigDataSource(provider);
    await config.initializeConfig();
    log = WeightLogRepository(WeightLogDataSource(provider));
    water = WaterIntakeRepository(WaterIntakeDataSource(provider));
    final users = UserRepository(UserDataSource(provider));
    await users.updateUserData(
      UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight,
    );
    store = _FakeHealthService();
    export = newExport();
    add = AddWeightLogUsecase(log, users, healthExport: export);
    delete = DeleteWeightLogUsecase(log, users, healthExport: export);
    ExportDiaryToHealthUsecase.clock = () => now;
    await config.setConfigHealthExportEnabled(true);
  });

  tearDown(() async {
    ExportDiaryToHealthUsecase.clock = DateTime.now;
    await Hive.close();
  });

  Future<void> save(DateTime day, double kg) =>
      add.addEntry(WeightLogEntity(date: day, weightKg: kg));

  /// As the settings screen does it.
  Future<void> switchOn() async {
    await export.rewriteRecentDays();
    await config.setConfigHealthExportEnabled(true);
  }

  test("today's weight is written with the time it was logged at, next to "
      "the day's water", () async {
    await water.addEntry(
      WaterIntakeEntity(id: 'w', dateTime: now, amountMl: 250),
    );
    await save(today, 80.4);

    expect(await export.exportNow(), 1);
    expect(store.held, {now: 80.4});
    expect(store.water.single.millilitres, 250);

    expect(await export.exportNow(), 0);
    expect(store.replaceCalls, 1);
  });

  test('a weight for another day is written at its noon', () async {
    await save(yesterday, 81);
    await export.exportNow();
    expect(store.held, {yesterdayNoon: 81});
  });

  test('a later weight of the same day replaces the first, at the first '
      'time', () async {
    await save(today, 80);
    await export.exportNow();

    final later = now.add(const Duration(hours: 3));
    ExportDiaryToHealthUsecase.clock = () => later;
    await save(today, 79.5);
    await export.exportNow();
    expect(store.held, {now: 79.5});
  });

  test(
    'a deleted weight is removed, and what else the day has stays',
    () async {
      await water.addEntry(
        WaterIntakeEntity(id: 'w', dateTime: now, amountMl: 250),
      );
      await save(today, 80);
      await export.exportNow();

      await delete.deleteEntry((await log.getEntry(today))!);
      await export.exportNow();
      expect(store.held, isEmpty);
      expect(store.water, hasLength(1));
      expect((await config.getConfig()).healthWeightTimes, isEmpty);
    },
  );

  test('weights logged before the export was on are not written, also next to '
      'one that is', () async {
    await config.setConfigHealthExportEnabled(false);
    await save(today, 80);
    await save(yesterday, 81);
    await switchOn();
    expect(await export.exportNow(), 0);
    expect(store.replaceCalls, 0);

    await save(yesterday, 82);
    await export.exportNow();
    expect(store.held, {yesterdayNoon: 82});
  });

  test(
    'switched off, the export leaves what it wrote and takes nothing on',
    () async {
      await save(today, 80);
      await export.exportNow();
      await config.setConfigHealthExportEnabled(false);

      await save(yesterday, 81);
      expect(await export.exportNow(), 0);
      expect(store.held, {now: 80.0});
    },
  );

  test('a weight changed or deleted while the export was off is taken out '
      'once it is on again, not written', () async {
    await save(today, 80);
    await save(yesterday, 81);
    await export.exportNow();
    await config.setConfigHealthExportEnabled(false);

    await save(today, 79);
    await delete.deleteEntry((await log.getEntry(yesterday))!);
    // Logged again: still while it was off.
    await save(yesterday, 77);

    await switchOn();
    await export.exportNow();
    expect(store.held, isEmpty);
  });

  test('an untouched weight is written again when the export is switched back '
      'on', () async {
    await save(today, 80);
    await export.exportNow();
    await config.setConfigHealthExportEnabled(false);
    store.weights.clear();

    await switchOn();
    await export.exportNow();
    expect(store.held, {now: 80.0});
  });

  test('without access nothing is deleted or written, and the weight follows '
      'once it is back', () async {
    await save(today, 80);
    await export.exportNow();

    store.permitted = false;
    await save(today, 79);
    await expectLater(
      export.exportNow(),
      throwsA(isA<HealthExportPermissionException>()),
    );
    expect(store.held, {now: 80.0});
    expect((await log.getEntry(today))!.weightKg, 79);

    store.permitted = true;
    await export.exportNow();
    expect(store.held, {now: 79.0});
  });

  test('a failed write is done again by the next start of the app', () async {
    store.refuse = true;
    await save(today, 80);
    await expectLater(export.exportNow(), throwsStateError);
    expect(store.held, isEmpty);

    store.refuse = false;
    await newExport().exportNow();
    expect(store.held, {now: 80.0});
  });

  test('a weight no store can hold costs the day nothing else', () async {
    await water.addEntry(
      WaterIntakeEntity(id: 'w', dateTime: now, amountMl: 250),
    );
    await save(today, 1000.5);
    await export.exportNow();
    expect(store.held, isEmpty);
    expect(store.water, hasLength(1));
  });

  test('a weight entered for a day further back than the meals go is written '
      'too, and can be deleted', () async {
    final day = DateTime(real.year, real.month, real.day - 60);
    await config.setConfigHealthExportEnabled(false);
    await save(DateTime(real.year, real.month, real.day - 61), 82);
    await switchOn();
    await save(day, 81);
    expect(await export.exportNow(), 1);
    expect(store.held, {DateTime(day.year, day.month, day.day, 12): 81.0});

    await delete.deleteEntry((await log.getEntry(day))!);
    await export.exportNow();
    expect(store.held, isEmpty);
  });

  test(
    'a weight that waited for access longer than that is still written',
    () async {
      store.permitted = false;
      await save(today, 80);
      await expectLater(
        export.exportNow(),
        throwsA(isA<HealthExportPermissionException>()),
      );

      ExportDiaryToHealthUsecase.clock = () =>
          now.add(const Duration(days: 45));
      store.permitted = true;
      await export.exportNow();
      expect(store.held, {now: 80.0});
    },
  );

  test('a weight is written where a clear of its day reaches it, also on the '
      'nights the clock changes', () async {
    // Each hour of the days around both changes of 2026, in the zone the
    // tests run in; one without changes has nothing to show here.
    await config.setConfigDayStartOffsetHours(4);
    for (final start in [DateTime(2026, 3, 27), DateTime(2026, 10, 23)]) {
      for (var hour = 0; hour < 96; hour++) {
        final time = start.add(Duration(hours: hour, minutes: 30));
        final day = DateTime(time.year, time.month, time.day);
        ExportDiaryToHealthUsecase.clock = () =>
            time.add(const Duration(days: 1));
        await log.addEntry(WeightLogEntity(date: day, weightKg: 80));
        await config.setConfigHealthWeightTime(day.toParsedDay(), time);
        await export.exportNow();
        expect(store.weights, hasLength(1), reason: '$time');

        await delete.deleteEntry((await log.getEntry(day))!);
        await export.exportNow();
        expect(store.weights, isEmpty, reason: '$time');
      }
    }
  });

  test('weighed before the day boundary, today and yesterday share a diary '
      'day and both stay', () async {
    final night = today.add(const Duration(hours: 1));
    ExportDiaryToHealthUsecase.clock = () => night;
    await config.setConfigDayStartOffsetHours(4);
    await save(yesterday, 81);
    await save(today, 80);

    await export.exportNow();
    expect(store.held, {yesterdayNoon: 81.0, night: 80.0});
    expect(await export.exportNow(), 0);

    // The boundary goes back: each moves to its own day, once.
    await config.setConfigDayStartOffsetHours(0);
    await export.exportNow();
    expect(store.weights, hasLength(2));
    expect(store.held, {yesterdayNoon: 81.0, night: 80.0});
  });

  test('a restored backup is not written, except over a weight that is '
      'already part of the export', () async {
    await save(today, 80);
    await log.addAllEntries([
      for (final (day, kg) in [(today, 70.0), (yesterday, 71.0)])
        WeightLogDBO.fromWeightLogEntity(
          WeightLogEntity(date: day, weightKg: kg),
        ),
    ]);
    await export.exportNow();
    expect(store.held, {now: 70.0});
  });

  test('deleting the data or the profile removes the weights too', () async {
    await save(today, 80);
    await save(yesterday, 81);
    await export.exportNow();

    expect(await export.clearProfile(provider.activeProfileId), isTrue);
    expect(store.held, isEmpty);
  });

  test('a clear the store refuses is reported', () async {
    await save(today, 80);
    await export.exportNow();
    store.refuse = true;
    expect(await export.clearProfile(provider.activeProfileId), isFalse);
  });

  group('a change that fails is put back for the health store too:', () {
    Future<void> failingSave(DateTime day, double kg) => expectLater(
      add.putBackOnFailure(day, () async {
        await save(day, kg);
        throw StateError('disk full');
      }),
      throwsStateError,
    );

    test('a new weight is not written', () async {
      await failingSave(today, 80);
      expect(await log.getEntry(today), isNull);
      expect(await export.exportNow(), 0);
    });

    test('an exported one keeps its value and time', () async {
      await save(today, 80);
      await export.exportNow();
      await failingSave(today, 60);
      expect(await export.exportNow(), 0);
      expect(store.held, {now: 80.0});
    });

    test(
      'an exported one stays, also when the export was off by then',
      () async {
        await save(today, 80);
        await export.exportNow();
        await config.setConfigHealthExportEnabled(false);
        await failingSave(today, 60);

        await switchOn();
        await export.exportNow();
        expect(store.held, {now: 80.0});
      },
    );

    test('one from before the export does not join it', () async {
      await config.setConfigHealthExportEnabled(false);
      await save(today, 80);
      await switchOn();
      await failingSave(today, 60);
      expect((await log.getEntry(today))!.weightKg, 80);
      expect(await export.exportNow(), 0);
    });
  });

  test('a weight saved as the profile switched is not noted for the other '
      'one', () async {
    final startedOn = ProfileStamp.now();
    await withProfileSwitchLock(() async {});
    await export.weightSaved(today, startedOn: startedOn);
    expect((await config.getConfig()).healthWeightTimes, isNull);
  });

  test('a config that cannot be written does not make the save fail', () async {
    await Hive.box<ConfigDBO>('weight_export_config_$tag').close();
    await save(today, 80);
    expect((await log.getEntry(today))!.weightKg, 80);
    await add.putBackOnFailure(today, () => save(today, 81));
    expect((await log.getEntry(today))!.weightKg, 81);
  });

  test('the noted time is one the config box keeps exactly', () async {
    ExportDiaryToHealthUsecase.clock = () =>
        now.add(const Duration(microseconds: 1500));
    await save(today, 80);
    final noted = (await config.getConfig()).healthWeightTimes!;
    expect(noted, {
      today.toParsedDay(): now.add(const Duration(milliseconds: 1)),
    });
  });
}
