import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:introduction_screen/introduction_screen.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/create_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_all_user_data_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/switch_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_profile_usecase.dart';
import 'package:opennutritracker/core/presentation/splash_screen.dart';
import 'package:opennutritracker/core/utils/demo/demo_seeder.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/notification_service.dart';
import 'package:opennutritracker/core/utils/theme_mode_provider.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_writer.dart';
import 'package:opennutritracker/features/onboarding/domain/usecase/restore_backup_usecase.dart';
import 'package:opennutritracker/features/onboarding/onboarding_screen.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_switch_coordinator.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import '../../fixture/user_entity_fixtures.dart';
import '../../helpers/test_l10n.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.path);

  final String path;

  @override
  Future<String?> getApplicationDocumentsPath() async => path;

  @override
  Future<String?> getTemporaryPath() async => path;
}

class _FakeNotifications extends Fake implements NotificationService {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

class _FakeCalorieWidgetStore extends Fake implements CalorieWidgetStore {
  @override
  int get generation => 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

/// A file picker the user leaves without a file.
class _DismissedPicker extends Fake implements RestoreBackupUsecase {
  static var opened = false;

  @override
  Future<bool> hasUnfinishedRestore() async => false;

  @override
  Future<RestoreBackupResult> restore() async {
    opened = true;
    return const RestoreBackupResult(RestoreBackupOutcome.cancelled);
  }
}

class _BreakableDeleteProfile extends DeleteProfileUsecase {
  _BreakableDeleteProfile(
    super._profileRepository,
    super._hiveDBProvider,
    super._switchProfileUsecase,
  );

  bool broken = false;

  @override
  Future<bool> deleteProfile(ProfileEntity profile) async =>
      broken ? throw StateError('box is locked') : super.deleteProfile(profile);
}

/// Setting up a further profile can be cancelled on the first page, also after
/// a restart, and never costs a profile that had been in use. Runs on the
/// app's own locator and encrypted boxes; only the main screen is a stand-in.
void main() {
  late Directory dir;
  late _BreakableDeleteProfile deleteProfile;

  final mainScreen = find.text('Main screen');
  final cancel = find.text(l10nEn.dialogCancelLabel);

  Future<void> startApp() async {
    await initLocator();
    deleteProfile = _BreakableDeleteProfile(locator(), locator(), locator());
    locator
      ..allowReassignment = true
      ..registerSingleton<NotificationService>(_FakeNotifications())
      ..registerSingleton<CalorieWidgetStore>(_FakeCalorieWidgetStore())
      ..registerSingleton<DeleteProfileUsecase>(deleteProfile)
      ..allowReassignment = false;
  }

  Future<void> stopApp() async {
    await locator.reset();
    await Supabase.instance.dispose();
    await Hive.close();
  }

  setUp(() async {
    PackageInfo.setMockInitialValues(
      appName: 'OpenNutriTracker',
      packageName: 'com.example.opennutritracker',
      version: '1.2.0',
      buildNumber: '46',
      buildSignature: '',
    );
    dir = await Directory.systemTemp.createTemp('ont_cancel_setup_test_');
    PathProviderPlatform.instance = _FakePathProvider(dir.path);
    FlutterSecureStorage.setMockInitialValues({});
    // Supabase reads its stored session at start-up, and listens for links.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      ..setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/shared_preferences'),
        (call) async => call.method == 'getAll' ? <String, Object>{} : true,
      )
      ..setMockMethodCallHandler(
        const MethodChannel('com.llfbandit.app_links/events'),
        (_) async => null,
      );
    await startApp();
  });

  tearDown(() => dir.delete(recursive: true));

