import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/custom_activity_template_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/recipe_dbo.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/usecase/delete_all_user_data_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/demo_mode_banner.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/profile/presentation/screens/manage_profiles_screen.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/health_sync_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../helpers/test_l10n.dart';

ProfileEntity _profile(String id) => ProfileEntity(
  id: id,
  name: id,
  createdAt: DateTime(2026),
  boxSuffix: '_$id',
);

class _FakeGetProfilesUsecase extends Fake implements GetProfilesUsecase {
  final profiles = [_profile('Anna'), _profile('Ben')];

  @override
  List<ProfileEntity> getProfiles() => [...profiles];

  @override
  String get activeProfileId => 'Anna';

  @override
  ProfileEntity? getActiveProfile() => null;
}

class _FakeDeleteProfileUsecase extends Fake implements DeleteProfileUsecase {
  final _FakeGetProfilesUsecase profiles;
  final bool cleared;

  _FakeDeleteProfileUsecase(this.profiles, this.cleared);

  @override
  Future<bool> deleteProfile(ProfileEntity profile) async {
    profiles.profiles.remove(profile);
    return cleared;
  }
}

class _FakeDeleteAllUserDataUsecase extends Fake
    implements DeleteAllUserDataUsecase {
  final bool cleared;

  _FakeDeleteAllUserDataUsecase(this.cleared);

  @override
  Future<bool> deleteAll() async => cleared;
}

class _FakeBox<T> extends Fake implements Box<T> {
  @override
  Future<int> clear() async => 0;
}

class _FakeHiveDBProvider extends Fake implements HiveDBProvider {
  @override
  final Box<MealDBO> customMealBox = _FakeBox();
  @override
  final Box<RecipeDBO> recipeBox = _FakeBox();
  @override
  final Box<CustomActivityTemplateDBO> customActivityTemplateBox = _FakeBox();
}

void main() {
  final message = l10nEn.healthSyncEntriesRemainLabel(healthPlatformName);
  late _FakeGetProfilesUsecase profiles;

  setUp(() {
    profiles = _FakeGetProfilesUsecase();
    locator.registerSingleton<GetProfilesUsecase>(profiles);
    locator.registerSingleton<HiveDBProvider>(_FakeHiveDBProvider());
  });

  tearDown(() => locator.reset());

  Future<void> pump(WidgetTester tester, Widget home) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [S.delegate],
        supportedLocales: S.supportedLocales,
        home: home,
        routes: {
          NavigationOptions.onboardingRoute: (_) =>
              const Scaffold(body: Text('onboarding')),
        },
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final cleared in [false, true]) {
    final outcome = cleared
        ? 'says nothing once all are gone'
        : 'says entries remain';

    testWidgets('deleting a profile: $outcome', (tester) async {
      locator.registerSingleton<DeleteProfileUsecase>(
        _FakeDeleteProfileUsecase(profiles, cleared),
      );
      await pump(tester, const ManageProfilesScreen());

      await tester.tap(find.byIcon(Icons.delete_outline).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10nEn.dialogDeleteLabel));
      await tester.pumpAndSettle();

      expect(find.text('Ben'), findsNothing);
      expect(find.text(message), cleared ? findsNothing : findsOneWidget);
    });

    testWidgets('leaving the demo: $outcome', (tester) async {
      locator.registerSingleton<DeleteAllUserDataUsecase>(
        _FakeDeleteAllUserDataUsecase(cleared),
      );
      await pump(tester, const Scaffold(body: DemoModeBanner()));

      await tester.tap(find.byType(DemoModeBanner));
      await tester.pumpAndSettle();
      await tester.tap(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(TextButton),
            )
            .last,
      );
      await tester.pumpAndSettle();

      // Shown on the screen the reset leads to, not lost with the old one.
      expect(find.text('onboarding'), findsOneWidget);
      expect(find.text(message), cleared ? findsNothing : findsOneWidget);
    });
  }
}
