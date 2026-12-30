import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/physical_activity_dbo.dart';

import '../fixture/physical_activity_entity_fixtures.dart';
import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

UserActivityDBO _dbo(String id) => UserActivityDBO(
  id,
  30,
  320,
  DateTime(2026, 12, 28),
  PhysicalActivityDBO.fromPhysicalActivityEntity(
    PhysicalActivityFixtures.moderateBicycling,
  ),
);

/// Throws when Hive reads its fields to write them.
class _Unwritable extends UserActivityDBO {
  _Unwritable(UserActivityDBO dbo)
    : super(
        dbo.id,
        dbo.duration,
        dbo.burnedKcal,
        dbo.date,
        dbo.physicalActivityDBO,
      );

  @override
  double get duration => throw StateError('cannot be written');
}

/// Copying the activity section relies on this: its entries go to Hive in
/// one write, so there is nothing to undo when that write fails.
void main() {
  test('a write that fails at the second activity stores none', () async {
    registerHiveAdaptersOnce();
    final dir = await Directory.systemTemp.createTemp('activity_one_write');
    addTearDown(() => dir.delete(recursive: true));
    Future<Box<UserActivityDBO>> open() =>
        Hive.openBox<UserActivityDBO>('activity_one_write', path: dir.path);

    var box = await open();
    final source = UserActivityDataSource(
      FakeHiveDBProvider(userActivityBox: box),
    );
    await source.addUserActivity(_dbo('before'));

    await expectLater(
      source.upsertAllUserActivities([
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
}
