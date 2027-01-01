import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:introduction_screen/introduction_screen.dart';
import 'package:opennutritracker/core/data/data_source/custom_activity_template_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/recipe_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/profile_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_all_user_data_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/switch_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/update_profile_usecase.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/core/utils/daily_reminder_scheduler.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/theme_mode_provider.dart';
import 'package:opennutritracker/core/utils/widget/calorie_widget_writer.dart';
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
import 'package:opennutritracker/generated/l10n.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';

import '../../helpers/fake_prepared_food_bloc.dart';
import '../../helpers/fake_reload_blocs.dart';
import '../../helpers/recording_add_weight_log_usecase.dart';
import '../../helpers/test_l10n.dart';

const _step = Duration(milliseconds: 100);

ProfileEntity _profile(String id, {bool neverUsed = false}) => ProfileEntity(
  id: id,
  name: id,
  createdAt: DateTime(2026, 12, 1),
  boxSuffix: '_$id',
  neverUsed: neverUsed,
);

/// Three profiles: "first" and "previous" are finished, "draft" is the one
/// being added from "previous". Every step takes a while, as on a phone.
class _Profiles {
  final all = [
    _profile('first'),
    _profile('previous'),
    _profile('draft', neverUsed: true),
  ];
  final deletedBoxes = <String>[];
  String activeId = 'draft';
  bool failNextBoxDeletion = false;

  /// Fails the switch away from the draft, while the draft is still active.
  bool failNextSwitch = false;

  /// Fails the write that ends the draft's being new, before a save.
  bool failNextRegistryWrite = false;

  /// The profiles that Start saved the answers to, and that the demo wiped.
  final savedTo = <String>[];
  final wiped = <String>[];

  List<String> get ids => [for (final profile in all) profile.id];
}

class _FakeProfileRepository extends Fake implements ProfileRepository {
  _FakeProfileRepository(this._profiles);

  final _Profiles _profiles;

  @override
  List<ProfileEntity> getAllProfiles() => List.of(_profiles.all);

  @override
  ProfileEntity? getProfile(String id) =>
      _profiles.all.where((profile) => profile.id == id).firstOrNull;

  @override
  Future<void> saveProfile(ProfileEntity profile) async {
    if (_profiles.failNextRegistryWrite) {
      _profiles.failNextRegistryWrite = false;
      throw StateError('disk is full');
    }
    final index = _profiles.all.indexWhere((other) => other.id == profile.id);
    _profiles.all[index] = profile;
  }

  @override
  Future<void> deleteProfile(String id) async =>
      _profiles.all.removeWhere((profile) => profile.id == id);
}

class _FakeHive extends Fake implements HiveDBProvider {
  _FakeHive(this._profiles);

  final _Profiles _profiles;

  @override
  String get activeProfileId => _profiles.activeId;

  @override
  Box<RecipeDBO> get recipeBox => _EmptyBox();

  @override
  Box<CustomActivityTemplateDBO> get customActivityTemplateBox => _EmptyBox();

  @override
  Future<void> deleteProfileBoxes(String suffix) async {
    await Future<void>.delayed(_step);
    if (_profiles.failNextBoxDeletion) {
      _profiles.failNextBoxDeletion = false;
      throw StateError('box is locked');
    }
    _profiles.deletedBoxes.add(suffix);
  }
}

/// The shared libraries, which the demo seed clears of old samples first.
class _EmptyBox<T> extends Fake implements Box<T> {
  @override
  Map<dynamic, T> toMap() => {};

  @override
  Future<void> deleteAll(Iterable<dynamic> keys) async {}
}

class _FakeSwitchProfile extends Fake implements SwitchProfileUsecase {
  _FakeSwitchProfile(this._profiles);

  final _Profiles _profiles;

  @override
  Future<void> switchProfile(ProfileEntity profile) async {
    await Future<void>.delayed(_step);
    if (_profiles.failNextSwitch) {
      _profiles.failNextSwitch = false;
      throw StateError('box is locked');
    }
    _profiles.activeId = profile.id;
  }
}

