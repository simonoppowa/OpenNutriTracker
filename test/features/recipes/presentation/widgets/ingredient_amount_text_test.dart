import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/recipe_ingredient_entity.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/app_theme.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/ingredient_list_item.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/ingredient_quantity_dialog.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

MealEntity _food({String? mealUnit}) => MealEntity(
  code: 'bread',
  name: 'Bread',
  url: null,
  mealQuantity: null,
  mealUnit: mealUnit,
  servingQuantity: 30,
  servingUnit: 'g',
  servingSize: '1 slice',
  nutriments: MealNutrimentsEntity(
    energyKcal100: 100,
    carbohydrates100: null,
    fat100: null,
    proteins100: null,
    sugars100: null,
    saturatedFat100: null,
    fiber100: null,
  ),
  source: MealSourceEntity.custom,
);

RecipeIngredientEntity _ingredient(double amount, String unit) =>
    RecipeIngredientEntity(
      snapshotMeal: _food(),
      amount: amount,
      unit: unit,
      convertedAmountG: 100,
    );

Widget _app(String language, Widget child, {ThemeData? theme}) =>
    ChangeNotifierProvider(
      create: (_) => EnergyUnitProvider(),
      child: MaterialApp(
        theme: theme,
        locale: Locale(language),
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: Scaffold(body: child),
      ),
    );

