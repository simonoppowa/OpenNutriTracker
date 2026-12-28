import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';

/// Reports [count] profiles, for code that only asks how many there are.
class FakeGetProfiles extends Fake implements GetProfilesUsecase {
  FakeGetProfiles(this.count);

  final int count;

  @override
  List<ProfileEntity> getProfiles() => [
    for (var i = 0; i < count; i++)
      ProfileEntity(
        id: 'profile-$i',
        name: 'Profile $i',
        createdAt: DateTime(2026),
        boxSuffix: i == 0 ? '' : '$i',
      ),
  ];
}
