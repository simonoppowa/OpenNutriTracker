import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/water_intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/weight_log_data_source.dart';
import 'package:opennutritracker/core/data/dbo/water_intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/weight_log_dbo.dart';
import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/data/repository/water_intake_repository.dart';
import 'package:opennutritracker/core/data/repository/weight_log_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_pal_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_weight_goal_entity.dart';
import 'package:opennutritracker/core/domain/entity/water_intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_weight_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_weight_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_weight_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_user_activity_usecase.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';

import '../helpers/fake_hive_db_provider.dart';
import '../helpers/fake_reload_blocs.dart';
import '../helpers/hive_test_setup.dart';

/// #1309, for water and the weight log: a glass or a weigh-in stays on the
/// day it was logged on, whatever zone the phone is in now. Food and
/// activities are covered by `time_zone_travel_day_keys_test.dart`, which
/// also explains how these tests travel: an entry is built the way Hive hands
/// it back on a phone that has since changed zone, as the instant it was
/// logged at plus the UTC offset it was logged under.
const _brazil = -180;
const _berlinSummer = 120;
const _berlinWinter = 60;
const _kiribati = 840;

DateTime _loggedAt(
  int offsetMinutes,
  int y,
  int mo,
  int d, [
  int h = 0,
  int mi = 0,
  int s = 0,
  int ms = 0,
]) => DateTime.utc(
  y,
  mo,
  d,
  h,
  mi,
  s,
  ms,
).subtract(Duration(minutes: offsetMinutes)).toLocal();

