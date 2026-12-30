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

IntakeDBO _dbo(String id) => IntakeDBO(
  id: id,
  unit: 'g',
  amount: 100,
  type: IntakeTypeDBO.breakfast,
  meal: MealDBO.fromMealEntity(MealEntityFixtures.mealOne),
  dateTime: DateTime(2026, 12, 28),
);

/// Throws when Hive reads its fields to write them.
class _Unwritable extends IntakeDBO {
  _Unwritable(IntakeDBO dbo)
    : super(
        id: dbo.id,
        unit: dbo.unit,
        amount: dbo.amount,
        type: dbo.type,
        meal: dbo.meal,
        dateTime: dbo.dateTime,
      );

  @override
  String get unit => throw StateError('cannot be written');
}

/// A box that can only delete in one write: anything else throws.
class _OneWriteBox extends Fake implements Box<IntakeDBO> {
  final Map<int, IntakeDBO> rows;
  final deletes = <List<dynamic>>[];

  _OneWriteBox(this.rows);

  @override
  Map<dynamic, IntakeDBO> toMap() => rows;

  @override
  Future<void> deleteAll(Iterable<dynamic> keys) async =>
      deletes.add(keys.toList());
}

/// Copying a meal section relies on this: its entries go to Hive in one
/// write, so there is nothing to undo when that write fails.
void main() {
  test('a write that fails at the second entry stores none of them', () async {
    registerHiveAdaptersOnce();
    final dir = await Directory.systemTemp.createTemp('intake_one_write');
    addTearDown(() => dir.delete(recursive: true));
    Future<Box<IntakeDBO>> open() =>
        Hive.openBox<IntakeDBO>('one_write', path: dir.path);

    var box = await open();
    final source = IntakeDataSource(FakeHiveDBProvider(intakeBox: box));
    await source.addIntake(_dbo('before'));

    await expectLater(
      source.upsertAllIntakes([
        _dbo('one'),
        _Unwritable(_dbo('two')),
        _dbo('three'),
      ]),
      throwsStateError,
    );
    expect(box.values.map((dbo) => dbo.id), ['before']);

    await box.close();
    box = await open();
    addTearDown(box.close);
    expect(box.values.map((dbo) => dbo.id), ['before'], reason: 'on disk');
  });

  test('deleting several is one write, with every copy of an id', () async {
    final box = _OneWriteBox({
      0: _dbo('one'),
      1: _dbo('other'),
      2: _dbo('two'),
      3: _dbo('one'),
    });

    await IntakeDataSource(
      FakeHiveDBProvider(intakeBox: box),
    ).deleteIntakes({'one', 'two', 'gone'});

    expect(box.deletes, [
      [0, 2, 3],
    ]);
  });
}
