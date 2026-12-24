import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/repository/profile_repository.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/usecase/delete_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/switch_profile_usecase.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';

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

  _FakeSwitchProfileUsecase(this.log, this.provider);

  @override
  Future<void> switchProfile(ProfileEntity profile) async {
    log.add('switch ${profile.id}');
    provider.activeProfileId = profile.id;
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

  /// Runs while the export of the profile being deleted is cleared.
  Future<void> Function()? whileClearing;

  setUp(() {
    log = [];
    profiles = [profile('a'), profile('b')];
    provider = _FakeHiveDBProvider(log);
    whileClearing = null;
  });

  DeleteProfileUsecase usecase({required bool cleared}) => DeleteProfileUsecase(
    _FakeProfileRepository(profiles, log),
    provider,
    _FakeSwitchProfileUsecase(log, provider),
    clearHealthExport: (id) async {
      log.add('clear $id');
      await whileClearing?.call();
      return cleared;
    },
  );

  test('the export is cleared before the profile is switched away', () async {
    expect(await usecase(cleared: true).deleteProfile(profiles.first), isTrue);
    expect(log, ['clear a', 'switch b', 'boxes _a', 'delete a']);
  });

  test('a profile that is not active has its export cleared too', () async {
    expect(await usecase(cleared: true).deleteProfile(profiles.last), isTrue);
    expect(log, ['clear b', 'boxes _b', 'delete b']);
  });

  test('entries left behind do not stop the deletion', () async {
    expect(await usecase(cleared: false).deleteProfile(profiles.last), isFalse);
    expect(profiles.map((profile) => profile.id), ['a']);
  });

  test('the last profile is refused with its export untouched', () async {
    profiles.removeLast();
    await expectLater(
      usecase(cleared: true).deleteProfile(profiles.single),
      throwsStateError,
    );
    expect(log, isEmpty);
  });

  test('two deletions at once leave the last profile', () async {
    final [a, b] = profiles.toList();
    final gate = Completer<void>();
    whileClearing = () => gate.future;
    final sut = usecase(cleared: true);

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
    final sut = usecase(cleared: true);

    final both = Future.wait([sut.deleteProfile(b), sut.deleteProfile(b)]);
    await pumpEventQueue();
    gate.complete();

    expect(await both, [true, true]);
    expect(log, ['clear b', 'boxes _b', 'delete b']);
  });

  test('a profile that became the last one during the clear stays', () async {
    final b = profiles.last;
    whileClearing = () async => profiles.removeWhere((p) => p.id == 'a');

    await expectLater(
      usecase(cleared: true).deleteProfile(b),
      throwsStateError,
    );
    expect(profiles, [b]);
    expect(log, ['clear b']);
  });

  test('a profile switched to during the clear is switched away from '
      'before its boxes go', () async {
    whileClearing = () async => provider.activeProfileId = 'b';

    expect(await usecase(cleared: true).deleteProfile(profiles.last), isTrue);
    expect(log, ['clear b', 'switch a', 'boxes _b', 'delete b']);
  });

  test('nothing is removed while a switch is under way', () async {
    final switched = Completer<void>();
    final switching = withTrackedDayLock(() => switched.future);
    final deleting = usecase(cleared: true).deleteProfile(profiles.last);
    await pumpEventQueue();
    expect(log, ['clear b']);

    // It ends on the profile being deleted.
    provider.activeProfileId = 'b';
    switched.complete();
    await switching;
    await deleting;
    expect(log, ['clear b', 'switch a', 'boxes _b', 'delete b']);
  });

  test('a deletion that fails does not block the next one', () async {
    whileClearing = () async => throw StateError('gone wrong');
    final sut = usecase(cleared: true);
    await expectLater(sut.deleteProfile(profiles.last), throwsStateError);

    whileClearing = null;
    expect(await sut.deleteProfile(profiles.last), isTrue);
    expect(profiles.map((profile) => profile.id), ['a']);
  });
}
