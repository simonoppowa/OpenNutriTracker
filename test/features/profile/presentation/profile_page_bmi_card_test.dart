import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/probe_ai_endpoint_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/run_ai_endpoint_probe_usecase.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/bmi_overview.dart';
import 'package:opennutritracker/features/profile/profile_page.dart';
import 'package:opennutritracker/features/settings/domain/daily_totals_service.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/settings/settings_screen.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../fixture/user_entity_fixtures.dart';
import '../../../helpers/fake_daily_totals_service.dart';
import '../../../helpers/test_l10n.dart';

/// What both blocs read. The switch writes it, as the config box would.
class _Config {
  bool showBmiCard;

  /// Held open by the test when set, so a reload sent before the flag is
  /// stored shows up.
  Completer<void>? saving;

  _Config({required this.showBmiCard});

  ConfigEntity get entity => ConfigEntity(
    true,
    true,
    false,
    AppThemeEntity.system,
    showBmiCard: showBmiCard,
  );
}

class _FakeGetConfigUsecase extends Fake implements GetConfigUsecase {
  final _Config config;

  _FakeGetConfigUsecase(this.config);

  @override
  Future<ConfigEntity> getConfig() async => config.entity;
}

class _FakeGetUserUsecase extends Fake implements GetUserUsecase {
  final UserEntity user;

  _FakeGetUserUsecase(this.user);

  @override
  Future<UserEntity> getUserData() async => user;
}

class _FakeAddUserUsecase extends Fake implements AddUserUsecase {}

class _FakeAddTrackedDayUsecase extends Fake implements AddTrackedDayUsecase {}

class _FakeGetKcalGoalUsecase extends Fake implements GetKcalGoalUsecase {}

class _FakeGetMacroGoalUsecase extends Fake implements GetMacroGoalUsecase {}

class _FakeSettingsBloc extends Fake implements SettingsBloc {
  final _Config config;
  final _states = StreamController<SettingsState>.broadcast();

  _FakeSettingsBloc(this.config);

  @override
  SettingsState get state => SettingsLoadedState(
    '1.0.0',
    false,
    AppThemeEntity.system,
    false,
    showBmiCard: config.showBmiCard,
  );

  @override
  Stream<SettingsState> get stream => _states.stream;

  @override
  void add(SettingsEvent event) => _states.add(state);

  @override
  Future<void> setShowBmiCard(bool showBmiCard) async {
    await config.saving?.future;
    config.showBmiCard = showBmiCard;
  }
}

class _FakeHomeBloc extends Fake implements HomeBloc {}

class _FakeDiaryBloc extends Fake implements DiaryBloc {}

class _FakeCalendarDayBloc extends Fake implements CalendarDayBloc {}

class _FakeTrendsBloc extends Fake implements TrendsBloc {}

class _FakeProber extends Fake implements AiEndpointProber {}

class _FakeGetProfilesUsecase implements GetProfilesUsecase {
  static final _profile = ProfileEntity(
    id: 'p1',
    name: 'Me',
    createdAt: DateTime(2026, 1, 1),
    boxSuffix: '',
  );

  @override
  List<ProfileEntity> getProfiles() => [_profile];

  @override
  String get activeProfileId => 'p1';

  @override
  ProfileEntity? getActiveProfile() => _profile;
}

/// The real You tab, its real bloc and the real inline Settings, with only
/// what is below them faked.
Future<void> _pump(
  WidgetTester tester,
  _Config config, {
  UserEntity? user,
}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.625;
  addTearDown(tester.view.reset);

  locator.registerSingleton<ProfileBloc>(
    ProfileBloc(
      _FakeGetUserUsecase(
        user ?? UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight,
      ),
      _FakeAddUserUsecase(),
      _FakeAddTrackedDayUsecase(),
      _FakeGetConfigUsecase(config),
      _FakeGetKcalGoalUsecase(),
      _FakeGetMacroGoalUsecase(),
    ),
  );
  locator.registerSingleton<GetProfilesUsecase>(_FakeGetProfilesUsecase());
  locator.registerSingleton<SettingsBloc>(_FakeSettingsBloc(config));
  locator.registerSingleton<HomeBloc>(_FakeHomeBloc());
  locator.registerSingleton<DailyTotalsService>(FakeDailyTotalsService());
  locator.registerSingleton<DiaryBloc>(_FakeDiaryBloc());
  locator.registerSingleton<CalendarDayBloc>(_FakeCalendarDayBloc());
  locator.registerSingleton<TrendsBloc>(_FakeTrendsBloc());
  FlutterSecureStorage.setMockInitialValues({});
  final credentials = AiCredentialStorage(const FlutterSecureStorage());
  locator.registerSingleton<AiCredentialStorage>(credentials);
  locator.registerSingleton<AiEndpointProbeRunner>(
    AiEndpointProbeRunner(credentials, _FakeProber()),
  );

  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: S.localizationsDelegates,
      supportedLocales: S.supportedLocales,
      home: const Scaffold(body: ProfilePage()),
    ),
  );
  await tester.pumpAndSettle();
}

