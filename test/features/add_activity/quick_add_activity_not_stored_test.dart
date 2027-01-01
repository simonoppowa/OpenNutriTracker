import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/domain/usecase/log_user_activity_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/add_activity/presentation/widgets/quick_add_activity_bottom_sheet.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../helpers/fake_reload_blocs.dart';
import '../../helpers/test_l10n.dart';

/// A quick add that was not stored says so where the user can read it: in
/// the sheet while it is open, since the sheet covers the snackbars of the
/// page below, and in a snackbar once it is closed.
void main() {
  late _FakeLogActivity log;
  late ReloadRecorder reloads;

  final sheet = find.byType(QuickAddActivityBottomSheet);
  final notSaved = find.text(l10nEn.infoIntakeNotSavedLabel);
  final profileChanged = find.text(l10nEn.infoIntakeProfileChangedLabel);
  final added = find.text(l10nEn.quickAddActivityAddedSnack);

  setUp(() {
    log = _FakeLogActivity();
    locator.registerSingleton<LogUserActivityUsecase>(log);
    reloads = ReloadRecorder()
      ..register()
      ..registerHome();
  });

  tearDown(() async => locator.reset());

  Finder submitButton() =>
      find.bySemanticsIdentifier('quick-add-activity-submit');

  Finder field(String name) => find.descendant(
    of: find.bySemanticsIdentifier('quick-add-activity-$name'),
    matching: find.byType(EditableText),
  );

  String typed(WidgetTester tester, String name) =>
      tester.widget<EditableText>(field(name)).controller.text;

  Finder inSheet(Finder finder) => find.descendant(of: sheet, matching: finder);

  Finder inSnackBar(Finder finder) =>
      find.descendant(of: find.byType(SnackBar), matching: finder);

  /// Main screen, activity page and the filled sheet on top, as in the app.
  Future<void> openFilledSheet(
    WidgetTester tester, {
    EnergyUnit energyUnit = EnergyUnit.kcal,
  }) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(energyUnit: energyUnit),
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
              builder: (_) => const Scaffold(body: Text('activity page')),
            ),
          ],
          onGenerateRoute: (_) => null,
        ),
      ),
    );
    await tester.pumpAndSettle();
    unawaited(
      showModalBottomSheet<void>(
        context: tester.element(find.text('activity page')),
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) =>
            QuickAddActivityBottomSheet(day: DateTime(2026, 10, 14)),
      ),
    );
    await tester.pumpAndSettle();
    // The keyboard, which covers a snackbar too.
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.enterText(field('name'), 'Climbing');
    await tester.enterText(field('energy'), '150');
    await tester.enterText(field('duration'), '45');
    await tester.pumpAndSettle();
    await tester.ensureVisible(submitButton());
    await tester.pumpAndSettle();
  }

  testWidgets('a failed save says so in the sheet, keeps what was typed and '
      'can be tried again', (tester) async {
    await openFilledSheet(tester);

    log.fail = true;
    await tester.tap(submitButton());
    await tester.pumpAndSettle();

    expect(inSheet(notSaved).hitTestable(), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(typed(tester, 'name'), 'Climbing');
    expect(typed(tester, 'energy'), '150');
    expect(typed(tester, 'duration'), '45');
    expect(added, findsNothing);
    expect(reloads.log, isEmpty);

    log.fail = false;
    await tester.ensureVisible(submitButton());
    await tester.tap(submitButton());
    await tester.pumpAndSettle();

    final activity = log.logged.single;
    expect(activity.physicalActivityEntity.customName, 'Climbing');
    expect(activity.burnedKcal, 150);
    expect(activity.duration, 45);
    expect(notSaved, findsNothing);
    expect(inSnackBar(added), findsOneWidget);
    expect(find.text('main screen'), findsOneWidget);
    expect(reloads.diaryReloaded, isTrue);
  });

  testWidgets('energy typed in Wh is stored in kcal', (tester) async {
    await openFilledSheet(tester, energyUnit: EnergyUnit.wh);
    expect(find.textContaining(l10nEn.quickAddActivityEnergyLabelWh), findsOneWidget);

    await tester.tap(submitButton());
    await tester.pumpAndSettle();

    // 150 Wh is 540 kJ.
    expect(log.logged.single.burnedKcal, closeTo(540 / 4.184, 1e-9));
    expect(log.logged.single.userKcal, closeTo(540 / 4.184, 1e-9));
  });

  testWidgets('the message of the last attempt goes away while the next one '
      'runs', (tester) async {
    await openFilledSheet(tester);
    log.fail = true;
    await tester.tap(submitButton());
    await tester.pumpAndSettle();
    expect(notSaved, findsOneWidget);

    log
      ..fail = false
      ..gate = Completer<void>();
    await tester.ensureVisible(submitButton());
    await tester.tap(submitButton());
    await tester.pump();
    expect(notSaved, findsNothing);

    log.gate!.complete();
    await tester.pumpAndSettle();
    expect(log.logged, hasLength(1));
  });

  testWidgets('a second tap while saving does not log it twice', (
    tester,
  ) async {
    await openFilledSheet(tester);
    log.gate = Completer<void>();

    await tester.tap(submitButton());
    // Once in the same frame, once with the spinner showing.
    await tester.tap(submitButton());
    await tester.pump();
    await tester.tap(submitButton(), warnIfMissed: false);
    await tester.pump();
    expect(log.calls, 1);

    log.gate!.complete();
    await tester.pumpAndSettle();
    expect(log.logged, hasLength(1));
    expect(sheet, findsNothing);
  });

  testWidgets('a stored activity is not reported as not added when the '
      'refresh after it fails, and a second tap does not log it again', (
    tester,
  ) async {
    locator.unregister<HomeBloc>();
    await openFilledSheet(tester);

    // The refresh fails after the tap has returned, so only its zone sees it.
    final errors = <Object>[];
    runZonedGuarded(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed!,
      (error, _) => errors.add(error),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(errors, [isStateError]);
    expect(log.logged, hasLength(1));
    expect(notSaved, findsNothing);

    await tester.tap(submitButton(), warnIfMissed: false);
    await tester.pump(const Duration(seconds: 1));
    expect(log.logged, hasLength(1));
  });

  testWidgets('a write that a profile switch dropped says so in the sheet, '
      'and can be tried again', (tester) async {
    await openFilledSheet(tester);

    final otherWrite = Completer<void>();
    unawaited(withTrackedDayLock(() => otherWrite.future));
    final switched = withProfileSwitchLock(() async {});
    await tester.tap(submitButton());
    await tester.pump();
    otherWrite.complete();
    await switched;
    await tester.pumpAndSettle();

    expect(log.logged, isEmpty);
    expect(inSheet(profileChanged).hitTestable(), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(typed(tester, 'energy'), '150');

    await tester.ensureVisible(submitButton());
    await tester.tap(submitButton());
    await tester.pumpAndSettle();
    expect(log.logged, hasLength(1));
    expect(sheet, findsNothing);
  });

  // The sheet stays mounted while it slides out, so both moments count.
  for (final (moment, wait) in [
    ('sliding out', const Duration(milliseconds: 50)),
    ('gone', const Duration(seconds: 1)),
  ]) {
    group('closed while saving, the sheet $moment:', () {
      Future<void> closeWhileSaving(WidgetTester tester) async {
        await openFilledSheet(tester);
        log.gate = Completer<void>();
        await tester.tap(submitButton());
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
        log.gate!.completeError(StateError('disk full'));
        await tester.pumpAndSettle();

        expect(inSnackBar(notSaved), findsOneWidget);
        expect(find.text('activity page'), findsOneWidget);
        expect(log.logged, isEmpty);
        expect(reloads.log, isEmpty);
      });

      testWidgets('a success shows in a snackbar and leaves the page below '
          'open', (tester) async {
        await closeWhileSaving(tester);
        log.gate!.complete();
        await tester.pumpAndSettle();

        expect(log.logged, hasLength(1));
        expect(inSnackBar(added), findsOneWidget);
        expect(find.text('activity page'), findsOneWidget);
        expect(reloads.diaryReloaded, isTrue);
      });
    });
  }

  testWidgets('closed while waiting behind a profile switch, the dropped '
      'write shows in a snackbar', (tester) async {
    await openFilledSheet(tester);
    final otherWrite = Completer<void>();
    unawaited(withTrackedDayLock(() => otherWrite.future));
    final switched = withProfileSwitchLock(() async {});
    await tester.tap(submitButton());
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);

    otherWrite.complete();
    await switched;
    await tester.pumpAndSettle();

    expect(log.logged, isEmpty);
    expect(inSnackBar(profileChanged), findsOneWidget);
  });
}

/// Writes as the real use case does: under the lock, all or nothing.
class _FakeLogActivity extends Fake implements LogUserActivityUsecase {
  final logged = <UserActivityEntity>[];
  int calls = 0;
  bool fail = false;

  /// Holds the write open until completed; create it inside the test body.
  Completer<void>? gate;

  @override
  Future<void> logActivity(
    UserActivityEntity activity, {
    required DateTime day,
  }) => withTrackedDayLock(() async {
    calls++;
    await gate?.future;
    if (fail) throw StateError('disk full');
    logged.add(activity);
  });
}
