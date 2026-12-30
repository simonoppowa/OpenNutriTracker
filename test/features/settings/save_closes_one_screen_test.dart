import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/update_profile_usecase.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/core/utils/calc/macro_calc.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/run_ai_endpoint_probe_usecase.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/screens/profile_editor_screen.dart';
import 'package:opennutritracker/features/settings/domain/daily_totals_service.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/diary_day_boundary_dialog.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/kcal_adjustment_dialog.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/macro_split_dialog.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/nutrient_goals_screen.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/per_meal_kcal_share_dialog.dart';
import 'package:opennutritracker/features/settings/settings_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../fixture/user_entity_fixtures.dart';
import '../../helpers/fake_daily_totals_service.dart';
import '../../helpers/fake_reload_blocs.dart';
import '../../helpers/test_l10n.dart';

/// The saves that were started. Each one waits until the test ends it.
class _Saves {
  final List<Completer<void>> started = [];

  Future<void> start() {
    started.add(Completer<void>());
    return started.last.future;
  }
}

class _SlowSettingsBloc extends Fake implements SettingsBloc {
  _SlowSettingsBloc(this._saves);

  final _Saves _saves;

  @override
  SettingsState get state =>
      const SettingsLoadedState('1.0.0', true, AppThemeEntity.system, false);

  @override
  Stream<SettingsState> get stream => const Stream<SettingsState>.empty();

  @override
  void add(SettingsEvent event) {}

  @override
  Future<DateTime> getCurrentLogicalDay() async => DateTime(2026, 10, 10);

  @override
  Future<void> updateTrackedDay(DateTime day) async {}

  @override
  Future<double> getKcalAdjustment() async => 0;

  @override
  Future<void> setKcalAdjustment(double kcalAdjustment) => _saves.start();

  // #671: the calorie dialog also reads and saves the fixed goal. The
  // offset save above is the slow one these tests hold open.
  @override
  Future<double?> getFixedKcalGoal() async => null;

  @override
  Future<void> setFixedKcalGoal(double? kcal) async {}

  @override
  Future<double?> getUserCarbGoalPct() async => 0.6;

  @override
  Future<double?> getUserProteinGoalPct() async => 0.15;

  @override
  Future<double?> getUserFatGoalPct() async => 0.25;

  @override
  Future<void> setMacroGoals(
    double carbGoalPct,
    double proteinGoalPct,
    double fatGoalPct,
  ) => _saves.start();

  /// Whether the macro dialog opens with gram goals (#642) or the split.
  bool macroInGrams = false;

  @override
  Future<({bool inGrams, MacroGrams? grams})> getMacroGramGoals() async =>
      macroInGrams
      ? (inGrams: true, grams: (carbs: 20.0, protein: 120.0, fat: 140.0))
      : (inGrams: false, grams: null);

  @override
  Future<void> setMacroGramGoals(
    double carbGrams,
    double proteinGrams,
    double fatGrams,
  ) => _saves.start();

  @override
  Future<double> getKcalGoalWithoutActivities() async => 2000;

  @override
  Future<Map<String, int>> getMealKcalSharesPct() async =>
      Map.of(ConfigEntity.defaultMealKcalSharesPct);

  @override
  Future<void> setMealKcalSharesPct(Map<String, int> shares) => _saves.start();

  @override
  Future<int> getDayStartOffsetHours() async => 0;

  @override
  Future<int> getDayStartOffsetMinutes() async => 0;

  @override
  Future<void> setDayStartOffset(int hours, int minutes) => _saves.start();

  @override
  Future<Map<String, double>> getNutrientGoalsToEdit(DateTime day) async => {};

  @override
  Future<void> setTodayNutrientGoals(
    DateTime day, {
    double? fibreGoal,
    double? satFatGoal,
    double? sugarsGoal,
    double? sodiumGoal,
    double? calciumGoal,
    double? ironGoal,
    double? potassiumGoal,
    double? vitaminDGoal,
    double? vitaminB12Goal,
    double? magnesiumGoal,
    bool clearAll = false,
  }) => _saves.start();

