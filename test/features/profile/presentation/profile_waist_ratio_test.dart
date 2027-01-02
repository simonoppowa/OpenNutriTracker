import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/repository/waist_log_repository.dart';
import 'package:opennutritracker/core/data/repository/hip_log_repository.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_pal_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_weight_goal_entity.dart';
import 'package:opennutritracker/core/domain/entity/waist_log_entity.dart';
import 'package:opennutritracker/core/domain/entity/hip_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_profiles_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_waist_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_hip_log_usecase.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/bmi_overview.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/waist_to_height_ratio_label.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/waist_to_hip_ratio_label.dart';
import 'package:opennutritracker/features/profile/profile_page.dart';
import 'package:opennutritracker/generated/l10n.dart';

class _Waist extends Fake implements WaistLogRepository {
  final List<WaistLogEntity> entries = [];

  @override
  Future<List<WaistLogEntity>> getAllEntries() async => [...entries];
}

class _Hip extends Fake implements HipLogRepository {
  final List<HipLogEntity> entries = [];

  @override
  Future<List<HipLogEntity>> getAllEntries() async => [...entries];
}

class _User extends Fake implements GetUserUsecase {
  double heightCm = 180;

  @override
  Future<UserEntity> getUserData() async => UserEntity(
    birthday: DateTime(1990),
    heightCM: heightCm,
    weightKG: 80,
    gender: UserGenderEntity.male,
    goal: UserWeightGoalEntity.maintainWeight,
    pal: UserPALEntity.sedentary,
  );
}

class _Config extends Fake implements GetConfigUsecase {
  bool showBmiCard = true;

  @override
  Future<ConfigEntity> getConfig() async => ConfigEntity(
    true,
    true,
    false,
    AppThemeEntity.system,
    showBmiCard: showBmiCard,
  );
}

class _AddUser extends Fake implements AddUserUsecase {}

class _AddTrackedDay extends Fake implements AddTrackedDayUsecase {}

class _KcalGoal extends Fake implements GetKcalGoalUsecase {}

class _MacroGoal extends Fake implements GetMacroGoalUsecase {}

class _Profiles extends Fake implements GetProfilesUsecase {
  static final _profile = ProfileEntity(
    id: 'p1',
    name: 'Me',
    createdAt: DateTime(2026),
    boxSuffix: '',
  );

  @override
  List<ProfileEntity> getProfiles() => [_profile];

  @override
  String get activeProfileId => 'p1';

  @override
  ProfileEntity? getActiveProfile() => _profile;
}

WaistLogEntity _measured(int day, double cm) =>
    WaistLogEntity(day: DateTime(2026, 3, day), waistCm: cm);

HipLogEntity _measuredHip(int day, double cm) =>
    HipLogEntity(day: DateTime(2026, 3, day), hipCm: cm);