/// Recipe rows and their unit menu showed the stored unit ("2 serving" in
/// every language) and rounded amounts to one decimal ("0.0 kg").
void main() {
  setUpAll(() async {
    // The app's own font: the test font's square letters fit nothing.
    final nunito = File('fonts/Nunito.ttf').readAsBytesSync();
    await (FontLoader(
      'Nunito',
    )..addFont(Future.value(ByteData.sublistView(nunito)))).load();
  });

  Future<String> rowAmount(
    WidgetTester tester,
    String language,
    double amount,
    String unit,
  ) async {
    await tester.pumpWidget(
      _app(language, IngredientListItem(ingredient: _ingredient(amount, unit))),
    );
    await tester.pumpAndSettle();
    final line = tester
        .widget<Text>(find.textContaining(' · '))
        .data!
        .split(' · ');
    expect(line, hasLength(2));
    return line.first;
  }

  final rows = {
    'en': {
      (1.0, 'serving'): '1 serving',
      (2.0, 'serving'): '2 servings',
      (0.5, 'serving'): '0.5 servings',
      (150.0, 'g'): '150 g',
      (1000.0, 'g'): '1000 g',
      (0.25, 'kg'): '0.25 kg',
      (0.04, 'kg'): '0.04 kg',
      (3.5, 'oz'): '3.5 oz',
      (200.0, 'ml'): '200 ml',
      (0.25, 'l'): '0.25 l',
      (8.0, 'fl.oz'): '8 fl.oz',
      (8.0, 'fl oz'): '8 fl.oz',
      (100.0, 'gml'): '100 g/ml',
    },
    'de': {
      (1.0, 'serving'): '1 Portion',
      (2.0, 'serving'): '2 Portionen',
      (150.0, 'g'): '150 g',
      (1000.0, 'g'): '1000 g',
      (0.25, 'kg'): '0,25 kg',
      (0.04, 'kg'): '0,04 kg',
      (3.5, 'oz'): '3,5 oz',
      (200.0, 'ml'): '200 ml',
      (0.25, 'l'): '0,25 l',
      (8.0, 'fl.oz'): '8 fl.oz',
    },
    'ru': {
      (1.0, 'serving'): '1 порция',
      (2.0, 'serving'): '2 порции',
      (5.0, 'serving'): '5 порций',
      (21.0, 'serving'): '21 порция',
      (1.5, 'serving'): '1,5 порции',
      (150.0, 'g'): '150 г',
      (1000.0, 'g'): '1000 г',
      (0.25, 'kg'): '0,25 кг',
      (0.04, 'kg'): '0,04 кг',
      (3.5, 'oz'): '3,5 унц.',
      (200.0, 'ml'): '200 мл',
      (8.0, 'fl.oz'): '8 жидк.унц.',
    },
  };
  for (final MapEntry(key: language, value: cases) in rows.entries) {
    testWidgets('a row names amount and unit in "$language"', (tester) async {
      for (final MapEntry(key: (amount, unit), value: text) in cases.entries) {
        expect(await rowAmount(tester, language, amount, unit), text);
      }
    });
  }

  testWidgets('odd amounts stay short and never read as nothing', (
    tester,
  ) async {
    final cases = {
      (0.1 + 0.2, 'kg'): '0.3 kg',
      (33.333333333333336, 'g'): '33.33 g',
      (1 / 3, 'serving'): '0.33 servings',
      // Shown as one serving, so named as one.
      (1.0000000000000002, 'serving'): '1 serving',
      (0.9999, 'serving'): '1 serving',
      // The third decimal of a kilogram or litre is a gram or millilitre.
      (1.255, 'kg'): '1.255 kg',
      (0.125, 'l'): '0.125 l',
      (0.004, 'kg'): '0.004 kg',
      (0.0375, 'kg'): '0.0375 kg',
      (0.0012345, 'g'): '0.00123 g',
      (0.0, 'g'): '0 g',
      (double.nan, 'g'): 'NaN g',
    };
    for (final MapEntry(key: (amount, unit), value: text) in cases.entries) {
      expect(await rowAmount(tester, 'en', amount, unit), text);
    }
  });

  testWidgets('a unit without a text is shown as it was imported', (
    tester,
  ) async {
    expect(await rowAmount(tester, 'ru', 2, 'cups'), '2 cups');
    expect(await rowAmount(tester, 'de', 1.5, 'dl'), '1,5 dl');
    expect(await rowAmount(tester, 'de', 1.5, ''), '1,5 ');
  });

  testWidgets('a screen reader hears the same amount', (tester) async {
    final semantics = tester.ensureSemantics();
    await rowAmount(tester, 'de', 2, 'serving');
    expect(
      find.bySemanticsLabel(RegExp(r'2 Portionen · 100 kcal')),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('the amount fits a narrow screen with large text', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    for (final (language, unit) in [
      ('en', 'serving'),
      ('de', 'serving'),
      ('ru', 'serving'),
      ('ru', 'fl.oz'),
    ]) {
      await tester.pumpWidget(
        _app(
          language,
          IngredientListItem(
            ingredient: _ingredient(12.25, unit),
            onRemove: () {},
          ),
          theme: buildAppTheme(AppPalette.light),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final line = find.textContaining(' · ');
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: line, matching: find.byType(RichText)),
      );
      expect(paragraph.didExceedMaxLines, isFalse, reason: '$language $unit');
    }
  });

  group('the unit menu', () {
    Future<IngredientQuantitySelection? Function()> open(
      WidgetTester tester,
      String language, {
      String? mealUnit,
      double? initialAmount,
      String? initialUnit,
    }) async {
      IngredientQuantitySelection? selection;
      await tester.pumpWidget(
        _app(
          language,
          Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  selection = await showIngredientQuantityDialog(
                    context,
                    meal: _food(mealUnit: mealUnit),
                    initialAmount: initialAmount,
                    initialUnit: initialUnit,
                  ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return () => selection;
    }

    Map<String?, String?> items(WidgetTester tester) => {
      for (final item
          in tester
              .widget<DropdownButton<String>>(
                find.byType(DropdownButton<String>),
              )
              .items!)
        item.value: (item.child as Text).data,
    };

    const menus = {
      'en': ['Serving', 'g', 'kg', 'oz', 'ml', 'l', 'fl.oz'],
      'de': ['Portion', 'g', 'kg', 'oz', 'ml', 'l', 'fl.oz'],
      // No Russian text for litres yet.
      'ru': ['Порция', 'г', 'кг', 'унц.', 'мл', 'l', 'жидк.унц.'],
    };
    for (final MapEntry(key: language, value: texts) in menus.entries) {
      testWidgets('is translated in "$language"', (tester) async {
        await open(tester, language);
        expect(
          items(tester),
          Map.fromIterables([
            'serving',
            'g',
            'kg',
            'oz',
            'ml',
            'l',
            'fl.oz',
          ], texts),
        );
      });
    }

    testWidgets('still returns the stored unit', (tester) async {
      final selection = await open(tester, 'de');
      expect(find.text('Portion'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField), '0,25');
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();
      expect(selection()?.unit, 'serving');
      expect(selection()?.amount, 0.25);
    });

    testWidgets('keeps an imported unit it has no text for', (tester) async {
      final selection = await open(
        tester,
        'ru',
        mealUnit: 'g',
        initialAmount: 2,
        initialUnit: 'cups',
      );
      expect(items(tester)['cups'], 'cups');
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();
      expect(selection()?.unit, 'cups');
    });

    testWidgets('fits a narrow screen with large text', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final language in ['en', 'de', 'ru']) {
        await open(tester, language);
        expect(tester.takeException(), isNull);
        await tester.tapAt(const Offset(5, 5));
        await tester.pumpAndSettle();
      }
    });
  });
}
