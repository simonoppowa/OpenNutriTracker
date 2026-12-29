import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:introduction_screen/introduction_screen.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/create_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/switch_profile_usecase.dart';
import 'package:opennutritracker/core/styles/accent_colors.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/notification_service.dart';
import 'package:opennutritracker/core/utils/theme_mode_provider.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_writer.dart';
import 'package:opennutritracker/features/onboarding/domain/entity/user_activity_selection_entity.dart';
import 'package:opennutritracker/features/onboarding/domain/entity/user_gender_selection_entity.dart';
import 'package:opennutritracker/features/onboarding/domain/entity/user_goal_selection_entity.dart';
import 'package:opennutritracker/features/onboarding/onboarding_screen.dart';
import 'package:opennutritracker/features/onboarding/presentation/bloc/onboarding_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_switch_coordinator.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import '../../fixture/user_entity_fixtures.dart';
import '../../helpers/test_l10n.dart';

typedef _Look = ({AppThemeEntity theme, bool materialYou, int? accent});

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

class _BreakableGetConfig extends GetConfigUsecase {
  _BreakableGetConfig(super._configRepository);

  bool broken = false;

  @override
  Future<ConfigEntity> getConfig() async =>
      broken ? throw StateError('config is locked') : super.getConfig();
}

class _BreakableAddUser extends AddUserUsecase {
  _BreakableAddUser(super._userRepository);

  bool broken = false;

  @override
  Future<void> addUser(UserEntity userEntity) async =>
      broken ? throw StateError('disk is full') : super.addUser(userEntity);
}

class _BreakableAddConfig extends AddConfigUsecase {
  _BreakableAddConfig(super._configRepository);

  /// Stops a save after the theme is stored and before the accent is.
  bool broken = false;

  @override
  Future<void> setConfigAccentColor(int? value) async => broken
      ? throw StateError('disk is full')
      : super.setConfigAccentColor(value);
}

class _BreakableDeleteProfile extends DeleteProfileUsecase {
  _BreakableDeleteProfile(
    super._profileRepository,
    super._hiveDBProvider,
    super._switchProfileUsecase,
  );

  bool broken = false;

  @override
  Future<void> deleteProfile(ProfileEntity profile) async =>
      broken ? throw StateError('box is locked') : super.deleteProfile(profile);
}

