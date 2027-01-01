import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/add_meal/presentation/log_time.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/quick_add_bottom_sheet.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../../helpers/fake_hive_db_provider.dart';
import '../../../../helpers/fake_reload_blocs.dart';
import '../../../../helpers/hive_test_setup.dart';
import '../../../../helpers/test_l10n.dart';

/// A quick add that was not stored says so in the sheet, keeps what was
/// typed, and leaves nothing behind that a retry would count twice. Runs on
/// real boxes, since the last part is about what they hold.
void main() {
  final day = DateTime.utc(2026, 10, 14);
  var boxTag = 0;

  late Box<IntakeDBO> intakes;
  late Box<TrackedDayDBO> days;
  late _FailingAddIntake addIntake;
  late _FailingAddTrackedDay addTrackedDay;
  late ReloadRecorder reloads;

  final sheet = find.byType(QuickAddBottomSheet);
  final notSaved = find.text(l10nEn.infoIntakeNotSavedLabel);
  final profileChanged = find.text(l10nEn.infoIntakeProfileChangedLabel);
  final added = find.text(l10nEn.quickAddAddedSnack(l10nEn.lunchLabel));

  setUpAll(registerHiveAdaptersOnce);

  setUp(() async {
    final tag = boxTag++;
    Future<Box<T>> open<T>(String name) =>
        Hive.openBox<T>('quick_add_${name}_$tag', bytes: Uint8List(0));
    intakes = await open('intake');
    days = await open('day');
    final db = FakeHiveDBProvider(
      intakeBox: intakes,
      trackedDayBox: days,
      configBox: await open<ConfigDBO>('config'),
    );
    final dayRepository = TrackedDayRepository(TrackedDayDataSource(db));
    addIntake = _FailingAddIntake(IntakeRepository(IntakeDataSource(db)));
    addTrackedDay = _FailingAddTrackedDay(dayRepository);
    locator
      ..registerSingleton<AddIntakeUsecase>(addIntake)
      ..registerSingleton<AddTrackedDayUsecase>(addTrackedDay)
      ..registerSingleton<GetTrackedDayUsecase>(
        GetTrackedDayUsecase(dayRepository),
      )
      ..registerSingleton<GetKcalGoalUsecase>(_KcalGoal())
      ..registerSingleton<GetMacroGoalUsecase>(_MacroGoals());
    reloads = ReloadRecorder()
      ..register()
      ..registerHome();
  });

  tearDown(() async => locator.reset());

  Finder submit() => find.bySemanticsIdentifier('quick-add-submit');

  Finder field(String name) => find.descendant(
    of: find.bySemanticsIdentifier('quick-add-$name'),
    matching: find.byType(EditableText),
  );

  Finder inSheet(Finder finder) => find.descendant(of: sheet, matching: finder);

  Finder inSnackBar(Finder finder) =>
      find.descendant(of: find.byType(SnackBar), matching: finder);

  Future<void> tapSubmit(WidgetTester tester) async {
    await tester.ensureVisible(submit());
    await tester.tap(submit());
    await tester.pumpAndSettle();
  }

  /// Main screen, add-food page and the filled sheet on top, as in the app.
  /// [logTime] is the add-food screen's, with another day picked than the one
  /// it was opened for.
  Future<void> openFilledSheet(WidgetTester tester, {LogTime? logTime}) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          initialRoute: NavigationOptions.mainRoute,
          onGenerateInitialRoutes: (_) => [
            MaterialPageRoute<void>(
              settings: const RouteSettings(name: NavigationOptions.mainRoute),
              builder: (_) => const Scaffold(body: Text('main screen')),
            ),
            MaterialPageRoute<void>(
              builder: (_) => const Scaffold(body: Text('add page')),
            ),
          ],
          onGenerateRoute: (_) => null,
        ),
      ),
    );
    await tester.pumpAndSettle();
    unawaited(
      showQuickAddBottomSheet(
        tester.element(find.text('add page')),
        intakeType: IntakeTypeEntity.lunch,
        day: day,
        logTime: logTime,
      ),
    );
    await tester.pumpAndSettle();
    // The keyboard, which covers a snackbar too.
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.enterText(field('title'), 'Cake');
    await tester.enterText(field('energy'), '350');
    await tester.enterText(field('carbs'), '40');
    await tester.enterText(field('fat'), '15');
    await tester.enterText(field('protein'), '5');
    await tester.pumpAndSettle();
  }

  void expectTypedInputKept(WidgetTester tester) {
    expect(
      [
        for (final name in ['title', 'energy', 'carbs', 'fat', 'protein'])
          tester.widget<EditableText>(field(name)).controller.text,
      ],
      ['Cake', '350', '40', '15', '5'],
    );
  }

  /// The day's totals are those of [before] plus [cakes] logged cakes.
  void expectLogged(int cakes, {double before = 0}) {
    expect(intakes.values.map((intake) => intake.meal.name), [
      for (var i = 0; i < cakes; i++) 'Cake',
    ]);
    final row = days.values.single;
    expect(row.caloriesTracked, before + cakes * 350);
    expect(row.carbsTracked ?? 0, before / 10 + cakes * 40);
    expect(row.fatTracked ?? 0, before / 20 + cakes * 15);
    expect(row.proteinTracked ?? 0, before / 25 + cakes * 5);
  }

  for (final (step, fail) in [
    ('storing the food', () => addIntake.fail = true),
    ('adding the calories', () => addTrackedDay.failCalories = true),
    ('adding the macros', () => addTrackedDay.failMacros = true),
  ]) {
    for (final before in [0.0, 500.0]) {
      testWidgets('$step fails: the sheet says so, and a retry logs the food '
          'once (${before == 0 ? 'new' : 'tracked'} day)', (tester) async {
        if (before > 0) {
          await days.put(
            '2026-10-14',
            TrackedDayDBO(
              day: day,
              calorieGoal: 2000,
              caloriesTracked: before,
              carbsTracked: before / 10,
              fatTracked: before / 20,
              proteinTracked: before / 25,
            ),
          );
        }
        await openFilledSheet(tester);
        fail();
        await tapSubmit(tester);

        expect(inSheet(notSaved).hitTestable(), findsOneWidget);
        expect(find.byType(SnackBar), findsNothing);
        expectTypedInputKept(tester);
        expectLogged(0, before: before);
        expect(reloads.log, isEmpty);

        await tapSubmit(tester);

        expectLogged(1, before: before);
        expect(sheet, findsNothing);
        expect(inSnackBar(added), findsOneWidget);
        expect(find.text('main screen'), findsOneWidget);
        expect(reloads.log, contains('LoadItemsEvent'));
        expect(reloads.diaryReloaded, isTrue);
      });
    }
  }

  group('with another day picked', () {
    // A Saturday, three days before the day the screen was opened for.
    final picked = DateTime(2026, 10, 10, 20);

    double kcalOn(String day) => days.get(day)?.caloriesTracked ?? 0;

    for (final (step, fail) in [
      ('storing the food', () => addIntake.fail = true),
      ('adding the calories', () => addTrackedDay.failCalories = true),
      ('adding the macros', () => addTrackedDay.failMacros = true),
    ]) {
      for (final before in [0.0, 500.0]) {
        testWidgets('$step fails: both days keep their totals, and a retry '
            'counts on the picked one ($before kcal before)', (tester) async {
          final logTime = LogTime(picked);
          addTearDown(logTime.dispose);
          await days.put(
            '2026-10-14',
            TrackedDayDBO(day: day, calorieGoal: 2000, caloriesTracked: 900),
          );
          if (before > 0) {
            await days.put(
              '2026-10-10',
              TrackedDayDBO(
                day: DateTime(2026, 10, 10),
                calorieGoal: 2000,
                caloriesTracked: before,
              ),
            );
          }
          await openFilledSheet(tester, logTime: logTime);
          fail();
          await tapSubmit(tester);

          expect(inSheet(notSaved).hitTestable(), findsOneWidget);
          expect(intakes.values, isEmpty);
          expect(kcalOn('2026-10-14'), 900);
          expect(kcalOn('2026-10-10'), before);

          await tapSubmit(tester);

          expect(intakes.values.single.dateTime, picked);
          expect(kcalOn('2026-10-14'), 900);
          expect(kcalOn('2026-10-10'), before + 350);
        });
      }
    }

    testWidgets('a new row gets the goal of the picked weekday', (
      tester,
    ) async {
      final logTime = LogTime(picked);
      addTearDown(logTime.dispose);
      await openFilledSheet(tester, logTime: logTime);
      await tapSubmit(tester);

      expect(days.get('2026-10-10')!.calorieGoal, 2600);
    });
  });

  testWidgets('totals that cannot be put back still leave no food behind', (
    tester,
  ) async {
    await openFilledSheet(tester);
    addTrackedDay
      ..failMacros = true
      ..failRestore = true;
    await tapSubmit(tester);

    expect(inSheet(notSaved).hitTestable(), findsOneWidget);
    expectTypedInputKept(tester);
    expect(intakes.values, isEmpty);

    await tapSubmit(tester);
    expect(intakes.values, hasLength(1));
    expect(sheet, findsNothing);
  });

  testWidgets('a write that a profile switch dropped says so in the sheet, '
      'and can be tried again', (tester) async {
    await openFilledSheet(tester);

    final otherWrite = Completer<void>();
    unawaited(withTrackedDayLock(() => otherWrite.future));
    final switched = withProfileSwitchLock(() async {});
    await tester.ensureVisible(submit());
    await tester.tap(submit());
    await tester.pump();
    otherWrite.complete();
    await switched;
    await tester.pumpAndSettle();

    expect(intakes.values, isEmpty);
    expect(days.values, isEmpty);
    expect(inSheet(profileChanged).hitTestable(), findsOneWidget);
    expectTypedInputKept(tester);

    await tapSubmit(tester);
    expectLogged(1);
    expect(sheet, findsNothing);
  });

  testWidgets('the message goes away while the next attempt runs, and a '
      'second tap does not log the food twice', (tester) async {
    await openFilledSheet(tester);
    addIntake.fail = true;
    await tapSubmit(tester);
    expect(notSaved, findsOneWidget);

    addIntake.gate = Completer<void>();
    await tester.ensureVisible(submit());
    await tester.tap(submit());
    // Once in the same frame, once with the spinner showing.
    await tester.tap(submit());
    await tester.pump();
    expect(notSaved, findsNothing);
    await tester.tap(submit(), warnIfMissed: false);
    await tester.pump();

    addIntake.gate!.complete();
    await tester.pumpAndSettle();
    expectLogged(1);
  });

  testWidgets('a stored food is not reported as not added when the refresh '
      'after it fails', (tester) async {
    locator.unregister<HomeBloc>();
    await openFilledSheet(tester);

    // The refresh fails after the tap has returned, so only its zone sees it.
    final errors = <Object>[];
    runZonedGuarded(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed!,
      (error, _) => errors.add(error),
    );
    await tester.pumpAndSettle();

    expect(errors, [isStateError]);
    expectLogged(1);
    expect(notSaved, findsNothing);
    expect(sheet, findsNothing);
    expect(inSnackBar(added), findsOneWidget);
  });

  // Emptied while the save runs, the form closes without asking. It stays
  // mounted while it slides out, so both moments count.
  for (final (moment, wait) in [
    ('sliding out', const Duration(milliseconds: 50)),
    ('gone', const Duration(seconds: 1)),
  ]) {
    group('closed while saving, the sheet $moment:', () {
      Future<void> closeWhileSaving(WidgetTester tester) async {
        await openFilledSheet(tester);
        addIntake.gate = Completer<void>();
        await tester.ensureVisible(submit());
        await tester.tap(submit());
        await tester.pump();
        for (final name in ['title', 'energy', 'carbs', 'fat', 'protein']) {
          await tester.enterText(field(name), '');
        }
        await tester.pump();
        await tester.binding.handlePopRoute();
        await tester.pump();
        await tester.pump(wait);
        expect(
          sheet,
          moment == 'gone' ? findsNothing : findsOneWidget,
          reason: 'the moment under test',
        );
      }

      testWidgets('a failure shows in a snackbar', (tester) async {
        await closeWhileSaving(tester);
        addIntake.gate!.completeError(StateError('disk full'));
        await tester.pumpAndSettle();

        expectLogged(0);
        expect(inSnackBar(notSaved), findsOneWidget);
        expect(find.text('add page'), findsOneWidget);
      });

      testWidgets('a success shows in a snackbar and leaves the page below '
          'open', (tester) async {
        await closeWhileSaving(tester);
        addIntake.gate!.complete();
        await tester.pumpAndSettle();

        expectLogged(1);
        expect(inSnackBar(added), findsOneWidget);
        expect(find.text('add page'), findsOneWidget);
        expect(reloads.diaryReloaded, isTrue);
      });
    });
  }
}

