import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_nutriments_dbo.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';

import '../helpers/hive_test_setup.dart';

// #538: the reminder follows the food log, so every change to the active
// profile's log has to be heard, and a profile switch must not lose the thread.

/// Two profiles' intake boxes and the switch between them.
class _TwoProfiles extends HiveDBProvider {
  _TwoProfiles(this.active);

  Box<IntakeDBO> active;

  @override
  Box<IntakeDBO> get intakeBox => active;

  Future<void> switchTo(Box<IntakeDBO> other) async {
    await active.close();
    active = other;
    notifyListeners();
  }
}

IntakeDBO _intake(
  String id,
  DateTime dateTime, {
  int? loggedUtcOffsetMinutes,
}) => IntakeDBO(
  id: id,
  unit: 'g',
  amount: 100,
  type: IntakeTypeDBO.breakfast,
  meal: MealDBO(
    code: 'code',
    name: 'Bread',
    brands: null,
    thumbnailImageUrl: null,
    mainImageUrl: null,
    url: null,
    mealQuantity: null,
    mealUnit: 'g',
    servingQuantity: null,
    servingUnit: null,
    servingSize: null,
    nutriments: MealNutrimentsDBO(
      energyKcal100: 200,
      carbohydrates100: null,
      fat100: null,
      proteins100: null,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
    ),
    source: MealSourceDBO.custom,
  ),
  dateTime: dateTime,
  loggedUtcOffsetMinutes: loggedUtcOffsetMinutes,
);

void main() {
  late Directory dir;
  late Box<IntakeDBO> first;
  late Box<IntakeDBO> second;
  late _TwoProfiles db;
  late IntakeDataSource source;

  setUp(() async {
    registerHiveAdaptersOnce();
    dir = await Directory.systemTemp.createTemp('intake_listen');
    Hive.init(dir.path);
    first = await Hive.openBox<IntakeDBO>('first');
    second = await Hive.openBox<IntakeDBO>('second');
    db = _TwoProfiles(first);
    source = IntakeDataSource(db);
  });

  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  test(
    'hears an entry added, changed, deleted, imported and cleared',
    () async {
      var heard = 0;
      source.listen(() => heard++);
      Future<void> expectHeard(Future<void> Function() change) async {
        heard = 0;
        await change();
        await pumpEventQueue();
        expect(heard, greaterThan(0));
      }

      final moment = DateTime(2026, 6, 13, 12);
      await expectHeard(() => source.addIntake(_intake('a', moment)));
      await expectHeard(() => source.updateIntake('a', {'amount': 5.0}));
      await expectHeard(() => source.deleteIntakeFromId('a'));
      await expectHeard(() => source.upsertAllIntakes([_intake('b', moment)]));
      await expectHeard(first.clear);
    },
  );

  test('follows a switch to another profile', () async {
    var heard = 0;
    source.listen(() => heard++);

    await db.switchTo(second);
    expect(heard, 1);

    await source.addIntake(_intake('c', DateTime(2026, 6, 13, 12)));
    await pumpEventQueue();
    expect(heard, 2);
  });

  test('hasIntakeOn reads the day the way the Diary lists it', () async {
    await source.addIntake(_intake('a', DateTime(2026, 6, 13, 2)));
    final friday = DateTime(2026, 6, 12);
    final saturday = DateTime(2026, 6, 13);

    expect(await source.hasIntakeOn(saturday, 0), isTrue);
    expect(await source.hasIntakeOn(friday, 0), isFalse);
    // With the day starting at 04:00, 02:00 is still Friday.
    expect(await source.hasIntakeOn(saturday, 4 * 60), isFalse);
    expect(await source.hasIntakeOn(friday, 4 * 60), isTrue);
  });

  test('hasIntakeOn keeps an entry on the day it was logged on in another '
      'time zone, as the Diary does (#1309)', () async {
    // 01:30 on Saturday in UTC, logged at 22:30 on Friday in UTC-3.
    await source.addIntake(
      _intake(
        'a',
        DateTime.utc(2026, 6, 13, 1, 30).toLocal(),
        loggedUtcOffsetMinutes: -180,
      ),
    );

    expect(await source.hasIntakeOn(DateTime(2026, 6, 12), 0), isTrue);
    expect(await source.hasIntakeOn(DateTime(2026, 6, 13), 0), isFalse);
  });
}
