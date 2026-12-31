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
  boxSuffix: id,
  neverUsed: neverUsed,
);

/// "finished" is a profile in use, "draft" the one being added from it.
/// As in the app, a write goes to whichever profile is active when it runs.
class _Profiles {
  final all = [_profile('finished'), _profile('draft', neverUsed: true)];
  String activeId = 'draft';

  /// The profiles that the demo seed wiped.
  final wiped = <String>[];

  /// The profiles that Start saved the new user's data to.
  final savedTo = <String>[];
  bool failNextSave = false;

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
    final index = _profiles.all.indexWhere((other) => other.id == profile.id);
    _profiles.all[index] = profile;
  }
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
}

/// The shared libraries, which the demo seed clears of old samples first.
class _EmptyBox<T> extends Fake implements Box<T> {
  @override
  Map<dynamic, T> toMap() => {};

  @override
  Future<void> deleteAll(Iterable<dynamic> keys) async {}
}

class _FakeDeleteProfile extends Fake implements DeleteProfileUsecase {
  _FakeDeleteProfile(this._profiles);

  final _Profiles _profiles;

  @override
  Future<bool> deleteProfile(ProfileEntity profile) async {
    _profiles.activeId = 'finished';
    await Future<void>.delayed(_step * 3);
    _profiles.all.removeWhere((other) => other.id == profile.id);
    return true;
  }
}

class _FakeCoordinator extends Fake implements ProfileSwitchCoordinator {
  @override
  Future<void> switchTo(BuildContext context, ProfileEntity profile) async {
    unawaited(
      Navigator.of(context).pushNamedAndRemoveUntil('/main', (_) => false),
    );
  }
}

/// The first thing the demo seed does to the profile itself. What comes after
/// it is not registered here, so the seed then fails.
class _FakeDeleteAll extends Fake implements DeleteAllUserDataUsecase {
  _FakeDeleteAll(this._profiles);

  final _Profiles _profiles;

  @override
  Future<bool> clearActiveProfile() async {
    await Future<void>.delayed(_step * 2);
    _profiles.wiped.add(_profiles.activeId);
    return true;
  }
}

class _FakeAddUser extends Fake implements AddUserUsecase {
  _FakeAddUser(this._profiles);

  final _Profiles _profiles;

  @override
  Future<void> addUser(UserEntity userEntity) async {
    if (_profiles.failNextSave) {
      _profiles.failNextSave = false;
      throw StateError('disk is full');
    }
    _profiles.savedTo.add(_profiles.activeId);
  }
}

class _FakeNotifications extends Fake implements NotificationService {
  @override
  Future<void> initialize() async {}

  @override
  Future<bool> requestPermission() async {
    await Future<void>.delayed(_step * 2);
    return true;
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

/// Back while adding a profile deletes the unfinished one and activates a
/// finished one. A save still running would write the rest there.
void main() {
  late _Profiles profiles;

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
  });

  tearDown(() => locator.reset());

