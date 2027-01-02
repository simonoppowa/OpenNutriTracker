import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/kcal_schedule_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/low_kcal_warning_card.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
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
  final KcalScheduleEntity stored;
  final int dayStartMinutes;
  final savedSchedules = <KcalScheduleEntity>[];
  bool fails = false;

  /// Holds the write open while a test leaves the screen mid-save.
  Completer<void>? writeGate;

  _FakeSettingsBloc(this.stored, {this.dayStartMinutes = 0});

  @override
  Future<KcalScheduleEntity> getKcalSchedule() async => stored;

  @override
  Future<DateTime> getCurrentLogicalDay() async =>
      DayBoundaryCalc.currentLogicalDayMinutes(dayStartMinutes);

  @override
  Future<void> setKcalSchedule(KcalScheduleEntity schedule) async {
    await writeGate?.future;
    if (fails) throw StateError('disk full');
    savedSchedules.add(schedule);
  }

  List<Map<int, int>> get saved => [
    for (final schedule in savedSchedules) schedule.weekdayTargets,
  ];
}

/// A male profile, so the recommended minimum is 1500 kcal.
class _FakeProfileBloc extends Fake implements ProfileBloc {
  @override
  Future<UserEntity> getUser() async =>
      UserEntityFixtures.youngSedentaryMaleWantingToMaintainWeight;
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
    DayBoundaryCalc.clock = () => DateTime(2026, 12, 23, 12);
    addTearDown(() => DayBoundaryCalc.clock = DateTime.now);
  });
  tearDown(() => locator.reset());

  Future<_FakeSettingsBloc> open(
    WidgetTester tester, {
    Map<int, int> stored = const {},
    Map<String, int?> dates = const {},
    bool paused = false,
    EnergyUnit energyUnit = EnergyUnit.kcal,
    double textScale = 1,
    int dayStartMinutes = 0,
    Locale locale = const Locale('en'),
  }) async {
    tester.view.physicalSize = const Size(400, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final settingsBloc = _FakeSettingsBloc(
      KcalScheduleEntity(
        weekdayTargets: stored,
        dateTargets: dates,
        paused: paused,
      ),
      dayStartMinutes: dayStartMinutes,
    );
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
                    profileBloc: _FakeProfileBloc(),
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

  Finder pauseSwitch() => find.widgetWithText(SwitchListTile, 'Pause targets');
  bool isPaused(WidgetTester tester) =>
      tester.widget<SwitchListTile>(pauseSwitch()).value;

  testWidgets('pausing keeps the targets and is stored with Save', (
    tester,
  ) async {
    final bloc = await open(tester, stored: {1: 2400});
    expect(isPaused(tester), isFalse);

    await tester.tap(pauseSwitch());
    await tester.pump();
    expect(bloc.savedSchedules, isEmpty);
    expect(textOf(tester, 'Monday'), '2400');
    await save(tester);

    expect(bloc.savedSchedules, [
      const KcalScheduleEntity(weekdayTargets: {1: 2400}, paused: true),
    ]);
  });

  testWidgets('shows a paused schedule, and resumes it', (tester) async {
    final bloc = await open(tester, stored: {1: 2400}, paused: true);
    expect(isPaused(tester), isTrue);
    expect(textOf(tester, 'Monday'), '2400');

    // Another edit does not resume it.
    await tester.enterText(field('Tuesday'), '2000');
    await tester.pump();
    expect(isPaused(tester), isTrue);

    await tester.tap(pauseSwitch());
    await save(tester);
    expect(bloc.savedSchedules, [
      const KcalScheduleEntity(weekdayTargets: {1: 2400, 2: 2000}),
    ]);
  });

  testWidgets('Reset also ends the pause', (tester) async {
    final bloc = await open(tester, stored: {1: 2400}, paused: true);
    await tester.tap(find.text('Reset'));
    await tester.pump();
    expect(isPaused(tester), isFalse);
    await save(tester);
    expect(bloc.savedSchedules, [KcalScheduleEntity.none]);
  });

  group('single dates', () {
    // Today is Wednesday, 2026-12-23.
    const christmasEve = 'Thu, Dec 24, 2026';

    Future<void> pick(WidgetTester tester, String day) async {
      await tester.tap(find.text('Add a date'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(day));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
    }

    testWidgets('can be added with a target, or empty for the normal goal', (
      tester,
    ) async {
      final bloc = await open(tester, stored: {4: 1800});
      await pick(tester, '25');
      await pick(tester, '24');
      await tester.enterText(field(christmasEve), '2800');
      await save(tester);

      expect(bloc.savedSchedules, [
        const KcalScheduleEntity(
          weekdayTargets: {4: 1800},
          dateTargets: {'2026-12-24': 2800, '2026-12-25': null},
        ),
      ]);
    });

    testWidgets('are listed in order from today on, and past ones are kept '
        'when the rest is saved', (tester) async {
      final bloc = await open(
        tester,
        dates: {
          '2027-01-01': null,
          '2026-12-23': 2600,
          '2026-12-24': 700,
          '2026-12-22': 2500,
        },
      );
      expect(find.textContaining('Dec 22'), findsNothing);
      expect(textOf(tester, 'Wed, Dec 23, 2026'), '2600');
      expect(textOf(tester, christmasEve), '1500', reason: 'the minimum');
      expect(textOf(tester, 'Fri, Jan 1, 2027'), isEmpty);
      final tops = [
        for (final date in ['Wed, Dec 23', 'Thu, Dec 24', 'Fri, Jan 1'])
          tester.getTopLeft(find.textContaining(date)).dy,
      ];
      expect(tops, [...tops]..sort());

      await save(tester);
      expect(bloc.savedSchedules.single.dateTargets, {
        '2026-12-22': 2500,
        '2026-12-23': 2600,
        '2026-12-24': 1500,
        '2027-01-01': null,
      });
    });

    // 2401 kcal is 10045.8 kJ and 2790.5 Wh. In Wh the range is rounded
    // inwards, and its lower end reads back as 1501 kcal.
    for (final (unit, kept, tooLow, range, min, minKcal) in [
      (EnergyUnit.kcal, '2401', '1499', '1500 to 10000 kcal', '1500', 1500),
      (EnergyUnit.kJ, '10046', '1500', '6276 to 41840 kJ', '6276', 1500),
      (EnergyUnit.wh, '2790', '1500', '1744 to 11622 Wh', '1744', 1501),
    ]) {
      testWidgets('are read, limited and kept exact in ${unit.name}, also '
          'when the targets are paused', (tester) async {
        final bloc = await open(
          tester,
          dates: {'2026-12-24': 2401, '2026-12-25': null},
          energyUnit: unit,
        );
        expect(textOf(tester, christmasEve), kept);

        await tester.tap(pauseSwitch());
        await tester.enterText(field('Fri, Dec 25, 2026'), tooLow);
        await save(tester);
        expect(bloc.savedSchedules, isEmpty);
        expect(find.text('Enter $range, or leave it empty'), findsOneWidget);
        expect(find.byType(LowKcalWarningCard), findsOneWidget);

        await tester.enterText(field('Fri, Dec 25, 2026'), min);
        // The warning is gone, which moves Save.
        await tester.pumpAndSettle();
        await save(tester);
        expect(bloc.savedSchedules, [
          KcalScheduleEntity(
            dateTargets: {'2026-12-24': 2401, '2026-12-25': minKcal},
            paused: true,
          ),
        ]);
      });
    }

    testWidgets('can be removed, also one with an entry that was refused', (
      tester,
    ) async {
      final bloc = await open(
        tester,
        dates: {'2026-12-24': 2800, '2026-12-25': 2700},
      );
      await tester.enterText(field(christmasEve), '1499');
      await save(tester);
      expect(bloc.saved, isEmpty);
      expect(find.byType(LowKcalWarningCard), findsOneWidget);

      await tester.tap(find.byTooltip('Remove $christmasEve'));
      await tester.pumpAndSettle();
      expect(find.byType(LowKcalWarningCard), findsNothing);
      expect(textOf(tester, 'Fri, Dec 25, 2026'), '2700');
      await save(tester);
      expect(bloc.savedSchedules.single.dateTargets, {'2026-12-25': 2700});
    });

    testWidgets('a removed date starts empty when it is added again', (
      tester,
    ) async {
      final bloc = await open(tester, dates: {'2026-12-24': 2800});
      await tester.tap(find.byTooltip('Remove $christmasEve'));
      await tester.pumpAndSettle();
      await pick(tester, '24');
      expect(textOf(tester, christmasEve), isEmpty);
      await save(tester);
      expect(bloc.savedSchedules.single.dateTargets, {'2026-12-24': null});
    });

    testWidgets('cannot be picked twice or in the past, and closing the '
        'picker adds none', (tester) async {
      final bloc = await open(tester, dates: {'2026-12-23': 2600});
      await tester.tap(find.text('Add a date'));
      await tester.pumpAndSettle();
      for (final day in ['22', '23']) {
        await tester.tap(find.text(day));
        await tester.pump();
      }
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add a date'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('22'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await save(tester);

      expect(bloc.savedSchedules.single.dateTargets, {
        '2026-12-23': 2600,
        '2026-12-24': null,
      }, reason: 'the 24th is the first free date the picker starts at');
    });

    group('when a new day starts while the screen is open', () {
      const today = 'Wed, Dec 23, 2026';
      const dayAfterTomorrow = 'Fri, Dec 25, 2026';

      // The day starts at 04:00, so at midnight it is still the 23rd.
      Future<_FakeSettingsBloc> openLate(
        WidgetTester tester, {
        Map<String, int?> dates = const {},
        bool paused = false,
      }) {
        DayBoundaryCalc.clock = () => DateTime(2026, 12, 24, 3, 59);
        return open(
          tester,
          dates: dates,
          paused: paused,
          dayStartMinutes: 4 * 60,
        );
      }

      void startNextDay() =>
          DayBoundaryCalc.clock = () => DateTime(2026, 12, 24, 4);

      testWidgets('the picker starts at the new day', (tester) async {
        final bloc = await openLate(tester);
        startNextDay();
        await tester.tap(find.text('Add a date'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('23'));
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        await save(tester);

        expect(bloc.savedSchedules.single.dateTargets, {'2026-12-24': null});
      });

      testWidgets('a date that ends while the picker is open is not added', (
        tester,
      ) async {
        final bloc = await openLate(tester);
        await tester.tap(find.text('Add a date'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('23'));
        startNextDay();
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(field(today), findsNothing);
        await save(tester);

        expect(bloc.savedSchedules, [KcalScheduleEntity.none]);
      });

      testWidgets('the date of today can be added until then', (tester) async {
        final bloc = await openLate(tester);
        await pick(tester, '23');
        await tester.enterText(field(today), '2600');
        await save(tester);

        expect(bloc.savedSchedules.single.dateTargets, {'2026-12-23': 2600});
      });

      for (final paused in [false, true]) {
        testWidgets('a stored date that ended is saved as it was, '
            '${paused ? 'paused' : 'in effect'}', (tester) async {
          final bloc = await openLate(
            tester,
            // 700 is shown, and would be saved, as the minimum.
            dates: {
              '2026-12-22': 2500,
              '2026-12-23': 700,
              '2026-12-24': 2400,
              '2026-12-25': null,
            },
            paused: paused,
          );
          await tester.enterText(field(today), '2900');
          await tester.enterText(field(dayAfterTomorrow), '2800');
          startNextDay();
          await save(tester);

          expect(bloc.savedSchedules, [
            KcalScheduleEntity(
              dateTargets: const {
                '2026-12-22': 2500,
                '2026-12-23': 700,
                '2026-12-24': 2400,
                '2026-12-25': 2800,
              },
              paused: paused,
            ),
          ]);
        });
      }

      testWidgets('a stored date that was removed and then ended stays, and '
          'a new one is dropped', (tester) async {
        var bloc = await openLate(tester, dates: {'2026-12-23': 2600});
        await tester.tap(find.byTooltip('Remove $today'));
        await tester.pumpAndSettle();
        startNextDay();
        await save(tester);
        expect(bloc.savedSchedules.single.dateTargets, {'2026-12-23': 2600});

        bloc = await openLate(tester);
        await pick(tester, '23');
        await tester.enterText(field(today), '2600');
        startNextDay();
        await save(tester);
        expect(bloc.savedSchedules, [KcalScheduleEntity.none]);
      });

      testWidgets('an entry that is refused does not hold up the save once '
          'its date ended', (tester) async {
        final bloc = await openLate(tester, dates: {'2026-12-23': 2600});
        await tester.enterText(field(today), '100');
        await save(tester);
        expect(bloc.savedSchedules, isEmpty);
        expect(find.byType(LowKcalWarningCard), findsOneWidget);

        startNextDay();
        await save(tester);
        expect(bloc.savedSchedules.single.dateTargets, {'2026-12-23': 2600});
      });

      testWidgets('a refused entry of another date keeps the screen open, '
          'without the date that ended', (tester) async {
        final bloc = await openLate(tester, dates: {'2026-12-23': 2600});
        await pick(tester, '25');
        await tester.enterText(field(dayAfterTomorrow), '100');
        startNextDay();
        await save(tester);
        expect(bloc.savedSchedules, isEmpty);
        expect(field(today), findsNothing);

        await tester.enterText(field(dayAfterTomorrow), '2800');
        await tester.pumpAndSettle();
        await save(tester);
        expect(bloc.savedSchedules.single.dateTargets, {
          '2026-12-23': 2600,
          '2026-12-25': 2800,
        });
      });

      testWidgets('a retry after a failed save drops it too', (tester) async {
        final bloc = await openLate(tester, dates: {'2026-12-23': 2600});
        bloc.fails = true;
        await tester.enterText(field(today), '2900');
        await save(tester);
        expect(textOf(tester, today), '2900');

        bloc.fails = false;
        startNextDay();
        await save(tester);
        expect(bloc.savedSchedules.single.dateTargets, {'2026-12-23': 2600});
      });

      testWidgets('Reset before that still clears every date', (tester) async {
        final bloc = await openLate(
          tester,
          dates: {'2026-12-22': 2500, '2026-12-23': 2600},
        );
        await tester.tap(find.text('Reset'));
        await tester.pumpAndSettle();
        startNextDay();
        await save(tester);
        expect(bloc.savedSchedules, [KcalScheduleEntity.none]);
      });

      testWidgets('a clock set back keeps the dates already past', (
        tester,
      ) async {
        final bloc = await openLate(
          tester,
          dates: {'2026-12-22': 2500, '2026-12-24': 2800},
        );
        DayBoundaryCalc.clock = () => DateTime(2026, 12, 22, 12);
        await save(tester);
        expect(bloc.savedSchedules.single.dateTargets, {
          '2026-12-22': 2500,
          '2026-12-24': 2800,
        });
      });
    });

    testWidgets('are cleared by Reset, past ones too', (tester) async {
      final bloc = await open(
        tester,
        dates: {'2026-12-22': 2500, '2026-12-24': 2800},
      );
      await tester.tap(find.text('Reset'));
      await tester.pumpAndSettle();
      expect(field(christmasEve), findsNothing);
      await save(tester);
      expect(bloc.savedSchedules, [KcalScheduleEntity.none]);
    });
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
    await open(
      tester,
      locale: const Locale('de'),
      textScale: 2,
      dates: {'2026-12-24': 2800},
    );
    expect(find.text('Donnerstag'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
