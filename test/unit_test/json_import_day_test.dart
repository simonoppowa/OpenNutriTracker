import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/tracked_day_reconciler.dart';
import 'package:opennutritracker/features/settings/domain/usecase/import_meals_json_usecase.dart';

import '../helpers/dst.dart';
import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

/// The day an entry of "Import meals (json)" is filed on, with the real
/// storage behind the import: the day the Diary lists it on and the row its
/// calories go to. `just test_dst` runs this file in zones that change their
/// clocks and lie on either side of UTC.
class _KcalGoal extends Fake implements GetKcalGoalUsecase {
  @override
  Future<double> getKcalGoal({
    UserEntity? userEntity,
    double? totalKcalActivitiesParam,
    double? kcalUserAdjustment,
    DateTime? day,
    bool applySchedule = true,
  }) async => 2000;
}

class _MacroGoals extends Fake implements GetMacroGoalUsecase {
  @override
  Future<double> getCarbsGoal(double totalCalorieGoal) async => 250;

  @override
  Future<double> getFatsGoal(double totalCalorieGoal) async => 70;

  @override
  Future<double> getProteinsGoal(double totalCalorieGoal) async => 100;
}

class _UnreadableConfig extends Fake implements GetConfigUsecase {
  @override
  Future<Never> getConfig() async => throw StateError('config');
}

final _springForward = DateTime(2026, 3, 29);
final _fallBack = DateTime(2026, 10, 25);