  Future<void> openOnboarding(WidgetTester tester) async {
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
      ..registerSingleton<NotificationService>(_FakeNotifications())
      ..registerSingleton(GetProfilesUsecase(repository, hive))
      ..registerSingleton(UpdateProfileUsecase(repository))
      ..registerSingleton<HiveDBProvider>(hive)
      ..registerSingleton<ProfileSwitchCoordinator>(_FakeCoordinator())
      ..registerSingleton<DeleteProfileUsecase>(_FakeDeleteProfile(profiles))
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
                  settings: const RouteSettings(
                    name: '/',
                    arguments: 'finished',
                  ),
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

  final tryDemo = find.text(l10nEn.onboardingTryDemoLabel);
  final start = find.text(l10nEn.buttonStartLabel);
  final cancel = find.text(l10nEn.dialogCancelLabel);

  /// Opens the first page with the privacy policy accepted.
  Future<void> openIntro(WidgetTester tester) async {
    await openOnboarding(tester);
    await tester.ensureVisible(find.byType(Checkbox).first);
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(tryDemo);
    await tester.pumpAndSettle();
  }

  /// Opens the last page with everything answered and the reminder wanted.
  Future<void> openOverview(WidgetTester tester) async {
    await openOnboarding(tester);
    locator<OnboardingBloc>().userSelection
      ..gender = UserGenderSelectionEntity.genderFemale
      ..birthday = DateTime(1990)
      ..height = 170
      ..weight = 65
      ..activity = UserActivitySelectionEntity.active
      ..goal = UserGoalSelectionEntity.maintainWeight
      ..dailyReminderEnabled = true;
    final intro = tester.state<IntroductionScreenState>(
      find.byType(IntroductionScreen),
    );
    unawaited(intro.animateScroll(intro.getPagesLength() - 1));
    await tester.pumpAndSettle();
  }

  Future<void> back(WidgetTester tester) => tester.binding.handlePopRoute();

  /// Long enough for a whole save followed by a whole cancel.
  Future<void> finish(WidgetTester tester) async {
    await tester.pump(_step * 10);
    await tester.pumpAndSettle();
  }

  void expectStillOnboarding() {
    expect(profiles.ids, ['finished', 'draft']);
    expect(profiles.activeId, 'draft');
    expect(find.byType(OnboardingScreen), findsOneWidget);
  }

  void expectBackInFinishedProfile() {
    expect(profiles.ids, ['finished']);
    expect(profiles.activeId, 'finished');
    expect(find.text('Main screen'), findsOneWidget);
  }

  testWidgets('Back while the demo is being set up does nothing', (
    tester,
  ) async {
    await openIntro(tester);

    await tester.tap(tryDemo);
    await tester.pump(_step);
    await back(tester);
    await finish(tester);

    expect(profiles.wiped, ['draft']);
    expectStillOnboarding();
  });

  testWidgets('Cancel while the demo is being set up does nothing', (
    tester,
  ) async {
    await openIntro(tester);

    await tester.tap(tryDemo);
    await tester.pump(_step);
    await tester.ensureVisible(cancel);
    await tester.tap(cancel);
    await finish(tester);

    expect(profiles.wiped, ['draft']);
    expectStillOnboarding();
  });

  testWidgets('Try demo while Cancel runs does nothing', (tester) async {
    await openIntro(tester);

    await tester.ensureVisible(cancel);
    await tester.tap(cancel);
    await tester.pump(_step);
    await tester.ensureVisible(tryDemo);
    await tester.tap(tryDemo);
    await finish(tester);

    expect(profiles.wiped, isEmpty);
    expectBackInFinishedProfile();
  });

  testWidgets('Back works again after the demo failed', (tester) async {
    await openIntro(tester);

    await tester.tap(tryDemo);
    await finish(tester);
    expect(find.text(l10nEn.onboardingTryDemoError), findsOneWidget);

    await back(tester);
    await finish(tester);

    expect(profiles.wiped, ['draft']);
    expectBackInFinishedProfile();
  });

  testWidgets('Try demo while the profile is being deleted does nothing', (
    tester,
  ) async {
    await openIntro(tester);

    await back(tester);
    await tester.pump(_step);
    await tester.tap(tryDemo);
    await finish(tester);

    expect(profiles.wiped, isEmpty);
    expectBackInFinishedProfile();
  });

  testWidgets('Back while Start is saving does nothing', (tester) async {
    await openOverview(tester);

    await tester.tap(start);
    await tester.pump(_step);
    await back(tester);
    await finish(tester);

    expect(profiles.savedTo, ['draft']);
    expect(profiles.ids, ['finished', 'draft']);
    expect(profiles.activeId, 'draft');
    expect(find.text('Main screen'), findsOneWidget);
  });

  testWidgets('Back works again after Start failed to save', (tester) async {
    profiles.failNextSave = true;
    await openOverview(tester);

    // Nothing awaits the handler, so its error goes to the zone, which would
    // end the test.
    final errors = <Object>[];
    await runZonedGuarded(
      () => tester.tap(start),
      (error, _) => errors.add(error),
    );
    await finish(tester);
    expect(errors, [isStateError]);
    expectStillOnboarding();

    await back(tester);
    await finish(tester);

    expect(profiles.savedTo, isEmpty);
    expectBackInFinishedProfile();
  });

  testWidgets('Start while the profile is being deleted does nothing', (
    tester,
  ) async {
    await openOverview(tester);

    await back(tester);
    await tester.pump(_step);
    await tester.tap(start);
    await finish(tester);

    expect(profiles.savedTo, isEmpty);
    expectBackInFinishedProfile();
  });
}
