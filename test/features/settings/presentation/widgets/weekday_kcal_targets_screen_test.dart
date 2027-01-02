import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/low_kcal_warning_card.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/weekday_kcal_targets_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../../fixture/user_entity_fixtures.dart';
import '../../../../helpers/fake_reload_blocs.dart';

class _FakeSettingsBloc extends Fake implements SettingsBloc {
  final Map<int, int> stored;
  final saved = <Map<int, int>>[];
  bool fails = false;

  /// Holds the write open while a test leaves the screen mid-save.
  Completer<void>? writeGate;

  _FakeSettingsBloc(this.stored);

  @override
  Future<Map<int, int>> getWeekdayKcalTargets() async => stored;

  @override
  Future<void> setWeekdayKcalTargets(Map<int, int> targets) async {
    await writeGate?.future;
    if (fails) throw StateError('disk full');
    saved.add(targets);
  }
}

class _FakeProfileBloc extends Fake implements ProfileBloc {
  final UserEntity? user;

  _FakeProfileBloc(this.user);

  /// By default a male profile, so the recommended minimum is 1500 kcal.
  @override
  Future<UserEntity> getUser() async =>
      user ?? UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
}

class _FakeHomeBloc extends Fake implements HomeBloc {
  final events = <HomeEvent>[];

  @override
  void add(HomeEvent event) => events.add(event);
}

