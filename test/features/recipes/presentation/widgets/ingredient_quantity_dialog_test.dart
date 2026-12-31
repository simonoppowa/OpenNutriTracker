import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/app_theme.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/ingredient_quantity_dialog.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../../helpers/test_l10n.dart';

MealEntity _solidMeal() => MealEntity(
      code: 'flour',
      name: 'Flour',
      url: null,
      mealQuantity: null,
      mealUnit: 'g',
      servingQuantity: null,
      servingUnit: null,
      servingSize: null,
      nutriments: MealNutrimentsEntity.empty(),
      source: MealSourceEntity.off,
    );

Widget _wrap({required Widget child, Locale? locale, ThemeData? theme}) {
  return MaterialApp(
    locale: locale,
    theme: theme,
    localizationsDelegates: S.localizationsDelegates,
    supportedLocales: S.supportedLocales,
    home: child,
  );
}

void main() {
  setUpAll(() async {
    // The app's own font: the test font is wider and would wrap sooner.
    final nunito = File('fonts/Nunito.ttf').readAsBytesSync();
    await (FontLoader(
      'Nunito',
    )..addFont(Future.value(ByteData.sublistView(nunito)))).load();
  });

  testWidgets('returns selection on confirm', (tester) async {
    IngredientQuantitySelection? captured;

    await tester.pumpWidget(_wrap(
      child: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () async {
                captured = await showIngredientQuantityDialog(
                  context,
                  meal: _solidMeal(),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    // Default amount is 0; type 150 and confirm with the Add button.
    await tester.enterText(find.byType(TextFormField).first, '150');
    // The confirm button label is the localized addLabel ("Add").
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    expect(captured, isNotNull);
    expect(captured!.amount, 150);
    // Default unit for a solid meal without serving values is 'g'.
    expect(captured!.unit, 'g');
  });

  testWidgets('stays open when there is no amount', (tester) async {
    const untouched = IngredientQuantitySelection(amount: -1, unit: 'sentinel');
    IngredientQuantitySelection? captured = untouched;

    await tester.pumpWidget(_wrap(
      child: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () async {
                captured = await showIngredientQuantityDialog(
                  context,
                  meal: _solidMeal(),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    // Don't enter anything; just tap Add.
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    expect(captured, same(untouched), reason: 'the sheet has not returned');
    expect(find.text(l10nEn.bulkAddRowQuantityTooSmall), findsOneWidget);
  });

  // Edge-to-edge draws the navigation bar over the sheet; its buttons must
  // sit above the bar, not under it.
  testWidgets('keeps the Add button above the navigation bar', (tester) async {
    // A phone's height, so the whole sheet fits above the bar.
    tester.view.physicalSize = const Size(1080, 2400);
    // As a device reports a 48 dp bar, at 3x.
    tester.view.padding = const FakeViewPadding(bottom: 144);
    tester.view.viewPadding = const FakeViewPadding(bottom: 144);
    addTearDown(tester.view.reset);
    final navigationBar = 144 / tester.view.devicePixelRatio;

    await tester.pumpWidget(_wrap(
      child: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () =>
                  showIngredientQuantityDialog(context, meal: _solidMeal()),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    final screenHeight =
        tester.view.physicalSize.height / tester.view.devicePixelRatio;
    expect(
      tester.getBottomLeft(find.text('Add')).dy,
      lessThanOrEqualTo(screenHeight - navigationBar),
    );
  });

  for (final code in ['en', 'de']) {
    testWidgets('the error fits a small screen with a large font ($code)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        _wrap(
          locale: Locale(code),
          theme: buildAppTheme(AppPalette.light),
          child: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () =>
                    showIngredientQuantityDialog(context, meal: _solidMeal()),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();

      // An overflow would fail the test by itself.
      final error = lookupS(Locale(code)).bulkAddRowQuantityTooSmall;
      expect(find.text(error).hitTestable(), findsOneWidget);
      expect(
        tester.getBottomLeft(find.byType(FilledButton)).dy,
        lessThanOrEqualTo(640 - 280),
        reason: 'above the keyboard',
      );
    });
  }

  testWidgets('a swipe down closes the sheet', (tester) async {
    await tester.pumpWidget(
      _wrap(
        child: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () =>
                  showIngredientQuantityDialog(context, meal: _solidMeal()),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.fling(find.text('Flour'), const Offset(0, 200), 1500);
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
  });
}
