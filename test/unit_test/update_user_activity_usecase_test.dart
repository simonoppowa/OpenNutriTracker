import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/data_source/user_data_source.dart';
import 'package:opennutritracker/core/data/dbo/physical_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_dbo.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_user_activity_usecase.dart';
import 'package:opennutritracker/core/utils/calc/met_calc.dart';
import 'package:opennutritracker/core/utils/csv_data_exporter.dart';

import '../fixture/user_entity_fixtures.dart';
import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

final _running = PhysicalActivityDBO(
  '12150',
  'running',
  'running, general',
  8.0,
  const <String>[],
  PhysicalActivityTypeDBO.running,
);

/// What Quick Add stores for a named activity.
final _gardening = PhysicalActivityDBO.fromPhysicalActivityEntity(
  PhysicalActivityEntity.customNamed('Gardening'),
);

/// Fails one edit, before it reaches the box.
class _FailingOnce extends UserActivityDataSource {
  _FailingOnce(super.db);

  var _failed = false;

  @override
  Future<UserActivityDBO?> updateUserActivity(
    String id,
    double newDuration,
    double newBurnedKcal, {
    double? userKcal,
    double? sourceReportedKcal,
  }) {
    if (!_failed) {
      _failed = true;
      throw HiveError('disk full');
    }
    return super.updateUserActivity(
      id,
      newDuration,
      newBurnedKcal,
      userKcal: userKcal,
      sourceReportedKcal: sourceReportedKcal,
    );
  }
}