void main() {
  var boxTag = 0;

  setUpAll(registerHiveAdaptersOnce);

  group('water', () {
    late Box<WaterIntakeDBO> box;
    late WaterIntakeRepository repository;
    late GetWaterIntakeUsecase water;

    setUp(() async {
      box = await Hive.openBox<WaterIntakeDBO>(
        'travel_water_${boxTag++}',
        bytes: Uint8List(0),
      );
      repository = WaterIntakeRepository(
        WaterIntakeDataSource(FakeHiveDBProvider(waterIntakeBox: box)),
      );
      water = GetWaterIntakeUsecase(repository);
    });

    tearDown(() async {
      DayBoundaryCalc.clock = DateTime.now;
      await box.close();
    });

    /// A glass logged at [at] on a phone whose zone was at [offset].
    Future<void> glass(String id, DateTime at, int? offset, {int ml = 250}) =>
        box.put(
          id,
          WaterIntakeDBO(
            id: id,
            dateTime: at,
            amountMl: ml,
            loggedUtcOffsetMinutes: offset,
          ),
        );

    Future<List<String>> idsOn(int mo, int d, {int boundary = 0}) async => [
      for (final entry in await water.getEntriesForDay(
        DateTime(2026, mo, d),
        dayStartOffsetTotalMinutes: boundary,
      ))
        entry.id,
    ];

    test('eastward: 22:30 in UTC−3 stays on its day', () async {
      await glass('late', _loggedAt(_brazil, 2026, 4, 8, 22, 30), _brazil);

      expect(await idsOn(4, 7), isEmpty);
      expect(await idsOn(4, 8), ['late']);
      expect(await idsOn(4, 9), isEmpty);
    });

    test('westward: 10:00 in UTC+14 stays on its day', () async {
      await glass('early', _loggedAt(_kiribati, 2026, 4, 9, 10), _kiribati);

      expect(await idsOn(4, 8), isEmpty);
      expect(await idsOn(4, 9), ['early']);
    });

    test('a glass a moment either side of midnight keeps its side', () async {
      await glass(
        'before',
        _loggedAt(_brazil, 2026, 4, 8, 23, 59, 59, 999),
        _brazil,
      );
      await glass('at', _loggedAt(_brazil, 2026, 4, 9), _brazil);

      expect(await idsOn(4, 8), ['before']);
      // Water is only ever logged at "now", so midnight is a clock reading.
      expect(await idsOn(4, 9), ['at']);
      expect(await idsOn(4, 8, boundary: 4 * 60), ['before', 'at']);
    });

    test('a moved day boundary applies to the logged clock', () async {
      await glass('night', _loggedAt(_brazil, 2026, 4, 9, 3, 59), _brazil);
      await glass('morning', _loggedAt(_brazil, 2026, 4, 9, 4), _brazil);

      expect(await idsOn(4, 8, boundary: 4 * 60), ['night']);
      expect(await idsOn(4, 9, boundary: 4 * 60), ['morning']);
    });

    test('a clock the reading zone skips stays on its day', () async {
      // 02:30 does not exist on 29 March in Berlin, nor on 8 March in Los
      // Angeles, which `just test_dst` runs this in.
      await glass('eu', _loggedAt(_brazil, 2026, 3, 29, 2, 30), _brazil);
      await glass(
        'us',
        _loggedAt(_berlinWinter, 2026, 3, 8, 2, 30),
        _berlinWinter,
      );

      expect(await idsOn(3, 28), isEmpty);
      expect(await idsOn(3, 29), ['eu']);
      expect(await idsOn(3, 29, boundary: 3 * 60), isEmpty);
      expect(await idsOn(3, 28, boundary: 3 * 60), ['eu']);
      expect(await idsOn(3, 7), isEmpty);
      expect(await idsOn(3, 8), ['us']);
    });

    test('both sides of the night Berlin falls back stay on their day, '
        'read abroad', () async {
      // 02:30 twice, an hour apart, then 03:30 after the change.
      await glass(
        'first',
        _loggedAt(_berlinSummer, 2026, 10, 25, 2, 30),
        _berlinSummer,
      );
      await glass(
        'second',
        _loggedAt(_berlinWinter, 2026, 10, 25, 2, 30),
        _berlinWinter,
      );
      await glass(
        'third',
        _loggedAt(_berlinWinter, 2026, 10, 25, 3, 30),
        _berlinWinter,
      );

      expect(await idsOn(10, 25), ['first', 'second', 'third']);
      expect(await idsOn(10, 25, boundary: 3 * 60), ['third']);
      expect(await idsOn(10, 24, boundary: 3 * 60), ['first', 'second']);
    });

    test('"today" counts only the glasses logged on that date', () async {
      // Landed in the test's zone on the 9th; the evening before was the 8th.
      DayBoundaryCalc.clock = () => DateTime(2026, 4, 9, 12);
      await glass('flight', _loggedAt(_brazil, 2026, 4, 8, 22, 30), _brazil);
      await repository.addEntry(
        WaterIntakeEntity(
          id: 'here',
          dateTime: DateTime(2026, 4, 9, 11),
          amountMl: 300,
        ),
      );

      final today = await water.getTodayEntries(dayStartOffsetTotalMinutes: 0);
      expect(today.map((e) => e.id), ['here']);
    });

    test('a new glass records the zone it is logged in, and keeps it when '
        'the box is reopened', () async {
      final at = DateTime(2026, 4, 9, 11);
      final name = 'travel_water_reopen_${boxTag++}';
      Hive.init('.');
      var disk = await Hive.openBox<WaterIntakeDBO>(name);
      addTearDown(() => disk.deleteFromDisk());
      await WaterIntakeRepository(
        WaterIntakeDataSource(FakeHiveDBProvider(waterIntakeBox: disk)),
      ).addEntry(WaterIntakeEntity(id: 'here', dateTime: at, amountMl: 300));
      await disk.close();
      disk = await Hive.openBox<WaterIntakeDBO>(name);

      final stored = disk.get('here')!;
      expect(stored.loggedUtcOffsetMinutes, at.timeZoneOffset.inMinutes);
      expect(stored.dateTime, at);
    });

    test(
      'a glass stored before the offset was recorded reads as before',
      () async {
        final at = _loggedAt(_brazil, 2026, 4, 8, 22, 30);
        await glass('old', at, null);

        expect((await water.getAllEntries()).single.dateTime, at);
        expect(await idsOn(at.month, at.day), ['old']);
      },
    );

    test('undo removes the glass logged last, not the one with the latest '
        'clock', () async {
      // Logged three hours further east at 14:00, an hour before landing at
      // 12:00 on the same date.
      final landed = DateTime(2026, 4, 9, 12);
      await glass(
        'z',
        landed.subtract(const Duration(hours: 1)),
        landed.timeZoneOffset.inMinutes + 3 * 60,
      );
      await glass('a', landed, landed.timeZoneOffset.inMinutes);
      DayBoundaryCalc.clock = () => landed;
      ReloadRecorder().register();
      addTearDown(locator.reset);
      final bloc = _homeBloc(water, DeleteWaterIntakeUsecase(repository));
      addTearDown(bloc.close);

      expect(await bloc.undoLastWaterIntake(), isTrue);
      expect(box.keys, ['z']);
      expect(await bloc.undoLastWaterIntake(), isTrue);
      expect(box.keys, isEmpty);
      expect(await bloc.undoLastWaterIntake(), isFalse);
    });

    test('Trends adds a glass to the day it was logged on', () async {
      DayBoundaryCalc.clock = () => DateTime(2026, 4, 10, 12);
      await glass('a', _loggedAt(_brazil, 2026, 4, 8, 22), _brazil, ml: 300);
      await glass('b', _loggedAt(_brazil, 2026, 4, 9, 3), _brazil, ml: 200);
      await glass('c', _loggedAt(_kiribati, 2026, 4, 9, 9), _kiribati, ml: 100);

      final state = await _loadTrends(water, _NoWeight(), boundaryHours: 4);

      expect(state.waterByDay, {
        DateTime(2026, 4, 8): 500,
        DateTime(2026, 4, 9): 100,
      });
    });

    test('JSON carries the offset, so a glass keeps its day and moment', () {
      final at = _loggedAt(_brazil, 2026, 4, 8, 22, 30);
      final json =
          jsonDecode(
                jsonEncode(
                  WaterIntakeDBO(
                    id: 'late',
                    dateTime: at,
                    amountMl: 250,
                    loggedUtcOffsetMinutes: _brazil,
                  ).toJson(),
                ),
              )
              as Map<String, dynamic>;

      expect(json['dateTime'], '2026-04-08T22:30:00.000');
      expect(json['loggedUtcOffsetMinutes'], _brazil);
      final restored = WaterIntakeDBO.fromJson(json);
      expect(restored.dateTime, at);
      expect(restored.loggedUtcOffsetMinutes, _brazil);
    });
  });

  group('the weight log', () {
    late Box<WeightLogDBO> box;
    late WeightLogRepository repository;
    late AddWeightLogUsecase add;

    setUp(() async {
      box = await Hive.openBox<WeightLogDBO>(
        'travel_weight_${boxTag++}',
        bytes: Uint8List(0),
      );
      repository = WeightLogRepository(
        WeightLogDataSource(FakeHiveDBProvider(weightLogBox: box)),
      );
      add = AddWeightLogUsecase(repository, _Users());
    });

    tearDown(() => box.close());

    /// The reading for [mo]-[d] as a phone in a zone at [offset] stored it:
    /// that zone's midnight, under that day's key.
    Future<void> weighed(int offset, int mo, int d, double kg) => box.put(
      DateTime.utc(2026, mo, d).toIso8601String().substring(0, 10),
      WeightLogDBO(
        date: _loggedAt(offset, 2026, mo, d),
        weightKg: kg,
        loggedUtcOffsetMinutes: offset,
      ),
    );

    Future<Map<DateTime, double>> shown() async => {
      for (final entry in await repository.getAllEntries())
        entry.date: entry.weightKg,
    };

    test('a reading shows the day it was logged for, east and west', () async {
      await weighed(_brazil, 4, 7, 80);
      await weighed(_kiribati, 4, 9, 81);

      // Local midnights, which is what the charts window by.
      expect(await shown(), {
        DateTime(2026, 4, 7): 80,
        DateTime(2026, 4, 9): 81,
      });
      for (final entry in await repository.getAllEntries()) {
        expect(entry.filedDay, entry.date);
      }
    });

    test('readings on both clock-change days keep their day', () async {
      // Midnight comes before the change on both nights.
      await weighed(_berlinWinter, 3, 29, 80);
      await weighed(_berlinSummer, 3, 30, 81);
      await weighed(_berlinSummer, 10, 25, 82);
      await weighed(_berlinWinter, 10, 26, 83);

      expect(await shown(), {
        DateTime(2026, 3, 29): 80,
        DateTime(2026, 3, 30): 81,
        DateTime(2026, 10, 25): 82,
        DateTime(2026, 10, 26): 83,
      });
    });

    test('a weigh-in on the day before, after a flight west, is a reading of '
        'its own', () async {
      await weighed(_kiribati, 4, 9, 81);

      await add.addEntry(
        WeightLogEntity(date: DateTime(2026, 4, 8), weightKg: 80),
      );

      expect(box.keys, ['2026-04-08', '2026-04-09']);
      expect(await shown(), {
        DateTime(2026, 4, 8): 80,
        DateTime(2026, 4, 9): 81,
      });
    });

    test('a second weigh-in on the same date after a flight replaces the '
        'first', () async {
      await weighed(_kiribati, 4, 9, 81);

      await add.addEntry(
        WeightLogEntity(date: DateTime(2026, 4, 9), weightKg: 80.5),
      );

      expect(box.keys, ['2026-04-09']);
      expect(await shown(), {DateTime(2026, 4, 9): 80.5});
    });

    test('a new reading records the zone it is logged in', () async {
      final day = DateTime(2026, 7, 5);
      await add.addEntry(WeightLogEntity(date: day, weightKg: 80));

      final stored = box.get('2026-07-05')!;
      expect(stored.date, day);
      expect(stored.loggedUtcOffsetMinutes, day.timeZoneOffset.inMinutes);
    });

    test('deleting a travelled reading removes that one', () async {
      await weighed(_kiribati, 4, 9, 81);
      await weighed(_brazil, 4, 8, 80);
      final entry = (await repository.getAllEntries()).singleWhere(
        (e) => e.weightKg == 81,
      );

      await DeleteWeightLogUsecase(repository, _Users()).deleteEntry(entry);

      expect(box.keys, ['2026-04-08']);
    });

    test('a range reads the logged day, both ends included', () async {
      await weighed(_brazil, 4, 7, 79);
      await weighed(_brazil, 4, 8, 80);
      await weighed(_kiribati, 4, 9, 81);
      await weighed(_kiribati, 4, 10, 82);

      final range = await repository.getEntriesInRange(
        DateTime(2026, 4, 8),
        DateTime(2026, 4, 9),
      );
      expect(range.map((e) => e.weightKg), [80, 81]);
      final day = DateTime(2026, 4, 9);
      final one = await repository.getEntriesInRange(day, day);
      expect(one.map((e) => e.weightKg), [81]);
    });

    test(
      'a reading stored before the offset was recorded reads as before',
      () async {
        final at = _loggedAt(_kiribati, 2026, 4, 9);
        await box.put('2026-04-09', WeightLogDBO(date: at, weightKg: 81));

        final entry = (await repository.getAllEntries()).single;
        expect(entry.date, at);
        expect(entry.filedDay, DateTime(2026, 4, 9));
      },
    );

    test('Trends plots a reading on the day it was logged for', () async {
      DayBoundaryCalc.clock = () => DateTime(2026, 4, 9, 12);
      addTearDown(() => DayBoundaryCalc.clock = DateTime.now);
      await weighed(_kiribati, 4, 9, 81);
      await weighed(_kiribati, 4, 6, 80);

      final state = await _loadTrends(
        _NoWater(),
        GetWeightLogUsecase(repository),
        rangeDays: 0,
      );

      expect(state.weight.map((e) => e.date), [
        DateTime(2026, 4, 6),
        DateTime(2026, 4, 9),
      ]);
      // "All" starts on the first reading: the 6th to the 9th.
      expect(state.windowDays, 4);
    });

    /// Writes [dbos] as `weight_log.json` holds them, and restores them.
    Future<List<Map<String, dynamic>>> export(List<WeightLogDBO> dbos) async =>
        (jsonDecode(jsonEncode([for (final dbo in dbos) dbo.toJson()]))
                as List<dynamic>)
            .cast<Map<String, dynamic>>();

    Future<void> restore(List<Map<String, dynamic>> rows) =>
        repository.addAllEntries(rows.map(WeightLogDBO.fromJson).toList());

    test('a backup restores to the logged days in another zone', () async {
      await weighed(_brazil, 4, 7, 80);
      await weighed(_kiribati, 4, 9, 81);
      final rows = await export(await repository.getAllEntriesDBO());

      expect(rows.map((row) => row['date']), [
        '2026-04-07T00:00:00.000',
        '2026-04-09T00:00:00.000',
      ]);
      expect(rows.map((row) => row['loggedUtcOffsetMinutes']), [
        _brazil,
        _kiribati,
      ]);

      await box.clear();
      await restore(rows);
      expect(box.keys, ['2026-04-07', '2026-04-09']);
      expect(await shown(), {
        DateTime(2026, 4, 7): 80,
        DateTime(2026, 4, 9): 81,
      });

      // Again, over what is there: nothing doubles or moves.
      await restore(rows);
      expect(box.keys, ['2026-04-07', '2026-04-09']);
    });

    test('a backup replaces only the reading of its own day', () async {
      await add.addEntry(
        WeightLogEntity(date: DateTime(2026, 4, 8), weightKg: 80),
      );
      await restore([
        {
          'date': '2026-04-09T00:00:00.000',
          'weightKg': 81.0,
          'note': null,
          'loggedUtcOffsetMinutes': _kiribati,
        },
      ]);

      expect(await shown(), {
        DateTime(2026, 4, 8): 80,
        DateTime(2026, 4, 9): 81,
      });
    });

    test('a backup without an offset, or with one no zone has, restores to '
        'its date', () async {
      const text = '2026-04-09T00:00:00.000';
      for (final row in <Map<String, dynamic>>[
        {'date': text, 'weightKg': 81},
        {'date': text, 'weightKg': 81, 'loggedUtcOffsetMinutes': null},
        {'date': text, 'weightKg': 81, 'loggedUtcOffsetMinutes': 'x'},
        {'date': text, 'weightKg': 81, 'loggedUtcOffsetMinutes': 99999},
        {'date': '2026-04-09', 'weightKg': 81},
      ]) {
        await box.clear();
        await restore([row]);

        expect(box.keys, ['2026-04-09'], reason: '$row');
        expect(await shown(), {DateTime(2026, 4, 9): 81}, reason: '$row');
        expect(
          box.values.single.loggedUtcOffsetMinutes,
          DateTime(2026, 4, 9).timeZoneOffset.inMinutes,
          reason: '$row',
        );
      }
    });

    test('a reading without an offset is exported in the current zone', () {
      final day = DateTime(2026, 4, 9);
      final json = WeightLogDBO(date: day, weightKg: 81).toJson();

      expect(json['date'], '2026-04-09T00:00:00.000');
      expect(json['loggedUtcOffsetMinutes'], day.timeZoneOffset.inMinutes);
    });

    test('a missing or unreadable date still rejects the file', () {
      for (final date in [null, '', 'yesterday', 5]) {
        expect(
          () => WeightLogDBO.fromJson({'date': date, 'weightKg': 81}),
          throwsA(anything),
          reason: '$date',
        );
      }
    });
  });
}

