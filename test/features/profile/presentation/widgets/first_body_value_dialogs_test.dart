import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/horizontal_picker.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/set_height_dialog.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/set_target_weight_dialog.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/set_weight_dialog.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../../helpers/test_l10n.dart';

/// #1754: with nothing entered yet, the dialogs must not offer a value that
/// OK would then store as the user's own.
void main() {
  Future<Object? Function()> open(WidgetTester tester, Widget dialog) async {
    Object? result;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showDialog<Object>(
              context: context,
              builder: (_) => dialog,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return () => result;
  }

  bool canSave(WidgetTester tester) =>
      tester
          .widget<TextButton>(
            find.widgetWithText(TextButton, l10nEn.dialogOKLabel),
          )
          .onPressed !=
      null;

  Future<void> typeAll(WidgetTester tester, List<String> texts) async {
    for (final (index, text) in texts.indexed) {
      await tester.enterText(find.byType(TextField).at(index), text);
    }
    await tester.pumpAndSettle();
  }

  for (final (name, dialog, bad, good, expected, error) in [
    (
      'weight in kg',
      const SetWeightDialog(initialKg: null, unit: BodyWeightUnit.kg),
      ['1'],
      ['72.5'],
      72.5,
      l10nEn.onboardingWrongWeightLabel,
    ),
    (
      'weight in lb',
      const SetWeightDialog(initialKg: null, unit: BodyWeightUnit.lb),
      ['1'],
      ['160'],
      72.57,
      l10nEn.onboardingWrongWeightLabel,
    ),
    (
      'weight in st',
      const SetWeightDialog(initialKg: null, unit: BodyWeightUnit.st),
      ['0', '1'],
      ['11', '6'],
      72.57,
      l10nEn.onboardingWrongWeightLabel,
    ),
    (
      'height in cm',
      const SetHeightDialog(userHeightCm: null, usesImperialUnits: false),
      ['5'],
      ['175'],
      175.0,
      l10nEn.onboardingWrongHeightLabel,
    ),
    (
      'height in ft',
      const SetHeightDialog(userHeightCm: null, usesImperialUnits: true),
      ['0', '1'],
      ['5', '9'],
      175.0,
      l10nEn.onboardingWrongHeightLabel,
    ),
  ]) {
    testWidgets('a first $name is typed', (tester) async {
      final result = await open(tester, dialog);
      expect(canSave(tester), isFalse);
      expect(find.text(error), findsNothing);
      expect(find.byType(HorizontalPicker), findsNothing);
      expect(find.byType(TextField), findsNWidgets(good.length));

      await typeAll(tester, bad);
      expect(canSave(tester), isFalse);
      expect(find.text(error), findsOneWidget);

      await typeAll(tester, good);
      expect(find.text(error), findsNothing);
      await tester.tap(find.text(l10nEn.dialogOKLabel));
      await tester.pumpAndSettle();
      expect(result(), closeTo(expected, 0.01));
    });
  }

  testWidgets('a target weight can come before the weight', (tester) async {
    final result = await open(
      tester,
      const SetTargetWeightDialog(
        initialKg: null,
        unit: BodyWeightUnit.kg,
        hasExistingTarget: false,
      ),
    );
    expect(canSave(tester), isFalse);
    expect(find.byType(HorizontalPicker), findsNothing);
    expect(find.text(l10nEn.onboardingWrongWeightLabel), findsNothing);
    await typeAll(tester, ['68']);
    expect(canSave(tester), isTrue);
    await typeAll(tester, ['']);
    expect(canSave(tester), isFalse);
    await typeAll(tester, ['68']);
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();
    expect(result(), isNotNull);
  });
}