void main() {
  late Box<IntakeDBO> intakes;
  late Box<TrackedDayDBO> days;
  late Box<MealDBO> customMeals;
  late FakeHiveDBProvider db;
  late int dayStartMinutes;

  setUpAll(registerHiveAdaptersOnce);

  setUp(() async {
    Future<Box<T>> open<T>(String name) =>
        Hive.openBox<T>('json_import_day_$name', bytes: Uint8List(0));
    intakes = await open<IntakeDBO>('intakes');
    days = await open<TrackedDayDBO>('days');
    customMeals = await open<MealDBO>('custom');
    db = FakeHiveDBProvider(
      intakeBox: intakes,
      trackedDayBox: days,
      customMealBox: customMeals,
      configBox: await open<ConfigDBO>('config'),
      userActivityBox: await open<UserActivityDBO>('activities'),
    );
    dayStartMinutes = 0;
    DayBoundaryCalc.clock = () => DateTime(2026, 5, 13, 12);
  });

  tearDown(() async {
    DayBoundaryCalc.clock = DateTime.now;
    await Hive.close();
  });

  Future<void> startDayAt(int hours, [int minutes = 0]) async {
    dayStartMinutes = hours * 60 + minutes;
    await ConfigDataSource(db).setConfigDayStartOffset(hours, minutes);
  }

  Future<ImportMealsJsonResult> import(
    List<Object?> dates, {
    GetConfigUsecase? config,
  }) =>
      ImportMealsJsonUsecase(
        AddIntakeUsecase(IntakeRepository(IntakeDataSource(db))),
        AddTrackedDayUsecase(TrackedDayRepository(TrackedDayDataSource(db))),
        _KcalGoal(),
        _MacroGoals(),
        CustomMealDataSource(db),
        config ?? GetConfigUsecase(ConfigRepository(ConfigDataSource(db))),
      ).importFromJsonString(
        jsonEncode([
          for (final date in dates)
            {
              'name': 'Apple',
              'kcal': 95,
              'protein': 1,
              'carbs': 25,
              'fat': 2,
              'date': ?date,
            },
        ]),
      );

  /// Imports one entry and expects it on [day], listed and counted.
  Future<void> expectFiledOn(String day, {Object? date}) async {
    await intakes.clear();
    await days.clear();
    final reason = 'date $date, day start $dayStartMinutes min';

    final result = await import([date]);

    expect(result.errorMessages, isEmpty, reason: reason);
    expect(result.imported, 1, reason: reason);
    expect(days.keys, [day], reason: reason);
    final row = days.get(day)!;
    expect(row.day.toParsedDay(), day, reason: reason);
    expect(row.caloriesTracked, closeTo(95, 1e-6), reason: reason);
    expect(row.carbsTracked, closeTo(25, 1e-6), reason: reason);
    expect(row.fatTracked, closeTo(2, 1e-6), reason: reason);
    expect(row.proteinTracked, closeTo(1, 1e-6), reason: reason);
    final listed = await IntakeDataSource(db).getAllIntakesByDate(
      IntakeTypeDBO.snack,
      DateTime.parse('${day}T00:00:00Z'),
      dayStartOffsetHours: dayStartMinutes ~/ 60,
      dayStartOffsetMinutes: dayStartMinutes % 60,
    );
    expect(listed, hasLength(1), reason: reason);
    // The check on app start finds nothing to move.
    expect(
      await reconcileTrackedDays(db, offsetMinutes: dayStartMinutes),
      0,
      reason: reason,
    );
  }

  /// The date and time the Diary reads off the only entry.
  String clockOfEntry() =>
      intakes.values.single.loggedDateTime.toIso8601String().substring(0, 16);

  group('without a date', () {
    test(
      'is filed on the calendar day when the day starts at midnight',
      () async {
        for (final hour in [0, 1, 12, 23]) {
          DayBoundaryCalc.clock = () => DateTime(2026, 5, 13, hour, 30);
          await expectFiledOn('2026-05-13');
        }
      },
    );

    test('is filed on the day Home shows beside a later day start', () async {
      await startDayAt(4);
      DayBoundaryCalc.clock = () => DateTime(2026, 5, 13, 1);
      await expectFiledOn('2026-05-12');
      DayBoundaryCalc.clock = () => DateTime(2026, 5, 13, 3, 59, 59);
      await expectFiledOn('2026-05-12');
      DayBoundaryCalc.clock = () => DateTime(2026, 5, 13, 4);
      await expectFiledOn('2026-05-13');
    });

    test('goes by the minutes of the day start', () async {
      await startDayAt(4, 30);
      DayBoundaryCalc.clock = () => DateTime(2026, 5, 13, 4, 15);
      await expectFiledOn('2026-05-12');
      DayBoundaryCalc.clock = () => DateTime(2026, 5, 13, 4, 45);
      await expectFiledOn('2026-05-13');
    });

    test('a blank date counts as none', () async {
      await startDayAt(4);
      DayBoundaryCalc.clock = () => DateTime(2026, 5, 13, 1);
      await expectFiledOn('2026-05-12', date: '  ');
    });
  });

  group('a date without a time', () {
    test('is that date, whatever the day start and the time now', () async {
      for (final hours in [0, 4, 23]) {
        await startDayAt(hours);
        for (final hour in [1, 12]) {
          DayBoundaryCalc.clock = () => DateTime(2026, 5, 20, hour);
          await expectFiledOn('2026-05-13', date: '2026-05-13');
          await expectFiledOn('2026-05-13', date: '20260513');
          await expectFiledOn('2026-05-13', date: '2026-05-13T00:00:00');
        }
      }
    });
  });

  group('a time with an offset', () {
    test('keeps the date and time on its own clock', () async {
      for (final (text, day, clock) in [
        ('2026-05-13T20:00:00-05:00', '2026-05-13', '2026-05-13T20:00'),
        ('2026-05-13T23:30:00-1200', '2026-05-13', '2026-05-13T23:30'),
        ('2026-05-13T00:30:00+14:00', '2026-05-13', '2026-05-13T00:30'),
        ('2026-05-13T23:30:00.250+05:30', '2026-05-13', '2026-05-13T23:30'),
        ('2026-05-13T00:30:00+00:00', '2026-05-13', '2026-05-13T00:30'),
        ('2026-05-13 08:15+02', '2026-05-13', '2026-05-13T08:15'),
      ]) {
        await expectFiledOn(day, date: text);
        expect(clockOfEntry(), clock, reason: text);
      }
    });

    test('before the day start belongs to the day before', () async {
      await startDayAt(4);
      for (final offset in ['-05:00', '+14:00', '']) {
        await expectFiledOn('2026-05-12', date: '2026-05-13T01:00:00$offset');
        await expectFiledOn('2026-05-12', date: '2026-05-13T03:59:00$offset');
        await expectFiledOn('2026-05-13', date: '2026-05-13T04:00:00$offset');
        // A bare midnight names the day, here as everywhere in the app.
        await expectFiledOn('2026-05-13', date: '2026-05-13T00:00:00$offset');
      }
    });
  });

  test('a time in UTC is read on the local clock', () async {
    for (final hour in [0, 3, 11, 22]) {
      final text = '2026-05-13T${'$hour'.padLeft(2, '0')}:30:00Z';
      final local = DateTime.utc(2026, 5, 13, hour, 30).toLocal();
      await startDayAt(0);
      await expectFiledOn(local.toParsedDay(), date: text);
      expect(clockOfEntry(), local.toIso8601String().substring(0, 16));
      await startDayAt(4);
      await expectFiledOn(DayBoundaryCalc.dayKeyOf(local, 4 * 60), date: text);
    }
  });

  test('entries of one paste each go to their own day', () async {
    await startDayAt(4);
    DayBoundaryCalc.clock = () => DateTime(2026, 5, 13, 1);

    final result = await import([
      null,
      '2026-05-12T20:00:00-05:00',
      'yesterday',
      '2026-05-13',
    ]);

    expect(result.imported, 3);
    expect(result.errorMessages.single, startsWith('Entry 3: date must be'));
    expect(days.keys, unorderedEquals(['2026-05-12', '2026-05-13']));
    expect(days.get('2026-05-12')!.caloriesTracked, closeTo(190, 1e-6));
    expect(days.get('2026-05-13')!.caloriesTracked, closeTo(95, 1e-6));
  });

  test('a text that is no date is reported and nothing is stored', () async {
    for (final text in [
      'yesterday',
      '13.05.2026',
      '2026-05-13T20:00:00-05:00 or so',
      '2026-05-13T20:00:00 Europe/Berlin',
      'Z',
      '-05:00',
      {'day': 13},
    ]) {
      final result = await import([text]);

      expect(result.imported, 0, reason: '$text');
      expect(result.errorMessages.single, contains('date must be ISO-8601'));
    }
    expect(intakes.values, isEmpty);
    expect(days.values, isEmpty);
    expect(customMeals.values, isEmpty);
  });

  test('nothing is stored when the day start cannot be read', () async {
    await expectLater(
      import([null], config: _UnreadableConfig()),
      throwsStateError,
    );
    expect(intakes.values, isEmpty);
    expect(days.values, isEmpty);
    expect(customMeals.values, isEmpty);

    await expectFiledOn('2026-05-13');
  });

  group('the night the clocks go forward', () {
    test('no date and a UTC time go by the clock on the wall', () async {
      await startDayAt(4);
      DayBoundaryCalc.clock = () => DateTime(2026, 3, 29, 3, 30);
      await expectFiledOn('2026-03-28');
      DayBoundaryCalc.clock = () => DateTime(2026, 3, 29, 4, 30);
      await expectFiledOn('2026-03-29');
      // 01:30, 03:30 and 04:30 in Berlin.
      await expectFiledOn('2026-03-28', date: '2026-03-29T00:30:00Z');
      await expectFiledOn('2026-03-28', date: '2026-03-29T01:30:00Z');
      await expectFiledOn('2026-03-29', date: '2026-03-29T02:30:00Z');
      await expectFiledOn('2026-03-29', date: '2026-03-29');
    });

    test('a time elsewhere in the skipped hour keeps its clock', () async {
      await startDayAt(3);
      await expectFiledOn('2026-03-28', date: '2026-03-29T02:30:00-05:00');
      expect(clockOfEntry(), '2026-03-29T02:30');
      await expectFiledOn('2026-03-29', date: '2026-03-29T03:30:00-05:00');
    });
  }, skip: skipUnlessDayHas(_springForward, 23, 'spring-forward'));

  group('the night the clocks go back', () {
    test('both passes of the repeated hour go to the same day', () async {
      for (final (start, day) in [(2, '2026-10-25'), (4, '2026-10-24')]) {
        await startDayAt(start);
        for (final text in [
          '2026-10-25T00:30:00Z',
          '2026-10-25T01:30:00Z',
          '2026-10-25T02:30:00+02:00',
          '2026-10-25T02:30:00+01:00',
          '2026-10-25T02:30:00-05:00',
          '2026-10-25T02:30:00',
        ]) {
          await expectFiledOn(day, date: text);
          expect(clockOfEntry(), '2026-10-25T02:30', reason: text);
        }
      }
    });

    test('no date goes by the clock on the wall', () async {
      await startDayAt(4);
      DayBoundaryCalc.clock = () => DateTime(2026, 10, 25, 3, 30);
      await expectFiledOn('2026-10-24');
      DayBoundaryCalc.clock = () => DateTime(2026, 10, 25, 4, 30);
      await expectFiledOn('2026-10-25');
      await expectFiledOn('2026-10-25', date: '2026-10-25');
    });
  }, skip: skipUnlessDayHas(_fallBack, 25, 'fall-back'));
}