Future<TrendsLoaded> _loadTrends(
  GetWaterIntakeUsecase water,
  GetWeightLogUsecase weight, {
  int boundaryHours = 0,
  int rangeDays = 7,
}) async {
  final bloc = TrendsBloc(
    _NoTrackedDays(),
    weight,
    _GetUser(),
    _Config(boundaryHours),
    water,
  );
  addTearDown(bloc.close);
  bloc.add(LoadTrendsEvent(rangeDays: rangeDays));
  final state = await bloc.stream.firstWhere((s) => s is! TrendsLoading);
  return state as TrendsLoaded;
}

UserEntity _user() => UserEntity(
  birthday: DateTime(1990),
  heightCM: 175,
  weightKG: 75,
  gender: UserGenderEntity.female,
  goal: UserWeightGoalEntity.maintainWeight,
  pal: UserPALEntity.active,
);

class _Users extends Fake implements UserRepository {
  @override
  Future<UserEntity> getUserData() async => _user();

  @override
  Future<void> updateUserData(UserEntity userEntity) async {}
}

class _GetUser extends Fake implements GetUserUsecase {
  @override
  Future<UserEntity> getUserData() async => _user();
}

class _Config extends Fake implements GetConfigUsecase {
  _Config([this.dayStartHours = 0]);

