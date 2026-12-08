import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_pal_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_weight_goal_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_profile_usecase.dart';
import 'package:opennutritracker/core/presentation/adaptive/device_layout.dart';
import 'package:opennutritracker/core/presentation/widgets/user_image_picker_tile.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/profile/presentation/screens/manage_profiles_screen.dart';
import 'package:opennutritracker/features/profile/presentation/screens/profile_editor_screen.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/bmi_info_screen.dart';

import '../../../helpers/book_pose_harness.dart';
import '../../../helpers/test_l10n.dart';

class _FakeUpdateProfileUsecase extends Fake implements UpdateProfileUsecase {
  final saved = <ProfileEntity>[];

  @override
  Future<void> updateProfile(ProfileEntity profile) async => saved.add(profile);
}

class _FakeGetProfilesUsecase extends Fake implements GetProfilesUsecase {
  final List<ProfileEntity> profiles;

  _FakeGetProfilesUsecase(this.profiles);

  @override
  List<ProfileEntity> getProfiles() => profiles;

  @override
  String get activeProfileId => profiles[1].id;
}

class _FakeGetUserUsecase extends Fake implements GetUserUsecase {
  @override
  Future<UserEntity> getUserData() async => UserEntity(
    birthday: DateTime(1990, 6, 15),
    heightCM: 180,
    weightKG: 80,
    gender: UserGenderEntity.male,
    goal: UserWeightGoalEntity.maintainWeight,
    pal: UserPALEntity.sedentary,
  );
}

ProfileEntity _profile(String id, String name) => ProfileEntity(
  id: id,
  name: name,
  createdAt: DateTime(2026, 1, 1),
  boxSuffix: id,
);

void main() {
  tearDown(() async => locator.reset());

  group('ProfileEditorScreen on iPhone Duo', () {
    testWidgets('book pose: Back and Save in the strip, the picture beside '
        'the name, and the typed name survives the device turning', (
      tester,
    ) async {
      final update = _FakeUpdateProfileUsecase();
      locator.registerSingleton<UpdateProfileUsecase>(update);
      final layout = await pumpInBookPose(
        tester,
        ProfileEditorScreen(profile: _profile('p1', 'Ada')),
      );

      final save = find.byTooltip(l10nEn.buttonSaveLabel);
      expect(inBookStrip(tester, find.byType(BackButton)), isTrue);
      expect(inBookStrip(tester, save), isTrue);
      expect(
        tester.getRect(find.byType(BackButton)).top,
        lessThan(tester.getRect(save).top),
        reason: 'Back first, then Save',
      );
      // The text button stays out of the strip, and the id is there once.
      expect(find.text(l10nEn.buttonSaveLabel), findsNothing);
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Semantics &&
              w.properties.identifier == 'profile-editor-save',
        ),
        findsOneWidget,
      );

      final screen = find.byType(ProfileEditorScreen);
      expect(
        tester.getRect(find.byType(UserImagePickerTile)).right,
        lessThan(bookFold.left),
      );
      expect(
        tester.getRect(find.byType(TextField)).left,
        greaterThanOrEqualTo(bookFold.right),
      );
      expectClearOfFold(tester, screen);

      await tester.enterText(find.byType(TextField), 'Grace');
      layout.value = DeviceLayout.compact;
      await tester.pumpAndSettle();
      expect(find.text(l10nEn.buttonSaveLabel), findsOneWidget);
      expect(find.text('Grace'), findsOneWidget);
      layout.value = bookPose;
      await tester.pumpAndSettle();
      expect(find.text('Grace'), findsOneWidget);

      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(update.saved.single.name, 'Grace');
      expect(screen, findsNothing);
    });
  });

  group('ManageProfilesScreen on iPhone Duo', () {
    testWidgets('book pose: the active profile beside the others', (
      tester,
    ) async {
      locator.registerSingleton<GetProfilesUsecase>(
        _FakeGetProfilesUsecase([
          _profile('p1', 'Ada'),
          _profile('p2', 'Grace'),
          _profile('p3', 'Linus'),
        ]),
      );
      final layout = await pumpInBookPose(tester, const ManageProfilesScreen());

      expect(inBookStrip(tester, find.byType(BackButton)), isTrue);
      expect(tester.getRect(find.text('Grace')).right, lessThan(bookFold.left));
      for (final other in ['Ada', 'Linus']) {
        expect(
          tester.getRect(find.text(other)).left,
          greaterThanOrEqualTo(bookFold.right),
        );
      }
      expectClearOfFold(tester, find.byType(ManageProfilesScreen));

      // On a phone, one list in the stored order.
      layout.value = DeviceLayout.compact;
      await tester.pumpAndSettle();
      expect(find.byType(ListView), findsOneWidget);
      final tops = [
        for (final name in ['Ada', 'Grace', 'Linus'])
          tester.getRect(find.text(name)).top,
      ];
      expect(tops, orderedEquals([...tops]..sort()));
    });
  });

  group('BmiInfoScreen on iPhone Duo', () {
    testWidgets('book pose: the user\'s numbers beside the WHO table', (
      tester,
    ) async {
      await pumpInBookPose(
        tester,
        BmiInfoScreen(userUsecase: _FakeGetUserUsecase()),
      );

      expect(inBookStrip(tester, find.byType(BackButton)), isTrue);
      expect(
        tester.getRect(find.text(l10nEn.bmiInfoFormulaSection)).right,
        lessThan(bookFold.left),
      );
      expect(
        tester.getRect(find.text(l10nEn.bmiInfoClassificationSection)).left,
        greaterThanOrEqualTo(bookFold.right),
      );
      expectClearOfFold(tester, find.byType(BmiInfoScreen));
    });
  });
}
