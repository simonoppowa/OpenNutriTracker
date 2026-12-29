import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/box_put_back.dart';
import 'package:opennutritracker/core/data/data_source/hidden_recent_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/recipe_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_user_activity_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/quick_snack/domain/usecase/undo_intake_usecase.dart';

import '../fixture/physical_activity_entity_fixtures.dart';
import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

class _Note extends HiveObject {
  double amount;
  _Note(this.amount);
}

/// Cannot write a negative amount, so that a real Hive write fails.
class _NoteAdapter extends TypeAdapter<_Note> {
  @override
  final typeId = 200;

  @override
  _Note read(BinaryReader reader) => _Note(reader.readDouble());

  @override
  void write(BinaryWriter writer, _Note obj) {
    if (obj.amount < 0) throw StateError('disk full');
    writer.writeDouble(obj.amount);
  }
}

/// Fails after the write, as the second of a day's two writes.
class _Days extends TrackedDayDataSource {
  bool fail = false;
  _Days(super.db);

  @override
  Future<void> removeDayMacroTracked(
    DateTime day, {
    double? carbsAmount,
    double? fatAmount,
    double? proteinAmount,
  }) async {
    await super.removeDayMacroTracked(
      day,
      carbsAmount: carbsAmount,
      fatAmount: fatAmount,
      proteinAmount: proteinAmount,
    );
    if (fail) throw StateError('disk full');
  }
}

class _FullConfig extends Fake implements ConfigRepository {
  @override
  Future<void> addConfigHealthDeletedWorkout(
    String externalId,
    DateTime workoutStart,
  ) async => throw StateError('disk full');
}

final _toast = MealEntity(
  code: null,
  name: 'Toast',
  url: null,
  mealQuantity: '100',
  mealUnit: 'g',
  servingQuantity: 100,
  servingUnit: 'g',
  servingSize: null,
  nutriments: MealNutrimentsEntity(
    energyKcal100: 200,
    carbohydrates100: 40,
    fat100: 2,
    proteins100: 6,
    sugars100: null,
    saturatedFat100: null,
    fiber100: null,
  ),
  source: MealSourceEntity.custom,
);

final _day = DateTime(2026, 5, 4);