/// Switching away from the draft clears the home-screen widgets.
class _FakeWidgetStore extends Fake implements CalorieWidgetStore {
  @override
  Future<void> clear() async {}
}

class _FakeCoordinator extends Fake implements ProfileSwitchCoordinator {
  _FakeCoordinator(this._profiles);

  final _Profiles _profiles;
  final switchedTo = <String>[];
  bool failNext = false;

  @override
  Future<void> switchTo(BuildContext context, ProfileEntity profile) async {
    switchedTo.add(profile.id);
    await Future<void>.delayed(_step);
    if (failNext) {
      failNext = false;
      throw StateError('box is locked');
    }
    _profiles.activeId = profile.id;
    if (!context.mounted) return;
    unawaited(
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute<void>(builder: (_) => const Text('Main screen')),
        (_) => false,
      ),
    );
  }
}

class _FakeConfigRepository extends Fake implements ConfigRepository {
  final _config = ConfigDBO.empty();

  @override
  Future<ConfigDBO> getConfigDBO() async => _config;

  @override
  Future<ConfigEntity> getConfig() async => ConfigEntity.fromConfigDBO(_config);

  /// The setters, which are not what these tests look at.
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

/// As in the app, a write goes to whichever profile is active when it runs.
class _FakeAddUser extends Fake implements AddUserUsecase {
  _FakeAddUser(this._profiles);

  final _Profiles _profiles;

  @override
  Future<void> addUser(UserEntity userEntity) async =>
      _profiles.savedTo.add(_profiles.activeId);
}

/// The first thing the demo seed does to the profile itself. What comes after
/// it is not registered here, so the seed then fails.
class _FakeDeleteAll extends Fake implements DeleteAllUserDataUsecase {
  _FakeDeleteAll(this._profiles);

  final _Profiles _profiles;