void main() {
  final user = UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;

  late Box<UserActivityDBO> activityBox;
  late Box<UserDBO> userBox;
  late UserActivityRepository userActivityRepository;
  late FakeHiveDBProvider provider;
  late GetUserUsecase getUserUsecase;
  late UpdateUserActivityUsecase usecase;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    registerHiveAdaptersOnce();
  });

  setUp(() async {
    Hive.init('.');
    activityBox = await Hive.openBox<UserActivityDBO>(
      'update_activity_activity_test',
    );
    userBox = await Hive.openBox<UserDBO>('update_activity_user_test');
    await activityBox.clear();
    await userBox.clear();

    provider = FakeHiveDBProvider(
      userActivityBox: activityBox,
      userBox: userBox,
    );
    userActivityRepository = UserActivityRepository(
      UserActivityDataSource(provider),
    );
    final userRepository = UserRepository(UserDataSource(provider));
    await userRepository.updateUserData(user);

    getUserUsecase = GetUserUsecase(userRepository);
    usecase = UpdateUserActivityUsecase(userActivityRepository, getUserUsecase);
  });

  tearDown(() async {
    // deleteFromDisk removes only open boxes, so it runs before any close
    await Hive.deleteFromDisk();
  });

  Future<UserActivityEntity> storeActivity({
    required double duration,
    required double burnedKcal,
    double? userKcal,
    String? externalId,
    double? sourceReportedKcal,
    PhysicalActivityDBO? activity,
  }) async {
    final dbo = UserActivityDBO(
      'activity-1',
      duration,
      burnedKcal,
      DateTime(2026, 5, 23, 7, 0),
      activity ?? _running,
      userKcal: userKcal,
      externalId: externalId,
      sourceReportedKcal: sourceReportedKcal,
    );
    await activityBox.add(dbo);
    return UserActivityEntity.fromUserActivityDBO(dbo);
  }

  group('UpdateUserActivityUsecase on an imported workout', () {
    test(
      'the device figure is scaled with the duration, not replaced',
      () async {
        // 500 kcal reported by the watch, credited at 70%. Editing an hour
        // down to 40 minutes has to keep crediting the measurement — a MET
        // recompute would substitute a formula estimate off the compendium
        // value the importer never consulted in the first place.
        final activity = await storeActivity(
          duration: 60,
          burnedKcal: 350,
          userKcal: 350,
          externalId: 'record-1',
          sourceReportedKcal: 500,
        );

        final updated = await usecase.updateUserActivity(activity, 40);

        expect(updated, isNotNull);
        expect(updated!.duration, closeTo(40, 0.001));
        expect(updated.burnedKcal, closeTo(350 * 40 / 60, 0.001));
        expect(updated.userKcal, closeTo(350 * 40 / 60, 0.001));
        expect(
          updated.burnedKcal,
          isNot(
            closeTo(
              METCalc.getTotalBurnedKcal(
                user,
                activity.physicalActivityEntity,
                40,
              )!,
              0.001,
            ),
          ),
        );
      },
    );

    test('the provenance fields survive the edit', () async {
      final activity = await storeActivity(
        duration: 60,
        burnedKcal: 350,
        userKcal: 350,
        externalId: 'record-1',
        sourceReportedKcal: 500,
      );

      final updated = await usecase.updateUserActivity(activity, 40);

      // What the device said does not change because the user corrected the
      // session's length, and the dedupe key has to stay put or the next
      // import files the workout a second time.
      expect(updated!.sourceReportedKcal, closeTo(500, 0.001));
      expect(updated.externalId, equals('record-1'));
    });

    test(
      'a zero-length record keeps its credit rather than dividing by it',
      () async {
        final activity = await storeActivity(
          duration: 0,
          burnedKcal: 350,
          userKcal: 350,
          externalId: 'record-1',
          sourceReportedKcal: 500,
        );

        final updated = await usecase.updateUserActivity(activity, 40);

        expect(updated!.burnedKcal, closeTo(350, 0.001));
      },
    );
  });

  // Logged at another weight than the 80 kg the user has now: that weight,
  // and the MET value of the day, are in the stored kcal.
  group('UpdateUserActivityUsecase after a weight change', () {
    for (final (weightThen, logged) in [(90, 360.0), (70, 280.0)]) {
      for (final minutes in [32.0, 20.0, 30.0]) {
        test('30 min at $weightThen kg changed to $minutes min', () async {
          final activity = await storeActivity(
            duration: 30,
            burnedKcal: logged,
          );

          final updated = await usecase.updateUserActivity(activity, minutes);

          expect(updated!.duration, minutes);
          expect(updated.burnedKcal, closeTo(logged * minutes / 30, 1e-9));
          expect(updated.userKcal, isNull);
        });
      }
    }

    test('OK without a change leaves the kcal exactly as they were', () async {
      final activity = await storeActivity(duration: 37, burnedKcal: 401.3);

      final updated = await usecase.updateUserActivity(activity, 37);

      expect(updated!.burnedKcal, 401.3);
    });

    test('several edits do not add up to an error', () async {
      var activity = await storeActivity(duration: 30, burnedKcal: 360);

      for (var i = 0; i < 100; i++) {
        for (final minutes in [32.0, 7.0, 0.1, 1000.0, 30.0]) {
          activity = (await usecase.updateUserActivity(activity, minutes))!;
        }
      }

      expect(activity.duration, 30);
      expect(activity.burnedKcal, closeTo(360, 1e-6));
    });
  });

  // Quick Add can store minutes with a Custom activity; its edit is in kcal.
  test('the kcal typed for a Custom activity are not scaled', () async {
    await userActivityRepository.addUserActivity(
      UserActivityEntity(
        'custom-1',
        45,
        200,
        DateTime(2026, 5, 23, 7),
        PhysicalActivityEntity.custom,
        userKcal: 200,
      ),
    );
    final activity = await userActivityRepository.getUserActivityById(
      'custom-1',
    );

    final updated = await usecase.updateUserActivity(activity!, 320);

    expect(updated!.burnedKcal, 320);
    expect(updated.userKcal, 320);
  });

  // Nothing to scale: the kcal are worked out from MET, as for a new entry.
  group('UpdateUserActivityUsecase without a usable stored rate', () {
    for (final (duration, burnedKcal) in [
      (0.0, 360.0),
      (30.0, 0.0),
      (0.0, 0.0),
      (-30.0, 360.0),
      (double.infinity, 360.0),
      (30.0, double.infinity),
      (30.0, double.nan),
    ]) {
      test('$burnedKcal kcal in $duration min', () async {
        final activity = await storeActivity(
          duration: duration,
          burnedKcal: burnedKcal,
        );

        final updated = await usecase.updateUserActivity(activity, 45);

        expect(updated!.duration, 45);
        expect(updated.burnedKcal, closeTo(8 * 80 * 45 / 60, 1e-9));
      });
    }
  });

  group('UpdateUserActivityUsecase on a manually logged activity', () {
    test('at an unchanged weight the kcal are what MET gives', () async {
      // Logged at the weight the user still has: 8 MET x 80 kg x 1 h.
      final activity = await storeActivity(duration: 60, burnedKcal: 640);

      final updated = await usecase.updateUserActivity(activity, 40);

      expect(
        updated!.burnedKcal,
        closeTo(
          METCalc.getTotalBurnedKcal(
            user,
            activity.physicalActivityEntity,
            40,
          )!,
          0.001,
        ),
      );
    });
  });

  group('UpdateUserActivityUsecase on a Custom activity', () {
    Future<UserActivityEntity> storeCustom({
      required double duration,
      String? externalId,
    }) => storeActivity(
      duration: duration,
      burnedKcal: 200,
      userKcal: 200,
      externalId: externalId,
      sourceReportedKcal: externalId == null ? null : 200,
      activity: _gardening,
    );

    void expectStored({required double duration, required double kcal}) {
      final row = activityBox.values.single;
      expect(row.duration, duration);
      expect(row.burnedKcal, kcal);
      expect(row.userKcal, kcal);
    }

    test('new energy leaves the logged duration alone', () async {
      final activity = await storeCustom(duration: 45);

      final updated = await usecase.updateUserActivity(activity, 320);

      expect(updated!.duration, 45);
      expectStored(duration: 45, kcal: 320);
    });

    test('without a duration it stays without one', () async {
      final activity = await storeCustom(duration: 0);

      await usecase.updateUserActivity(activity, 320);

      expectStored(duration: 0, kcal: 320);
    });

    test('a second edit keeps the duration too', () async {
      final activity = await storeCustom(duration: 45);

      final once = await usecase.updateUserActivity(activity, 320);
      await usecase.updateUserActivity(once!, 150);

      expectStored(duration: 45, kcal: 150);
    });

    // The import takes the 0 as the sign of an edit, see
    // `ImportWorkoutsUsecase`.
    test('an imported one is marked as edited by a duration of 0', () async {
      final activity = await storeCustom(duration: 60, externalId: 'record-1');

      final once = await usecase.updateUserActivity(activity, 320);
      expectStored(duration: 0, kcal: 320);
      await usecase.updateUserActivity(once!, 150);

      expectStored(duration: 0, kcal: 150);
      expect(activityBox.values.single.externalId, 'record-1');
    });

    test('a failed write changes nothing, and the next try keeps the '
        'duration', () async {
      final activity = await storeCustom(duration: 45);
      final failingOnce = UpdateUserActivityUsecase(
        UserActivityRepository(_FailingOnce(provider)),
        getUserUsecase,
      );

      await expectLater(
        failingOnce.updateUserActivity(activity, 320),
        throwsA(isA<HiveError>()),
      );
      expectStored(duration: 45, kcal: 200);

      await failingOnce.updateUserActivity(activity, 320);
      expectStored(duration: 45, kcal: 320);
    });

    for (final (format, restore) in [
      (
        'JSON',
        (UserActivityDBO a) =>
            UserActivityDBO.fromJson(jsonDecode(jsonEncode(a.toJson()))),
      ),
      (
        'CSV',
        (UserActivityDBO a) => CsvDataExporter.parseUserActivitiesFromCsv(
          CsvDataExporter.userActivitiesToCsv([a]),
        ).single,
      ),
    ]) {
      test('the duration survives an edit, a $format backup and an edit of '
          'the restored row', () async {
        await usecase.updateUserActivity(await storeCustom(duration: 45), 320);
        final backup = restore(activityBox.values.single);
        await activityBox.clear();

        await userActivityRepository.upsertAllUserActivityDBOs([backup]);
        expectStored(duration: 45, kcal: 320);

        // The empty CSV cell must not read as a health-store id.
        final restored = await userActivityRepository.getUserActivityById(
          'activity-1',
        );
        expect(restored!.externalId, isNull);
        await usecase.updateUserActivity(restored, 150);
        expectStored(duration: 45, kcal: 150);
      });
    }
  });

  test('without a weight (#1754) an entry that has nothing to scale keeps its '
      'kcal', () async {
    await userBox.clear();
    await UserRepository(
      UserDataSource(provider),
    ).updateUserData(UserEntity.withoutBodyData());
    final activity = await storeActivity(duration: 0, burnedKcal: 360);

    final updated = await usecase.updateUserActivity(activity, 45);

    expect(updated!.duration, 45);
    expect(updated.burnedKcal, 360);
  });
}
