import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/edit_dialog.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../helpers/test_l10n.dart';

final _intake = IntakeEntity(
  id: 'i-1',
  unit: 'g',
  amount: 300,
  type: IntakeTypeEntity.lunch,
  meal: MealEntity(
    code: 'pelmeni',
    name: 'Pelmeni',
    url: null,
    mealQuantity: null,
    mealUnit: 'g',
    servingQuantity: null,
    servingUnit: 'g',
    servingSize: null,
    nutriments: MealNutrimentsEntity.empty(),
    source: MealSourceEntity.custom,
  ),
  dateTime: DateTime.utc(2026, 10, 22),
);

void main() {
  late Future<IntakeEdit?> result;
  late bool closed;

  /// Opens the dialog; [result] completes with what it pops with.
  Future<void> open(
    WidgetTester tester, {
    IntakeEntity? intake,
    bool imperial = false,
  }) async {
    closed = false;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [S.delegate],
        supportedLocales: S.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () {
              result = showDialog<IntakeEdit>(
                context: context,
                builder: (_) => EditDialog(
                  intakeEntity: intake ?? _intake,
                  usesImperialUnits: imperial,
                ),
              );
              result.whenComplete(() => closed = true);
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('Delete returns the delete result', (tester) async {
    await open(tester);

    await tester.tap(find.bySemanticsIdentifier('edit-item-delete'));
    await tester.pumpAndSettle();

    expect(await result, EditDialog.deleteResult);
  });

  testWidgets('Delete sits alone on the left, Cancel and OK on the right', (
    tester,
  ) async {
    await open(tester);

    final delete = tester.getCenter(find.text(l10nEn.dialogDeleteLabel));
    final cancel = tester.getCenter(find.text(l10nEn.dialogCancelLabel));
    final ok = tester.getCenter(find.text(l10nEn.dialogOKLabel));
    expect(delete.dx, lessThan(cancel.dx));
    expect(cancel.dx, lessThan(ok.dx));
    // The gap is between Delete and the pair, not inside the pair.
    expect(cancel.dx - delete.dx, greaterThan(ok.dx - cancel.dx));
  });

  testWidgets('OK returns the new amount', (tester) async {
    await open(tester);

    await tester.enterText(find.byType(TextFormField), '150');
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();

    expect((await result)?.amount, 150);
  });

  for (final amount in ['0', '0.00']) {
    testWidgets('OK refuses an amount of $amount', (tester) async {
      await open(tester);

      await tester.enterText(find.byType(TextFormField), amount);
      await tester.tap(find.text(l10nEn.dialogOKLabel));
      await tester.pumpAndSettle();

      expect(closed, isFalse);
      expect(find.byType(EditDialog), findsOneWidget);
    });
  }

  // Logged as "1 serving" of a product whose serving size was 0.
  for (final (imperial, typed, grams) in [
    (false, '50', 50.0),
    (true, '2', 56.7),
  ]) {
    testWidgets('an entry of 0 g changes only once an amount is typed, '
        'imperial: $imperial', (tester) async {
      final intake = IntakeEntity(
        id: 'i-0',
        unit: 'serving',
        amount: 0,
        type: IntakeTypeEntity.lunch,
        meal: MealEntity(
          code: '3038359005572',
          name: 'Pesto',
          url: null,
          mealQuantity: '200',
          mealUnit: 'g',
          servingQuantity: 0,
          servingUnit: 'g',
          servingSize: '0 g',
          nutriments: MealNutrimentsEntity.empty(),
          source: MealSourceEntity.off,
        ),
        dateTime: DateTime.utc(2026, 10, 22),
      );
      await open(tester, intake: intake, imperial: imperial);
      expect(find.text('0'), findsOneWidget);

      await tester.tap(find.text(l10nEn.dialogOKLabel));
      await tester.pumpAndSettle();
      expect(closed, isFalse);

      await tester.enterText(find.byType(TextFormField), typed);
      await tester.tap(find.text(l10nEn.dialogOKLabel));
      await tester.pumpAndSettle();
      expect((await result)?.amount, closeTo(grams, 0.01));
    });
  }

  group('what was left over', () {
    String amountShown(WidgetTester tester) => tester
        .widget<TextFormField>(find.byKey(EditDialog.amountFieldKey))
        .controller!
        .text;

    /// Types [text] one key at a time, as a person does.
    Future<void> typeLeftover(WidgetTester tester, String text) async {
      for (var i = 1; i <= text.length; i++) {
        await tester.enterText(
          find.byKey(EditDialog.leftoverFieldKey),
          text.substring(0, i),
        );
        await tester.pump();
      }
    }

    testWidgets('a fraction takes that share off the amount', (tester) async {
      await open(tester);

      await tester.tap(find.text('⅓'));
      await tester.pump();

      expect(amountShown(tester), '200');
      await tester.tap(find.text(l10nEn.dialogOKLabel));
      await tester.pumpAndSettle();
      expect((await result)?.amount, 200);
    });

    testWidgets('an amount is subtracted as it is typed', (tester) async {
      await open(tester);

      await typeLeftover(tester, '120');

      expect(amountShown(tester), '180');
      await tester.tap(find.text(l10nEn.dialogOKLabel));
      await tester.pumpAndSettle();
      expect((await result)?.amount, 180);
    });

    testWidgets('more than was logged, or a cleared field, takes nothing off', (
      tester,
    ) async {
      await open(tester);

      await typeLeftover(tester, '400');
      expect(amountShown(tester), '300');

      await typeLeftover(tester, '100');
      expect(amountShown(tester), '200');
      await tester.enterText(find.byKey(EditDialog.leftoverFieldKey), '');
      await tester.pump();
      expect(amountShown(tester), '300');
    });

    testWidgets('all of it is refused, as an amount of 0 is', (tester) async {
      await open(tester);

      await typeLeftover(tester, '300');
      await tester.tap(find.text(l10nEn.dialogOKLabel));
      await tester.pumpAndSettle();

      expect(closed, isFalse);
    });

    testWidgets('is read in the unit shown', (tester) async {
      await open(tester, imperial: true);

      await typeLeftover(tester, '2');
      await tester.tap(find.text(l10nEn.dialogOKLabel));
      await tester.pumpAndSettle();

      expect((await result)?.amount, closeTo(300 - 56.7, 0.01));
    });
  });

  testWidgets('Cancel returns nothing', (tester) async {
    await open(tester);

    await tester.tap(find.text(l10nEn.dialogCancelLabel));
    await tester.pumpAndSettle();

    expect(await result, isNull);
  });
}
