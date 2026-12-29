import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/meal_value_unit_text.dart';
import 'package:opennutritracker/core/utils/json_meal_importer.dart';
import 'package:opennutritracker/features/add_meal/presentation/log_tray.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// 400 kcal pasted as [amount] [unit].
IntakeEntity _import(num amount, String unit) => JsonMealImporter.parse(
  '{"name":"Food","kcal":400,"protein":40,"carbs":20,"fat":10,'
  '"amount":$amount,"unit":"$unit"}',
).intakes.single;

void main() {
  /// Shows the diary's amount of [intake] and returns what the + on a search
  /// result adds for its food.
  Future<LogTrayItem> pump(
    WidgetTester tester,
    IntakeEntity intake, {
    required bool imperial,
    bool raw = false,
  }) async {
    late LogTrayItem item;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          S.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
        ],
        supportedLocales: S.supportedLocales,
        home: Builder(
          builder: (context) {
            item = defaultLogTrayItem(
              context,
              intake.meal,
              usesImperialUnits: imperial,
              defaultToRawFoodUnits: raw,
            )!;
            return MealValueUnitText(
              value: intake.amount,
              meal: intake.meal,
              usesImperialUnits: imperial,
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    return item;
  }

  testWidgets('4 oz with metric units', (tester) async {
    final intake = _import(4, 'oz');

    final serving = await pump(tester, intake, imperial: false);
    expect(find.text('113.4 g'), findsOneWidget);
    expect(serving.kcal, closeTo(400, 1e-9));

    final raw = await pump(tester, intake, imperial: false, raw: true);
    expect(raw.amountLabel, '100 g');
    expect(raw.kcal, closeTo(352.74, 0.01));
  });

  testWidgets('4 oz with imperial units', (tester) async {
    final intake = _import(4, 'oz');

    final serving = await pump(tester, intake, imperial: true);
    expect(find.text('4 oz'), findsOneWidget);
    expect(serving.kcal, closeTo(400, 1e-9));

    final raw = await pump(tester, intake, imperial: true, raw: true);
    expect(raw.amountLabel, '1 oz');
    expect(raw.kcal, closeTo(100, 1e-9));
  });

  for (final imperial in [false, true]) {
    testWidgets('2 pieces with imperial units: $imperial', (tester) async {
      final item = await pump(
        tester,
        _import(2, 'piece'),
        imperial: imperial,
        raw: true,
      );

      expect(find.text('2 servings'), findsOneWidget);
      expect(item.unit, 'serving');
      expect(item.kcal, closeTo(200, 1e-9));
    });
  }
}
