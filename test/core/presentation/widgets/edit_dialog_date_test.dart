import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/edit_dialog.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../helpers/test_l10n.dart';

/// 40 g of a chocolate bar, typed in at 01:04 on the 13th.
final _bar = IntakeEntity(
  id: 'bar',
  unit: 'g',
  amount: 40,
  type: IntakeTypeEntity.snack,
  meal: MealEntity(
    code: null,
    name: 'Chocolate bar',
    url: null,
    mealQuantity: '100',
    mealUnit: 'g',
    servingQuantity: 100,
    servingUnit: 'g',
    servingSize: null,
    nutriments: MealNutrimentsEntity(
      energyKcal100: 500,
      carbohydrates100: 60,
      fat100: 30,
      proteins100: 5,
      sugars100: null,
      saturatedFat100: null,
      fiber100: null,
    ),
    source: MealSourceEntity.custom,
  ),
  dateTime: DateTime(2026, 12, 13, 1, 4),
);

/// A screen with one button that opens the dialog and keeps what it pops
/// with in [result].
Widget _app(List<IntakeEdit?> result) => MaterialApp(
  localizationsDelegates: const [
    S.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  supportedLocales: S.supportedLocales,
  builder: (context, child) => ChangeNotifierProvider(
    create: (_) => EnergyUnitProvider(usesKilojoules: false),
    child: MediaQuery(
      data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
      child: child!,
    ),
  ),
  home: Builder(
    builder: (context) => Scaffold(
      body: TextButton(
        onPressed: () async => result.add(
          await showDialog<IntakeEdit>(
            context: context,
            builder: (_) =>
                EditDialog(intakeEntity: _bar, usesImperialUnits: false),
          ),
        ),
        child: const Text('open'),
      ),
    ),
  ),
);

Future<void> _open(WidgetTester tester, List<IntakeEdit?> result) async {
  await tester.pumpWidget(_app(result));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

/// Picks the 12th in the date picker the dialog's date chip opens.
Future<void> _pickThe12th(WidgetTester tester) async {
  final date = find.bySemanticsIdentifier('edit-intake-date');
  // Below the energy and macros, which fill the test screen.
  await tester.ensureVisible(date);
  await tester.pumpAndSettle();
  await tester.tap(date);
  await tester.pumpAndSettle();
  final picker = find.byType(DatePickerDialog);
  await tester.tap(find.descendant(of: picker, matching: find.text('12')));
  // The dialog underneath has an OK of its own.
  await tester.tap(find.descendant(of: picker, matching: find.text('OK')));
  await tester.pumpAndSettle();
}

/// The dialog a tap on a logged entry opens. It used to change the amount
/// only; an entry typed in after midnight also needs its day put right.
void main() {
  setUp(() {
    DayBoundaryCalc.clock = () => DateTime(2026, 12, 13, 1, 5);
  });

  tearDown(() {
    DayBoundaryCalc.clock = DateTime.now;
  });

  testWidgets('opens on the entry\'s amount, day and time', (tester) async {
    await _open(tester, []);

    expect(find.text('40'), findsOneWidget);
    expect(find.text(l10nEn.intakeDateTodayLabel), findsOneWidget);
    expect(find.text('01:04'), findsOneWidget);
  });

  testWidgets('confirming without touching the date changes the amount only', (
    tester,
  ) async {
    final result = <IntakeEdit?>[];
    await _open(tester, result);

    await tester.enterText(find.byKey(EditDialog.amountFieldKey), '60');
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();

    final edit = result.single!;
    expect(edit.amount, 60);
    expect(edit.dateTime, _bar.dateTime);
    expect(edit.fieldsFor(_bar), {'amount': 60.0});
  });

  testWidgets('a picked day comes back with the edit', (tester) async {
    final result = <IntakeEdit?>[];
    await _open(tester, result);

    await _pickThe12th(tester);
    expect(find.text(l10nEn.intakeDateYesterdayLabel), findsOneWidget);

    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();

    final edit = result.single!;
    expect(edit.amount, 40);
    expect(edit.dateTime, DateTime(2026, 12, 12, 1, 4));
    expect(edit.fieldsFor(_bar), {
      'amount': 40.0,
      'dateTime': DateTime(2026, 12, 12, 1, 4),
    });
  });

  testWidgets('cancelling drops a picked day', (tester) async {
    final result = <IntakeEdit?>[];
    await _open(tester, result);

    await _pickThe12th(tester);
    await tester.tap(find.text(l10nEn.dialogCancelLabel));
    await tester.pumpAndSettle();

    expect(result.single, isNull);
  });

  testWidgets('the message after an edit names the day the entry went to', (
    tester,
  ) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: S.supportedLocales,
        home: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );

    expect(intakeEditedMessage(context, null), l10nEn.itemUpdatedSnackbar);
    final moved = DateTime(DateTime.now().year, 3, 7);
    expect(
      intakeEditedMessage(context, moved),
      l10nEn.intakeMovedSnackbar(
        MaterialLocalizations.of(context).formatMediumDate(moved),
      ),
    );
  });
}
