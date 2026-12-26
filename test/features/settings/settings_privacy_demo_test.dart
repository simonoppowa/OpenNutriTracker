import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/probe_ai_endpoint_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/run_ai_endpoint_probe_usecase.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/settings/domain/daily_totals_service.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/settings/settings_screen.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../helpers/fake_daily_totals_service.dart';
import '../../helpers/fake_hive_db_provider.dart';
import '../../helpers/hive_test_setup.dart';
import '../../helpers/test_l10n.dart';

/// Shows and saves the crash-report choice through the real config storage;
/// everything else the settings bloc does is left out.
class _SettingsBloc extends Fake implements SettingsBloc {
  _SettingsBloc(this._config, this.state);

  final ConfigDataSource _config;

  @override
  final SettingsState state;

  @override
  Stream<SettingsState> get stream => const Stream<SettingsState>.empty();

  @override
  void add(SettingsEvent event) {}

  @override
  Future<void> setHasAcceptedAnonymousData(bool hasAcceptedAnonymousData) =>
      _config.setConfigAcceptedAnonymousData(hasAcceptedAnonymousData);
}

class _FakeProfileBloc extends Fake implements ProfileBloc {}

class _FakeHomeBloc extends Fake implements HomeBloc {}

class _FakeDiaryBloc extends Fake implements DiaryBloc {}

class _FakeCalendarDayBloc extends Fake implements CalendarDayBloc {}

class _FakeTrendsBloc extends Fake implements TrendsBloc {}

class _EmptyStorage implements FlutterSecureStorage {
  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeProber extends Fake implements AiEndpointProber {}

/// The crash-report choice is shared by every profile, the demo flag is not.
/// So a demo profile can be open while reports are on, accepted during the
/// setup of another profile. Its Privacy dialog used to show them as off, and
/// locked, all the same.
void main() {
  late ConfigDataSource demoConfig;

  setUpAll(registerHiveAdaptersOnce);

  Future<Box<ConfigDBO>> memoryBox(String name) =>
      Hive.openBox<ConfigDBO>(name, bytes: Uint8List(0));

  /// A demo profile, then a second profile whose setup stores [shared].
  Future<void> seed({required bool shared}) async {
    final appBox = await memoryBox('privacy_demo_app');
    demoConfig = ConfigDataSource(
      FakeHiveDBProvider(
        configBox: await memoryBox('privacy_demo_demo'),
        appConfigBox: appBox,
      ),
    );
    await demoConfig.initializeConfig();
    await demoConfig.setIsDemoData(true);

    final otherConfig = ConfigDataSource(
      FakeHiveDBProvider(
        configBox: await memoryBox('privacy_demo_other'),
        appConfigBox: appBox,
      ),
    );
    await otherConfig.initializeConfig();
    await otherConfig.setConfigAcceptedAnonymousData(shared);
    await otherConfig.setIsDemoData(false);
  }

  Future<bool> storedChoice() async =>
      (await demoConfig.getConfig()).hasAcceptedSendAnonymousData;

  Future<void> openPrivacyDialog(WidgetTester tester) async {
    final config = await demoConfig.getConfig();
    expect(config.isDemoData, isTrue);
    final getIt = GetIt.instance;
    getIt.registerSingleton<SettingsBloc>(
      _SettingsBloc(
        demoConfig,
        SettingsLoadedState(
          '1.0.0',
          config.hasAcceptedSendAnonymousData,
          AppThemeEntity.system,
          false,
          isDemoData: config.isDemoData ?? false,
        ),
      ),
    );
    getIt.registerSingleton<ProfileBloc>(_FakeProfileBloc());
    getIt.registerSingleton<HomeBloc>(_FakeHomeBloc());
    getIt.registerSingleton<DiaryBloc>(_FakeDiaryBloc());
    getIt.registerSingleton<CalendarDayBloc>(_FakeCalendarDayBloc());
    getIt.registerSingleton<TrendsBloc>(_FakeTrendsBloc());
    getIt.registerSingleton<DailyTotalsService>(FakeDailyTotalsService());
    final credentials = AiCredentialStorage(_EmptyStorage());
    getIt.registerSingleton<AiCredentialStorage>(credentials);
    getIt.registerSingleton<AiEndpointProbeRunner>(
      AiEndpointProbeRunner(credentials, _FakeProber()),
    );

    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: [Locale('en')],
        home: SettingsScreen(),
      ),
    );
    await tester.pumpAndSettle();
    final tile = find.text(l10nEn.settingsPrivacySettings);
    await tester.scrollUntilVisible(
      tile,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();
  }

  final crashSwitch = find.widgetWithText(
    SwitchListTile,
    l10nEn.sendCrashReports,
  );
  SwitchListTile crashTile(WidgetTester tester) =>
      tester.widget<SwitchListTile>(crashSwitch);

  tearDown(() async {
    await locator.reset();
    await Hive.close();
  });

  testWidgets('with crash reports on, a demo profile shows them on and can '
      'turn them off', (tester) async {
    await seed(shared: true);
    await openPrivacyDialog(tester);

    expect(crashTile(tester).value, isTrue);
    expect(find.text(l10nEn.settingsDemoPrivacyNote), findsNothing);

    await tester.tap(crashSwitch);
    await tester.pumpAndSettle();
    expect(crashTile(tester).value, isFalse);

    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(await storedChoice(), isFalse);
  });

  testWidgets('OK without a change keeps crash reports on', (tester) async {
    await seed(shared: true);
    await openPrivacyDialog(tester);

    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(await storedChoice(), isTrue);
  });

  testWidgets('with crash reports off, a demo profile shows them off and '
      'locked', (tester) async {
    await seed(shared: false);
    await openPrivacyDialog(tester);

    expect(crashTile(tester).value, isFalse);
    expect(crashTile(tester).onChanged, isNull);
    expect(find.text(l10nEn.settingsDemoPrivacyNote), findsOneWidget);

    await tester.tap(crashSwitch);
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(await storedChoice(), isFalse);
  });
}