  @override
  Future<bool> deleteAll() async {
    _profiles.wiped.add(_profiles.activeId);
    return true;
  }
}

class _FakeReminderScheduler extends Fake implements DailyReminderScheduler {
  @override
  Future<void> setEnabled(bool enabled, {required Locale locale}) async {}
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

/// Back while adding a profile deletes the unfinished one. It must never
/// reach a finished one, and neither may a save after a Back that failed.
void main() {
  late _Profiles profiles;
  late _FakeCoordinator coordinator;

  setUp(() {
    PackageInfo.setMockInitialValues(
      appName: 'OpenNutriTracker',
      packageName: 'com.example.opennutritracker',
      version: '1.2.0',
      buildNumber: '46',
      buildSignature: '',
    );
    FlutterSecureStorage.setMockInitialValues({});
    profiles = _Profiles();
    coordinator = _FakeCoordinator(profiles);
  });

  tearDown(() => locator.reset());

  /// [cancelTo] is the profile Back returns to. The onboarding of the very
  /// first profile has none.
  Future<void> openOnboarding(
    WidgetTester tester, {
    String? cancelTo = 'previous',
  }) async {
    // Registered here, not in setUp: a bloc made there would belong to the
    // zone outside the test's fake clock and never finish loading inside it.
    final config = _FakeConfigRepository();
    final repository = _FakeProfileRepository(profiles);
    final hive = _FakeHive(profiles);
    ReloadRecorder()
      ..register()
      ..registerHome();
    locator
      ..registerSingleton(
        OnboardingBloc(
          _FakeAddUser(profiles),
          AddConfigUsecase(config),
          GetConfigUsecase(config),
          RecordingAddWeightLogUsecase(),
          _FakeReminderScheduler(),
        ),
        dispose: (bloc) => bloc.close(),
      )
      ..registerSingleton(AiCredentialStorage(const FlutterSecureStorage()))
      ..registerSingleton<AiEndpointProbeRunner>(_FakeProbeRunner())
      ..registerSingleton<RestoreBackupUsecase>(_NoRestore())
      ..registerSingleton(GetProfilesUsecase(repository, hive))
      ..registerSingleton(UpdateProfileUsecase(repository))
      ..registerSingleton<ProfileSwitchCoordinator>(coordinator)
      ..registerSingleton(
        DeleteProfileUsecase(
          repository,
          hive,
          _FakeSwitchProfile(profiles),
          calorieWidgetStore: _FakeWidgetStore(),
        ),
      )
      ..registerSingleton<HiveDBProvider>(hive)
      ..registerSingleton<DeleteAllUserDataUsecase>(_FakeDeleteAll(profiles))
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
          localizationsDelegates: const [S.delegate],
          supportedLocales: const [Locale('en')],
          onGenerateRoute: (settings) => settings.name == '/'
              ? MaterialPageRoute<void>(
                  settings: RouteSettings(name: '/', arguments: cancelTo),
                  builder: (_) => const OnboardingScreen(),
                )
              : MaterialPageRoute<void>(
                  builder: (_) => const Text('Main screen'),
                ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> back(WidgetTester tester) => tester.binding.handlePopRoute();

  /// Long enough for every step of the deletion and the switch.
  Future<void> finish(WidgetTester tester) async {
    await tester.pump(_step * 10);
    await tester.pumpAndSettle();
  }

  /// Back, when something it starts fails: nothing awaits the handler, so the
  /// error goes to the zone, which would end the test.
  Future<void> backWithError(WidgetTester tester) async {
    final errors = <Object>[];
    await runZonedGuarded(() => back(tester), (error, _) => errors.add(error));
    await finish(tester);
    expect(errors, [isStateError]);
  }

  final tryDemo = find.text(l10nEn.onboardingTryDemoLabel);
  final start = find.text(l10nEn.buttonStartLabel);
  final cancelFailed = find.text(
    "Couldn't cancel setting up this profile. Tap Cancel on the first page "
    'to try again.',
  );

  /// Accepts the privacy policy on the first page, which the demo needs.
  Future<void> acceptPolicy(WidgetTester tester) async {
    await tester.ensureVisible(find.byType(Checkbox).first);
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(tryDemo);
    await tester.pumpAndSettle();
  }

  /// Goes to the last page with everything answered.
  Future<void> answerEverything(WidgetTester tester) async {
    locator<OnboardingBloc>().userSelection
      ..gender = UserGenderSelectionEntity.genderFemale
      ..birthday = DateTime(1990)
      ..height = 170
      ..weight = 65
      ..activity = UserActivitySelectionEntity.active
      ..goal = UserGoalSelectionEntity.maintainWeight;
    final intro = tester.state<IntroductionScreenState>(
      find.byType(IntroductionScreen),
    );
    unawaited(intro.animateScroll(intro.getPagesLength() - 1));
    await tester.pumpAndSettle();
  }

  /// Waits until no message is on screen, so that the next one is new.
  Future<void> waitForMessageToGo(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
  }

  void expectOnlyTheDraftGone() {
    expect(profiles.ids, ['first', 'previous']);
    expect(profiles.deletedBoxes, ['_draft']);
    expect(profiles.activeId, 'previous');
    expect(find.text('Main screen'), findsOneWidget);
  }

  testWidgets('Back deletes the draft and returns to the previous profile', (
    tester,
  ) async {
    await openOnboarding(tester);

    await back(tester);
    await finish(tester);

    expectOnlyTheDraftGone();
    expect(coordinator.switchedTo, ['previous']);
  });

  // 50 ms: the draft is still active. 150 ms: "first" is active while the
  // draft's boxes go. 250 ms: the app is switching to "previous".
  for (final wait in [0, 50, 150, 250]) {
    testWidgets('a second Back after $wait ms does nothing', (tester) async {
      await openOnboarding(tester);

      await back(tester);
      await tester.pump(Duration(milliseconds: wait));
      await back(tester);
      await finish(tester);

      expectOnlyTheDraftGone();
      expect(coordinator.switchedTo, ['previous']);
    });
  }

  testWidgets('Back after a failed deletion deletes the draft, not the '
      'profile that became active', (tester) async {
    profiles.failNextBoxDeletion = true;
    await openOnboarding(tester);

    await backWithError(tester);
    expect(profiles.ids, ['first', 'previous', 'draft']);
    expect(profiles.activeId, 'first');

    await back(tester);
    await finish(tester);

    expectOnlyTheDraftGone();
  });

  testWidgets('Back after a failed switch only returns to the previous '
      'profile', (tester) async {
    coordinator.failNext = true;
    await openOnboarding(tester);

    await backWithError(tester);
    expect(profiles.ids, ['first', 'previous']);

    await back(tester);
    await finish(tester);

    expectOnlyTheDraftGone();
  });

  testWidgets('Start after a failed deletion saves nothing, and Back still '
      'cancels', (tester) async {
    profiles.failNextBoxDeletion = true;
    await openOnboarding(tester);
    await answerEverything(tester);

    await backWithError(tester);
    expect(profiles.activeId, 'first');
    await waitForMessageToGo(tester);
    await tester.tap(start);
    await finish(tester);

    expect(profiles.savedTo, isEmpty);
    expect(find.byType(OnboardingScreen), findsOneWidget);
    expect(cancelFailed, findsOneWidget);

    await back(tester);
    await finish(tester);

    expectOnlyTheDraftGone();
  });

  testWidgets('Try demo after a failed deletion wipes nothing, and Back '
      'still cancels', (tester) async {
    profiles.failNextBoxDeletion = true;
    await openOnboarding(tester);
    await acceptPolicy(tester);

    await backWithError(tester);
    expect(profiles.activeId, 'first');
    await waitForMessageToGo(tester);
    await tester.tap(tryDemo);
    await finish(tester);

    expect(profiles.wiped, isEmpty);
    expect(find.byType(OnboardingScreen), findsOneWidget);
    expect(cancelFailed, findsOneWidget);

    await back(tester);
    await finish(tester);

    expectOnlyTheDraftGone();
  });

  testWidgets('Start after a failed switch back saves nothing', (tester) async {
    coordinator.failNext = true;
    await openOnboarding(tester);
    await answerEverything(tester);

    await backWithError(tester);
    expect(profiles.ids, ['first', 'previous']);
    await tester.tap(start);
    await finish(tester);

    expect(profiles.savedTo, isEmpty);
    expect(find.byType(OnboardingScreen), findsOneWidget);
  });

  testWidgets('a failed deletion is reported', (tester) async {
    profiles.failNextBoxDeletion = true;
    await openOnboarding(tester);

    await backWithError(tester);

    expect(cancelFailed, findsOneWidget);
  });

  testWidgets('a failed switch back is reported', (tester) async {
    coordinator.failNext = true;
    await openOnboarding(tester);

    await backWithError(tester);

    expect(cancelFailed, findsOneWidget);
  });

  testWidgets('a failure before the draft is left is reported, and Back '
      'still cancels', (tester) async {
    profiles.failNextSwitch = true;
    await openOnboarding(tester);

    await backWithError(tester);

    expect(profiles.ids, ['first', 'previous', 'draft']);
    expect(profiles.activeId, 'draft');
    expect(cancelFailed, findsOneWidget);

    await back(tester);
    await finish(tester);

    expectOnlyTheDraftGone();
  });

  testWidgets('Start after a failure before the draft is left finishes the '
      'draft', (tester) async {
    profiles.failNextSwitch = true;
    await openOnboarding(tester);
    await answerEverything(tester);

    await backWithError(tester);
    await waitForMessageToGo(tester);
    await tester.tap(start);
    await finish(tester);

    expect(profiles.savedTo, ['draft']);
    expect(find.text('Main screen'), findsOneWidget);
  });

  group('the Cancel button', () {
    final cancel = find.text(l10nEn.dialogCancelLabel);

    /// A tap, when something it starts fails. See [backWithError].
    Future<void> cancelWithError(WidgetTester tester) async {
      final errors = <Object>[];
      await runZonedGuarded(
        () => tester.tap(cancel),
        (error, _) => errors.add(error),
      );
      await finish(tester);
      expect(errors, [isStateError]);
    }

    testWidgets('deletes the draft and returns to the previous profile', (
      tester,
    ) async {
      await openOnboarding(tester);

      await tester.tap(cancel);
      await finish(tester);

      expectOnlyTheDraftGone();
      expect(coordinator.switchedTo, ['previous']);
    });

    for (final wait in [0, 50, 150, 250]) {
      testWidgets('tapped again after $wait ms does nothing', (tester) async {
        await openOnboarding(tester);

        await tester.tap(cancel);
        await tester.pump(Duration(milliseconds: wait));
        await tester.tap(cancel);
        await finish(tester);

        expectOnlyTheDraftGone();
        expect(coordinator.switchedTo, ['previous']);
      });
    }

    testWidgets('reports a failed deletion, and cancels when tapped again', (
      tester,
    ) async {
      profiles.failNextBoxDeletion = true;
      await openOnboarding(tester);

      await cancelWithError(tester);
      expect(cancelFailed, findsOneWidget);
      expect(profiles.ids, ['first', 'previous', 'draft']);

      await tester.tap(cancel);
      await finish(tester);

      expectOnlyTheDraftGone();
    });

    testWidgets('reports a failed switch back, and cancels when tapped '
        'again', (tester) async {
      coordinator.failNext = true;
      await openOnboarding(tester);

      await cancelWithError(tester);
      expect(cancelFailed, findsOneWidget);

      await tester.tap(cancel);
      await finish(tester);

      expectOnlyTheDraftGone();
    });

    testWidgets('only switches when the profile had been used', (tester) async {
      profiles.all.last = _profile('draft');
      await openOnboarding(tester);

      await tester.tap(cancel);
      await finish(tester);

      expect(profiles.ids, ['first', 'previous', 'draft']);
      expect(profiles.deletedBoxes, isEmpty);
      expect(profiles.activeId, 'previous');
      expect(find.text('Main screen'), findsOneWidget);
    });
  });

  testWidgets('Start ends the draft being new', (tester) async {
    await openOnboarding(tester);
    await answerEverything(tester);
    expect(profiles.all.last.neverUsed, isTrue);

    await tester.tap(start);
    await finish(tester);

    expect(profiles.savedTo, ['draft']);
    expect(profiles.all.last, _profile('draft'));
  });

  testWidgets('Start saves nothing while the draft cannot be marked used', (
    tester,
  ) async {
    profiles.failNextRegistryWrite = true;
    await openOnboarding(tester);
    await answerEverything(tester);

    final errors = <Object>[];
    await runZonedGuarded(
      () => tester.tap(start),
      (error, _) => errors.add(error),
    );
    await finish(tester);
    expect(errors, [isStateError]);
    expect(profiles.savedTo, isEmpty);

    await tester.tap(start);
    await finish(tester);

    expect(profiles.savedTo, ['draft']);
  });

  group('the very first profile', () {
    setUp(() => profiles.all.removeWhere((profile) => profile.id != 'draft'));

    testWidgets('Back deletes nothing and leaves the app', (tester) async {
      await openOnboarding(tester, cancelTo: null);

      expect(find.text(l10nEn.dialogCancelLabel), findsNothing);
      // False: nothing here handled it, so the system closes the app.
      expect(await tester.binding.handlePopRoute(), isFalse);
      await finish(tester);

      expect(profiles.ids, ['draft']);
      expect(cancelFailed, findsNothing);
    });

    testWidgets('Start saves', (tester) async {
      await openOnboarding(tester, cancelTo: null);
      await answerEverything(tester);

      await tester.tap(start);
      await finish(tester);

      expect(profiles.savedTo, ['draft']);
      expect(find.text('Main screen'), findsOneWidget);
    });

    testWidgets('Try demo fills it', (tester) async {
      await openOnboarding(tester, cancelTo: null);
      await acceptPolicy(tester);

      await tester.tap(tryDemo);
      await finish(tester);

      expect(profiles.wiped, ['draft']);
    });
  });
}