final _switch = find.bySemanticsIdentifier('settings-show-bmi-card');

/// Opens the inline Settings at the end of the tab and brings the switch up.
Future<void> _openSettingsAtSwitch(WidgetTester tester) async {
  final list = find.byType(Scrollable).first;
  final settings = find.byType(ExpansionTile);
  await tester.scrollUntilVisible(settings, 300, scrollable: list);
  await tester.ensureVisible(settings);
  await tester.pumpAndSettle();
  await tester.tap(find.text(l10nEn.settingsLabel));
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(_switch, 300, scrollable: list);
  await tester.ensureVisible(_switch);
  await tester.pumpAndSettle();
}

bool _switchValue(WidgetTester tester) => tester
    .widget<SwitchListTile>(
      find.descendant(of: _switch, matching: find.byType(SwitchListTile)),
    )
    .value;

Future<void> _scrollToTop(WidgetTester tester) async {
  await tester.fling(
    find.byType(Scrollable).first,
    const Offset(0, 4000),
    9000,
  );
  await tester.pumpAndSettle();
  await tester.fling(
    find.byType(Scrollable).first,
    const Offset(0, 4000),
    9000,
  );
  await tester.pumpAndSettle();
}

void main() {
  tearDown(() => locator.reset());

  testWidgets('hidden, the You tab starts with its first section and leaves '
      'no gap', (tester) async {
    await _pump(tester, _Config(showBmiCard: true));
    expect(find.byType(BMIOverview), findsOneWidget);
    final card = tester.getRect(find.byType(BMIOverview));
    final header = find.text(l10nEn.goalLabel).first;
    expect(tester.getRect(header).top, greaterThan(card.bottom));
    await locator.reset();
    await tester.pumpWidget(const SizedBox());

    await _pump(tester, _Config(showBmiCard: false));
    expect(find.byType(BMIOverview), findsNothing);
    expect(find.text(l10nEn.bmiLabel), findsNothing);
    expect(tester.getRect(header).top, closeTo(card.top, 8));
    final hiddenTop = tester.getRect(header).top;

    // The same without the body data for a BMI, though the card is on (#1754).
    await locator.reset();
    await tester.pumpWidget(const SizedBox());
    await _pump(
      tester,
      _Config(showBmiCard: true),
      user: UserEntity.withoutBodyData(),
    );
    expect(find.byType(BMIOverview), findsNothing);
    expect(tester.getRect(header).top, hiddenTop);
  });

  testWidgets('the switch hides the card, and Settings stays open and in '
      'place', (tester) async {
    final config = _Config(showBmiCard: true);
    await _pump(tester, config);
    await _openSettingsAtSwitch(tester);
    expect(_switchValue(tester), isTrue);
    final before = tester.getRect(_switch);

    await tester.tap(_switch);
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.pumpAndSettle();

    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(_switchValue(tester), isFalse);
    expect(tester.getRect(_switch), before);

    await _scrollToTop(tester);
    expect(find.byType(BMIOverview), findsNothing);
  });

  testWidgets('the switch brings the card back', (tester) async {
    await _pump(tester, _Config(showBmiCard: false));
    await _openSettingsAtSwitch(tester);
    expect(_switchValue(tester), isFalse);

    await tester.tap(_switch);
    await tester.pumpAndSettle();

    expect(find.byType(SettingsScreen), findsOneWidget);
    await _scrollToTop(tester);
    expect(find.byType(BMIOverview), findsOneWidget);
  });

  testWidgets('the tab is not reloaded before the choice is stored', (
    tester,
  ) async {
    final config = _Config(showBmiCard: true);
    await _pump(tester, config);
    await _openSettingsAtSwitch(tester);
    final bloc = locator<ProfileBloc>();
    config.saving = Completer<void>();

    await tester.tap(_switch);
    await tester.pumpAndSettle();
    expect((bloc.state as ProfileLoadedState).showBmiCard, isTrue);

    config.saving!.complete();
    await tester.pumpAndSettle();
    expect((bloc.state as ProfileLoadedState).showBmiCard, isFalse);
  });
}
