import 'dart:async';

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
import 'package:opennutritracker/features/profile/presentation/utils/profile_switch_coordinator.dart';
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
  String activeProfileId = 'Anna';

  @override
  ProfileEntity? getActiveProfile() =>
      profiles.where((profile) => profile.id == activeProfileId).firstOrNull;
}

class _FakeDeleteProfileUsecase extends Fake implements DeleteProfileUsecase {
  final _FakeGetProfilesUsecase profiles;
  final bool cleared;
  final Future<void>? until;

  _FakeDeleteProfileUsecase(this.profiles, this.cleared, {this.until});

  @override
  Future<bool> deleteProfile(ProfileEntity profile) async {
    await until;
    profiles.profiles.remove(profile);
    if (profiles.activeProfileId == profile.id) {
      profiles.activeProfileId = profiles.profiles.first.id;
    }
    return cleared;
  }
}

class _FakeDeleteAllUserDataUsecase extends Fake
    implements DeleteAllUserDataUsecase {
  final bool cleared;
  final Future<void>? until;

  _FakeDeleteAllUserDataUsecase(this.cleared, {this.until});

  @override
  Future<bool> deleteAll() async {
    await until;
    return cleared;
  }
}

/// Routes as the real one does once the boxes are swapped.
class _FakeProfileSwitchCoordinator extends Fake
    implements ProfileSwitchCoordinator {
  final switchedTo = <String>[];

  @override
  Future<void> switchTo(BuildContext context, ProfileEntity profile) async {
    switchedTo.add(profile.id);
    unawaited(
      Navigator.of(
        context,
      ).pushNamedAndRemoveUntil(NavigationOptions.mainRoute, (_) => false),
    );
  }
}

class _FakeBox<T> extends Fake implements Box<T> {
  @override
  Map<dynamic, T> toMap() => {};

  @override
  Future<void> deleteAll(Iterable<dynamic> keys) async {}
}

class _FakeHiveDBProvider extends Fake implements HiveDBProvider {
  @override
  String activeProfileId = 'Anna';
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
  final navigatorKey = GlobalKey<NavigatorState>();

  setUp(() {
    profiles = _FakeGetProfilesUsecase();
    locator.registerSingleton<GetProfilesUsecase>(profiles);
    locator.registerSingleton<HiveDBProvider>(_FakeHiveDBProvider());
  });

  tearDown(() => locator.reset());

  Future<void> pump(WidgetTester tester, Widget home) async {
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        localizationsDelegates: const [S.delegate],
        supportedLocales: S.supportedLocales,
        home: home,
        routes: {
          NavigationOptions.onboardingRoute: (_) =>
              const Scaffold(body: Text('onboarding')),
          NavigationOptions.mainRoute: (_) =>
              const Scaffold(body: Text('main')),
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
      profiles.profiles.clear();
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

  /// Pumps past the dialog's exit; the progress indicator never settles.
  Future<void> confirm(WidgetTester tester, Finder button) async {
    await tester.tap(button);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  /// What a notification or an opened file can do to the screen underneath.
  Future<void> leaveScreen(WidgetTester tester) async {
    unawaited(
      navigatorKey.currentState!.pushAndRemoveUntil(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('elsewhere')),
        ),
        (_) => false,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('elsewhere'), findsOneWidget);
  }

  group('while a profile is deleted', () {
    late Completer<void> gate;
    late _FakeProfileSwitchCoordinator coordinator;

    Future<void> startDeleting(WidgetTester tester, Finder icon) async {
      gate = Completer<void>();
      coordinator = _FakeProfileSwitchCoordinator();
      locator.registerSingleton<ProfileSwitchCoordinator>(coordinator);
      locator.registerSingleton<DeleteProfileUsecase>(
        _FakeDeleteProfileUsecase(profiles, false, until: gate.future),
      );
      await pump(tester, const ManageProfilesScreen());
      await tester.tap(icon);
      await tester.pumpAndSettle();
      await confirm(tester, find.text(l10nEn.dialogDeleteLabel));
    }

    testWidgets('nothing else can be tapped, and Back does nothing', (
      tester,
    ) async {
      final icons = find.byIcon(Icons.delete_outline);
      await startDeleting(tester, icons.last);

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(icons.hitTestable(), findsNothing);
      // Two pumps each: the first only starts a dialog's way out.
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      gate.complete();
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(ManageProfilesScreen), findsOneWidget);
      expect(find.text('Ben'), findsNothing);
    });

    testWidgets('a screen that is gone still ends on the remaining '
        'profile', (tester) async {
      await startDeleting(tester, find.byIcon(Icons.delete_outline).first);
      await leaveScreen(tester);

      gate.complete();
      await tester.pumpAndSettle();
      expect(coordinator.switchedTo, ['Ben']);
      expect(find.text('main'), findsOneWidget);
      expect(find.text(message), findsOneWidget);
    });
  });

  testWidgets('leaving the demo ends on onboarding even if the screen is '
      'gone by then', (tester) async {
    final gate = Completer<void>();
    locator.registerSingleton<DeleteAllUserDataUsecase>(
      _FakeDeleteAllUserDataUsecase(false, until: gate.future),
    );
    profiles.profiles.clear();
    await pump(tester, const Scaffold(body: DemoModeBanner()));
    await tester.tap(find.byType(DemoModeBanner));
    await tester.pumpAndSettle();
    await confirm(tester, find.text(l10nEn.homeDemoBannerConfirmAction));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await leaveScreen(tester);

    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('onboarding'), findsOneWidget);
    expect(find.text(message), findsOneWidget);
  });
}