/// Fails once where told to, before anything is stored: Hive takes an entry
/// it could not write back out of the box.
class _FailingAddIntake extends AddIntakeUsecase {
  bool fail = false;

  /// Holds the write open until completed; create it inside the test body.
  Completer<void>? gate;

  _FailingAddIntake(super.repository);

  @override
  Future<void> addIntake(IntakeEntity intakeEntity) async {
    if (fail) {
      fail = false;
      throw StateError('intake');
    }
    await gate?.future;
    await super.addIntake(intakeEntity);
  }
}

/// Fails once where told to, after the row has already been changed: Hive
/// keeps the changed object in memory when the write to disk fails.
class _FailingAddTrackedDay extends AddTrackedDayUsecase {
  bool failCalories = false;
  bool failMacros = false;
  bool failRestore = false;

  _FailingAddTrackedDay(super.repository);

  @override
  Future<void> addDayCaloriesTracked(
    DateTime day,
    double caloriesTracked,
  ) async {
    await super.addDayCaloriesTracked(day, caloriesTracked);
    if (failCalories) {
      failCalories = false;
      throw StateError('calories');
    }
  }

  @override
  Future<void> addDayMacrosTracked(
    DateTime day, {
    double? carbsTracked,
    double? fatTracked,
    double? proteinTracked,
  }) async {
    await super.addDayMacrosTracked(
      day,
      carbsTracked: carbsTracked,
      fatTracked: fatTracked,
      proteinTracked: proteinTracked,
    );
    if (failMacros) {
      failMacros = false;
      throw StateError('macros');
    }
  }

  @override
  Future<void> reconcileDayTracked(
    DateTime day,
    double calories,
    double carbs,
    double fat,
    double protein,
  ) async {
    if (failRestore) throw StateError('restore');
    await super.reconcileDayTracked(day, calories, carbs, fat, protein);
  }
}

class _KcalGoal extends Fake implements GetKcalGoalUsecase {
  @override
  Future<double> getKcalGoal({
    UserEntity? userEntity,
    double? totalKcalActivitiesParam,
    double? kcalUserAdjustment,
    DateTime? day,
    bool applySchedule = true,
  }) async => day?.weekday == DateTime.saturday ? 2600 : 2000;
}

class _MacroGoals extends Fake implements GetMacroGoalUsecase {
  @override
  Future<double> getCarbsGoal(double totalCalorieGoal) async => 200;

  @override
  Future<double> getFatsGoal(double totalCalorieGoal) async => 60;

  @override
  Future<double> getProteinsGoal(double totalCalorieGoal) async => 90;
}
