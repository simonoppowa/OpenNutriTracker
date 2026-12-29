import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:introduction_screen/introduction_screen.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/core/utils/daily_reminder_scheduler.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/notification_service.dart';
import 'package:opennutritracker/core/utils/theme_mode_provider.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/run_ai_endpoint_probe_usecase.dart';
import 'package:opennutritracker/features/onboarding/domain/entity/user_activity_selection_entity.dart';
import 'package:opennutritracker/features/onboarding/domain/entity/user_gender_selection_entity.dart';
import 'package:opennutritracker/features/onboarding/domain/entity/user_goal_selection_entity.dart';
import 'package:opennutritracker/features/onboarding/domain/usecase/restore_backup_usecase.dart';
import 'package:opennutritracker/features/onboarding/onboarding_screen.dart';
import 'package:opennutritracker/features/onboarding/presentation/bloc/onboarding_bloc.dart';
import 'package:opennutritracker/features/onboarding/presentation/widgets/onboarding_overview_page_body.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/prepared_food_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipes_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/custom_meals_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';

import '../../helpers/fake_hive_db_provider.dart';
import '../../helpers/fake_notification_platform.dart';
import '../../helpers/fake_prepared_food_bloc.dart';
import '../../helpers/fake_reload_blocs.dart';
import '../../helpers/hive_test_setup.dart';
import '../../helpers/recording_add_weight_log_usecase.dart';

class _Users extends Fake implements UserRepository {
  @override
  Future<void> updateUserData(UserEntity userEntity) async {}
}

class _FakeProbeRunner extends Fake implements AiEndpointProbeRunner {}

/// No backup was restored before this onboarding opened.
class _NoRestore extends Fake implements RestoreBackupUsecase {
  @override
  Future<bool> hasUnfinishedRestore() async => false;
}

class _FakeProfileBloc extends Fake implements ProfileBloc {
  @override
  void add(ProfileEvent event) {}
}

class _FakeRecipesBloc extends Fake implements RecipesBloc {
  @override
  void add(RecipesEvent event) {}
}

class _FakeCustomMealsBloc extends Fake implements CustomMealsBloc {
  @override
  void add(CustomMealsEvent event) {}
}

class _FakeSettingsBloc extends Fake implements SettingsBloc {
  @override
  void add(SettingsEvent event) {}
}

/// The real repository, whose read can be held back or made to fail.
class _Config extends ConfigRepository {
  _Config(super.source);

  Future<void>? beforeRead;

  @override
  Future<ConfigEntity> getConfig() async {
    await beforeRead;
    return super.getConfig();
  }
}

