import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/repository/profile_repository.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/usecase/delete_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/switch_profile_usecase.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';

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

  _FakeSwitchProfileUsecase(this.log);

  @override
  Future<void> switchProfile(ProfileEntity profile) async =>
      log.add('switch ${profile.id}');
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

  setUp(() {
    log = [];
    profiles = [profile('a'), profile('b')];
  });

  DeleteProfileUsecase usecase({required bool cleared}) => DeleteProfileUsecase(
    _FakeProfileRepository(profiles, log),
    _FakeHiveDBProvider(log),
    _FakeSwitchProfileUsecase(log),
    clearHealthExport: (id) async {
      log.add('clear $id');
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
}
