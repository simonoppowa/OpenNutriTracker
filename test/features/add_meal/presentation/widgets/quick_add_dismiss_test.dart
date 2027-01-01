import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/add_meal/presentation/log_tray.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/quick_add_bottom_sheet.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../../helpers/test_l10n.dart';

/// Holds the save open at its first step until [gate] is completed, then
/// fails when it completes with an error.
class _GatedGetTrackedDayUsecase extends Fake implements GetTrackedDayUsecase {
  final gate = Completer<TrackedDayEntity?>();

  @override
  Future<TrackedDayEntity?> getTrackedDay(DateTime day) => gate.future;
}

/// #1673: a tap beside the Quick Add form, a swipe or Back must not throw
/// away what was typed.
void main() {
  Future<void> openSheet(WidgetTester tester, {LogTray? tray}) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showQuickAddBottomSheet(
                  context,
                  intakeType: IntakeTypeEntity.lunch,
                  day: DateTime(2026, 12, 24),
                  logTray: tray,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(QuickAddBottomSheet), findsOneWidget);
  }

  Finder field(String identifier) => find.descendant(
    of: find.bySemanticsIdentifier(identifier),
    matching: find.byType(TextField),
  );

  Future<void> type(WidgetTester tester, String identifier, String text) async {
    await tester.enterText(field(identifier), text);
    await tester.pumpAndSettle();
  }

  final sheet = find.byType(QuickAddBottomSheet);
  final prompt = find.text(l10nEn.discardChangesTitle);

  final dismissals = <String, Future<void> Function(WidgetTester)>{
    'a tap beside it': (tester) => tester.tapAt(const Offset(200, 20)),
    'Back': (tester) => tester.binding.handlePopRoute(),
    'a fling down on the title': (tester) => tester.fling(
      find.text(l10nEn.quickAddBottomSheetTitle),
      const Offset(0, 300),
      1500,
    ),
    'a slow drag down on the title': (tester) => tester.timedDrag(
      find.text(l10nEn.quickAddBottomSheetTitle),
      // Past half of the sheet, where it closes on release.
      const Offset(0, 480),
      const Duration(seconds: 2),
    ),
    'a fling down on the handle': (tester) => tester.flingFrom(
      tester.getTopLeft(find.byType(BottomSheet)) + const Offset(206, 24),
      const Offset(0, 300),
      1500,
    ),
    'the handle\'s screen reader action': (tester) async {
      final handle = tester.getSemantics(
        find.bySemanticsIdentifier('quick-add-drag-handle'),
      );
      handle.owner!.performAction(handle.id, SemanticsAction.tap);
    },
  };

  for (final MapEntry(key: name, value: dismiss) in dismissals.entries) {
    testWidgets('$name closes an empty form at once', (tester) async {
      await openSheet(tester);

      await dismiss(tester);
      await tester.pumpAndSettle();

      expect(prompt, findsNothing);
      expect(sheet, findsNothing);
    });

    testWidgets('$name asks before dropping a filled form', (tester) async {
      await openSheet(tester);
      await type(tester, 'quick-add-title', 'Cake');

      await dismiss(tester);
      await tester.pumpAndSettle();

      expect(prompt, findsOneWidget);
      await tester.tap(find.text(l10nEn.dialogCancelLabel));
      await tester.pumpAndSettle();
      expect(prompt, findsNothing);
      expect(sheet, findsOneWidget);
      expect(find.text('Cake').hitTestable(), findsOneWidget);

      await dismiss(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10nEn.discardChangesConfirmLabel));
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
    });
  }

  // Every field counts, not only the two that enable Add.
  for (final identifier in [
    'quick-add-title',
    'quick-add-energy',
    'quick-add-carbs',
    'quick-add-fat',
    'quick-add-protein',
  ]) {
    testWidgets('$identifier alone is worth asking about', (tester) async {
      await openSheet(tester);
      await type(tester, identifier, '12');

      await tester.tapAt(const Offset(200, 20));
      await tester.pumpAndSettle();
      expect(prompt, findsOneWidget);
    });
  }

  testWidgets('a second stray tap closes the question, not the form', (
    tester,
  ) async {
    await openSheet(tester);
    await type(tester, 'quick-add-title', 'Cake');

    await tester.tapAt(const Offset(200, 20));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(200, 20));
    await tester.pumpAndSettle();

    expect(prompt, findsNothing);
    expect(sheet, findsOneWidget);
    expect(find.text('Cake'), findsOneWidget);
  });

  testWidgets('a swipe down that turns back up does not ask', (tester) async {
    await openSheet(tester);
    await type(tester, 'quick-add-title', 'Cake');

    final gesture = await tester.startGesture(
      tester.getCenter(find.text(l10nEn.quickAddBottomSheetTitle)),
    );
    var time = Duration.zero;
    Future<void> move(double dy) async {
      time += const Duration(milliseconds: 10);
      await gesture.moveBy(Offset(0, dy), timeStamp: time);
    }

    for (var i = 0; i < 20; i++) {
      await move(15);
    }
    // Still 180 px below the start when it is let go, but on its way up.
    for (var i = 0; i < 8; i++) {
      await move(-15);
    }
    await gesture.up(timeStamp: time);
    await tester.pumpAndSettle();

    expect(prompt, findsNothing);
    expect(sheet, findsOneWidget);
  });

  testWidgets('with the keyboard up, a swipe on the handle asks', (
    tester,
  ) async {
    await openSheet(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 480);
    await type(tester, 'quick-add-title', 'Cake');

    await tester.fling(
      find.bySemanticsIdentifier('quick-add-drag-handle'),
      const Offset(0, 300),
      1500,
    );
    await tester.pumpAndSettle();

    expect(prompt, findsOneWidget);
  });

  // With the keyboard up the sheet is as tall as it may get, and its handle
  // must not end up under the status bar, where nothing can touch it.
  group('below a status bar, with the keyboard up', () {
    Finder handle() => find.bySemanticsIdentifier('quick-add-drag-handle');

    Future<void> openBelowStatusBar(WidgetTester tester) async {
      await openSheet(tester);
      tester.view.physicalSize = const Size(402, 874);
      tester.view.padding = const FakeViewPadding(top: 62);
      tester.view.viewPadding = const FakeViewPadding(top: 62, bottom: 34);
      tester.view.viewInsets = const FakeViewPadding(bottom: 336);
      await tester.pumpAndSettle();
    }

    Future<void> flingHandle(WidgetTester tester) async {
      await tester.flingFrom(
        tester.getCenter(handle()),
        const Offset(0, 300),
        1500,
      );
      await tester.pumpAndSettle();
    }

    testWidgets('the handle is below the status bar', (tester) async {
      await openBelowStatusBar(tester);

      expect(tester.getRect(handle()).top, 62);
    });

    testWidgets('a fling on the handle closes an empty form', (tester) async {
      await openBelowStatusBar(tester);

      await flingHandle(tester);

      expect(prompt, findsNothing);
      expect(sheet, findsNothing);
    });

    testWidgets('a fling on the handle asks about typed text', (tester) async {
      await openBelowStatusBar(tester);
      await type(tester, 'quick-add-title', 'Cake');

      await flingHandle(tester);

      expect(prompt, findsOneWidget);
      expect(sheet, findsOneWidget);
    });
  });

  // A screen reader scroll reaches every vertical drag that publishes its
  // semantics. The one that closes the form must not be among them.
  for (final keyboard in [0.0, 480.0]) {
    testWidgets('a screen reader scroll does not ask about a filled form '
        '(keyboard $keyboard)', (tester) async {
      await openSheet(tester);
      tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
      await type(tester, 'quick-add-title', 'Cake');

      var scrolls = 0;
      for (final action in [
        SemanticsAction.scrollUp,
        SemanticsAction.scrollDown,
      ]) {
        final nodes = find.semantics.byAction(action).evaluate().toList();
        for (final node in nodes) {
          node.owner!.performAction(node.id, action);
          scrolls++;
          await tester.pumpAndSettle();
          expect(prompt, findsNothing, reason: '$action');
        }
      }
      // Above the keyboard the fields do not fit, and scroll both ways.
      expect(scrolls, keyboard > 0 ? 2 : 0);
      expect(sheet, findsOneWidget);
      expect(find.text('Cake'), findsOneWidget);
    });
  }

  testWidgets('a form cleared again closes at once', (tester) async {
    await openSheet(tester);
    await type(tester, 'quick-add-title', 'Cake');
    await type(tester, 'quick-add-title', '  ');

    await tester.tapAt(const Offset(200, 20));
    await tester.pumpAndSettle();

    expect(prompt, findsNothing);
    expect(sheet, findsNothing);
  });

  testWidgets('adding to the list closes the filled form without asking', (
    tester,
  ) async {
    final tray = LogTray();
    addTearDown(tray.dispose);
    await openSheet(tester, tray: tray);
    await type(tester, 'quick-add-title', 'Cake');
    await type(tester, 'quick-add-energy', '350');

    await tester.tap(find.bySemanticsIdentifier('quick-add-add-to-list'));
    await tester.pumpAndSettle();

    expect(prompt, findsNothing);
    expect(sheet, findsNothing);
    expect(tray.items.single.meal.name, 'Cake');
  });

  testWidgets('while the entry is being saved, a tap beside it does nothing; '
      'after a failed save it asks again', (tester) async {
    final getTrackedDay = _GatedGetTrackedDayUsecase();
    locator.registerSingleton<GetTrackedDayUsecase>(getTrackedDay);
    addTearDown(locator.reset);
    await openSheet(tester);
    await type(tester, 'quick-add-title', 'Cake');
    await type(tester, 'quick-add-energy', '350');

    await tester.tap(find.bySemanticsIdentifier('quick-add-submit'));
    await tester.pump();
    await tester.tapAt(const Offset(200, 20));
    await tester.pump(const Duration(seconds: 1));
    expect(prompt, findsNothing);
    expect(sheet, findsOneWidget);

    getTrackedDay.gate.completeError(StateError('disk full'));
    await tester.pumpAndSettle();
    expect(find.text('Cake'), findsOneWidget);
    await tester.tapAt(const Offset(200, 20));
    await tester.pumpAndSettle();
    expect(prompt, findsOneWidget);
  });
}
