import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/repository/profile_repository.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/usecase/delete_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/switch_profile_usecase.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_writer.dart';

class _FakeProfileRepository extends Fake implements ProfileRepository {
  final List<ProfileEntity> profiles;
  final List<String> log;

  _FakeProfileRepository(this.profiles, this.log);

  @override
  List<ProfileEntity> getAllProfiles() => [...profiles];

  @override
  Future<void> deleteProfile(String id) async {
    log.add('delete $id');
    profiles.removeWhere((profile) => profile.id == id);
  }
}

class _FakeHiveDBProvider extends Fake implements HiveDBProvider {
  final List<String> log;

  _FakeHiveDBProvider(this.log);

  @override
  String activeProfileId = 'a';

  @override
  Future<void> deleteProfileBoxes(String boxSuffix) async =>
      log.add('boxes $boxSuffix');
}

class _FakeSwitchProfileUsecase extends Fake implements SwitchProfileUsecase {
  final List<String> log;
  final _FakeHiveDBProvider provider;

  /// What the use case lets the outgoing profile finish first.
  Future<void> Function()? beforeSwitch;

  _FakeSwitchProfileUsecase(this.log, this.provider);

  @override
  Future<void> switchProfile(ProfileEntity profile) async {
    await beforeSwitch?.call();
    log.add('switch ${profile.id}');
    provider.activeProfileId = profile.id;
  }
}

class _FakeWidgetStore extends Fake implements CalorieWidgetStore {
  final List<String> log;
  final bool fails;

  _FakeWidgetStore(this.log, {required this.fails});

  @override
  Future<void> clear() async {
    log.add('clear widgets');
    if (fails) throw StateError('no widget');
  }
}

