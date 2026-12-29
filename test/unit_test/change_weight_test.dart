import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/user_data_source.dart';
import 'package:opennutritracker/core/data/data_source/weight_log_data_source.dart';
import 'package:opennutritracker/core/data/dbo/user_dbo.dart';
import 'package:opennutritracker/core/data/dbo/weight_log_dbo.dart';
import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/data/repository/weight_log_repository.dart';
import 'package:opennutritracker/core/domain/usecase/add_weight_log_usecase.dart';
import 'package:opennutritracker/core/utils/extensions.dart';

import '../fixture/user_entity_fixtures.dart';
import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

class _Users extends UserDataSource {
  bool failing = false;

  _Users(super.db);

  @override
  Future<void> saveUserData(UserDBO userDBO) async {
    if (failing) throw StateError('disk full');
    await super.saveUserData(userDBO);
  }
}

/// [AddWeightLogUsecase.changeWeight] on rows the pages cannot make. What the
/// pages do with it is in weight_change_keeps_note_test.dart.
void main() {
  late Box<WeightLogDBO> log;
  late _Users users;
  late AddWeightLogUsecase usecase;
  var tag = 0;

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final yesterday = DateTime(now.year, now.month, now.day - 1);

  setUp(() async {
    registerHiveAdaptersOnce();
    tag++;
    log = await Hive.openBox('change_weight_log_$tag', bytes: Uint8List(0));
    final db = FakeHiveDBProvider(
      weightLogBox: log,
      userBox: await Hive.openBox(
        'change_weight_user_$tag',
        bytes: Uint8List(0),
      ),
    );
    users = _Users(db);
    final userRepository = UserRepository(users);
    await userRepository.updateUserData(
      UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight,
    );
    usecase = AddWeightLogUsecase(
      WeightLogRepository(WeightLogDataSource(db)),
      userRepository,
    );
  });

  tearDown(Hive.close);

  for (final (what, row) in [
    (
      'logged or imported in another time zone',
      WeightLogDBO(
        date: DateTime.utc(
          today.year,
          today.month,
          today.day,
        ).subtract(const Duration(hours: 14)),
        weightKg: 80,
        note: 'after a run',
        loggedUtcOffsetMinutes: 14 * 60,
      ),
    ),
    (
      // Its date can show the day before after a time-zone change (#1418).
      'from before time zones were recorded',
      WeightLogDBO(
        date: yesterday.add(const Duration(hours: 20)),
        weightKg: 80,
        note: 'after a run',
      ),
    ),
  ]) {
    test("today's entry, $what, keeps its note and is not doubled", () async {
      await log.put(today.toParsedDay(), row);

      await usecase.changeWeight(today, 75);

      expect(log.keys, [today.toParsedDay()]);
      final stored = log.values.single;
      expect((stored.weightKg, stored.note), (75, 'after a run'));
      expect(stored.loggedDay, today);
    });
  }

  test('a past day keeps its note and leaves the current weight', () async {
    final before = users.userDataOrNull!.weightKG;
    await log.put(
      yesterday.toParsedDay(),
      WeightLogDBO(date: yesterday, weightKg: 80, note: 'after a run'),
    );

    await usecase.changeWeight(yesterday, 75);

    final stored = log.values.single;
    expect((stored.weightKg, stored.note), (75, 'after a run'));
    expect(users.userDataOrNull!.weightKG, before);
  });

  test(
    'the note survives a failed save of the profile and the retry',
    () async {
      await log.put(
        today.toParsedDay(),
        WeightLogDBO(date: today, weightKg: 80, note: 'after a run'),
      );
      users.failing = true;
      await expectLater(usecase.changeWeight(today, 75), throwsStateError);
      expect(log.values.single.note, 'after a run');

      users.failing = false;
      await usecase.changeWeight(today, 75);

      final stored = log.values.single;
      expect((stored.weightKg, stored.note), (75, 'after a run'));
      expect(users.userDataOrNull!.weightKG, 75);
    },
  );
}