void main() {
  final throwsDiskFull = throwsA(
    isA<StateError>().having((e) => e.message, 'message', 'disk full'),
  );

  setUpAll(registerHiveAdaptersOnce);

  group('a Hive write that fails', () {
    late Directory dir;
    late Box<_Note> box;

    setUpAll(() => Hive.registerAdapter(_NoteAdapter()));

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('put_back');
      box = await Hive.openBox<_Note>('notes', path: dir.path);
      await box.addAll([_Note(1), _Note(2), _Note(3)]);
    });

    tearDown(() async {
      await box.close();
      await dir.delete(recursive: true);
    });

    void Function() remember(_Note note) {
      final amount = note.amount;
      return () => note.amount = amount;
    }

    Future<List<double>> amounts({bool reopened = false}) async {
      if (reopened) {
        await box.close();
        box = await Hive.openBox<_Note>('notes', path: dir.path);
      }
      return [for (final note in box.values) note.amount];
    }

    test('does not leave the edit in what Hive has in memory', () async {
      final note = box.getAt(1)!;
      await expectLater(
        box.putBackOnFailure(
          () async {
            note.amount = -5;
            await note.save();
          },
          where: (it) => it.amount == 2,
          remember: remember,
        ),
        throwsDiskFull,
      );
      expect(await amounts(), [1, 2, 3]);
      expect(await amounts(reopened: true), [1, 2, 3]);
    });

    test('puts back what was edited and deleted before it, in place', () async {
      await expectLater(
        box.putBackOnFailure(
          () async {
            final first = box.getAt(0)!..amount = 9;
            await first.save();
            await box.getAt(1)!.delete();
            await box.add(_Note(-1));
          },
          where: (it) => it.amount < 3,
          remember: remember,
        ),
        throwsDiskFull,
      );
      expect(await amounts(), [1, 2, 3]);
      expect(await amounts(reopened: true), [1, 2, 3]);
    });

    test('is what the caller hears of when putting back fails too', () async {
      await expectLater(
        box.putBackOnFailure(() async {
          await box.close();
          throw StateError('disk full');
        }, where: (it) => true),
        throwsDiskFull,
      );
      box = await Hive.openBox<_Note>('notes', path: dir.path);
      expect(await amounts(), [1, 2, 3]);
    });

    test('is not needed: a change that works stays', () async {
      final result = await box.putBackOnFailure(
        () async {
          await box.getAt(0)!.delete();
          return 'done';
        },
        where: (it) => true,
        remember: remember,
      );
      expect(result, 'done');
      expect(await amounts(reopened: true), [2, 3]);
    });
  });

  group('an entry and its day', () {
    var tag = 0;
    late FakeHiveDBProvider db;
    late _Days days;
    late AddTrackedDayUsecase trackedDays;
    late IntakeRepository intakes;

    setUp(() async {
      Future<Box<T>> open<T>(String name) =>
          Hive.openBox<T>('change_entry_${name}_${tag++}', bytes: Uint8List(0));
      db = FakeHiveDBProvider(
        intakeBox: await open<IntakeDBO>('intake'),
        trackedDayBox: await open<TrackedDayDBO>('day'),
        userActivityBox: await open<UserActivityDBO>('activity'),
      );
      days = _Days(db);
      trackedDays = AddTrackedDayUsecase(TrackedDayRepository(days));
      intakes = IntakeRepository(IntakeDataSource(db));
      await db.trackedDayBox.put(
        _day.toParsedDay(),
        TrackedDayDBO(
          day: _day,
          calorieGoal: 2150,
          caloriesTracked: 500,
          carbsTracked: 100,
          fatTracked: 10,
          proteinTracked: 30,
        ),
      );
    });

    Future<void> addToast() => intakes.addIntake(
      IntakeEntity(
        id: 'toast',
        unit: 'g',
        amount: 100,
        type: IntakeTypeEntity.breakfast,
        meal: _toast,
        dateTime: _day,
      ),
    );

    List<double?> totals() {
      final row = db.trackedDayBox.get(_day.toParsedDay())!;
      return [
        row.caloriesTracked,
        row.carbsTracked,
        row.fatTracked,
        row.proteinTracked,
      ];
    }

    test('an undo that fails takes nothing back, and works when tried '
        'again', () async {
      await addToast();
      final undo = UndoIntakeUsecase(
        GetIntakeUsecase(
          intakes,
          RecipeRepository(RecipeDataSource(db)),
          HiddenRecentDataSource(db),
        ),
        DeleteIntakeUsecase(intakes),
        trackedDays,
      );
      final loggedOn = ProfileStamp.now();

      days.fail = true;
      await expectLater(
        undo.undoIntake('toast', _day, loggedOn: loggedOn),
        throwsDiskFull,
      );
      expect(db.intakeBox.values.single.amount, 100);
      expect(totals(), [500, 100, 10, 30]);

      days.fail = false;
      expect(await undo.undoIntake('toast', _day, loggedOn: loggedOn), isTrue);
      expect(db.intakeBox.values, isEmpty);
      expect(totals(), [300, 60, 8, 24]);
    });

    test('every copy of an entry an old import doubled comes back', () async {
      await addToast();
      await addToast();
      db.intakeBox.getAt(1)!.amount = 70;

      await expectLater(
        trackedDays.changeEntryOnDay(intakeId: 'toast', _day, () async {
          await intakes.updateIntake('toast', {'amount': 50.0});
          throw StateError('disk full');
        }),
        throwsDiskFull,
      );
      expect([for (final dbo in db.intakeBox.values) dbo.amount], [100, 70]);
    });

    test('a day without a row stays without one', () async {
      await addToast();
      final other = DateTime(2026, 5, 3);
      await expectLater(
        trackedDays.changeEntryOnDay(intakeId: 'toast', other, () async {
          await db.intakeBox.clear();
          throw StateError('disk full');
        }),
        throwsDiskFull,
      );
      expect(db.intakeBox.values.single.id, 'toast');
      expect(db.trackedDayBox.keys, [_day.toParsedDay()]);
      expect(totals(), [500, 100, 10, 30]);
    });

    test('an imported workout stays when its deletion cannot be remembered, '
        'or the next import would bring it back', () async {
      final activities = UserActivityRepository(UserActivityDataSource(db));
      final run = UserActivityEntity(
        'run',
        30,
        150,
        _day,
        PhysicalActivityFixtures.moderateBicycling,
        externalId: 'health-1',
      );
      await activities.addUserActivity(run);

      await expectLater(
        trackedDays.changeEntryOnDay(
          activityId: 'run',
          _day,
          () => DeleteUserActivityUsecase(
            activities,
            _FullConfig(),
          ).deleteUserActivity(run),
        ),
        throwsDiskFull,
      );
      expect(db.userActivityBox.values.single.externalId, 'health-1');
    });
  });
}