void main() {
  ProfileEntity profile(String id) => ProfileEntity(
    id: id,
    name: id,
    createdAt: DateTime(2026),
    boxSuffix: '_$id',
  );

  late List<String> log;
  late List<ProfileEntity> profiles;
  late _FakeHiveDBProvider provider;
  late _FakeSwitchProfileUsecase switching;

  /// Runs while the export of the profile being deleted is cleared.
  Future<void> Function()? whileClearing;

  setUp(() {
    log = [];
    profiles = [profile('a'), profile('b')];
    provider = _FakeHiveDBProvider(log);
    switching = _FakeSwitchProfileUsecase(log, provider);
    whileClearing = null;
  });

  DeleteProfileUsecase usecase({
    bool cleared = true,
    bool widgetsFail = false,
    Future<void> Function(ProfileEntity profile)? stopAutoExport,
    Future<void> Function(ProfileEntity profile)? forgetDailyTotals,
    Future<void> Function(String profileId)? clearQueuedWater,
  }) => DeleteProfileUsecase(
    _FakeProfileRepository(profiles, log),
    provider,
    switching,
    calorieWidgetStore: _FakeWidgetStore(log, fails: widgetsFail),
    stopAutoExport: stopAutoExport,
    forgetDailyTotals: forgetDailyTotals,
    clearQueuedWater: clearQueuedWater,
    clearHealthExport: (id) async {
      log.add('clear $id');
      await whileClearing?.call();
      return cleared;
    },
  );

  // #532: the home-screen widgets must not keep a deleted profile's figures.
  test('deleting the active profile clears the widgets', () async {
    // After the switch, so a Home load that still reads the old profile is
    // dropped by the store.
    await usecase().deleteProfile(profiles.first);
    expect(log, containsAllInOrder(['switch b', 'clear widgets', 'delete a']));
  });

  test('deleting another profile leaves them alone', () async {
    await usecase().deleteProfile(profiles.last);
    expect(log, isNot(contains('clear widgets')));
    expect(log, contains('delete b'));
  });

  test('widgets that cannot be cleared do not keep the profile', () async {
    await usecase(widgetsFail: true).deleteProfile(profiles.first);
    expect(log, containsAllInOrder(['switch b', 'clear widgets', 'delete a']));
  });

  test('the water still queued on the widget goes with its profile', () async {
    await usecase(
      clearQueuedWater: (id) async => log.add('queue $id'),
    ).deleteProfile(profiles.first);
    // After the widget, whose button could still be tapped until then.
    expect(log, containsAllInOrder(['clear widgets', 'delete a', 'queue a']));
  });

  test('a queue that cannot be cleared does not fail the deletion', () async {
    expect(
      await usecase(
        clearQueuedWater: (_) async => throw StateError('no channel'),
      ).deleteProfile(profiles.last),
      isTrue,
    );
    expect(profiles.map((profile) => profile.id), ['a']);
  });

  test('the daily totals and the automatic export stop before anything else, '
      'while the profile is still active', () async {
    await usecase(
      forgetDailyTotals: (profile) async =>
          log.add('totals ${profile.id} on ${provider.activeProfileId}'),
      stopAutoExport: (profile) async =>
          log.add('export ${profile.id} on ${provider.activeProfileId}'),
    ).deleteProfile(profiles.first);
    expect(log, [
      'totals a on a',
      'export a on a',
      'clear a',
      'switch b',
      'clear widgets',
      'boxes _a',
      'delete a',
    ]);
  });

  test('a secret that cannot be removed keeps the profile and what it '
      'exported', () async {
    await expectLater(
      usecase(
        forgetDailyTotals: (_) async => throw StateError('no keystore'),
      ).deleteProfile(profiles.first),
      throwsStateError,
    );
    expect(log, isEmpty);
    expect(profiles, hasLength(2));
  });

  test('the outgoing profile can finish its work before the switch', () async {
    // The automatic export of a last change needs the tracked-day lock, from
    // outside the zone the deletion runs in.
    switching.beforeSwitch = () => Zone.root
        .run(() => withTrackedDayLock(() async => log.add('finished')))
        .timeout(const Duration(seconds: 2));

    await usecase().deleteProfile(profiles.first);
    expect(log, containsAllInOrder(['finished', 'switch b', 'delete a']));
  });

  test('a switch that fails keeps the profile', () async {
    switching.beforeSwitch = () async => throw StateError('damaged box');

    await expectLater(
      usecase().deleteProfile(profiles.first),
      throwsStateError,
    );
    expect(log, ['clear a']);
    expect(profiles, hasLength(2));
  });

  test('the export is cleared before the profile is switched away', () async {
    expect(await usecase().deleteProfile(profiles.first), isTrue);
    expect(log, [
      'clear a',
      'switch b',
      'clear widgets',
      'boxes _a',
      'delete a',
    ]);
  });

  test('a profile that is not active has its export cleared too', () async {
    expect(await usecase().deleteProfile(profiles.last), isTrue);
    expect(log, ['clear b', 'boxes _b', 'delete b']);
  });

  test('entries left behind do not stop the deletion', () async {
    expect(await usecase(cleared: false).deleteProfile(profiles.last), isFalse);
    expect(profiles.map((profile) => profile.id), ['a']);
  });

  test('the last profile is refused with its export untouched', () async {
    profiles.removeLast();
    await expectLater(
      usecase().deleteProfile(profiles.single),
      throwsStateError,
    );
    expect(log, isEmpty);
  });

  test('two deletions at once leave the last profile', () async {
    final [a, b] = profiles.toList();
    final gate = Completer<void>();
    whileClearing = () => gate.future;
    final sut = usecase();

    final second = sut.deleteProfile(b);
    final last = expectLater(sut.deleteProfile(a), throwsStateError);
    await pumpEventQueue();
    gate.complete();

    expect(await second, isTrue);
    await last;
    expect(profiles, [a]);
    expect(provider.activeProfileId, 'a');
    expect(log, ['clear b', 'boxes _b', 'delete b']);
  });

  test('the same profile deleted twice at once goes once', () async {
    profiles.add(profile('c'));
    final b = profiles[1];
    final gate = Completer<void>();
    whileClearing = () => gate.future;
    final sut = usecase();

    final both = Future.wait([sut.deleteProfile(b), sut.deleteProfile(b)]);
    await pumpEventQueue();
    gate.complete();

    expect(await both, [true, true]);
    expect(log, ['clear b', 'boxes _b', 'delete b']);
  });

  test('a profile that became the last one during the clear stays', () async {
    final b = profiles.last;
    whileClearing = () async => profiles.removeWhere((p) => p.id == 'a');

    await expectLater(usecase().deleteProfile(b), throwsStateError);
    expect(profiles, [b]);
    expect(log, ['clear b']);
  });

  test('a profile switched to during the clear is switched away from '
      'before its boxes go', () async {
    whileClearing = () async => provider.activeProfileId = 'b';

    expect(await usecase().deleteProfile(profiles.last), isTrue);
    expect(log, [
      'clear b',
      'switch a',
      'clear widgets',
      'boxes _b',
      'delete b',
    ]);
  });

  test('nothing is removed while a switch is under way', () async {
    final switched = Completer<void>();
    final switching = withTrackedDayLock(() => switched.future);
    final deleting = usecase().deleteProfile(profiles.last);
    await pumpEventQueue();
    expect(log, ['clear b']);

    // It ends on the profile being deleted.
    provider.activeProfileId = 'b';
    switched.complete();
    await switching;
    await deleting;
    expect(log, [
      'clear b',
      'switch a',
      'clear widgets',
      'boxes _b',
      'delete b',
    ]);
  });

  test('a deletion that fails does not block the next one', () async {
    whileClearing = () async => throw StateError('gone wrong');
    final sut = usecase();
    await expectLater(sut.deleteProfile(profiles.last), throwsStateError);

    whileClearing = null;
    expect(await sut.deleteProfile(profiles.last), isTrue);
    expect(profiles.map((profile) => profile.id), ['a']);
  });
}