  @override
  Future<void> setHasAcceptedAnonymousData(bool hasAcceptedAnonymousData) =>
      _saves.start();
}

class _SlowUpdateProfileUsecase extends Fake implements UpdateProfileUsecase {
  _SlowUpdateProfileUsecase(this._saves);

  final _Saves _saves;

  @override
  Future<void> updateProfile(ProfileEntity profile) => _saves.start();
}

class _FakeProfileBloc extends Fake implements ProfileBloc {
  @override
  Future<UserEntity> getUser() async =>
      UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
}

/// Nothing is configured.
class _EmptyStorage extends Fake implements FlutterSecureStorage {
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
}

class _FakeProbeRunner extends Fake implements AiEndpointProbeRunner {}

/// Opens one dialog or screen over a page that shows [_below].
typedef _Surface = ({
  bool isDialog,
  Finder finder,
  String save,
  Future<void> Function(WidgetTester tester) open,
});

const _below = 'Screen below';

/// The handlers wait for the save and then pop. A dialog or screen stays
/// mounted while it leaves, so a second pop closes the screen below it, and a
/// third one leaves the app without a screen.
void main() {
  late _Saves saves;

  setUp(() {
    saves = _Saves();
    final credentials = AiCredentialStorage(_EmptyStorage());
    ReloadRecorder()
      ..register()
      ..registerHome();
    locator
      ..registerSingleton<SettingsBloc>(_SlowSettingsBloc(saves))
      ..registerSingleton<ProfileBloc>(_FakeProfileBloc())
      ..registerSingleton<UpdateProfileUsecase>(
        _SlowUpdateProfileUsecase(saves),
      )
      ..registerSingleton<AiCredentialStorage>(credentials)
      ..registerSingleton<AiEndpointProbeRunner>(_FakeProbeRunner())
      ..registerSingleton<DailyTotalsService>(FakeDailyTotalsService());
  });

  tearDown(() async => locator.reset());

  Future<BuildContext> pumpBelow(WidgetTester tester, Widget below) async {
    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(usesKilojoules: false),
        child: MaterialApp(
          localizationsDelegates: const [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const [Locale('en')],
          home: Column(
            children: [
              const Text(_below),
              Expanded(child: below),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return tester.element(find.text(_below));
  }

  _Surface dialog(Widget Function() build, Type type) => (
    isDialog: true,
    finder: find.byType(type),
    save: l10nEn.dialogOKLabel,
    open: (tester) async {
      final context = await pumpBelow(tester, const SizedBox());
      if (!context.mounted) return;
      unawaited(showDialog<void>(context: context, builder: (_) => build()));
      await tester.pumpAndSettle();
    },
  );

  _Surface screen(Widget Function() build, Type type) => (
    isDialog: false,
    finder: find.byType(type),
    save: l10nEn.buttonSaveLabel,
    open: (tester) async {
      final context = await pumpBelow(tester, const SizedBox());
      if (!context.mounted) return;
      unawaited(
        Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => build())),
      );
      await tester.pumpAndSettle();
    },
  );

  final surfaces = <String, _Surface>{
    'calorie adjustment': dialog(
      () => KcalAdjustmentDialog(
        settingsBloc: locator<SettingsBloc>(),
        profileBloc: locator<ProfileBloc>(),
        homeBloc: locator<HomeBloc>(),
      ),
      KcalAdjustmentDialog,
    ),
    'macro split': dialog(
      () => MacroSplitDialog(
        settingsBloc: locator<SettingsBloc>(),
        homeBloc: locator<HomeBloc>(),
      ),
      MacroSplitDialog,
    ),
    'macro goals in grams': (
      isDialog: true,
      finder: find.byType(MacroSplitDialog),
      save: l10nEn.dialogOKLabel,
      open: (tester) async {
        (locator<SettingsBloc>() as _SlowSettingsBloc).macroInGrams = true;
        await dialog(
          () => MacroSplitDialog(
            settingsBloc: locator<SettingsBloc>(),
            homeBloc: locator<HomeBloc>(),
          ),
          MacroSplitDialog,
        ).open(tester);
      },
    ),
    'meal shares': dialog(
      () => PerMealKcalShareDialog(
        settingsBloc: locator<SettingsBloc>(),
        homeBloc: locator<HomeBloc>(),
        calendarDayBloc: locator<CalendarDayBloc>(),
      ),
      PerMealKcalShareDialog,
    ),
    'day boundary': dialog(
      () => DiaryDayBoundaryDialog(
        settingsBloc: locator<SettingsBloc>(),
        homeBloc: locator<HomeBloc>(),
        diaryBloc: locator<DiaryBloc>(),
        calendarDayBloc: locator<CalendarDayBloc>(),
      ),
      DiaryDayBoundaryDialog,
    ),
    'crash reports': (
      isDialog: true,
      finder: find.byType(AlertDialog),
      save: l10nEn.dialogOKLabel,
      open: (tester) async {
        await pumpBelow(tester, const SettingsScreen());
        final tile = find.text(l10nEn.settingsPrivacySettings);
        await tester.scrollUntilVisible(
          tile,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(tile);
        await tester.pumpAndSettle();
      },
    ),
    'nutrient goals': screen(
      () => NutrientGoalsScreen(
        settingsBloc: locator<SettingsBloc>(),
        profileBloc: locator<ProfileBloc>(),
        diaryBloc: locator<DiaryBloc>(),
        calendarDayBloc: locator<CalendarDayBloc>(),
        homeBloc: locator<HomeBloc>(),
      ),
      NutrientGoalsScreen,
    ),
    'profile editor': screen(
      () => ProfileEditorScreen(
        profile: ProfileEntity(
          id: 'a',
          name: 'A',
          createdAt: DateTime(2026),
          boxSuffix: 'a',
        ),
      ),
      ProfileEditorScreen,
    ),
  };

  for (final MapEntry(key: name, value: surface) in surfaces.entries) {
    group('$name, while the save runs', () {
      Future<void> open(WidgetTester tester) async {
        await surface.open(tester);
        expect(surface.finder, findsOneWidget);
      }

      void expectOnlyThisClosed() {
        expect(surface.finder, findsNothing);
        expect(find.text(_below), findsOneWidget);
      }

      testWidgets('a second tap does nothing', (tester) async {
        await open(tester);

        await tester.tap(find.text(surface.save));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tap(find.text(surface.save));
        for (final save in saves.started) {
          save.complete();
        }
        await tester.pumpAndSettle();

        expectOnlyThisClosed();
        expect(saves.started, hasLength(1));
      });

      testWidgets('Back closes one screen', (tester) async {
        await open(tester);

        await tester.tap(find.text(surface.save));
        await tester.binding.handlePopRoute();
        // The save ends while the dialog or screen is still leaving.
        saves.started.single.complete();
        await tester.pumpAndSettle();

        expectOnlyThisClosed();
      });

      if (surface.isDialog) {
        testWidgets('a tap outside closes one screen', (tester) async {
          await open(tester);

          await tester.tap(find.text(surface.save));
          await tester.tapAt(const Offset(5, 5));
          saves.started.single.complete();
          await tester.pumpAndSettle();

          expectOnlyThisClosed();
        });
      }

      testWidgets('a failure keeps it open and saving works again', (
        tester,
      ) async {
        await open(tester);

        final errors = <Object>[];
        await runZonedGuarded(
          () => tester.tap(find.text(surface.save)),
          (error, _) => errors.add(error),
        );
        saves.started.single.completeError(StateError('box is closed'));
        await tester.pumpAndSettle();

        expect(errors, [isA<StateError>()]);
        expect(surface.finder, findsOneWidget);

        await tester.tap(find.text(surface.save));
        expect(saves.started, hasLength(2));
        saves.started.last.complete();
        await tester.pumpAndSettle();

        expectOnlyThisClosed();
      });
    });
  }
}
