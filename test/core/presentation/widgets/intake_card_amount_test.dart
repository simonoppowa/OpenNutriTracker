import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/intake_card.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../helpers/test_l10n.dart';

final _intake = IntakeEntity(
  id: 'i',
  unit: 'g',
  amount: 150,
  type: IntakeTypeEntity.lunch,
  dateTime: DateTime.utc(2026, 11, 3),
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
);

Widget _card({
  void Function(BuildContext, IntakeEntity, bool)? onTapped,
  double scale = 1,
}) => ChangeNotifierProvider<EnergyUnitProvider>(
  create: (_) => EnergyUnitProvider(),
  child: MaterialApp(
    localizationsDelegates: const [
      S.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    supportedLocales: S.supportedLocales,
    home: MediaQuery(
      data: MediaQueryData(
        size: const Size(320, 640),
        textScaler: TextScaler.linear(scale),
      ),
      child: Scaffold(
        body: SizedBox(
          width: 320,
          child: IntakeCard(
            key: const ValueKey('card'),
            intake: _intake,
            onItemTapped: onTapped,
            onShare: onTapped == null ? null : () {},
            firstListElement: false,
            usesImperialUnits: false,
          ),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('a row that can be tapped marks its amount as editable', (
    tester,
  ) async {
    IntakeEntity? tapped;
    await tester.pumpWidget(_card(onTapped: (_, intake, _) => tapped = intake));
    await tester.pump();

    expect(find.byIcon(Icons.edit_rounded), findsOneWidget);
    // One node for the row, which says what a tap does.
    expect(
      find.bySemanticsLabel(
        RegExp('Pelmeni[^]*150 g[^]*${l10nEn.logTrayEditAmountLabel}'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byIcon(Icons.edit_rounded));
    expect(tapped, _intake);
  });

  testWidgets('a row that cannot be tapped, as while dragging, does not', (
    tester,
  ) async {
    await tester.pumpWidget(_card());
    await tester.pump();

    expect(find.text('150 g'), findsOneWidget);
    expect(find.byIcon(Icons.edit_rounded), findsNothing);
  });

  testWidgets('the pencil fits a narrow row at a large font', (tester) async {
    await tester.pumpWidget(_card(onTapped: (_, _, _) {}, scale: 2));
    await tester.pump();

    expect(find.byIcon(Icons.edit_rounded), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