  /// Lets the boxes, which need real time, and the screens, which run on the
  /// test's clock, take turns until [done].
  Future<void> settle(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 2000 && !done(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(done(), isTrue, reason: 'still not there');
    await tester.pumpAndSettle();
  }

  /// Waits until onboarding has looked for a finished profile. The search
  /// holds the tracked-day lock, so whoever queues behind it runs after it.
  Future<void> searched(WidgetTester tester) async {
    var done = false;
    unawaited(withTrackedDayLock(() async => done = true));
    await settle(tester, () => done);
  }

  /// Stops the app inside the test: a box still written to by a bloc of this
  /// test only closes while the test's clock runs. So does a search still
  /// running, whose lock the next start needs.
  Future<void> closeApp(WidgetTester tester) async {
    await searched(tester);
    await tester.pumpWidget(const SizedBox());
    var stopped = false;
    unawaited(stopApp().whenComplete(() => stopped = true));
    await settle(tester, () => stopped);
  }

  /// A widget test that ends with [closeApp].
  void testApp(
    String description,
    Future<void> Function(WidgetTester tester) body, {
    TestVariant<Object?> variant = const DefaultTestVariant(),
  }) => testWidgets(description, (tester) async {
    try {
      await body(tester);
    } finally {
      await closeApp(tester);
    }
  }, variant: variant);

  bool onMain() => mainScreen.evaluate().isNotEmpty;
  bool onOnboarding() =>
      find.byType(IntroductionScreen).evaluate().isNotEmpty &&
      find.byType(Checkbox).evaluate().isNotEmpty;

  /// Opens the app as `main` does, through the splash screen.
  Future<void> openApp(WidgetTester tester, {required bool onboarded}) async {
    await tester.pumpWidget(
      MultiProvider(
        key: UniqueKey(),
        providers: [
          ChangeNotifierProvider(
            create: (_) => ThemeModeProvider(appTheme: AppThemeEntity.system),
          ),
          ChangeNotifierProvider(create: (_) => EnergyUnitProvider()),
        ],
        child: MaterialApp(
          localizationsDelegates: const [S.delegate],
          supportedLocales: const [Locale('en')],
          home: SplashScreen(userInitialized: onboarded),
          routes: {
            NavigationOptions.mainRoute: (_) => const Text('Main screen'),
            NavigationOptions.onboardingRoute: (_) => const OnboardingScreen(),
          },
        ),
      ),
    );
    await settle(tester, onboarded ? onMain : onOnboarding);
  }

  List<ProfileEntity> profiles() => locator<GetProfilesUsecase>().getProfiles();
  Set<String> names() => {for (final profile in profiles()) profile.name};
  String activeName() => locator<GetProfilesUsecase>().getActiveProfile()!.name;
  ProfileEntity named(String name) =>
      profiles().singleWhere((profile) => profile.name == name);

  /// Names the first profile and finishes it, as onboarding would.
  Future<void> finishFirst(WidgetTester tester, {String name = 'First'}) =>
      tester.runAsync(() async {
        final first = locator<GetProfilesUsecase>().getActiveProfile()!;
        await locator<UpdateProfileUsecase>().updateProfile(
          ProfileEntity(
            id: first.id,
            name: name,
            createdAt: first.createdAt,
            boxSuffix: first.boxSuffix,
          ),
        );
        await locator<AddUserUsecase>().addUser(
          UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight,
        );
      });

  /// A further profile that is in use, and active.
  Future<void> addFinished(WidgetTester tester, String name) =>
      tester.runAsync(() async {
        final profile = await locator<CreateProfileUsecase>().createProfile(
          name: name,
        );
        await locator<SwitchProfileUsecase>().switchProfile(profile);
        // As onboarding leaves it: no longer new, with a user.
        await locator<UpdateProfileUsecase>().updateProfile(
          ProfileEntity(
            id: profile.id,
            name: profile.name,
            createdAt: profile.createdAt,
            boxSuffix: profile.boxSuffix,
          ),
        );
        await locator<AddUserUsecase>().addUser(
          UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight,
        );
      });

  Future<void> switchTo(WidgetTester tester, ProfileEntity profile) async {
    unawaited(
      locator<ProfileSwitchCoordinator>().switchTo(
        tester.element(mainScreen),
        profile,
      ),
    );
    await settle(tester, onOnboarding);
  }

  /// "Add profile" on the main screen, up to the first onboarding page.
  Future<void> addDraft(WidgetTester tester) async {
    late ProfileEntity draft;
    await tester.runAsync(() async {
      draft = await locator<CreateProfileUsecase>().createProfile(
        name: 'Draft',
      );
    });
    await openApp(tester, onboarded: true);
    await switchTo(tester, draft);
    expect(activeName(), 'Draft');
  }

  Future<void> restart(WidgetTester tester, {bool onboarded = false}) async {
    await closeApp(tester);
    await tester.runAsync(startApp);
    await openApp(tester, onboarded: onboarded);
    await searched(tester);
  }

  Future<void> tapCancel(WidgetTester tester) async {
    await tester.tap(cancel);
    await settle(tester, onMain);
  }

  bool boxOnDisk(String suffix) => File(
    '${dir.path}/${HiveDBProvider.boxNameFor('UserBox', suffix)}.hive'
        .toLowerCase()
        .replaceFirst(dir.path.toLowerCase(), dir.path),
  ).existsSync();

  testApp('a first run has no Cancel, and Back leaves the app', (tester) async {
    await openApp(tester, onboarded: false);
    await searched(tester);

    expect(cancel, findsNothing);
    expect(find.text(l10nEn.onboardingWelcomeLabel), findsOneWidget);
    // False: nothing here handled it, so the system closes the app.
    expect(await tester.binding.handlePopRoute(), isFalse);
  });

  testApp(
    'Cancel leaves an added profile and deletes it',
    (tester) async {
      await finishFirst(tester);
      await addDraft(tester);
      final suffix = named('Draft').boxSuffix;
      expect(boxOnDisk(suffix), isTrue);

      await tapCancel(tester);

      expect(names(), {'First'});
      expect(activeName(), 'First');
      expect(boxOnDisk(suffix), isFalse);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
  );

  testApp('Cancel after a dismissed backup picker and a restart still deletes '
      'the profile', (tester) async {
    await finishFirst(tester);
    await addDraft(tester);
    locator
      ..unregister<RestoreBackupUsecase>()
      ..registerSingleton<RestoreBackupUsecase>(_DismissedPicker());
    await tester.ensureVisible(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    final restore = find.text(l10nEn.onboardingRestoreBackupLabel);
    await tester.ensureVisible(restore);
    await tester.pumpAndSettle();
    await tester.tap(restore);
    await settle(
      tester,
      () =>
          _DismissedPicker.opened &&
          find.byType(CircularProgressIndicator).evaluate().isEmpty,
    );
    await restart(tester);

    await tapCancel(tester);

    expect(names(), {'First'});
    expect(activeName(), 'First');
  });

  testApp('Cancel is on the first page only', (tester) async {
    await finishFirst(tester);
    await addDraft(tester);
    expect(cancel.hitTestable(), findsOneWidget);

    unawaited(
      tester
          .state<IntroductionScreenState>(find.byType(IntroductionScreen))
          .animateScroll(1),
    );
    await tester.pumpAndSettle();
    expect(cancel.hitTestable(), findsNothing);

    await tester.tap(find.byIcon(Icons.arrow_back_outlined));
    await tester.pumpAndSettle();
    expect(cancel.hitTestable(), findsOneWidget);
  });

  testApp('Cancel returns to the profile used before, not to the first', (
    tester,
  ) async {
    await finishFirst(tester);
    await addFinished(tester, 'Second');
    await addDraft(tester);

    await tapCancel(tester);

    expect(names(), {'First', 'Second'});
    expect(activeName(), 'Second');
  });

  group('after a restart in the middle of the setup', () {
    testApp('Cancel deletes the added profile', (tester) async {
      await finishFirst(tester);
      await addDraft(tester);
      final suffix = named('Draft').boxSuffix;

      await restart(tester);
      expect(activeName(), 'Draft');
      await tapCancel(tester);

      expect(names(), {'First'});
      expect(activeName(), 'First');
      expect(boxOnDisk(suffix), isFalse);
      await restart(tester, onboarded: true);
      expect(activeName(), 'First');
    });

    testApp('Back does the same', (tester) async {
      await finishFirst(tester);
      await addDraft(tester);

      await restart(tester);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await settle(tester, onMain);

      expect(names(), {'First'});
      expect(activeName(), 'First');
    });

    testApp('Cancel goes to the first finished profile', (tester) async {
      await finishFirst(tester);
      await addFinished(tester, 'Second');
      await tester.runAsync(
        () =>
            locator<CreateProfileUsecase>().createProfile(name: 'Never opened'),
      );
      await addDraft(tester);
      final finished = [
        for (final profile in profiles())
          if ({'First', 'Second'}.contains(profile.name)) profile.name,
      ];

      await restart(tester);
      await tapCancel(tester);

      expect(names(), {'First', 'Second', 'Never opened'});
      expect(activeName(), finished.first);
    });

    testApp('without a finished profile there is no Cancel', (tester) async {
      await tester.runAsync(
        () => locator<CreateProfileUsecase>().createProfile(name: 'Draft'),
      );
      await openApp(tester, onboarded: false);

      await restart(tester);

      expect(cancel, findsNothing);
      expect(await tester.binding.handlePopRoute(), isFalse);
      expect(profiles(), hasLength(2));
    });

    testApp('a failed deletion says so, and Cancel works again', (
      tester,
    ) async {
      await finishFirst(tester);
      await addDraft(tester);
      await restart(tester);

      deleteProfile.broken = true;
      final errors = <Object>[];
      await runZonedGuarded(
        () => tester.tap(cancel),
        (error, _) => errors.add(error),
      );
      await settle(tester, () => errors.isNotEmpty);
      expect(errors, [isStateError]);
      expect(find.text(l10nEn.onboardingCancelFailedSnack), findsOneWidget);
      expect(names(), {'First', 'Draft'});

      deleteProfile.broken = false;
      await tapCancel(tester);

      expect(names(), {'First'});
      expect(activeName(), 'First');
    });
  });

  group('an emptied profile survives', () {
    Future<void> expectCancelOnlySwitches(WidgetTester tester) async {
      final before = profiles();
      await tapCancel(tester);
      expect(profiles(), before);
      expect(activeName(), 'First');
    }

    /// Two finished profiles, the second one active.
    Future<void> openTwo(WidgetTester tester) async {
      await finishFirst(tester);
      await addFinished(tester, 'Second');
      await openApp(tester, onboarded: true);
    }

    /// As the callers do: empty the profile, then open onboarding.
    Future<void> empty(
      WidgetTester tester,
      Future<void> Function() action,
    ) async {
      var done = false;
      unawaited(action().whenComplete(() => done = true));
      await settle(tester, () => done);
      unawaited(
        Navigator.of(tester.element(mainScreen)).pushNamedAndRemoveUntil(
          NavigationOptions.onboardingRoute,
          (_) => false,
        ),
      );
      await settle(tester, onOnboarding);
      await searched(tester);
    }

    Future<void> deleteAll() => locator<DeleteAllUserDataUsecase>().deleteAll();

    testApp('Cancel after "Delete all my data"', (tester) async {
      await openTwo(tester);
      await empty(tester, deleteAll);
      expect(activeName(), 'Second');

      await expectCancelOnlySwitches(tester);

      // Opened again from the list of profiles, it is still not a new one.
      await switchTo(tester, named('Second'));
      await expectCancelOnlySwitches(tester);
    });

    testApp('Cancel after "Delete all my data" and a restart', (tester) async {
      await openTwo(tester);
      await empty(tester, deleteAll);

      await restart(tester);

      await expectCancelOnlySwitches(tester);
    });

    testApp('Cancel after leaving the demo', (tester) async {
      await openTwo(tester);
      await empty(tester, exitDemoMode);

      await expectCancelOnlySwitches(tester);
    });
  });

  testApp('an unfinished profile from before the update is kept', (
    tester,
  ) async {
    await finishFirst(tester);
    await addDraft(tester);
    await tester.runAsync(() async {
      final draft = named('Draft');
      await locator<UpdateProfileUsecase>().updateProfile(
        ProfileEntity(
          id: draft.id,
          name: draft.name,
          createdAt: draft.createdAt,
          boxSuffix: draft.boxSuffix,
        ),
      );
    });

    await restart(tester);
    await tapCancel(tester);

    expect(names(), {'First', 'Draft'});
    expect(activeName(), 'First');
  });

  testApp('Cancel fits and works at 320 px with double text size', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(320, 568)
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await finishFirst(tester);
    await addDraft(tester);

    final button = tester.getRect(
      find.ancestor(of: cancel, matching: find.byType(TextButton)),
    );
    expect(button.left, greaterThanOrEqualTo(0));
    expect(button.right, lessThanOrEqualTo(320));
    expect(button.height, greaterThanOrEqualTo(48));
    expect(cancel.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tapCancel(tester);
    expect(names(), {'First'});
  });

  testApp('a screen reader reads Cancel as a button', (tester) async {
    final semantics = tester.ensureSemantics();
    await finishFirst(tester);
    await addDraft(tester);

    expect(
      tester.getSemantics(cancel),
      isSemantics(
        label: l10nEn.dialogCancelLabel,
        identifier: 'onboarding-cancel',
        isButton: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    semantics.dispose();
  });
}
