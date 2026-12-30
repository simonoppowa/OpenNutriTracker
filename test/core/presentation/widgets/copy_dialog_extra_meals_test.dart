import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/copy_dialog.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../helpers/test_l10n.dart';

AddMealType _extra(String name) => AddMealType(IntakeTypeEntity.extra(name));

/// #1562: the meals a copy can go to.
void main() {
  Future<void> pump(WidgetTester tester, CopyDialog dialog) =>
      tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [S.delegate],
          supportedLocales: S.supportedLocales,
          home: Scaffold(body: dialog),
        ),
      );

  List<String> offered(WidgetTester tester) => [
    for (final item
        in tester
            .widget<DropdownButton<AddMealType>>(
              find.byType(DropdownButton<AddMealType>),
            )
            .items!)
      (item.child as Text).data!,
  ];

  final usual = [
    l10nEn.breakfastLabel,
    l10nEn.lunchLabel,
    l10nEn.dinnerLabel,
    l10nEn.snackLabel,
  ];

  testWidgets('offers the four usual meals without extra ones', (tester) async {
    await pump(tester, const CopyDialog(initialValue: AddMealType.lunchType));
    expect(offered(tester), usual);
  });

  testWidgets('offers the meals in the order given, each once', (tester) async {
    await pump(
      tester,
      CopyDialog(
        initialValue: _extra('supper'),
        mealTypes: [
          AddMealType.breakfastType,
          _extra('Brunch'),
          ...AddMealType.values.skip(1),
          _extra('Supper'),
        ],
      ),
    );
    expect(offered(tester), [
      usual.first,
      'Brunch',
      ...usual.skip(1),
      'Supper',
    ]);
  });

  testWidgets('offers the meal of the entry when it is off the list, and its '
      'name fits', (tester) async {
    final name = 'W' * 80;
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(tester, CopyDialog(initialValue: _extra(name)));

    expect(offered(tester), [...usual, name]);
    expect(tester.takeException(), isNull);
  });
}
