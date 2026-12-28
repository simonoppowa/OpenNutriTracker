import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/profile_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_profile_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/switch_profile_usecase.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/core/utils/daily_reminder_scheduler.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/theme_mode_provider.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/run_ai_endpoint_probe_usecase.dart';
import 'package:opennutritracker/features/onboarding/onboarding_screen.dart';
import 'package:opennutritracker/features/onboarding/presentation/bloc/onboarding_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_switch_coordinator.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';

import '../../helpers/recording_add_weight_log_usecase.dart';

const _step = Duration(milliseconds: 100);

ProfileEntity _profile(String id) => ProfileEntity(
  id: id,
  name: id,
  createdAt: DateTime(2026, 12, 1),
  boxSuffix: '_$id',
);

/// Three profiles: "first" and "previous" are finished, "draft" is the one
/// being added from "previous". Every step takes a while, as on a phone.
class _Profiles {
  final all = [_profile('first'), _profile('previous'), _profile('draft')];
  final deletedBoxes = <String>[];
  String activeId = 'draft';
  bool failNextBoxDeletion = false;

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
  Future<void> deleteProfile(String id) async =>
      _profiles.all.removeWhere((profile) => profile.id == id);
}

class _FakeHive extends Fake implements HiveDBProvider {
  _FakeHive(this._profiles);

  final _Profiles _profiles;

  @override
  String get activeProfileId => _profiles.activeId;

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

class _FakeSwitchProfile extends Fake implements SwitchProfileUsecase {
  _FakeSwitchProfile(this._profiles);

  final _Profiles _profiles;

  @override
  Future<void> switchProfile(ProfileEntity profile) async {
    await Future<void>.delayed(_step);
    _profiles.activeId = profile.id;
  }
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
}

class _FakeAddUser extends Fake implements AddUserUsecase {}

class _FakeReminderScheduler extends Fake implements DailyReminderScheduler {}

class _FakeProbeRunner extends Fake implements AiEndpointProbeRunner {}

/// Back while adding a profile deletes the unfinished one. It must never
/// reach a finished one.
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

  Future<void> openOnboarding(WidgetTester tester) async {
    // Registered here, not in setUp: a bloc made there would belong to the
    // zone outside the test's fake clock and never finish loading inside it.
    final config = _FakeConfigRepository();
    final repository = _FakeProfileRepository(profiles);
    final hive = _FakeHive(profiles);
    locator
      ..registerSingleton(
        OnboardingBloc(
          _FakeAddUser(),
          AddConfigUsecase(config),
          GetConfigUsecase(config),
          RecordingAddWeightLogUsecase(),
          _FakeReminderScheduler(),
        ),
        dispose: (bloc) => bloc.close(),
      )
      ..registerSingleton(AiCredentialStorage(const FlutterSecureStorage()))
      ..registerSingleton<AiEndpointProbeRunner>(_FakeProbeRunner())
      ..registerSingleton(GetProfilesUsecase(repository, hive))
      ..registerSingleton<ProfileSwitchCoordinator>(coordinator)
      ..registerSingleton(
        DeleteProfileUsecase(repository, hive, _FakeSwitchProfile(profiles)),
      );
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => ThemeModeProvider(appTheme: AppThemeEntity.system),
        child: MaterialApp(
          localizationsDelegates: const [S.delegate],
          supportedLocales: const [Locale('en')],
          onGenerateRoute: (_) => MaterialPageRoute<void>(
            settings: const RouteSettings(name: '/', arguments: 'previous'),
            builder: (_) => const OnboardingScreen(),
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
}
