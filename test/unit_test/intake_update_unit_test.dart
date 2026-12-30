import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';

import '../fixture/meal_entity_fixtures.dart';
import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

/// #1637: an edit can change the unit an entry was entered in.
void main() {
  late Box<IntakeDBO> box;
  late IntakeRepository repository;
  var tag = 0;

  setUpAll(registerHiveAdaptersOnce);

  setUp(() async {
    box = await Hive.openBox<IntakeDBO>(
      'intake_update_unit_${tag++}',
      bytes: Uint8List(0),
    );
    repository = IntakeRepository(
      IntakeDataSource(FakeHiveDBProvider(intakeBox: box)),
    );
    await repository.addIntake(
      IntakeEntity(
        id: 'a',
        unit: 'serving',
        amount: 84,
        type: IntakeTypeEntity.snack,
        meal: MealEntityFixtures.mealOne,
        dateTime: DateTime.utc(2026, 11, 3),
      ),
    );
  });

  tearDown(() => box.close());

  test('writes the unit with the amount', () async {
    final updated = await repository.updateIntake('a', {
      'amount': 60.0,
      'unit': 'g',
    });
    expect(updated!.unit, 'g');
    expect(box.values.single.unit, 'g');
    expect(box.values.single.amount, 60);
  });

  test('keeps the unit when only the amount changes', () async {
    await repository.updateIntake('a', {'amount': 42.0});
    expect(box.values.single.unit, 'serving');
    expect(box.values.single.amount, 42);
  });

  test('changes nothing for an entry that is gone', () async {
    expect(await repository.updateIntake('b', {'unit': 'g'}), isNull);
    expect(box.values.single.unit, 'serving');
  });
}