/// The options page of onboarding shows a picked theme or accent at once, but
/// only finishing stores it. Every other way out has to show the stored look
/// again. Runs on the app's own locator and encrypted boxes; only the main
/// screen is a stand-in.
void main() {
  late Directory dir;
  late ThemeModeProvider shown;
  late _BreakableGetConfig getConfig;
  late _BreakableAddUser addUser;
  late _BreakableAddConfig addConfig;
  late _BreakableDeleteProfile deleteProfile;

  final coral = accentPresetColors[1].toARGB32();
  final red = accentPresetColors[0];
  final _Look stored = (
    theme: AppThemeEntity.light,
    materialYou: false,
    accent: coral,
  );
  final _Look picked = (
    theme: AppThemeEntity.dark,
    materialYou: false,
    accent: red.toARGB32(),
  );
  const _Look firstRun = (
    theme: AppThemeEntity.system,
    materialYou: true,
    accent: null,
  );

  final mainScreen = find.text('Main screen');
  final cancelFailed = find.text(l10nEn.onboardingCancelFailedSnack);
  final themePicker = find.byType(SegmentedButton<AppThemeEntity>);

  Future<void> startApp() async {
    await initLocator();
    getConfig = _BreakableGetConfig(locator());
    addUser = _BreakableAddUser(locator());
    addConfig = _BreakableAddConfig(locator());
    deleteProfile = _BreakableDeleteProfile(locator(), locator(), locator());
    locator
      ..allowReassignment = true
      ..registerSingleton<NotificationService>(_FakeNotifications())
      ..registerSingleton<CalorieWidgetStore>(_FakeCalorieWidgetStore())
      ..registerSingleton<AddUserUsecase>(addUser)
      ..registerSingleton<DeleteProfileUsecase>(deleteProfile)
      // Only onboarding's own reads can break: Home needs the config too.
      ..registerLazySingleton(
        () => OnboardingBloc(
          locator(),
          addConfig,
          getConfig,
          locator(),
          locator(),
          getProfilesUsecase: locator<GetProfilesUsecase>(),
        ),
        dispose: (bloc) => bloc.close(),
      )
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
    dir = await Directory.systemTemp.createTemp('ont_abandoned_look_test_');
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

  _Look look() => (
    theme: shown.appTheme,
    materialYou: shown.useMaterialYou,
    accent: shown.accentColor,
  );

  Future<_Look> storedLook() async {
    final config = await locator<ConfigRepository>().getConfig();
    return (
      theme: config.appTheme,
      materialYou: config.useMaterialYou,
      accent: config.accentColor,
    );
  }

  Future<_Look> readStoredLook(WidgetTester tester) async =>
      (await tester.runAsync(storedLook))!;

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
  /// test only closes while the test's clock runs.
  Future<void> closeApp(WidgetTester tester) async {
    await searched(tester);
    await tester.pumpWidget(const SizedBox());
    var stopped = false;
    unawaited(stopApp().whenComplete(() => stopped = true));
    await settle(tester, () => stopped);
  }

  /// A widget test that ends with [closeApp].
  void testLook(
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

  Future<void> openApp(WidgetTester tester, String route) async {
    final look = await readStoredLook(tester);
    shown = ThemeModeProvider(
      appTheme: look.theme,
      useMaterialYou: look.materialYou,
      accentColor: look.accent,
    );
    addTearDown(shown.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: shown),
          ChangeNotifierProvider(create: (_) => EnergyUnitProvider()),
        ],
        child: MaterialApp(
          localizationsDelegates: const [S.delegate],
          supportedLocales: const [Locale('en')],
          initialRoute: route,
          onGenerateInitialRoutes: (_) => [
            MaterialPageRoute<void>(
              builder: (_) => route == NavigationOptions.mainRoute
                  ? const Text('Main screen')
                  : const OnboardingScreen(),
            ),
          ],
          routes: {
            NavigationOptions.mainRoute: (_) => const Text('Main screen'),
            NavigationOptions.onboardingRoute: (_) => const OnboardingScreen(),
          },
        ),
      ),
    );
  }

  Future<void> onboardingLoaded(WidgetTester tester) => settle(
    tester,
    () => find.byType(IntroductionScreen).evaluate().isNotEmpty,
  );

  /// The first profile is finished and has stored [stored]; a second one is
  /// added from it.
  Future<void> addProfile(WidgetTester tester) async {
    late ProfileEntity second;
    await tester.runAsync(() async {
      await locator<AddUserUsecase>().addUser(
        UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight,
      );
      final config = locator<ConfigRepository>();
      await config.setConfigAppTheme(stored.theme);
      await config.setConfigUseMaterialYou(stored.materialYou);
      await config.setConfigAccentColor(stored.accent);
      second = await locator<CreateProfileUsecase>().createProfile(
        name: 'Second',
      );
    });
    await openApp(tester, NavigationOptions.mainRoute);
    unawaited(
      locator<ProfileSwitchCoordinator>().switchTo(
        tester.element(mainScreen),
        second,
      ),
    );
    await onboardingLoaded(tester);
  }

  Future<void> goToPage(WidgetTester tester, int page) async {
    unawaited(
      tester
          .state<IntroductionScreenState>(find.byType(IntroductionScreen))
          .animateScroll(page),
    );
    await tester.pumpAndSettle();
  }

  Future<void> goToOptions(WidgetTester tester) async {
    for (var page = 1; themePicker.evaluate().isEmpty; page++) {
      await goToPage(tester, page);
    }
  }

  Future<void> pickTheme(WidgetTester tester) async {
    await tester.tap(find.text(l10nEn.settingsThemeDarkLabel));
    await tester.pumpAndSettle();
  }

  Future<void> pickAccent(WidgetTester tester) async {
    await tester.tap(
      find.byWidgetPredicate(
        (widget) =>
            widget is Container &&
            widget.decoration is BoxDecoration &&
            (widget.decoration! as BoxDecoration).color ==
                resolveAccentColor(
                  red.toARGB32(),
                  Theme.of(tester.element(themePicker)).brightness,
                ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> pickBoth(WidgetTester tester) async {
    await goToOptions(tester);
    await pickTheme(tester);
    await pickAccent(tester);
    expect(look(), picked, reason: 'the choice shows at once');
  }

  /// Back. Nothing awaits its handler, so an error in it goes to the zone.
  Future<List<Object>> back(WidgetTester tester) async {
    final errors = <Object>[];
    await runZonedGuarded(
      () => tester.binding.handlePopRoute(),
      (error, _) => errors.add(error),
    );
    return errors;
  }

  /// Answers everything and presses Start on the last page.
  Future<List<Object>> pressStart(WidgetTester tester) async {
    locator<OnboardingBloc>().userSelection
      ..gender = UserGenderSelectionEntity.genderFemale
      ..birthday = DateTime(1990)
      ..height = 170
      ..weight = 65
      ..activity = UserActivitySelectionEntity.active
      ..goal = UserGoalSelectionEntity.maintainWeight;
    await goToPage(
      tester,
      tester
              .state<IntroductionScreenState>(find.byType(IntroductionScreen))
              .getPagesLength() -
          1,
    );
    final errors = <Object>[];
    await runZonedGuarded(
      () => tester.tap(find.text(l10nEn.buttonStartLabel)),
      (error, _) => errors.add(error),
    );
    return errors;
  }

  Future<void> tryDemo(WidgetTester tester) async {
    await goToPage(tester, 0);
    await tester.ensureVisible(find.byType(Checkbox).first);
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(l10nEn.onboardingTryDemoLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nEn.onboardingTryDemoLabel));
  }

  int profileCount() => locator<GetProfilesUsecase>().getProfiles().length;

  group('adding a profile', () {
    testLook('Back after picking a theme shows the stored one', (tester) async {
      await addProfile(tester);
      await goToOptions(tester);
      await pickTheme(tester);
      expect(shown.appTheme, AppThemeEntity.dark);

      await back(tester);
      await settle(tester, onMain);

      expect(look(), stored);
      expect(await readStoredLook(tester), stored);
      expect(profileCount(), 1);
    });

    testLook('Back after picking an accent shows the stored one', (
      tester,
    ) async {
      await addProfile(tester);
      await goToOptions(tester);
      await pickAccent(tester);
      expect(shown.accentColor, red.toARGB32());

      await back(tester);
      await settle(tester, onMain);

      expect(look(), stored);
      expect(await readStoredLook(tester), stored);
    });

    testLook("the app's own Back keeps the choice, the system's then "
        'drops it', (tester) async {
      await addProfile(tester);
      await pickBoth(tester);

      await tester.tap(find.byIcon(Icons.arrow_back_outlined));
      await tester.pumpAndSettle();
      expect(themePicker, findsNothing);
      expect(look(), picked);

      await back(tester);
      await settle(tester, onMain);

      expect(look(), stored);
    });

    testLook('a swipe from the edge leaves nothing on iOS', (tester) async {
      await addProfile(tester);
      await pickBoth(tester);

      await tester.dragFrom(const Offset(2, 300), const Offset(600, 0));
      await tester.pumpAndSettle();

      expect(find.byType(OnboardingScreen), findsOneWidget);
      expect(look(), picked);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testLook('finishing keeps and stores the choice', (tester) async {
      await addProfile(tester);
      await pickBoth(tester);

      final errors = await pressStart(tester);
      await settle(tester, onMain);

      expect(errors, isEmpty);
      expect(look(), picked);
      expect(await readStoredLook(tester), picked);
      expect(profileCount(), 2);
    });

    testLook('a failed save keeps the choice, and Back drops it', (
      tester,
    ) async {
      await addProfile(tester);
      await pickBoth(tester);

      addUser.broken = true;
      final errors = await pressStart(tester);
      await settle(tester, () => errors.isNotEmpty);
      expect(errors, [isStateError]);
      expect(look(), picked);

      await back(tester);
      await settle(tester, onMain);

      expect(look(), stored);
      expect(await readStoredLook(tester), stored);
    });

    testLook('Back after a save that stopped partway shows what is stored', (
      tester,
    ) async {
      await addProfile(tester);
      await pickBoth(tester);

      addConfig.broken = true;
      final errors = await pressStart(tester);
      await settle(tester, () => errors.isNotEmpty);
      expect(errors, [isStateError]);

      await back(tester);
      await settle(tester, onMain);

      final half = (
        theme: picked.theme,
        materialYou: stored.materialYou,
        accent: stored.accent,
      );
      expect(await readStoredLook(tester), half);
      expect(look(), half);
    });

    testLook('a Back that fails keeps the choice, and the next one drops '
        'it', (tester) async {
      await addProfile(tester);
      await pickBoth(tester);

      deleteProfile.broken = true;
      final errors = await back(tester);
      await settle(tester, () => errors.isNotEmpty);
      expect(errors, [isStateError]);
      expect(cancelFailed, findsOneWidget);
      expect(look(), picked);

      deleteProfile.broken = false;
      await back(tester);
      await settle(tester, onMain);

      expect(look(), stored);
    });

    testLook('a stored look that cannot be read does not keep the user '
        'from leaving', (tester) async {
      await addProfile(tester);
      await pickBoth(tester);

      getConfig.broken = true;
      final errors = await back(tester);
      await settle(tester, onMain);
      getConfig.broken = false;

      expect(errors, isEmpty);
      expect(cancelFailed, findsNothing);
      expect(profileCount(), 1);
      expect(await readStoredLook(tester), stored);
    });

    testLook('trying the demo shows the stored look', (tester) async {
      await addProfile(tester);
      await pickBoth(tester);

      await tryDemo(tester);
      await settle(tester, onMain);

      expect(look(), stored);
      expect(await readStoredLook(tester), stored);
    });

    testLook('a restart in the middle opens on the stored look', (
      tester,
    ) async {
      await addProfile(tester);
      await pickBoth(tester);

      await closeApp(tester);
      await tester.runAsync(startApp);

      await openApp(tester, NavigationOptions.onboardingRoute);
      await onboardingLoaded(tester);
      expect(look(), stored);
    });
  });

  group('a first run', () {
    testLook('finishing keeps and stores the choice', (tester) async {
      await openApp(tester, NavigationOptions.onboardingRoute);
      await onboardingLoaded(tester);
      expect(look(), firstRun);
      await pickBoth(tester);

      final errors = await pressStart(tester);
      await settle(tester, onMain);

      expect(errors, isEmpty);
      expect(look(), picked);
      expect(await readStoredLook(tester), picked);
    });

    testLook('Back leaves the app and stores nothing', (tester) async {
      await openApp(tester, NavigationOptions.onboardingRoute);
      await onboardingLoaded(tester);
      await pickBoth(tester);

      // False: nothing here handled it, so the system closes the app.
      expect(await tester.binding.handlePopRoute(), isFalse);

      expect(await readStoredLook(tester), firstRun);
    });

    testLook('trying the demo shows the stored look', (tester) async {
      await openApp(tester, NavigationOptions.onboardingRoute);
      await onboardingLoaded(tester);
      await pickBoth(tester);

      await tryDemo(tester);
      await settle(tester, onMain);

      expect(look(), firstRun);
      expect(await readStoredLook(tester), firstRun);
    });
  });

  test('all profiles share one look', () async {
    final config = locator<ConfigRepository>();
    await config.setConfigAppTheme(stored.theme);
    await config.setConfigUseMaterialYou(stored.materialYou);
    await config.setConfigAccentColor(stored.accent);
    final first = locator<GetProfilesUsecase>().getActiveProfile()!;
    final second = await locator<CreateProfileUsecase>().createProfile(
      name: 'Second',
    );

    await locator<SwitchProfileUsecase>().switchProfile(second);
    expect(await storedLook(), stored);

    await config.setConfigAppTheme(picked.theme);
    await config.setConfigAccentColor(picked.accent);
    await locator<SwitchProfileUsecase>().switchProfile(first);
    expect(await storedLook(), picked);

    await stopApp();
  });
}
