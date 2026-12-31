import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/repository/profile_repository.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/usecase/delete_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/switch_profile_usecase.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_writer.dart';

class _Profiles extends Fake implements ProfileRepository {
  final List<String> log;
  final all = [_profile('a'), _profile('b')];

  _Profiles(this.log);

  static ProfileEntity _profile(String id) =>
      ProfileEntity(id: id, name: id, boxSuffix: id, createdAt: DateTime(2026));

  @override
  List<ProfileEntity> getAllProfiles() => all;

  @override
  Future<void> deleteProfile(String id) async => log.add('delete $id');
}

class _Boxes extends Fake implements HiveDBProvider {
  @override
  String activeProfileId = 'a';

  @override
  Future<void> deleteProfileBoxes(String boxSuffix) async {}
}

class _Switch extends Fake implements SwitchProfileUsecase {
  final List<String> log;

  _Switch(this.log);

  @override
  Future<void> switchProfile(ProfileEntity profile) async =>
      log.add('switch ${profile.id}');
}

class _Store extends Fake implements CalorieWidgetStore {
  final List<String> log;
  final bool fails;

  _Store(this.log, {this.fails = false});

  @override
  Future<void> clear() async {
    log.add('clear');
    if (fails) throw StateError('no widget');
  }
}

/// #532: the home-screen widgets must not keep a deleted profile's figures.
void main() {
  late List<String> log;
  late _Profiles profiles;

  DeleteProfileUsecase usecase({bool storeFails = false}) =>
      DeleteProfileUsecase(
        profiles,
        _Boxes(),
        _Switch(log),
        calorieWidgetStore: _Store(log, fails: storeFails),
      );

  setUp(() {
    log = [];
    profiles = _Profiles(log);
  });

  test('deleting the active profile clears the widgets', () async {
    // After the switch, so a Home load that still reads the old profile is
    // dropped by the store.
    await usecase().deleteProfile(profiles.all.first);
    expect(log, ['switch b', 'clear', 'delete a']);
  });

  test('deleting another profile leaves them alone', () async {
    await usecase().deleteProfile(profiles.all.last);
    expect(log, ['delete b']);
  });

  test('widgets that cannot be cleared do not keep the profile', () async {
    await usecase(storeFails: true).deleteProfile(profiles.all.first);
    expect(log, ['switch b', 'clear', 'delete a']);
  });
}
