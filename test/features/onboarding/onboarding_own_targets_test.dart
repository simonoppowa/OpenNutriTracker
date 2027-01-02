import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:introduction_screen/introduction_screen.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/profile_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_profile_usecase.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/core/utils/daily_reminder_scheduler.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/notification_service.dart';
import 'package:opennutritracker/core/utils/theme_mode_provider.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/run_ai_endpoint_probe_usecase.dart';
import 'package:opennutritracker/features/onboarding/domain/entity/user_activity_selection_entity.dart';
import 'package:opennutritracker/features/onboarding/domain/entity/user_gender_selection_entity.dart';
import 'package:opennutritracker/features/onboarding/domain/entity/user_goal_selection_entity.dart';
import 'package:opennutritracker/features/onboarding/domain/usecase/restore_backup_usecase.dart';
import 'package:opennutritracker/features/onboarding/onboarding_screen.dart';
import 'package:opennutritracker/features/onboarding/presentation/bloc/onboarding_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_switch_coordinator.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/prepared_food_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipes_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/custom_meals_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/onboarding/presentation/widgets/onboarding_body_measurements_page_body.dart';
import 'package:opennutritracker/features/onboarding/presentation/widgets/onboarding_targets_page_body.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';

import '../../helpers/fake_prepared_food_bloc.dart';
import '../../helpers/fake_reload_blocs.dart';
import '../../helpers/recording_add_weight_log_usecase.dart';
import '../../helpers/test_l10n.dart';

/// The profile being set up, as a fake store. [log] is the order of the
/// writes that matter here.
class _Store {
  _Store({List<ProfileEntity>? profiles})
    : profiles =
          profiles ??
          [
            ProfileEntity(
              id: 'draft',
              name: 'draft',
              createdAt: DateTime(2026, 12, 1),
              boxSuffix: 'draft',
              neverUsed: true,
            ),
          ];

  final List<ProfileEntity> profiles;
  final config = ConfigDBO.empty();
  final log = <String>[];
  UserEntity? user;
  bool failNextUser = false;
}

class _FakeProfileRepository extends Fake implements ProfileRepository {
  _FakeProfileRepository(this._store);

  final _Store _store;

  @override
  List<ProfileEntity> getAllProfiles() => List.of(_store.profiles);

  @override
  ProfileEntity? getProfile(String id) =>
      _store.profiles.where((profile) => profile.id == id).firstOrNull;

  @override
  Future<void> saveProfile(ProfileEntity profile) async {
    final index = _store.profiles.indexWhere((other) => other.id == profile.id);
    _store.profiles[index] = profile;
  }
}

class _FakeHive extends Fake implements HiveDBProvider {
  @override
  String get activeProfileId => 'draft';
}

class _FakeAddUser extends Fake implements AddUserUsecase {
  _FakeAddUser(this._store);

  final _Store _store;

  @override
  Future<void> addUser(UserEntity userEntity) async {
    if (_store.failNextUser) {
      _store.failNextUser = false;
      throw StateError('disk is full');
    }
    _store.log.add('user');
    _store.user = userEntity;
  }
}

class _FakeConfigRepository extends Fake implements ConfigRepository {
  _FakeConfigRepository(this._store);

  final _Store _store;

  @override
  Future<ConfigDBO> getConfigDBO() async => _store.config;

  @override
  Future<ConfigEntity> getConfig() async =>
      ConfigEntity.fromConfigDBO(_store.config);

  @override
  Future<void> setConfigFixedKcalGoal(double? kcal) async {
    _store.log.add('kcal');
    _store.config.userFixedKcalGoal = kcal;
  }

  @override
  Future<void> setUserMacroGrams(
    double carbGrams,
    double proteinGrams,
    double fatGrams,
  ) async {
    _store.log.add('grams');
    _store.config
      ..userMacroGoalsInGrams = true
      ..userCarbGoalGrams = carbGrams
      ..userProteinGoalGrams = proteinGrams
      ..userFatGoalGrams = fatGrams;
  }

  @override
  Future<void> setUserMacroGoalsInGrams(bool inGrams) async {
    _store.log.add('inGrams');
    _store.config.userMacroGoalsInGrams = inGrams;
  }