void main() {
  late ReloadRecorder reloads;
  late _FakeHomeBloc homeBloc;

  setUp(() {
    reloads = ReloadRecorder()..register();
    homeBloc = _FakeHomeBloc();
  });
  tearDown(() => locator.reset());

  Future<_FakeSettingsBloc> open(
    WidgetTester tester, {
    Map<int, int> stored = const {},
    EnergyUnit energyUnit = EnergyUnit.kcal,
    double textScale = 1,
    UserEntity? user,
    Locale locale = const Locale('en'),
  }) async {
    tester.view.physicalSize = const Size(400, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final settingsBloc = _FakeSettingsBloc(stored);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => EnergyUnitProvider(energyUnit: energyUnit),
        child: MaterialApp(
          locale: locale,
          localizationsDelegates: const [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: S.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => WeekdayKcalTargetsScreen(
                    settingsBloc: settingsBloc,
                    profileBloc: _FakeProfileBloc(user),
                    homeBloc: homeBloc,
                  ),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    return settingsBloc;
  }

  Finder field(String weekday) => find.widgetWithText(TextField, weekday);
  String textOf(WidgetTester tester, String weekday) =>
      tester.widget<TextField>(field(weekday)).controller!.text;
  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
  }

  testWidgets('starts empty, and saving that stores no schedule', (
    tester,
  ) async {
    final bloc = await open(tester);
    expect(find.text('Normal goal'), findsNWidgets(7));

    await save(tester);
    expect(bloc.saved, [<int, int>{}]);
  });

  testWidgets('Back while the save finishes closes this screen only', (
    tester,
  ) async {
    final bloc = await open(tester, stored: {1: 2400});
    bloc.writeGate = Completer<void>();
    await tester.tap(find.text('Save'));
    await tester.pump();
    await tester.pageBack();
    // The screen still slides out when the write is done.
    await tester.pump();
    bloc.writeGate!.complete();
    await tester.pumpAndSettle();

    expect(bloc.saved, [
      {1: 2400},
    ]);
    expect(find.byType(WeekdayKcalTargetsScreen), findsNothing);
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets('saves the filled weekdays only, reloads the screens and '
      'closes', (tester) async {
    final bloc = await open(tester, stored: {1: 2400});
    expect(textOf(tester, 'Monday'), '2400');

    await tester.enterText(field('Saturday'), '2800');
    await save(tester);

    expect(bloc.saved, [
      {1: 2400, 6: 2800},
    ]);
    expect(homeBloc.events, [const LoadItemsEvent()]);
    expect(reloads.diaryReloaded, isTrue);
    expect(reloads.trendsReloaded, isTrue);
    expect(find.byType(WeekdayKcalTargetsScreen), findsNothing);
  });

  testWidgets('emptying a field removes its target, Reset removes all', (
    tester,
  ) async {
    var bloc = await open(tester, stored: {1: 2400, 2: 2000});
    await tester.enterText(field('Monday'), '');
    await save(tester);
    expect(bloc.saved, [
      {2: 2000},
    ]);

    bloc = await open(tester, stored: {1: 2400, 2: 2000});
    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    await save(tester);
    expect(bloc.saved, [<int, int>{}]);
  });

  testWidgets('does not accept a target below the recommended minimum and '
      'shows the low-calorie warning', (tester) async {
    final bloc = await open(tester);
    await tester.enterText(field('Tuesday'), '1499');
    await save(tester);

    expect(bloc.saved, isEmpty);
    expect(
      find.text('Enter 1500 to 10000 kcal, or leave it empty'),
      findsOneWidget,
    );
    expect(find.byType(LowKcalWarningCard), findsOneWidget);

    await tester.enterText(field('Tuesday'), '1500');
    await tester.pump();
    expect(
      find.byType(LowKcalWarningCard),
      findsNothing,
      reason: 'the entry it was about is gone',
    );
    await save(tester);
    expect(bloc.saved, [
      {2: 1500},
    ]);
  });

  testWidgets('without body data (#1754) targets work, from the lower '
      'minimum on', (tester) async {
    final bloc = await open(
      tester,
      stored: {1: 1300},
      user: UserEntity.withoutBodyData(),
    );
    expect(textOf(tester, 'Monday'), '1300');
    await tester.enterText(field('Tuesday'), '1199');
    await save(tester);
    expect(bloc.saved, isEmpty);
    expect(
      find.text('Enter 1200 to 10000 kcal, or leave it empty'),
      findsOneWidget,
    );

    await tester.enterText(field('Tuesday'), '1200');
    await save(tester);
    expect(bloc.saved, [
      {1: 1300, 2: 1200},
    ]);
  });

  testWidgets('does not accept a target above the range, without the '
      'low-calorie warning', (tester) async {
    final bloc = await open(tester);
    await tester.enterText(field('Tuesday'), '10001');
    await save(tester);

    expect(bloc.saved, isEmpty);
    expect(find.textContaining('Enter 1500 to 10000'), findsOneWidget);
    expect(find.byType(LowKcalWarningCard), findsNothing);
  });

  testWidgets('shows a stored target below the minimum as the one in '
      'effect', (tester) async {
    await open(tester, stored: {1: 700});
    expect(textOf(tester, 'Monday'), '1500');
  });

  testWidgets('reads and shows kJ, and keeps an untouched target exact', (
    tester,
  ) async {
    final bloc = await open(tester, stored: {1: 2401}, energyUnit: EnergyUnit.kJ);
    expect(textOf(tester, 'Monday'), '10046');

    await tester.enterText(field('Friday'), '10000');
    await save(tester);
    expect(bloc.saved, [
      {1: 2401, 5: 2390},
    ]);
  });

  testWidgets('gives the range in kJ, and accepts both of its ends', (
    tester,
  ) async {
    final bloc = await open(tester, energyUnit: EnergyUnit.kJ);
    await tester.enterText(field('Friday'), '1500');
    await save(tester);
    expect(
      find.text('Enter 6276 to 41840 kJ, or leave it empty'),
      findsOneWidget,
    );

    await tester.enterText(field('Friday'), '6276');
    await tester.enterText(field('Sunday'), '41840');
    await save(tester);
    expect(bloc.saved, [
      {5: 1500, 7: 10000},
    ]);
  });

  // 2401 kcal is 2790.5 Wh, and 2791 Wh is 2401.4 kcal.
  testWidgets('reads and shows Wh, and keeps an untouched target exact', (
    tester,
  ) async {
    final bloc = await open(
      tester,
      stored: {1: 2401},
      energyUnit: EnergyUnit.wh,
    );
    expect(textOf(tester, 'Monday'), '2790');
    expect(find.text('Wh'), findsWidgets);

    // 2500 / 1.16222 = 2151.05 kcal.
    await tester.enterText(field('Friday'), '2500');
    await save(tester);
    expect(bloc.saved, [
      {1: 2401, 5: 2151},
    ]);
  });

  testWidgets('gives the range in Wh, and accepts both of its ends', (
    tester,
  ) async {
    final bloc = await open(tester, energyUnit: EnergyUnit.wh);
    // Enough as kcal, but 1500 Wh is only 1291 kcal.
    await tester.enterText(field('Friday'), '1500');
    await save(tester);
    expect(bloc.saved, isEmpty);
    expect(
      find.text('Enter 1744 to 11622 Wh, or leave it empty'),
      findsOneWidget,
    );

    await tester.enterText(field('Friday'), '1744');
    await tester.enterText(field('Sunday'), '11622');
    await save(tester);
    expect(bloc.saved, [
      {5: 1501, 7: 10000},
    ]);
  });

  testWidgets('stays open with the input when saving fails, and can be '
      'saved again', (tester) async {
    final bloc = await open(tester);
    bloc.fails = true;
    await tester.enterText(field('Monday'), '2400');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.textContaining("Couldn't save"), findsOneWidget);
    expect(homeBloc.events, isEmpty);
    expect(textOf(tester, 'Monday'), '2400');

    bloc.fails = false;
    await save(tester);
    expect(bloc.saved, [
      {1: 2400},
    ]);
  });

  testWidgets('names the weekdays in the app language and fits a narrow '
      'screen with large text', (tester) async {
    await open(tester, locale: const Locale('de'), textScale: 2);
    expect(find.text('Donnerstag'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
