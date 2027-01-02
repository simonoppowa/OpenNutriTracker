import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/features/home/presentation/widgets/quick_weight_widget.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/set_weight_dialog.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../../helpers/test_l10n.dart';

void main() {
  testWidgets('without a weight (#1754) the chip on Home offers to add one', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: const Scaffold(
          body: QuickWeightWidget(
            weightKg: null,
            bodyWeightUnit: BodyWeightUnit.kg,
          ),
        ),
      ),
    );
    await tester.tap(find.text(l10nEn.addWeightLabel));
    await tester.pumpAndSettle();

    final dialog = find.byType(SetWeightDialog);
    expect(tester.widget<SetWeightDialog>(dialog).initialKg, isNull);
    expect(
      tester
          .widget<TextField>(
            find.descendant(of: dialog, matching: find.byType(TextField)),
          )
          .controller!
          .text,
      isEmpty,
    );
  });
}