/// The waist ratios on the profile (#1629), through the real bloc.
void main() {
  late _Waist waist;
  late _Hip hip;
  late _User user;
  late _Config config;

  setUp(() {
    config = _Config();
    waist = _Waist();
    hip = _Hip();
    user = _User();
  });

  tearDown(() async => locator.reset());

  ProfileBloc buildBloc() => ProfileBloc(
    user,
    _AddUser(),
    _AddTrackedDay(),
    config,
    _KcalGoal(),
    _MacroGoal(),
    getWaistLogUsecase: GetWaistLogUsecase(waist),
    getHipLogUsecase: GetHipLogUsecase(hip),
  );

  Future<double?> loadRatio() async {
    final bloc = buildBloc();
    addTearDown(bloc.close);
    bloc.add(LoadProfileEvent());
    final loaded = await bloc.stream.firstWhere((s) => s is ProfileLoadedState);
    return (loaded as ProfileLoadedState).waistToHeightRatio;
  }

  test('comes from the latest day, whatever order the log is in', () async {
    waist.entries.addAll([
      _measured(2, 99),
      _measured(9, 90),
      _measured(5, 95),
    ]);
    expect(await loadRatio(), 0.5);
  });

  test('is missing without a measurement', () async {
    expect(await loadRatio(), isNull);
  });

  test('is missing without a height', () async {
    waist.entries.add(_measured(2, 90));
    user.heightCm = 0;
    expect(await loadRatio(), isNull);
  });

  Future<ProfileBloc> pump(
    WidgetTester tester, {
    Locale locale = const Locale('en'),
  }) async {
    await tester.binding.setSurfaceSize(const Size(400, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final bloc = buildBloc();
    locator
      ..registerSingleton<ProfileBloc>(bloc)
      ..registerSingleton<GetProfilesUsecase>(_Profiles());
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: S.supportedLocales,
        home: const Scaffold(body: ProfilePage()),
        routes: {
          NavigationOptions.waistHistoryRoute: (_) =>
              const Text('history opened'),
          NavigationOptions.hipHistoryRoute: (_) =>
              const Text('hip history opened'),
        },
      ),
    );
    await tester.pumpAndSettle();
    return bloc;
  }

  testWidgets('the profile shows it under the BMI once there is a '
      'measurement, and drops it with the last one', (tester) async {
    final bloc = await pump(tester);
    expect(find.byType(WaistToHeightRatioLabel), findsNothing);

    waist.entries.add(_measured(2, 87));
    bloc.add(LoadProfileEvent());
    await tester.pumpAndSettle();
    expect(find.text('Waist-to-height ratio: 0.48'), findsOneWidget);

    waist.entries.clear();
    bloc.add(LoadProfileEvent());
    await tester.pumpAndSettle();
    expect(find.byType(WaistToHeightRatioLabel), findsNothing);
  });

  testWidgets('it stays when the BMI card is hidden', (tester) async {
    config.showBmiCard = false;
    waist.entries.add(_measured(2, 87));
    await pump(tester);
    expect(find.byType(BMIOverview), findsNothing);
    expect(find.text('Waist-to-height ratio: 0.48'), findsOneWidget);
  });

  testWidgets('it uses the language\'s decimal mark', (tester) async {
    waist.entries.add(_measured(2, 90));
    await pump(tester, locale: const Locale('de'));
    expect(find.textContaining('0,50'), findsOneWidget);
  });

  testWidgets('the profile opens the history', (tester) async {
    await pump(tester);
    await tester.tap(find.bySemanticsIdentifier('profile-waist-history'));
    await tester.pumpAndSettle();
    expect(find.text('history opened'), findsOneWidget);
  });

  testWidgets('the waist-to-hip ratio needs both measurements from one day, '
      'and names it', (tester) async {
    final bloc = await pump(tester);
    Future<void> reload() async {
      bloc.add(LoadProfileEvent());
      await tester.pumpAndSettle();
    }

    final label = find.byType(WaistToHipRatioLabel);
    hip.entries.add(_measuredHip(2, 100));
    await reload();
    expect(label, findsNothing);

    waist.entries.add(_measured(3, 90));
    await reload();
    expect(label, findsNothing);
    expect(find.text('Waist-to-height ratio: 0.50'), findsOneWidget);

    waist.entries.add(_measured(2, 85));
    await reload();
    expect(find.text('Waist-to-hip ratio: 0.85 (Mar 2, 2026)'), findsOneWidget);
    // The height ratio still uses the latest waist.
    expect(find.text('Waist-to-height ratio: 0.50'), findsOneWidget);

    hip.entries.clear();
    await reload();
    expect(label, findsNothing);
  });

  testWidgets('the waist-to-hip ratio stays when the BMI card is hidden, and '
      'uses the language\'s decimal mark', (tester) async {
    config.showBmiCard = false;
    waist.entries.add(_measured(2, 85));
    hip.entries.add(_measuredHip(2, 100));
    await pump(tester, locale: const Locale('de'));
    expect(find.byType(BMIOverview), findsNothing);
    expect(find.textContaining('0,85'), findsOneWidget);
  });

  testWidgets('the waist-to-hip ratio shows without a height', (tester) async {
    user.heightCm = 0;
    config.showBmiCard = false;
    waist.entries.add(_measured(2, 85));
    hip.entries.add(_measuredHip(2, 100));
    await pump(tester);
    expect(find.byType(WaistToHeightRatioLabel), findsNothing);
    expect(find.byType(WaistToHipRatioLabel), findsOneWidget);
  });

  testWidgets('the profile opens the hip history', (tester) async {
    await pump(tester);
    await tester.tap(find.bySemanticsIdentifier('profile-hip-history'));
    await tester.pumpAndSettle();
    expect(find.text('hip history opened'), findsOneWidget);
  });
}
