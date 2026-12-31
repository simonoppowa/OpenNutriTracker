import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';

import '../fixture/meal_entity_fixtures.dart';
import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

/// Throws while [stuck] when Hive reads its fields to write them.
class _Intake extends IntakeDBO {
  bool stuck = false;

  _Intake(String id)
    : super(
        id: id,
        unit: 'g',
        amount: 100,
        type: IntakeTypeDBO.breakfast,
        meal: MealDBO.fromMealEntity(MealEntityFixtures.mealOne),
        dateTime: DateTime(2026, 12, 28, 8, 30),
        loggedUtcOffsetMinutes: 540,
      );

  @override
  String get unit => stuck ? throw StateError('disk full') : super.unit;
}

void main() {
  late Directory dir;
  late Box<IntakeDBO> box;
  late IntakeDataSource source;

  Future<void> openBox() async {
    box = await Hive.openBox<IntakeDBO>('move_intake', path: dir.path);
    source = IntakeDataSource(FakeHiveDBProvider(intakeBox: box));
  }

  setUpAll(registerHiveAdaptersOnce);

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('move_intake');
    await openBox();
  });

  tearDown(() async {
    await box.close();
    await dir.delete(recursive: true);
  });

  List<(String, IntakeTypeDBO)> entries() => [
    for (final dbo in box.values) (dbo.id, dbo.type),
  ];

  test('changes the meal and nothing else, also on disk', () async {
    await source.addIntake(_Intake('toast'));
    await source.addIntake(_Intake('apple'));
    final json = box.values.first.toJson();

    expect(await source.moveIntake('toast', IntakeTypeDBO.dinner), isTrue);

    await box.close();
    await openBox();
    expect(entries(), [
      ('toast', IntakeTypeDBO.dinner),
      ('apple', IntakeTypeDBO.breakfast),
    ]);
    // Read back from disk, so the meal is compared as text.
    expect(
      box.values.first.toJson().toString(),
      ({...json, 'type': 'dinner'}).toString(),
    );
  });

  test('a write that fails moves no copy, and the entry can still be moved '
      'or deleted', () async {
    // An old import could store an entry twice (#1357).
    final second = _Intake('toast');
    await source.addIntake(_Intake('toast'));
    await source.addIntake(second);
    const before = [
      ('toast', IntakeTypeDBO.breakfast),
      ('toast', IntakeTypeDBO.breakfast),
    ];

    second.stuck = true;
    await expectLater(
      source.moveIntake('toast', IntakeTypeDBO.dinner),
      throwsStateError,
    );
    second.stuck = false;
    expect(entries(), before);

    expect(await source.moveIntake('toast', IntakeTypeDBO.dinner), isTrue);
    expect(entries(), [
      ('toast', IntakeTypeDBO.dinner),
      ('toast', IntakeTypeDBO.dinner),
    ]);

    second.stuck = true;
    await expectLater(
      source.moveIntake('toast', IntakeTypeDBO.lunch),
      throwsStateError,
    );
    second.stuck = false;
    await source.deleteIntakeFromId('toast');
    expect(box.values, isEmpty);

    await box.close();
    await openBox();
    expect(box.values, isEmpty, reason: 'on disk');
  });

  test('an entry that is gone is not stored again', () async {
    await source.addIntake(_Intake('apple'));

    expect(await source.moveIntake('toast', IntakeTypeDBO.dinner), isFalse);
    expect(entries(), [('apple', IntakeTypeDBO.breakfast)]);
  });
}
