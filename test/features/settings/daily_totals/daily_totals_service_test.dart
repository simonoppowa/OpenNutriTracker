import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/profile_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/data_source/user_data_source.dart';
import 'package:opennutritracker/core/data/dbo/physical_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_gender_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_pal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_weight_goal_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/profile_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/domain/usecase/delete_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/switch_profile_usecase.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/secure_app_storage_provider.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/settings/data/daily_totals_target_storage.dart';
import 'package:opennutritracker/features/settings/domain/entity/daily_totals_status_entity.dart';
import 'package:opennutritracker/features/settings/domain/goal_settings_backup.dart';

import '../../../fixture/physical_activity_entity_fixtures.dart';
import '../../../helpers/hive_test_setup.dart';
import 'daily_totals_harness.dart';

class _FakeSecureStorage extends SecureAppStorageProvider {
  @override
  Future<void> setActiveProfileId(String profileId) async {}
}

/// The service with real boxes, a real HTTP client and a server on this
/// machine.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TotalsHarness h;
  late FakeReceiver receiver;

  const today = '2026-12-24';
  const yesterday = '2026-12-23';

  setUp(() async {
    // The test binding answers every request with 400 otherwise.
    HttpOverrides.global = null;
    registerHiveAdaptersOnce();
    DayBoundaryCalc.clock = () => DateTime(2026, 12, 24, 15);
    receiver = await FakeReceiver.start();
    h = TotalsHarness(await TotalsTestDb.open(['a']));
  });

  tearDown(() async {
    h.service.dispose();
    await receiver.stop();
    await Hive.close();
    DayBoundaryCalc.clock = DateTime.now;
  });

  Future<void> addProfileB() async {
    h.service.dispose();
    await Hive.close();
    h = TotalsHarness(await TotalsTestDb.open(['a', 'b']));
  }

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 50));

  void lifecycle(List<AppLifecycleState> states) =>
      states.forEach(WidgetsBinding.instance.handleAppLifecycleStateChanged);

  void leaveApp() =>
      lifecycle([AppLifecycleState.inactive, AppLifecycleState.hidden]);

  void returnToApp() =>
      lifecycle([AppLifecycleState.inactive, AppLifecycleState.resumed]);

  test('is off by default and sends nothing', () async {
    h.service = h.newService(delay: Duration.zero)..start();
    await h.db.logDay(today, 500);
    await h.db.logWater(DateTime(2026, 12, 24, 9), 250);
    await h.service.sendNow();
    await settle();

    expect(h.service.state, const DailyTotalsStatusEntity());
    expect(receiver.requests, isEmpty);
    expect(h.keystore.store, isEmpty);
  });

  test('turning on sends today, and the page showed the same JSON', () async {
    await h.db.logDay(today, 500);
    await h.db.logWater(DateTime(2026, 12, 24, 9), 250);
    h.service.start();
    final shown = await h.service.example();
    await h.turnOn(receiver.url, secret: 's3cret');

    expect(receiver.bodies.single, jsonDecode(shown));
    expect(receiver.bodies.single['energy_kcal'], 500);
    expect(receiver.bodies.single['water_ml'], 250);
    expect(h.service.state.lastSuccess, isNotNull);
    expect(h.service.state.lastError, isNull);
    expect(h.service.state.pending, isEmpty);
  });

  test('sends the changed day after the delay, once per burst', () async {
    h.service = h.newService(delay: const Duration(milliseconds: 150))..start();
    await h.turnOn(receiver.url);
    await h.db.logDay(yesterday, 100);
    await h.db.logDay(yesterday, 200);
    await h.db.logDay(yesterday, 300);
    await settle();
    expect(receiver.dates, [today]);

    await h.until(() => receiver.bodies.length == 2);
    await settle();
    expect(receiver.dates, [today, yesterday]);
    expect(receiver.bodies.last['energy_kcal'], 300);
  });

  test('water counts on the day it belongs to, and when undone', () async {
    await ConfigDataSource(h.db).setConfigDayStartOffset(4, 0);
    h.service = h.newService(delay: const Duration(milliseconds: 20))..start();
    await h.turnOn(receiver.url);

    final night = DateTime(2026, 12, 24, 2);
    await h.db.logWater(night, 300);
    await h.until(() => receiver.bodies.length == 2);
    expect(receiver.dates.last, yesterday);
    expect(receiver.bodies.last['water_ml'], 300);
    expect(receiver.bodies.last['day_starts_at'], '04:00');

    await h.db.waterIntakeBox.delete('$night');
    await h.until(() => receiver.bodies.length == 3);
    expect(receiver.dates.last, yesterday);
    expect(receiver.bodies.last['water_ml'], 0);
  });

  test('goals and the start of the day are sent on a day without a '
      'row, other settings not', () async {
    h.service = h.newService(delay: const Duration(milliseconds: 20))..start();
    await h.turnOn(receiver.url);
    final config = ConfigDataSource(h.db);

    await config.setConfigDayStartOffset(4, 0);
    await h.until(() => receiver.bodies.length == 2);
    expect(receiver.bodies.last['day_starts_at'], '04:00');

    await config.setConfigKcalAdjustment(-200);
    await h.until(() => receiver.bodies.length == 3);

    await h.db.userBox.put(
      'user',
      UserDBO(
        birthday: DateTime(1990, 6, 15),
        heightCM: 175,
        weightKG: 62,
        gender: UserGenderDBO.male,
        goal: UserWeightGoalDBO.maintainWeight,
        pal: UserPALDBO.active,
      ),
    );
    await h.until(() => receiver.bodies.length == 4);
    expect(receiver.dates.toSet(), {today});

    for (final (index, change) in <Future<void> Function()>[
      () => config.setConfigEnergyEquation('mifflinStJeor'),
      () => config.setConfigFixedKcalGoal(1900),
      () => config.setConfigWeekdayKcalTargets({1: 1500}),
      () => config.setConfigWeekdayKcalTargets({1: 1500}, paused: true),
      () => config.setConfigWeekdayKcalTargets(
        {1: 1500},
        dateTargets: {'2026-12-24': 2800},
        paused: true,
      ),
      () => config.setConfigMacroGoalsInGrams(true),
      () => config.setConfigMacroGoalGrams(200, 140, 60),
    ].indexed) {
      await change();
      await h.until(() => receiver.bodies.length == 5 + index);
    }

    // Neither another setting nor the service's own state starts a delivery.
    await config.setConfigDisclaimer(true);
    await settle();
    await settle();
    expect(receiver.bodies, hasLength(11));
  });

  test('a day without a row is sent with the calorie target in effect '
      '(#749)', () async {
    await UserDataSource(h.db).saveUserData(
      UserDBO(
        birthday: DateTime(1990, 6, 15),
        heightCM: 175,
        weightKG: 62,
        gender: UserGenderDBO.male,
        goal: UserWeightGoalDBO.maintainWeight,
        pal: UserPALDBO.active,
      ),
    );
    final config = ConfigDataSource(h.db);
    await config.setConfigFixedKcalGoal(1900);
    final goal = GetKcalGoalUsecase(
      UserRepository(UserDataSource(h.db)),
      ConfigRepository(config),
      UserActivityRepository(UserActivityDataSource(h.db)),
    );
    h.service = h.newService(
      delay: const Duration(milliseconds: 20),
      currentGoals: () async => (
        kcal: await goal.getKcalGoal(totalKcalActivitiesParam: 0),
        carbs: null,
        fat: null,
        protein: null,
        weightGoal: null,
      ),
    )..start();
    await h.turnOn(receiver.url);
    expect(receiver.bodies.single['energy_goal_kcal'], 1900);

    final weekdays = {DateTime.parse(today).weekday: 2600};
    for (final (dates, paused, expected) in [
      (<String, int?>{}, false, 2600),
      (<String, int?>{}, true, 1900),
      ({today: 2800}, false, 2800),
      ({today: 2800}, true, 1900),
      (<String, int?>{today: null}, false, 1900),
      (<String, int?>{}, false, 2600),
    ]) {
      final sent = receiver.bodies.length;
      await config.setConfigWeekdayKcalTargets(
        weekdays,
        dateTargets: dates,
        paused: paused,
      );
      await h.until(() => receiver.bodies.length > sent);
      expect(
        receiver.bodies.last['energy_goal_kcal'],
        expected,
        reason: '$dates, paused: $paused',
      );
      expect(receiver.dates.last, today);
    }
  });

  test(
    'a change marked only after a delivery looked keeps its timer',
    () async {
      h.service = h.newService(delay: const Duration(milliseconds: 100))
        ..start();
      addTearDown(returnToApp);
      lifecycle([AppLifecycleState.resumed]);
      await h.turnOn(receiver.url);

      final writing = Completer<void>();
      final written = withTrackedDayLock(() async {
        await writing.future;
        await h.db.logDay(yesterday, 42);
        await settle();
      });
      // Finds nothing pending yet, and waits for the write.
      leaveApp();
      await settle();
      writing.complete();
      await written;

      await h.until(() => receiver.bodies.length == 2);
      expect(receiver.dates.last, yesterday);
    },
  );

  test('sends no history: only today and the six days before', () async {
    h.service.start();
    await h.turnOn(receiver.url);
    await h.db.trackedDayBox.putAll({
      for (var day = 1; day <= 26; day++)
        '2026-12-${'$day'.padLeft(2, '0')}': totalsRow('2026-12-24'),
    });
    await settle();
    await h.service.sendNow();

    expect(receiver.dates.skip(1), [
      for (var day = 24; day >= 18; day--) '2026-12-$day',
    ]);
    // Days ahead wait until they come.
    expect(h.service.state.pending, {'2026-12-25', '2026-12-26'});
    DayBoundaryCalc.clock = () => DateTime(2026, 12, 25, 8);
    await h.service.sendNow();
    expect(receiver.dates.last, '2026-12-25');
    expect(h.service.state.pending, {'2026-12-26'});
  });

  test('takes imported workouts out of the goals, not logged ones', () async {
    UserActivityDBO activity(String id, {String? externalId}) =>
        UserActivityDBO(
          id,
          30,
          400,
          DateTime(2026, 12, 24, 10),
          PhysicalActivityDBO.fromPhysicalActivityEntity(
            PhysicalActivityFixtures.vigorousRunning,
          ),
          externalId: externalId,
        );
    await h.db.trackedDayBox.put(today, totalsRow(today, kcalGoal: 2800));
    await h.db.userActivityBox.put('1', activity('1', externalId: 'hc-1'));
    await h.db.userActivityBox.put('2', activity('2'));

    final sent = jsonDecode(await h.service.example()) as Map<String, dynamic>;
    expect(sent['energy_goal_kcal'], 2400);
  });

  test('a copy of an imported workout is taken out of the goals too', () async {
    await h.db.trackedDayBox.put(today, totalsRow(today, kcalGoal: 2800));
    await h.db.userActivityBox.put(
      '1',
      UserActivityDBO(
        '1',
        30,
        400,
        DateTime(2026, 12, 24, 10),
        PhysicalActivityDBO.fromPhysicalActivityEntity(
          PhysicalActivityFixtures.vigorousRunning,
        ),
        sourceReportedKcal: 500,
      ),
    );

    final sent = jsonDecode(await h.service.example()) as Map<String, dynamic>;
    expect(sent['energy_goal_kcal'], 2400);
  });

  test('an imported workout logged in another time zone counts on the day '
      'it was logged on (#1309)', () async {
    // 21:00 on the 24th where it was logged, 02:00 on the 25th here.
    final here = DateTime(2026, 12, 25, 2);
    await h.db.trackedDayBox.put(today, totalsRow(today, kcalGoal: 2800));
    await h.db.userActivityBox.put(
      '1',
      UserActivityDBO(
        '1',
        30,
        400,
        here,
        PhysicalActivityDBO.fromPhysicalActivityEntity(
          PhysicalActivityFixtures.vigorousRunning,
        ),
        externalId: 'hc-1',
        loggedUtcOffsetMinutes: here.timeZoneOffset.inMinutes - 5 * 60,
      ),
    );

    final sent = jsonDecode(await h.service.example()) as Map<String, dynamic>;
    expect(sent['energy_goal_kcal'], 2400);
  });

  group('failures', () {
    test('keep the change, and the next delivery replaces the day', () async {
      h.service.start();
      await h.turnOn(receiver.url);
      final success = h.service.state.lastSuccess;

      receiver.status = 500;
      await h.db.logDay(today, 700);
      await h.service.sendNow();
      expect(h.service.state.lastError, DailyTotalsError.serverError);
      expect(h.service.state.lastSuccess, success);
      expect(h.service.state.pending, {today});

      receiver.status = 200;
      await h.service.sendNow();
      expect(h.service.state.lastError, isNull);
      expect(h.service.state.pending, isEmpty);
      expect(receiver.dates.toSet(), {today});
      expect(receiver.bodies.last['energy_kcal'], 700);
    });

    test('are tried again only as often as allowed', () async {
      receiver.status = 503;
      h.service = h.newService(
        retryDelays: const [Duration(milliseconds: 5), Duration.zero],
      )..start();
      await h.service.turnOn(DailyTotalsTarget(url: receiver.url));
      await h.until(() => receiver.requests.length == 3);
      await settle();
      expect(receiver.requests, hasLength(3));
    });

    test('that need the user are not tried again', () async {
      receiver.status = 401;
      h.service = h.newService(retryDelays: const [Duration.zero])..start();
      await h.turnOn(receiver.url);
      await settle();
      expect(receiver.requests, hasLength(1));
      expect(h.service.state.lastError, DailyTotalsError.unauthorized);
    });

    test('of an old day do not hold back today', () async {
      h.service.start();
      await h.turnOn(receiver.url);
      receiver.status = 400;
      await h.db.logDay(yesterday, 1);
      await h.service.sendNow();
      receiver.bodies.clear();
      await h.service.sendNow();
      expect(receiver.dates.first, today);
    });

    test('a hanging server blocks no logging and ends in a timeout', () async {
      receiver.gate = Completer();
      h.service = h.newService(timeout: const Duration(milliseconds: 300))
        ..start();
      await h.service.turnOn(DailyTotalsTarget(url: receiver.url));
      await h.until(() => receiver.requests.isNotEmpty);

      await withTrackedDayLock(() => h.db.logDay(today, 900));
      expect(h.service.isSending, isTrue);
      await h.until(() => !h.service.isSending);
      receiver.gate!.complete();
      expect(h.service.state.lastError, DailyTotalsError.timeout);
      expect(h.service.state.pending, {today});
    });

    test('of the keystore show as a missing address or a failure', () async {
      h.service.start();
      await h.turnOn(receiver.url);
      h.keystore.broken = true;
      await h.service.sendNow();
      expect(h.service.state.lastError, DailyTotalsError.failed);

      h.keystore
        ..broken = false
        ..store.clear();
      await h.service.sendNow();
      expect(h.service.state.lastError, DailyTotalsError.targetMissing);
      expect(receiver.requests, hasLength(1));
    });

    test('never put the address or the secret into the log', () async {
      final lines = <String>[];
      Logger.root.level = Level.ALL;
      final logging = Logger.root.onRecord.listen(
        (r) => lines.add('${r.message} ${r.error}'),
      );
      addTearDown(logging.cancel);
      h.service.start();
      final url = Uri.parse('http://127.0.0.1:${receiver.port}/hook-id');
      await receiver.stop();
      await h.turnOn(url, secret: 's3cret');

      expect(lines.join('\n'), contains('unreachable'));
      for (final private in ['127.0.0.1', 'hook-id', 's3cret']) {
        expect(lines.join('\n'), isNot(contains(private)));
      }
    });
  });

  test('a change during a delivery is sent afterwards', () async {
    h.service.start();
    await h.db.logDay(today, 1);
    receiver.gate = Completer();
    await h.service.turnOn(DailyTotalsTarget(url: receiver.url));
    await h.until(() => receiver.requests.isNotEmpty);
    await h.db.logDay(today, 2);
    await settle();
    receiver.gate!.complete();
    await h.until(() => !h.service.isSending);

    expect(h.service.state.pending, {today});
    await h.service.sendNow();
    expect(receiver.bodies.last['energy_kcal'], 2);
  });

  test('leaving the app ends the wait, returning tries again', () async {
    h.service.start();
    addTearDown(returnToApp);
    lifecycle([AppLifecycleState.resumed]);
    await h.turnOn(receiver.url);
    receiver.status = 500;
    // No pause in between: the change is not marked yet when the app goes.
    unawaited(h.db.logDay(today, 42));
    await Future<void>.value();
    leaveApp();
    await h.until(() => h.service.state.lastError != null);
    expect(receiver.bodies.last['energy_kcal'], 42);

    receiver.status = 200;
    returnToApp();
    await h.until(() => h.service.state.lastError == null);
    expect(h.service.state.pending, isEmpty);
  });

  test('disposed during a delivery, it ends without an error', () async {
    h.service.start();
    receiver.gate = Completer();
    await h.service.turnOn(DailyTotalsTarget(url: receiver.url));
    await h.until(() => receiver.requests.isNotEmpty);
    h.service.dispose();
    receiver.gate!.complete();
    await settle();

    // For the tear-down, which disposes the last one.
    h.service = h.newService();
  });

  test('a restart sends what the last run did not', () async {
    h.service.start();
    await h.turnOn(receiver.url);
    await h.db.logDay(yesterday, 77);
    await settle();
    h.service.dispose();

    h.service = h.newService(delay: Duration.zero)..start();
    await h.until(() => receiver.bodies.length == 2);
    expect(receiver.dates.last, yesterday);
  });

  test('a corrected secret also gets the days the old one did not', () async {
    h.service.start();
    await h.turnOn(receiver.url, secret: 'old');
    receiver.status = 401;
    await h.db.logDay(yesterday, 77);
    await settle();
    await h.service.sendNow();
    expect(h.service.state.pending, {yesterday, today});

    receiver
      ..status = 204
      ..bodies.clear();
    await h.turnOn(receiver.url, secret: 'new');
    await h.until(() => h.service.state.pending.isEmpty);
    expect(receiver.dates, [today, yesterday]);
  });

  test('a new address gets no secret or status of the old one', () async {
    final other = await FakeReceiver.start();
    addTearDown(other.stop);
    receiver.status = 401;
    h.service.start();
    await h.turnOn(receiver.url, secret: 'old');
    await h.turnOn(other.url);

    expect(other.requests.single.headers.value('authorization'), isNull);
    expect(h.service.state.lastError, isNull);
    expect(receiver.requests, hasLength(1));
  });

  group('turning off', () {
    test(
      'drops the delivery under way and removes address and secret',
      () async {
        h.service.start();
        receiver.gate = Completer();
        await h.service.turnOn(
          DailyTotalsTarget(url: receiver.url, secret: 's3cret'),
        );
        await h.until(() => receiver.requests.isNotEmpty);
        await h.service.turnOff();
        await h.until(() => !h.service.isSending);
        receiver.gate!.complete();

        expect(h.keystore.store, isEmpty);
        expect(h.service.state, const DailyTotalsStatusEntity());
        expect(storedConfig(h.db, 'a')!.dailyTotalsState, isNull);
        await h.db.logDay(today, 5);
        await h.service.sendNow();
        expect(receiver.requests, hasLength(1));
      },
    );

    test('stops sending even if the keystore fails', () async {
      h.service.start();
      await h.turnOn(receiver.url);
      h.keystore.broken = true;
      await expectLater(h.service.turnOff(), throwsException);
      expect(h.service.state.enabled, isFalse);

      h.keystore.broken = false;
      await h.service.turnOff();
      expect(h.keystore.store, isEmpty);
    });

    test('and a keystore that cannot store leaves it off', () async {
      h.service.start();
      h.keystore.broken = true;
      await expectLater(
        h.service.turnOn(DailyTotalsTarget(url: receiver.url)),
        throwsException,
      );
      expect(h.service.state.enabled, isFalse);
      expect(receiver.requests, isEmpty);
    });
  });

  group('with two profiles', () {
    late SwitchProfileUsecase switcher;

    setUp(() async {
      await addProfileB();
      switcher = SwitchProfileUsecase(
        h.db,
        _FakeSecureStorage(),
        ConfigDataSource(h.db),
        beforeSwitch: () => h.service.beforeProfileSwitch(),
      );
    });

    Future<void> switchTo(String id) async {
      await switcher.switchProfile(testProfile(id));
      expect(h.db.activeProfileId, id);
    }

    test('one that is off sends nothing, wherever the other sends', () async {
      h.service = h.newService(delay: Duration.zero)..start();
      await h.turnOn(receiver.url);
      await settle();
      await switchTo('b');
      receiver.bodies.clear();

      expect(h.service.state.enabled, isFalse);
      expect(await h.service.readTarget(), isNull);
      await h.db.logDay(today, 999);
      await h.service.sendNow();
      await settle();
      expect(receiver.bodies, isEmpty);
    });

    test('each sends its own totals to its own address', () async {
      final other = await FakeReceiver.start();
      addTearDown(other.stop);
      h.service.start();
      await h.db.logDay(today, 111);
      await h.turnOn(receiver.url, secret: 'sa');
      await switchTo('b');
      await h.db.logDay(today, 222);
      await h.turnOn(other.url, secret: 'sb');
      await h.service.sendNow();

      expect(receiver.bodies.map((b) => b['energy_kcal']).toSet(), {111});
      expect(other.bodies.map((b) => b['energy_kcal']).toSet(), {222});
      expect(
        other.requests.map((r) => r.headers.value('authorization')).toSet(),
        {'Bearer sb'},
      );
    });

    test('a meal copied into it on an earlier day is sent once it is '
        'active', () async {
      h.service = h.newService(delay: const Duration(milliseconds: 20))
        ..start();
      await h.db.switchProfile('b', 'b');
      await h.turnOn(receiver.url);
      await h.db.switchProfile('a', 'a');
      receiver.bodies.clear();

      // What a copy to another profile does: into boxes nothing watches.
      final other = h.db.days['b']!;
      await other.put(yesterday, totalsRow(yesterday, kcal: 640));
      await other.put('2026-12-10', totalsRow('2026-12-10', kcal: 10));
      await settle();
      expect(receiver.bodies, isEmpty);

      await h.db.switchProfile('b', 'b');
      await h.until(() => receiver.bodies.length >= 2);
      await settle();
      expect(receiver.bodies.map((b) => b['date']), [today, yesterday]);
      expect(receiver.bodies.last['energy_kcal'], 640);
    });

    test('a switch first sends the change that waits', () async {
      h.service.start();
      await h.turnOn(receiver.url);
      await h.db.logDay(today, 321);
      await switchTo('b');
      expect(receiver.bodies.last['energy_kcal'], 321);
    });

    test('a switch during a delivery keeps the day pending', () async {
      h.service.start();
      await h.db.logDay(today, 111);
      receiver.gate = Completer();
      await h.service.turnOn(DailyTotalsTarget(url: receiver.url));
      await h.until(() => receiver.requests.isNotEmpty);
      await h.db.switchProfile('b', 'b');
      receiver.gate!.complete();
      await h.until(() => !h.service.isSending);

      expect(storedConfig(h.db, 'b')!.dailyTotalsState, isNull);
      expect(storedConfig(h.db, 'a')!.dailyTotalsState, {'pending': today});
      expect(receiver.bodies.single['energy_kcal'], 111);
    });

    test('a change is never booked on the profile switched to', () async {
      h.service.start();
      await h.turnOn(receiver.url);
      await h.db.switchProfile('b', 'b');
      await h.turnOn(receiver.url);
      await h.db.switchProfile('a', 'a');
      await settle();
      await withTrackedDayLock(() async {
        await h.db.logDay(yesterday, 5);
        // Lets the change be noticed; storing it waits for this lock.
        await settle();
        await h.db.switchProfile('b', 'b');
      });
      await settle();
      expect(h.service.state.enabled, isTrue);
      expect(h.service.state.pending, isNot(contains(yesterday)));
    });

    test('a switch does not wait for a server that failed before', () async {
      h.service.start();
      receiver.status = 500;
      await h.turnOn(receiver.url);
      receiver.gate = Completer();
      addTearDown(() => receiver.gate!.complete());
      await switchTo('b');
      expect(receiver.requests, hasLength(1));
    });

    test('deleting a profile removes only its address and secret', () async {
      h.service.start();
      await h.turnOn(receiver.url, secret: 'sa');
      await h.db.switchProfile('b', 'b');
      await h.turnOn(receiver.url, secret: 'sb');
      final delete = DeleteProfileUsecase(
        ProfileRepository(ProfileDataSource(h.db)),
        h.db,
        switcher,
        forgetDailyTotals: (profile) => h.service.forgetProfile(profile),
      );

      await delete.deleteProfile(testProfile('a'));
      expect(await h.targets.read('a'), isNull);
      expect((await h.targets.read('b'))!.secret, 'sb');
      expect(h.service.state.enabled, isTrue);
    });

    test('a profile stays if its secret cannot be removed', () async {
      final profiles = ProfileRepository(ProfileDataSource(h.db));
      final delete = DeleteProfileUsecase(
        profiles,
        h.db,
        switcher,
        forgetDailyTotals: (profile) => h.service.forgetProfile(profile),
      );
      h.keystore.broken = true;
      await expectLater(
        delete.deleteProfile(testProfile('b')),
        throwsException,
      );
      expect(profiles.getAllProfiles(), hasLength(2));
    });
  });

  test('neither address nor secret are in the config or the backup', () async {
    h.service.start();
    await h.turnOn(Uri.parse('${receiver.url}/hook-id'), secret: 's3cret');
    final config = ConfigDataSource(h.db).getConfigNow();
    final stored = [
      jsonEncode(config.toJson()),
      jsonEncode(h.db.appConfigBox.values.first.toJson()),
      jsonEncode(GoalSettingsBackup.fromConfigDBO(config).toJson()),
    ];
    expect(config.dailyTotalsEnabled, isTrue);
    for (final json in stored) {
      expect(json, isNot(contains('127.0.0.1')));
      expect(json, isNot(contains('hook-id')));
      expect(json, isNot(contains('s3cret')));
    }
    expect(stored.last, isNot(contains('dailyTotals')));
  });
}