/// The daily reminder is shared by all profiles and finishing onboarding
/// writes it. Adding a profile must therefore start from the stored setting,
/// or it would switch the reminder off for everyone and cancel its alarm.
void main() {
  late FakeNotificationPlatform platform;
  late ConfigDataSource source;
  late _Config config;
  late DailyReminderScheduler scheduler;

  setUpAll(registerHiveAdaptersOnce);

  /// Runs inside the test body: a future made in `setUp` belongs to another
  /// zone, and awaiting it under the fake clock never returns.
  Future<void> prepare() async {
    PackageInfo.setMockInitialValues(
      appName: 'OpenNutriTracker',
      packageName: 'com.example.opennutritracker',
      version: '1.2.0',
      buildNumber: '46',
      buildSignature: '',
    );
    FlutterSecureStorage.setMockInitialValues({});

    // The added profile's own box is still empty; the reminder is in the
    // shared one.
    source = ConfigDataSource(
      FakeHiveDBProvider(
        configBox: await Hive.openBox<ConfigDBO>(
          'new_profile_config',
          bytes: Uint8List(0),
        ),
        appConfigBox: await Hive.openBox<ConfigDBO>(
          'app_config',
          bytes: Uint8List(0),
        ),
      ),
    );
    await source.initializeConfig();
    config = _Config(source);

    final notifications = NotificationService();
    scheduler = DailyReminderScheduler(config, notifications);
    locator
      ..registerSingleton<NotificationService>(notifications)
      ..registerSingleton(
        OnboardingBloc(
          AddUserUsecase(_Users()),
          AddConfigUsecase(config),
          GetConfigUsecase(config),
          RecordingAddWeightLogUsecase(),
          scheduler,
        ),
        dispose: (bloc) => bloc.close(),
      )
      ..registerSingleton(AiCredentialStorage(const FlutterSecureStorage()))
      ..registerSingleton<AiEndpointProbeRunner>(_FakeProbeRunner())
      ..registerSingleton<RestoreBackupUsecase>(_NoRestore())
      ..registerSingleton<ProfileBloc>(_FakeProfileBloc())
      ..registerSingleton<RecipesBloc>(_FakeRecipesBloc())
      ..registerSingleton<PreparedFoodBloc>(FakePreparedFoodBloc())
      ..registerSingleton<CustomMealsBloc>(_FakeCustomMealsBloc())
      ..registerSingleton<SettingsBloc>(_FakeSettingsBloc());
    ReloadRecorder()
      ..register()
      ..registerHome();
  }

  tearDown(() async {
    await locator.reset();
    await Hive.close();
  });

  /// [testWidgets] with the notification platform in place. It has to be gone
  /// again before the test body ends, which is when Flutter checks that no
  /// platform override is left.
  void testReminder(String description, WidgetTesterCallback body) {
    testWidgets(description, (tester) async {
      platform = FakeNotificationPlatform()..install();
      try {
        await prepare();
        await body(tester);
      } finally {
        platform.uninstall();
      }
    });
  }

  /// The first profile switched the reminder on, at half past six.
  Future<void> storeReminder() async {
    await source.setNotificationTime(18, 30);
    await scheduler.setEnabled(true, locale: const Locale('en'));
    expect(platform.pending.keys, [0]);
  }

  Future<void> openOnboarding(WidgetTester tester) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(
            create: (_) => ThemeModeProvider(appTheme: AppThemeEntity.system),
          ),
          ChangeNotifierProvider(create: (_) => EnergyUnitProvider()),
        ],
        child: MaterialApp(
          localizationsDelegates: const [S.delegate],
          supportedLocales: const [Locale('en')],
          home: OnboardingScreen(key: UniqueKey()),
          routes: {
            NavigationOptions.mainRoute: (_) =>
                const Scaffold(body: Text('main screen')),
          },
        ),
      ),
    );
  }

  Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    final intro = tester.state<IntroductionScreenState>(
      find.byType(IntroductionScreen),
    );
    for (var page = 1; finder.evaluate().isEmpty; page++) {
      expect(page, lessThan(intro.getPagesLength()));
      intro.animateScroll(page);
      await tester.pumpAndSettle();
    }
  }

  final reminderSwitch = find.descendant(
    of: find.byWidgetPredicate(
      (widget) =>
          widget is Semantics &&
          widget.properties.identifier == 'onboarding-daily-reminder',
    ),
    matching: find.byType(SwitchListTile),
  );

  /// Opens the screen and goes to the options page.
  Future<void> openOptions(WidgetTester tester) async {
    await openOnboarding(tester);
    await tester.pumpAndSettle();
    await scrollTo(tester, reminderSwitch);
  }

  bool shownAsOn(WidgetTester tester) =>
      tester.widget<SwitchListTile>(reminderSwitch).value;

  Future<void> flipSwitch(WidgetTester tester) async {
    await tester.ensureVisible(reminderSwitch);
    await tester.tap(reminderSwitch);
    await tester.pumpAndSettle();
  }

  /// Fills in the pages before the options page and taps the last button.
  Future<void> finish(WidgetTester tester) async {
    locator<OnboardingBloc>().userSelection
      ..gender = UserGenderSelectionEntity.genderFemale
      ..birthday = DateTime(1990, 6, 15)
      ..height = 165
      ..weight = 70
      ..activity = UserActivitySelectionEntity.sedentary
      ..goal = UserGoalSelectionEntity.maintainWeight;
    await scrollTo(tester, find.byType(OnboardingOverviewPageBody));
    await tester.tap(find.text('START'));
    await tester.pumpAndSettle();
    expect(find.text('main screen'), findsOneWidget);
  }

  Future<void> expectReminderAtHalfPastSix() async {
    final stored = await config.getConfig();
    expect(stored.notificationsEnabled, isTrue);
    expect((stored.notificationHour, stored.notificationMinute), (18, 30));
    expect(platform.pending.keys, [0]);
    expect(platform.pending[0]!['scheduledDateTime'], contains('T18:30:00'));
  }

  testReminder('adding a profile keeps the reminder and its time', (
    tester,
  ) async {
    await storeReminder();

    await openOptions(tester);
    expect(shownAsOn(tester), isTrue);
    await finish(tester);

    await expectReminderAtHalfPastSix();
  });

  testReminder('an untouched reminder does not ask for the permission', (
    tester,
  ) async {
    await storeReminder();

    await openOptions(tester);
    await finish(tester);

    expect(platform.permissionRequests, 0);
    await expectReminderAtHalfPastSix();
  });

  testReminder('a withdrawn permission does not switch the reminder off', (
    tester,
  ) async {
    await storeReminder();
    platform.permissionGranted = false;

    await openOptions(tester);
    await finish(tester);

    expect(find.byType(SnackBar), findsNothing);
    await expectReminderAtHalfPastSix();
  });

  testReminder('a reminder that cannot be rescheduled stays on', (
    tester,
  ) async {
    await storeReminder();

    await openOptions(tester);
    platform.failNextSchedule = true;
    await finish(tester);

    await expectReminderAtHalfPastSix();
  });

  testReminder('switching it off while adding a profile is saved', (
    tester,
  ) async {
    await storeReminder();

    await openOptions(tester);
    await flipSwitch(tester);
    await finish(tester);

    expect((await config.getConfig()).notificationsEnabled, isFalse);
    expect(platform.pending, isEmpty);
  });

  testReminder('leaving the onboarding halfway changes nothing', (
    tester,
  ) async {
    await storeReminder();

    await openOptions(tester);
    await flipSwitch(tester);
    expect(shownAsOn(tester), isFalse);
    await tester.pumpWidget(const SizedBox());

    await expectReminderAtHalfPastSix();

    // The bloc outlives the screen, so the next attempt must not open on the
    // abandoned answer.
    await openOptions(tester);
    expect(shownAsOn(tester), isTrue);
  });

  testReminder('no page opens before the stored reminder is read', (
    tester,
  ) async {
    await storeReminder();
    final read = Completer<void>();
    config.beforeRead = read.future;

    await openOnboarding(tester);
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byType(IntroductionScreen), findsNothing);

    read.complete();
    await tester.pumpAndSettle();
    await scrollTo(tester, reminderSwitch);
    expect(shownAsOn(tester), isTrue);
  });

  // Not a widget test: the bloc rethrows the error, which would end one.
  // The test above covers that the screen shows no page until it is loaded.
  test('a failed read keeps the onboarding from loading', () async {
    platform = FakeNotificationPlatform()..install();
    addTearDown(platform.uninstall);
    final errors = <Object>[];
    await runZonedGuarded(() async {
      await prepare();
      await storeReminder();
      config.beforeRead = Future.error(StateError('box unreadable'))..ignore();
      locator<OnboardingBloc>().add(LoadOnboardingEvent());
      await pumpEventQueue();
    }, (error, _) => errors.add(error));

    expect(errors, [isStateError]);
    expect(locator<OnboardingBloc>().state, isA<OnboardingLoadingState>());
    config.beforeRead = null;
    await expectReminderAtHalfPastSix();
  });

  testReminder('a first run leaves the reminder off', (tester) async {
    await openOptions(tester);
    expect(shownAsOn(tester), isFalse);
    await finish(tester);

    expect((await config.getConfig()).notificationsEnabled, isFalse);
    expect(platform.pending, isEmpty);
    expect(platform.permissionRequests, 0);
  });

  testReminder('switching it on asks for the permission once', (tester) async {
    await openOptions(tester);
    await flipSwitch(tester);
    await finish(tester);

    expect(platform.permissionRequests, 1);
    expect((await config.getConfig()).notificationsEnabled, isTrue);
    expect(platform.pending.keys, [0]);
  });

  testReminder('switching it on without the permission leaves it off', (
    tester,
  ) async {
    platform.permissionGranted = false;

    await openOptions(tester);
    await flipSwitch(tester);
    await finish(tester);

    expect(platform.permissionRequests, 1);
    expect((await config.getConfig()).notificationsEnabled, isFalse);
    expect(platform.pending, isEmpty);
  });
}