  final int dayStartHours;

  @override
  Future<ConfigEntity> getConfig() async => ConfigEntity(
    true,
    true,
    false,
    AppThemeEntity.system,
    dayStartOffsetHours: dayStartHours,
  );
}

class _NoTrackedDays extends Fake implements GetTrackedDayUsecase {
  @override
  Future<List<TrackedDayEntity>> getTrackedDaysByRange(
    DateTime start,
    DateTime end,
  ) async => [];
}

class _NoWater extends Fake implements GetWaterIntakeUsecase {
  @override
  Future<List<WaterIntakeEntity>> getAllEntries() async => [];
}

class _NoWeight extends Fake implements GetWeightLogUsecase {
  @override
  Future<List<WeightLogEntity>> getAllEntries() async => [];
}

/// Home, without the reload that follows a change.
class _HomeBloc extends HomeBloc {
  _HomeBloc(GetWaterIntakeUsecase water, DeleteWaterIntakeUsecase delete)
    : super(
        _Config(),
        _AddConfig(),
        _GetIntake(),
        _DeleteIntake(),
        _UpdateIntake(),
        _GetActivity(),
        _DeleteActivity(),
        _AddTrackedDay(),
        _GetKcalGoal(),
        _GetMacroGoal(),
        _UpdateActivity(),
        _GetUser(),
        water,
        _AddWater(),
        delete,
      );

  @override
  void add(HomeEvent event) {}
}

HomeBloc _homeBloc(
  GetWaterIntakeUsecase water,
  DeleteWaterIntakeUsecase delete,
) => _HomeBloc(water, delete);

class _AddConfig extends Fake implements AddConfigUsecase {}

class _GetIntake extends Fake implements GetIntakeUsecase {}

class _DeleteIntake extends Fake implements DeleteIntakeUsecase {}

class _UpdateIntake extends Fake implements UpdateIntakeUsecase {}

class _GetActivity extends Fake implements GetUserActivityUsecase {}

class _DeleteActivity extends Fake implements DeleteUserActivityUsecase {}

class _AddTrackedDay extends Fake implements AddTrackedDayUsecase {}

class _GetKcalGoal extends Fake implements GetKcalGoalUsecase {}

class _GetMacroGoal extends Fake implements GetMacroGoalUsecase {}

class _UpdateActivity extends Fake implements UpdateUserActivityUsecase {}

class _AddWater extends Fake implements AddWaterIntakeUsecase {}