  @override
  Future<void> setConfigHasAcceptedPolicy(bool hasAcceptedPolicy) async =>
      _store.config.hasAcceptedPolicy = hasAcceptedPolicy;

  /// The setters, which are not what these tests look at.
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

class _FakeReminderScheduler extends Fake implements DailyReminderScheduler {
  @override
  Future<void> setEnabled(bool enabled, {required Locale locale}) async {}
}

class _FakeProbeRunner extends Fake implements AiEndpointProbeRunner {}

class _FakeRestore extends Fake implements RestoreBackupUsecase {
  _FakeRestore({this.unfinished = false});

  final bool unfinished;
  int finished = 0;

  @override
  Future<bool> hasUnfinishedRestore() async => unfinished;

  @override
  Future<void> finish() async => finished++;
}

class _FakeNotifications extends Fake implements NotificationService {}

class _FakeCoordinator extends Fake implements ProfileSwitchCoordinator {}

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

/// The way through onboarding for someone who knows their targets (#1754).
void main() {
  late _Store store;
  late _FakeRestore restore;
  late RecordingAddWeightLogUsecase weightLog;

  setUp(() {
    PackageInfo.setMockInitialValues(
      appName: 'OpenNutriTracker',
      packageName: 'com.example.opennutritracker',
      version: '1.2.0',
      buildNumber: '46',
      buildSignature: '',
    );
    FlutterSecureStorage.setMockInitialValues({});
    store = _Store();
    restore = _FakeRestore();
    weightLog = RecordingAddWeightLogUsecase();
  });

  tearDown(() => locator.reset());

  Future<void> openOnboarding(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 3000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final config = _FakeConfigRepository(store);
    final repository = _FakeProfileRepository(store);
    final hive = _FakeHive();
    ReloadRecorder()
      ..register()
      ..registerHome();
    locator
      ..registerSingleton(
        OnboardingBloc(
          _FakeAddUser(store),
          AddConfigUsecase(config),
          GetConfigUsecase(config),
          weightLog,
          _FakeReminderScheduler(),
          localeName: 'de_DE',
        ),
        dispose: (bloc) => bloc.close(),
      )
      ..registerSingleton(AiCredentialStorage(const FlutterSecureStorage()))
      ..registerSingleton<AiEndpointProbeRunner>(_FakeProbeRunner())
      ..registerSingleton<RestoreBackupUsecase>(restore)
      ..registerSingleton<NotificationService>(_FakeNotifications())
      ..registerSingleton(GetProfilesUsecase(repository, hive))
      ..registerSingleton(UpdateProfileUsecase(repository))
      ..registerSingleton<HiveDBProvider>(hive)
      ..registerSingleton<ProfileSwitchCoordinator>(_FakeCoordinator())
      ..registerSingleton<ProfileBloc>(_FakeProfileBloc())
      ..registerSingleton<RecipesBloc>(_FakeRecipesBloc())
      ..registerSingleton<PreparedFoodBloc>(FakePreparedFoodBloc())
      ..registerSingleton<CustomMealsBloc>(_FakeCustomMealsBloc())
      ..registerSingleton<SettingsBloc>(_FakeSettingsBloc());
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(
            create: (_) => ThemeModeProvider(appTheme: AppThemeEntity.system),
          ),
          ChangeNotifierProvider(create: (_) => EnergyUnitProvider()),
        ],
        child: MaterialApp(
          key: UniqueKey(),
          localizationsDelegates: const [S.delegate],
          supportedLocales: const [Locale('en')],
          onGenerateRoute: (settings) => MaterialPageRoute<void>(
            builder: (_) => settings.name == '/'
                ? const OnboardingScreen()
                : const Text('Main screen'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapButton(WidgetTester tester, String label) async {
    await tester.tap(find.widgetWithText(ElevatedButton, label).hitTestable());
    await tester.pumpAndSettle();
  }

  Future<void> goBack(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.arrow_back_outlined).hitTestable());
    await tester.pumpAndSettle();
  }

  Future<void> openAboutYou(WidgetTester tester) async {
    await openOnboarding(tester);
    await tester.ensureVisible(find.byType(Checkbox).first);
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    await tapButton(tester, l10nEn.buttonStartLabel);
  }

  Future<void> knowTargets(WidgetTester tester) async {
    await tester.tap(find.text(l10nEn.onboardingKnowTargetsLabel));
    await tester.pumpAndSettle();
    expect(find.byType(OnboardingTargetsPageBody), findsOneWidget);
  }

  Finder field(String name) => find.descendant(
    of: find.bySemanticsIdentifier('onboarding-targets-$name'),
    matching: find.byType(TextField),
  );

  Future<void> type(WidgetTester tester, String name, String text) async {
    await tester.enterText(field(name), text);
    await tester.pumpAndSettle();
  }

  /// Answers the body data questions and presses Start on the overview. Only
  /// the first page is filled in by hand; the way to it is what changed.
  Future<void> finishFullPath(WidgetTester tester) async {
    await tester.tap(
      find.bySemanticsIdentifier('onboarding-gender-genderFemale'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsIdentifier('onboarding-birthday-field'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();
    await tapButton(tester, l10nEn.buttonNextLabel);
    locator<OnboardingBloc>().userSelection
      ..height = 170
      ..weight = 65
      ..activity = UserActivitySelectionEntity.active
      ..goal = UserGoalSelectionEntity.maintainWeight;
    final pager = tester.state<IntroductionScreenState>(
      find.byType(IntroductionScreen),
    );
    expect(pager.getPagesLength(), 7);
    unawaited(pager.animateScroll(6));
    await tester.pumpAndSettle();
    await tapButton(tester, l10nEn.buttonStartLabel);
    expect(find.text('Main screen'), findsOneWidget);
  }

  void expectNoBodyData() {
    final user = store.user!;
    expect([
      user.birthday,
      user.heightCM,
      user.weightKG,
      user.gender,
      user.goal,
      user.pal,
      user.targetWeightKg,
      user.caloriesProfile,
    ], everyElement(isNull));
    expect(weightLog.entries, isEmpty);
  }

  testWidgets('calories alone are enough to get to Home', (tester) async {
    await openAboutYou(tester);
    await knowTargets(tester);
    await type(tester, 'kcal', '1900');
    await tapButton(tester, l10nEn.buttonStartLabel);

    expect(find.text('Main screen'), findsOneWidget);
    expect(store.config.userFixedKcalGoal, 1900);
    expect(store.config.userMacroGoalsInGrams, isNot(true));
    expect(store.config.hasAcceptedPolicy, isTrue);
    expectNoBodyData();
    // A user without a goal must never be what a crash leaves behind.
    expect(store.log, ['kcal', 'inGrams', 'user']);
  });

  // The full path has the same test in app_shortcut_opener_test.dart.
  testWidgets('a shortcut run on the targets page is dropped, and what was '
      'typed stays (#1414)', (tester) async {
    const channel = MethodChannel('com.opennutritracker/app_shortcuts');
    const request = {
      'action': 'quickAdd',
      'name': 'Bagel',
      'energyKcal': 350.0,
    };
    final messenger = tester.binding.defaultBinaryMessenger;
    var pending = <Object?>[request];
    messenger.setMockMethodCallHandler(channel, (call) async {
      final taken = pending;
      pending = [];
      return taken;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await openAboutYou(tester);
    expect(pending, isEmpty);
    await knowTargets(tester);
    await type(tester, 'kcal', '1900');

    pending = [request];
    unawaited(
      messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(const MethodCall('requestArrived')),
        (_) {},
      ),
    );
    await tester.pumpAndSettle();
    expect(pending, isEmpty);
    expect(find.byType(OnboardingTargetsPageBody), findsOneWidget);
    expect(tester.widget<TextField>(field('kcal')).controller!.text, '1900');

    await tapButton(tester, l10nEn.buttonStartLabel);
    expect(find.text('Main screen'), findsOneWidget);
    expect(store.config.userFixedKcalGoal, 1900);
    expectNoBodyData();
  });

  testWidgets('macros are saved in grams', (tester) async {
    await openAboutYou(tester);
    await knowTargets(tester);
    await type(tester, 'kcal', '1900');
    await type(tester, 'carbs', '200');
    await type(tester, 'protein', '140');
    await type(tester, 'fat', '60');
    await tapButton(tester, l10nEn.buttonStartLabel);

    expect(find.text('Main screen'), findsOneWidget);
    expect(store.config.userMacroGoalsInGrams, isTrue);
    expect(store.config.userCarbGoalGrams, 200);
    expect(store.config.userProteinGoalGrams, 140);
    expect(store.config.userFatGoalGrams, 60);
    expectNoBodyData();
  });

  testWidgets('Start says what is missing and saves nothing', (tester) async {
    await openAboutYou(tester);
    await knowTargets(tester);
    await tapButton(tester, l10nEn.buttonStartLabel);

    expect(find.text(l10nEn.onboardingBlockedTargetsSnack), findsOneWidget);
    expect(
      find.text(l10nEn.onboardingTargetsKcalError('500', '10000', 'kcal')),
      findsOneWidget,
    );
    expect(store.log, isEmpty);
    expect(store.user, isNull);
  });

  testWidgets('body data given before the change of path is not stored', (
    tester,
  ) async {
    await openAboutYou(tester);
    locator<OnboardingBloc>().userSelection
      ..gender = UserGenderSelectionEntity.genderFemale
      ..birthday = DateTime(1990)
      ..height = 170
      ..weight = 65
      ..targetWeight = 60
      ..activity = UserActivitySelectionEntity.active
      ..goal = UserGoalSelectionEntity.loseWeight;
    await knowTargets(tester);
    await type(tester, 'kcal', '1900');
    await tapButton(tester, l10nEn.buttonStartLabel);

    expect(find.text('Main screen'), findsOneWidget);
    expectNoBodyData();
  });

  testWidgets('Back returns to the questions, and Next goes on with them', (
    tester,
  ) async {
    await openAboutYou(tester);
    await knowTargets(tester);
    await type(tester, 'kcal', '1900');
    await goBack(tester);
    expect(find.text(l10nEn.onboardingKnowTargetsLabel), findsOneWidget);

    await tester.tap(
      find.bySemanticsIdentifier('onboarding-gender-genderFemale'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsIdentifier('onboarding-birthday-field'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();
    await tapButton(tester, l10nEn.buttonNextLabel);

    expect(find.byType(OnboardingBodyMeasurementsPageBody), findsOneWidget);
    expect(find.byType(OnboardingTargetsPageBody), findsNothing);
    expect(store.log, isEmpty);

    // And over again: what was typed is still there.
    await goBack(tester);
    await knowTargets(tester);
    expect(tester.widget<TextField>(field('kcal')).controller!.text, '1900');
  });

  testWidgets('the full path saves body data and no targets', (tester) async {
    await openAboutYou(tester);
    await knowTargets(tester);
    await type(tester, 'kcal', '1900');
    await goBack(tester);
    await finishFullPath(tester);

    expect(store.user!.weightKG, 65);
    expect(store.user!.heightCM, 170);
    expect(weightLog.entries.single.weightKg, 65);
    expect(store.config.userFixedKcalGoal, isNull);
    expect(store.log, ['user']);
  });

  testWidgets('closing the app in the middle leaves nothing behind', (
    tester,
  ) async {
    await openAboutYou(tester);
    await knowTargets(tester);
    await type(tester, 'kcal', '1900');
    await tester.pumpWidget(const SizedBox());
    // Outside the fake clock, where closing the bloc would never finish.
    await tester.runAsync(locator.reset);

    expect(store.log, isEmpty);
    expect(store.user, isNull);

    // The next start asks from the beginning, with empty fields.
    await openAboutYou(tester);
    await knowTargets(tester);
    expect(tester.widget<TextField>(field('kcal')).controller!.text, isEmpty);
  });

  Future<void> failToSave(WidgetTester tester) async {
    store.failNextUser = true;
    // Nothing awaits the handler, so its error goes to the zone, which would
    // end the test.
    final errors = <Object>[];
    await runZonedGuarded(
      () => tester.tap(
        find.widgetWithText(ElevatedButton, l10nEn.buttonStartLabel),
      ),
      (error, _) => errors.add(error),
    );
    await tester.pumpAndSettle();
    expect(errors, [isStateError]);
  }

  testWidgets('Back keeps targets that are not complete yet', (tester) async {
    await openAboutYou(tester);
    await knowTargets(tester);
    await type(tester, 'kcal', '1900');
    await type(tester, 'carbs', '200');
    await goBack(tester);
    await knowTargets(tester);

    String text(String name) =>
        tester.widget<TextField>(field(name)).controller!.text;
    expect(['kcal', 'carbs', 'protein', 'fat'].map(text), [
      '1900',
      '200',
      '',
      '',
    ]);
    await tapButton(tester, l10nEn.buttonStartLabel);
    expect(store.log, isEmpty);

    // Without the carbs the calories count again.
    await type(tester, 'carbs', '');
    await tapButton(tester, l10nEn.buttonStartLabel);
    expect(store.config.userFixedKcalGoal, 1900);
  });

  testWidgets('a save that fails stays put and can be tried again', (
    tester,
  ) async {
    await openAboutYou(tester);
    await knowTargets(tester);
    await type(tester, 'kcal', '1900');
    await failToSave(tester);
    expect(store.user, isNull);
    expect(find.byType(OnboardingTargetsPageBody), findsOneWidget);

    await tapButton(tester, l10nEn.buttonStartLabel);
    expect(find.text('Main screen'), findsOneWidget);
    expect(store.config.userFixedKcalGoal, 1900);
    expectNoBodyData();
  });

  group('targets left by a save that did not finish', () {
    setUp(() {
      store.config
        ..userFixedKcalGoal = 1900
        ..userMacroGoalsInGrams = true
        ..userCarbGoalGrams = 200
        ..userProteinGoalGrams = 140
        ..userFatGoalGrams = 60;
    });

    testWidgets('do not replace the goal calculated on the full path', (
      tester,
    ) async {
      await openAboutYou(tester);
      await finishFullPath(tester);
      expect(store.config.userFixedKcalGoal, isNull);
      expect(store.config.userMacroGoalsInGrams, isFalse);
    });

    testWidgets('but those of a restored backup stay', (tester) async {
      restore = _FakeRestore(unfinished: true);
      await openAboutYou(tester);
      await finishFullPath(tester);
      expect(store.config.userFixedKcalGoal, 1900);
      expect(store.config.userMacroGoalsInGrams, isTrue);
      expect(restore.finished, 1);
    });

    testWidgets('and come back when others were saved in between', (
      tester,
    ) async {
      restore = _FakeRestore(unfinished: true);
      await openAboutYou(tester);
      await knowTargets(tester);
      await type(tester, 'kcal', '2500');
      for (final name in ['carbs', 'protein', 'fat']) {
        await type(tester, name, '');
      }
      await failToSave(tester);
      expect(store.config.userFixedKcalGoal, 2500);
      // A second failure must not take the first one's goals for the backup's.
      await failToSave(tester);
      await goBack(tester);
      await finishFullPath(tester);

      expect(store.config.userFixedKcalGoal, 1900);
      expect(store.config.userMacroGoalsInGrams, isTrue);
      expect(store.config.userFatGoalGrams, 60);
    });

    testWidgets('a restored backup without a goal of its own ends up with '
        'none', (tester) async {
      store.config
        ..userFixedKcalGoal = null
        ..userMacroGoalsInGrams = false;
      restore = _FakeRestore(unfinished: true);
      await openAboutYou(tester);
      await knowTargets(tester);
      await type(tester, 'kcal', '2500');
      await failToSave(tester);
      await goBack(tester);
      await finishFullPath(tester);

      expect(store.config.userFixedKcalGoal, isNull);
    });

    testWidgets('fill in the targets page', (tester) async {
      restore = _FakeRestore(unfinished: true);
      await openAboutYou(tester);
      await knowTargets(tester);
      expect(tester.widget<TextField>(field('kcal')).controller!.text, '1900');
      expect(tester.widget<TextField>(field('fat')).controller!.text, '60');
      await tapButton(tester, l10nEn.buttonStartLabel);

      expect(find.text('Main screen'), findsOneWidget);
      expect(store.config.userFatGoalGrams, 60);
      expect(restore.finished, 1);
      expectNoBodyData();
    });
  });
}
