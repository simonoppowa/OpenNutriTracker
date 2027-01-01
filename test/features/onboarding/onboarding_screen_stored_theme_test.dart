import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:introduction_screen/introduction_screen.dart';
import 'package:opennutritracker/core/data/dbo/app_theme_dbo.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/core/utils/daily_reminder_scheduler.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/theme_mode_provider.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/run_ai_endpoint_probe_usecase.dart';
import 'package:opennutritracker/features/onboarding/domain/usecase/restore_backup_usecase.dart';
import 'package:opennutritracker/features/onboarding/onboarding_screen.dart';
import 'package:opennutritracker/features/onboarding/presentation/bloc/onboarding_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';

import '../../helpers/recording_add_weight_log_usecase.dart';

class _StoredConfig extends Fake implements ConfigRepository {
  _StoredConfig(this._config);

  final ConfigDBO _config;

  @override
  Future<ConfigDBO> getConfigDBO() async => _config;

  @override
  Future<ConfigEntity> getConfig() async => ConfigEntity.fromConfigDBO(_config);
}

class _FakeAddUser extends Fake implements AddUserUsecase {}

class _FakeReminderScheduler extends Fake implements DailyReminderScheduler {}

class _FakeProbeRunner extends Fake implements AiEndpointProbeRunner {}

/// No backup was restored before this onboarding opened.
class _NoRestore extends Fake implements RestoreBackupUsecase {
  @override
  Future<bool> hasUnfinishedRestore() async => false;
}

/// The options page shows the theme that finishing onboarding will save, so it
/// has to open on the stored one when a profile is added.
void main() {
  setUp(() {
    PackageInfo.setMockInitialValues(
      appName: 'OpenNutriTracker',
      packageName: 'com.example.opennutritracker',
      version: '1.2.0',
      buildNumber: '46',
      buildSignature: '',
    );
    FlutterSecureStorage.setMockInitialValues({});
  });

  tearDown(() => locator.reset());

  Future<void> pumpOnboarding(
    WidgetTester tester,
    AppThemeDBO stored, {
    ThemeData? theme,
  }) async {
    final repository = _StoredConfig(
      ConfigDBO.empty()..selectedAppTheme = stored,
    );
    locator
      ..registerSingleton(
        OnboardingBloc(
          _FakeAddUser(),
          AddConfigUsecase(repository),
          GetConfigUsecase(repository),
          RecordingAddWeightLogUsecase(),
          _FakeReminderScheduler(),
        ),
        dispose: (bloc) => bloc.close(),
      )
      ..registerSingleton(AiCredentialStorage(const FlutterSecureStorage()))
      ..registerSingleton<AiEndpointProbeRunner>(_FakeProbeRunner())
      ..registerSingleton<RestoreBackupUsecase>(_NoRestore());

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => ThemeModeProvider(appTheme: AppThemeEntity.system),
        child: MaterialApp(
          theme: theme,
          localizationsDelegates: const [S.delegate],
          supportedLocales: const [Locale('en')],
          home: const OnboardingScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<Set<AppThemeEntity>> themeOnOptionsPage(
    WidgetTester tester,
    AppThemeDBO stored,
  ) async {
    await pumpOnboarding(tester, stored);

    final intro = tester.state<IntroductionScreenState>(
      find.byType(IntroductionScreen),
    );
    final picker = find.byType(SegmentedButton<AppThemeEntity>);
    for (var page = 1; picker.evaluate().isEmpty; page++) {
      expect(page, lessThan(intro.getPagesLength()));
      intro.animateScroll(page);
      await tester.pumpAndSettle();
    }
    return tester.widget<SegmentedButton<AppThemeEntity>>(picker).selected;
  }

  testWidgets('the options page opens on the stored theme', (tester) async {
    expect(await themeOnOptionsPage(tester, AppThemeDBO.dark), {
      AppThemeEntity.dark,
    });
  });

  testWidgets('the options page opens on "system" on a first run', (
    tester,
  ) async {
    expect(await themeOnOptionsPage(tester, AppThemeDBO.defaultTheme), {
      AppThemeEntity.system,
    });
  });

  // introduction_screen 5 takes its colours from the material_ui package,
  // which does not see the app's theme: the pages turned white under the
  // light text of the dark theme.
  testWidgets('the pages have the background of the app\'s theme', (
    tester,
  ) async {
    const background = Color(0xFF102030);
    await pumpOnboarding(
      tester,
      AppThemeDBO.dark,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: background,
      ),
    );

    expect(
      find.descendant(
        of: find.byType(IntroductionScreen),
        matching: find.byWidgetPredicate(
          (widget) => widget is Material && widget.color == background,
        ),
      ),
      findsOneWidget,
    );
  });
}
