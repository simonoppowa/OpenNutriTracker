import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/create_custom_food_dialog.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../../helpers/test_l10n.dart';

void main() {
  late int confirmed;

  Future<void> openDialog(WidgetTester tester) async {
    confirmed = 0;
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
          builder: (context) => TextButton(
            onPressed: () => showCreateCustomFoodDialog(
              context,
              onConfirm: () => confirmed++,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.createCustomDialogTitle), findsOneWidget);
    expect(find.text(l10nEn.createCustomDialogContent), findsOneWidget);
  }

  testWidgets('Yes closes the dialog and calls onConfirm once', (tester) async {
    await openDialog(tester);

    await tester.tap(find.text(l10nEn.buttonYesLabel));
    await tester.pumpAndSettle();

    expect(confirmed, 1);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('Cancel closes the dialog without calling onConfirm', (
    tester,
  ) async {
    await openDialog(tester);

    await tester.tap(find.text(l10nEn.dialogCancelLabel));
    await tester.pumpAndSettle();

    expect(confirmed, 0);
    expect(find.byType(AlertDialog), findsNothing);
  });
}
