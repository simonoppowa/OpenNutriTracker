import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_bmi_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/presentation/adaptive/device_layout.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/bmi_overview.dart';
import 'package:opennutritracker/features/profile/profile_page.dart';

import '../../../fixture/user_entity_fixtures.dart';
import '../../../helpers/book_pose_harness.dart';

class _FakeProfileBloc extends Bloc<ProfileEvent, ProfileState>
    implements ProfileBloc {
  _FakeProfileBloc(super.initialState) {
    on<LoadProfileEvent>((event, emit) => emit(state));
  }

  @override
  Future<UserEntity> getUser() async =>
      (state as ProfileLoadedState).userEntity;

  @override
  Future<void> setCaloriesTaperEnabled(bool enabled) async {}

  @override
  Future<void> updateUser(UserEntity userEntity) async {}
}

class _SingleProfileGetProfilesUsecase implements GetProfilesUsecase {
  static final _profile = ProfileEntity(
    id: 'p1',
    name: 'Me',
    createdAt: DateTime(2026, 1, 1),
    boxSuffix: '',
  );

  @override
  List<ProfileEntity> getProfiles() => [_profile];

  @override
  String get activeProfileId => 'p1';

  @override
  ProfileEntity? getActiveProfile() => _profile;
}

void main() {
  late _FakeProfileBloc profileBloc;

  setUp(() {
    profileBloc = _FakeProfileBloc(
      ProfileLoadedState(
        userBMI: const UserBMIEntity(
          bmiValue: 24.7,
          nutritionalStatus: UserNutritionalStatus.normalWeight,
        ),
        userEntity:
            UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight,
        bodyWeightUnit: BodyWeightUnit.kg,
        usesImperialHeightUnits: false,
        effectiveWaterGoalMl: 2000,
      ),
    );
    locator.registerSingleton<ProfileBloc>(profileBloc);
    locator.registerSingleton<GetProfilesUsecase>(
      _SingleProfileGetProfilesUsecase(),
    );
  });

  tearDown(() async {
    await profileBloc.close();
    await GetIt.instance.reset();
  });

  testWidgets('book pose: BMI, goal and weight beside the rest of the '
      'profile and the settings, none of it on the fold', (tester) async {
    final layout = await pumpInBookPose(
      tester,
      const ProfilePage(),
      push: false,
    );

    expect(find.byType(ListView), findsNWidgets(2));
    final leading = [
      find.byType(BMIOverview),
      find.bySemanticsIdentifier('profile-goal'),
    ];
    for (final finder in leading) {
      expect(tester.getRect(finder).right, lessThan(bookFold.left));
    }
    final trailing = [
      find.bySemanticsIdentifier('profile-water-goal'),
      find.bySemanticsIdentifier('profile-height'),
      find.byType(ExpansionTile),
    ];
    for (final finder in trailing) {
      expect(tester.getRect(finder).left, greaterThanOrEqualTo(bookFold.right));
    }
    expectClearOfFold(tester, find.byType(ProfilePage));

    // The weight section ends the leading side, which scrolls on its own.
    final trailingTop = tester.getRect(find.byType(ExpansionTile)).top;
    final weight = find.bySemanticsIdentifier('profile-fasting-entry');
    await tester.scrollUntilVisible(
      weight,
      100,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.getRect(weight).right, lessThan(bookFold.left));
    expect(tester.getRect(find.byType(ExpansionTile)).top, trailingTop);
    expectClearOfFold(tester, find.byType(ProfilePage));

    layout.value = DeviceLayout.compact;
    await tester.pumpAndSettle();
    expect(find.byType(ListView), findsOneWidget);
  });
}
