import 'dart:typed_data';

import 'package:flutter/material.dart' show DateUtils;
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/hidden_recent_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/recipe_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/move_intake_totals_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_user_activity_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';

import '../helpers/dst.dart';
import '../helpers/fake_hive_db_provider.dart';
import '../helpers/fake_reload_blocs.dart';
import '../helpers/hive_test_setup.dart';

/// Counts the writes and fails the one it is told to.
class _Disk {
  int writes = 0;
  int? failing;

  /// Whether the change that fails has reached the object Hive keeps in
  /// memory, as a real write that fails leaves it.
  bool changesMemory = true;

  Future<T> write<T>(Future<T> Function() write) async {
    final fails = ++writes == failing;
    if (fails && !changesMemory) throw StateError('disk full');
    final result = await write();
    if (fails) throw StateError('disk full');
    return result;
  }
}

class _Intakes extends IntakeDataSource {
  final _Disk disk;
  _Intakes(super.db, this.disk);

  @override
  Future<IntakeDBO?> updateIntake(
    String intakeId,
    Map<String, dynamic> fields,
  ) => disk.write(() => super.updateIntake(intakeId, fields));
}

class _Days extends TrackedDayDataSource {
  final _Disk disk;
  _Days(super.db, this.disk);

  @override
  Future<bool> saveTrackedDayIfAbsent(TrackedDayDBO trackedDayDBO) =>
      disk.write(() => super.saveTrackedDayIfAbsent(trackedDayDBO));

  @override
  Future<void> addDayCaloriesTracked(DateTime day, double addCalories) =>
      disk.write(() => super.addDayCaloriesTracked(day, addCalories));

  @override
  Future<void> decreaseDayCaloriesTracked(DateTime day, double calories) =>
      disk.write(() => super.decreaseDayCaloriesTracked(day, calories));

  @override
  Future<void> addDayMacroTracked(
    DateTime day, {
    double? carbsAmount,
    double? fatAmount,
    double? proteinAmount,
  }) => disk.write(
    () => super.addDayMacroTracked(
      day,
      carbsAmount: carbsAmount,
      fatAmount: fatAmount,
      proteinAmount: proteinAmount,
    ),
  );

  @override
  Future<void> removeDayMacroTracked(
    DateTime day, {
    double? carbsAmount,
    double? fatAmount,
    double? proteinAmount,
  }) => disk.write(
    () => super.removeDayMacroTracked(
      day,
      carbsAmount: carbsAmount,
      fatAmount: fatAmount,
      proteinAmount: proteinAmount,
    ),
  );
}

/// Aims at 2000 kcal, and at 2600 on Saturdays.
class _KcalGoal extends Fake implements GetKcalGoalUsecase {
  @override
  Future<double> getKcalGoal({
    UserEntity? userEntity,
    double? totalKcalActivitiesParam,
    double? kcalUserAdjustment,
    DateTime? day,
    bool applySchedule = true,
  }) async {
    expect(totalKcalActivitiesParam, 0);
    return day?.weekday == DateTime.saturday ? 2600 : 2000;
  }
}

class _MacroGoal extends Fake implements GetMacroGoalUsecase {
  @override
  Future<double> getCarbsGoal(double totalCalorieGoal) async =>
      totalCalorieGoal / 8;

  @override
  Future<double> getFatsGoal(double totalCalorieGoal) async =>
      totalCalorieGoal / 30;

  @override
  Future<double> getProteinsGoal(double totalCalorieGoal) async =>
      totalCalorieGoal / 20;
}

class _FakeGetUserActivity extends Fake implements GetUserActivityUsecase {}

class _FakeDeleteUserActivity extends Fake
    implements DeleteUserActivityUsecase {}

class _FakeUpdateUserActivity extends Fake
    implements UpdateUserActivityUsecase {}

class _FakeGetUser extends Fake implements GetUserUsecase {}

class _FakeGetWaterIntake extends Fake implements GetWaterIntakeUsecase {}

class _FakeAddWaterIntake extends Fake implements AddWaterIntakeUsecase {}

class _FakeDeleteWaterIntake extends Fake implements DeleteWaterIntakeUsecase {}

