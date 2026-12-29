import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/presentation/widgets/year_of_birth_dialog.dart';
import 'package:opennutritracker/core/utils/bounds/ranges_const.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../helpers/test_l10n.dart';

/// The dialog's answer. Stays [_open] while nothing has been answered.
const _open = -1;

void main() {
  final now = DateTime.now();
  late int? answer;

  Future<void> open(
    WidgetTester tester, {
    DateTime? birthday,
    bool suggestsYear = true,
  }) async {
    answer = _open;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => answer = await showDialog<int>(
                context: context,
                builder: (_) => YearOfBirthDialog(
                  birthday: birthday,
                  suggestsYear: suggestsYear,
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> tapOk(WidgetTester tester) async {
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();
  }

  testWidgets('nothing entered yet: opens 30 years back', (tester) async {
    await open(tester);

    expect(find.text('${now.year - 30}'), findsOneWidget);
    await tapOk(tester);
    expect(answer, now.year - 30);
  });

  testWidgets('without a suggestion OK waits for a picked year (#1754)', (
    tester,
  ) async {
    await open(tester, suggestsYear: false);

    final suggested = find.text('${now.year - 30}');
    expect(suggested.hitTestable(), findsOneWidget);
    expect(
      tester.getSemantics(suggested),
      isSemantics(label: '${now.year - 30}', isSelected: false),
    );
    await tapOk(tester);
    expect(answer, _open);

    await tester.tap(suggested);
    await tester.pumpAndSettle();
    await tapOk(tester);
    expect(answer, now.year - 30);
  });

  testWidgets('it asks for no month or day', (tester) async {
    await open(tester, birthday: DateTime(1990, 3, 4));

    expect(find.byType(CalendarDatePicker), findsNothing);
    expect(find.textContaining('Mar'), findsNothing);
    expect(find.text(l10nEn.yearOfBirthHint), findsOneWidget);
    expect(find.bySemanticsIdentifier('year-of-birth-grid'), findsOneWidget);
  });

  testWidgets('a tapped year waits for OK', (tester) async {
    await open(tester, birthday: DateTime(1990, 3, 4));

    await tester.tap(find.text('1992'));
    await tester.pumpAndSettle();
    expect(answer, _open);
    await tapOk(tester);
    expect(answer, 1992);
  });

  testWidgets('Cancel and a tap outside both answer nothing', (tester) async {
    await open(tester, birthday: DateTime(1990, 3, 4));
    await tester.tap(find.text('1992'));
    await tester.tap(find.text(l10nEn.dialogCancelLabel));
    await tester.pumpAndSettle();
    expect(answer, isNull);

    await open(tester, birthday: DateTime(1990, 3, 4));
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(answer, isNull);
  });

  testWidgets('the latest year has nobody under 13 in it', (tester) async {
    await open(tester);
    await tester.drag(find.byType(GridView), const Offset(0, -9000));
    await tester.pumpAndSettle();

    expect(find.text('${now.year - 14}'), findsOneWidget);
    expect(find.text('${now.year - 13}'), findsNothing);

    await tester.tap(find.text('${now.year - 14}'));
    await tapOk(tester);
    expect(answer, now.year - 14);
  });

  testWidgets('the first year on offer can be reached and picked', (
    tester,
  ) async {
    final first = now.subtract(Ranges.maxAge).year;
    await open(tester);
    await tester.drag(find.byType(GridView), const Offset(0, 9000));
    await tester.pumpAndSettle();

    expect(find.text('${first - 1}'), findsNothing);
    await tester.tap(find.text('$first'));
    await tapOk(tester);
    expect(answer, first);
  });

  testWidgets('a screen reader hears which year is selected', (tester) async {
    await open(tester, birthday: DateTime(1990, 3, 4));
    await tester.tap(find.text('1992'));
    await tester.pumpAndSettle();

    SemanticsNode year(int year) => tester.getSemantics(find.text('$year'));
    expect(
      year(1992),
      isSemantics(
        label: '1992',
        isButton: true,
        isSelected: true,
        hasTapAction: true,
      ),
    );
    expect(
      year(1990),
      isSemantics(label: '1990', isSelected: false, hasTapAction: true),
    );
  });

  // Flutter's own YearPicker fails this one at any scale above 1.
  for (final scale in const [1.0, 1.3, 1.7, 2.0]) {
    testWidgets('at ${scale}x text it opens on the selected '
        'year and stays there after a tap', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await open(tester, birthday: DateTime(1990, 3, 4));
      expect(find.text('1990').hitTestable(), findsOneWidget);

      await tester.tap(find.text('1991'));
      await tester.pumpAndSettle();
      expect(find.text('1991').hitTestable(), findsOneWidget);
      await tapOk(tester);
      expect(answer, 1991);
    });
  }

  testWidgets('it says why the list ends where it does', (tester) async {
    await open(tester);

    expect(
      find.text(l10nEn.yearOfBirthMinimumAgeHint(13, '${now.year - 14}')),
      findsOneWidget,
    );
  });

  testWidgets('it gives no such reason when a stored year makes the list '
      'longer', (tester) async {
    await open(tester, birthday: DateTime(now.year - 13, 1, 1));

    for (final year in [now.year - 14, now.year - 13]) {
      expect(
        find.text(l10nEn.yearOfBirthMinimumAgeHint(13, '$year')),
        findsNothing,
      );
    }
  });

  for (final age in [13, 12, 0]) {
    testWidgets('a stored year whose people are $age stays on the list', (
      tester,
    ) async {
      await open(tester, birthday: DateTime(now.year - age, 1, 1));

      await tapOk(tester);
      expect(answer, now.year - age);
    });
  }

  testWidgets('turning the phone keeps the selected year in view', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await open(tester, birthday: DateTime(1990, 3, 4));

    tester.view.physicalSize = const Size(844, 390);
    await tester.pumpAndSettle();

    expect(find.text('1990').hitTestable(), findsOneWidget);
  });

  testWidgets('an impossible stored date still opens the dialog', (
    tester,
  ) async {
    // An older build accepted anything up to 2100.
    await open(tester, birthday: DateTime(2099, 5, 6));
    expect(tester.takeException(), isNull);
    await tapOk(tester);
    expect(answer, now.year - 14);

    await open(tester, birthday: DateTime(1800, 5, 6));
    expect(tester.takeException(), isNull);
    await tapOk(tester);
    expect(answer, now.subtract(Ranges.maxAge).year);
  });

  for (final size in const [Size(320, 568), Size(568, 320)]) {
    for (final scale in const [1.0, 2.0, 3.0]) {
      testWidgets('fits ${size.width.round()}x${size.height.round()} at '
          '${scale}x text', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        await open(tester, birthday: DateTime(1990, 3, 4));

        expect(tester.takeException(), isNull);
        await tapOk(tester);
        expect(answer, 1990);
      });
    }
  }
}