/// [grams] of a food with 500 kcal, 60 g carbs, 30 g fat and 5 g protein per
/// 100 g.
IntakeEntity _food(String id, DateTime dateTime, {double grams = 40}) =>
    IntakeEntity(
      id: id,
      unit: 'g',
      amount: grams,
      type: IntakeTypeEntity.snack,
      meal: MealEntity(
        code: null,
        name: id,
        url: null,
        mealQuantity: '100',
        mealUnit: 'g',
        servingQuantity: 100,
        servingUnit: 'g',
        servingSize: null,
        nutriments: const MealNutrimentsEntity(
          energyKcal100: 500,
          carbohydrates100: 60,
          fat100: 30,
          proteins100: 5,
          sugars100: null,
          saturatedFat100: null,
          fiber100: null,
        ),
        source: MealSourceEntity.custom,
      ),
      dateTime: dateTime,
    );

/// An edit that gives an entry another date moves it, and what it counts, to
/// that day: after every success and every failure each day's totals are those
/// of the entries listed on it.
void main() {
  var boxTag = 0;

  late _Disk disk;
  late Box<TrackedDayDBO> days;
  late Box<IntakeDBO> intakes;
  late ConfigDataSource config;
  late IntakeDataSource intakeSource;
  late TrackedDayDataSource daySource;
  late HomeBloc home;
  late CalendarDayBloc diary;

  setUpAll(registerHiveAdaptersOnce);

  setUp(() async {
    final tag = boxTag++;
    Future<Box<T>> open<T>(String name) =>
        Hive.openBox<T>('move_entry_${name}_$tag', bytes: Uint8List(0));
    days = await open('day');
    intakes = await open('intake');
    final db = FakeHiveDBProvider(
      configBox: await open<ConfigDBO>('config'),
      intakeBox: intakes,
      trackedDayBox: days,
    );
    disk = _Disk();
    config = ConfigDataSource(db);
    await config.initializeConfig();
    intakeSource = IntakeDataSource(db);
    daySource = TrackedDayDataSource(db);

    final configRepository = ConfigRepository(config);
    final getConfig = GetConfigUsecase(configRepository);
    final intakeRepository = IntakeRepository(_Intakes(db, disk));
    final dayRepository = TrackedDayRepository(_Days(db, disk));
    final addTrackedDay = AddTrackedDayUsecase(dayRepository);
    final getIntake = GetIntakeUsecase(
      intakeRepository,
      RecipeRepository(RecipeDataSource(db)),
      HiddenRecentDataSource(db),
    );
    final moveTotals = MoveIntakeTotalsUsecase(
      addTrackedDay,
      getConfig,
      _KcalGoal(),
      _MacroGoal(),
    );
    ReloadRecorder().register();
    home = HomeBloc(
      getConfig,
      AddConfigUsecase(configRepository),
      getIntake,
      DeleteIntakeUsecase(intakeRepository),
      UpdateIntakeUsecase(intakeRepository),
      _FakeGetUserActivity(),
      _FakeDeleteUserActivity(),
      addTrackedDay,
      _KcalGoal(),
      _MacroGoal(),
      _FakeUpdateUserActivity(),
      _FakeGetUser(),
      _FakeGetWaterIntake(),
      _FakeAddWaterIntake(),
      _FakeDeleteWaterIntake(),
      moveIntakeTotals: moveTotals,
    );
    diary = CalendarDayBloc(
      _FakeGetUserActivity(),
      getIntake,
      DeleteIntakeUsecase(intakeRepository),
      _FakeDeleteUserActivity(),
      GetTrackedDayUsecase(dayRepository),
      addTrackedDay,
      UpdateIntakeUsecase(intakeRepository),
      _FakeUpdateUserActivity(),
      getConfig,
      AddConfigUsecase(configRepository),
      moveIntakeTotals: moveTotals,
    );
  });

  tearDown(() async {
    await home.close();
    await diary.close();
    await GetIt.instance.reset();
  });

  /// Logs [food] as the app does: the entry, and its share of its day.
  Future<void> log(IntakeEntity food) async {
    await intakeSource.addIntake(IntakeDBO.fromIntakeEntity(food));
    final day = food.dateTime;
    await daySource.saveTrackedDayIfAbsent(
      TrackedDayDBO(day: day, calorieGoal: 1900, caloriesTracked: 0),
    );
    await daySource.addDayCaloriesTracked(day, food.totalKcal);
    await daySource.addDayMacroTracked(
      day,
      carbsAmount: food.totalCarbsGram,
      fatAmount: food.totalFatsGram,
      proteinAmount: food.totalProteinsGram,
    );
  }

  Future<List<IntakeDBO>> listedOn(DateTime day) async {
    final offset = (await config.getConfig()).dayStartOffsetHours ?? 0;
    return intakeSource.getAllIntakesByDate(
      IntakeTypeDBO.snack,
      day,
      dayStartOffsetHours: offset,
    );
  }

  /// Every row holds the sums of the entries the Diary lists on its day, and
  /// every entry's day has a row.
  Future<void> expectTotalsMatchEntries() async {
    var listed = 0;
    for (final MapEntry(:key, value: row) in days.toMap().entries) {
      final entries = [
        for (final dbo in await listedOn(DateTime.parse('$key')))
          IntakeEntity.fromIntakeDBO(dbo),
      ];
      listed += entries.length;
      double sum(double Function(IntakeEntity) of) =>
          entries.fold(0, (total, entry) => total + of(entry));
      void same(double? actual, double expected, String what) =>
          expect(actual ?? 0, closeTo(expected, 1e-9), reason: '$what on $key');
      same(row.caloriesTracked, sum((it) => it.totalKcal), 'kcal');
      same(row.carbsTracked, sum((it) => it.totalCarbsGram), 'carbs');
      same(row.fatTracked, sum((it) => it.totalFatsGram), 'fat');
      same(row.proteinTracked, sum((it) => it.totalProteinsGram), 'protein');
    }
    expect(listed, intakes.length);
  }

  IntakeDBO bar() => intakes.values.singleWhere((it) => it.id == 'bar');

  for (final page in ['Home', 'the Diary']) {
    Future<({bool stored, DateTime? movedTo})> edit(
      Map<String, dynamic> fields,
      DateTime shownOn,
    ) => page == 'Home'
        ? home.updateIntakeItem('bar', fields)
        : diary.updateIntakeItem('bar', fields, shownOn);

    group('on $page', () {
      final thursday = DateTime(2026, 12, 10);
      final saturday = DateTime(2026, 12, 12);
      final eaten = DateTime(2026, 12, 12, 20);

      Future<void> logBar() async {
        await log(_food('bar', DateTime(2026, 12, 10, 9)));
        await log(_food('bread', DateTime(2026, 12, 10, 12), grams: 70));
      }

      for (final (name, hasRow, writes) in [
        ('a tracked day', true, 5),
        ('a day without a row', false, 6),
      ]) {
        test('moves to $name', () async {
          await logBar();
          if (hasRow) await log(_food('soup', saturday, grams: 200));

          final result = await edit({
            'amount': 60.0,
            'dateTime': eaten,
          }, thursday);

          expect(result, (stored: true, movedTo: saturday));
          expect(disk.writes, writes);
          expect(bar().dateTime, eaten);
          expect(bar().amount, 60);
          expect(days.get('2026-12-10')!.caloriesTracked, closeTo(350, 1e-9));
          await expectTotalsMatchEntries();
        });

        for (var failing = 1; failing <= writes; failing++) {
          for (final changesMemory in [true, false]) {
            test('moves nothing to $name when write $failing fails '
                '${changesMemory ? 'after' : 'before'} it changed '
                'the record', () async {
              await logBar();
              if (hasRow) await log(_food('soup', saturday, grams: 200));
              disk
                ..failing = failing
                ..changesMemory = changesMemory;

              await expectLater(
                edit({'amount': 60.0, 'dateTime': eaten}, thursday),
                throwsStateError,
              );

              expect(bar().dateTime, DateTime(2026, 12, 10, 9));
              expect(bar().amount, 40);
              expect(
                bar().loggedUtcOffsetMinutes,
                DateTime(2026, 12, 10, 9).timeZoneOffset.inMinutes,
              );
              await expectTotalsMatchEntries();

              // Tried again, it is counted once.
              disk.failing = null;
              await edit({'amount': 60.0, 'dateTime': eaten}, thursday);
              await expectTotalsMatchEntries();
              expect(
                days.get('2026-12-12')!.caloriesTracked,
                closeTo(hasRow ? 1300 : 300, 1e-9),
              );
            });
          }
        }
      }

      test('a new row gets the goals of its own weekday', () async {
        await logBar();
        await edit({'amount': 40.0, 'dateTime': eaten}, thursday);

        final row = days.get('2026-12-12')!;
        expect(row.calorieGoal, 2600);
        expect(row.carbsGoal, 325);
        expect(row.proteinGoal, 130);
      });

      test('the entry is on the picked day also when it was logged in '
          'another time zone', () async {
        // Ten hours from here, the day the entry is listed on is that of its
        // own clock (#1309). The picked moment is one of this phone's.
        final logged = DateTime(2026, 12, 10, 9);
        final here = logged.timeZoneOffset.inMinutes;
        for (final there in [here - 600, here + 600]) {
          await intakes.clear();
          await days.clear();
          final dbo = IntakeDBO.fromIntakeEntity(_food('bar', logged))
            ..dateTime = logged.add(Duration(minutes: here - there))
            ..loggedUtcOffsetMinutes = there;
          await intakeSource.addIntake(dbo);
          await daySource.saveTrackedDayIfAbsent(
            TrackedDayDBO(
              day: thursday,
              calorieGoal: 1900,
              caloriesTracked: 200,
              carbsTracked: 24,
              fatTracked: 12,
              proteinTracked: 2,
            ),
          );
          await expectTotalsMatchEntries();

          final result = await edit({
            'amount': 40.0,
            'dateTime': eaten,
          }, thursday);

          expect(result.movedTo, saturday);
          final stored = IntakeEntity.fromIntakeDBO(bar());
          expect(stored.dateTime, eaten);
          expect(bar().loggedUtcOffsetMinutes, eaten.timeZoneOffset.inMinutes);
          expect(await listedOn(saturday), hasLength(1));
          await expectTotalsMatchEntries();
        }
      });

      test('a day without a time takes the zone back off', () async {
        await logBar();
        await edit({
          'amount': 40.0,
          'dateTime': DateTime.utc(2026, 12, 12),
        }, thursday);

        expect(bar().loggedUtcOffsetMinutes, isNull);
        expect(await listedOn(saturday), hasLength(1));
        await expectTotalsMatchEntries();
      });

      for (final (from, to) in [
        // 03:30 on the night of a change is the day before under 04:00.
        (DateTime(2026, 10, 24, 12), DateTime(2026, 10, 26, 12)),
        (DateTime(2026, 10, 26, 12), DateTime(2026, 10, 25, 3, 30)),
        (DateTime(2026, 3, 30, 12), DateTime(2026, 3, 28, 12)),
        (DateTime(2026, 3, 27, 12), DateTime(2026, 3, 29, 3, 30)),
      ]) {
        test('moves across a clock change under a 04:00 day start: '
            '$from to $to', () async {
          await config.setConfigDayStartOffset(4, 0);
          await log(_food('bar', from));
          await log(_food('bread', from, grams: 70));
          final target = to.hour < 4
              ? DateTime(to.year, to.month, to.day - 1)
              : DateUtils.dateOnly(to);

          final result = await edit({
            'amount': 40.0,
            'dateTime': to,
          }, DateUtils.dateOnly(from));

          expect(result, (stored: true, movedTo: target));
          expect(bar().loggedUtcOffsetMinutes, to.timeZoneOffset.inMinutes);
          expect(await listedOn(target), hasLength(1));
          await expectTotalsMatchEntries();
        }, skip: skipUnlessDayHas(DateTime(2026, 10, 25), 25, 'clock change'));
      }

      test('a time before the day start moves the entry a day back', () async {
        await config.setConfigDayStartOffset(4, 0);
        await logBar();

        final result = await edit({
          'amount': 40.0,
          'dateTime': DateTime(2026, 12, 10, 1, 30),
        }, thursday);

        expect(result.movedTo, DateTime(2026, 12, 9));
        expect(days.get('2026-12-09')!.caloriesTracked, closeTo(200, 1e-9));
        await expectTotalsMatchEntries();
      });
    });
  }
}
