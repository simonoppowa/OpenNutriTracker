import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_ingredient_entity.dart';
import 'package:opennutritracker/core/domain/usecase/compute_recipe_nutrition_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/save_recipe_usecase.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/app_theme.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipe_builder_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipe_builder_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../../helpers/test_l10n.dart';

class _FakeRecipeRepository implements RecipeRepository {
  @override
  Future<void> saveRecipe(RecipeEntity recipe) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

MealNutrimentsEntity _stockNutriments({
  double energyKcal100 = 90,
  double? fiber100,
  double? sodium100,
}) => MealNutrimentsEntity(
  energyKcal100: energyKcal100,
  carbohydrates100: null,
  fat100: null,
  proteins100: null,
  sugars100: null,
  saturatedFat100: null,
  fiber100: fiber100,
  sodium100: sodium100,
);

MealEntity _stock(MealNutrimentsEntity nutriments) => MealEntity(
  code: 'stock',
  name: 'stock',
  url: null,
  mealQuantity: null,
  mealUnit: 'g',
  servingQuantity: null,
  servingUnit: null,
  servingSize: null,
  nutriments: nutriments,
  source: MealSourceEntity.off,
);

RecipeEntity _soup({required double totalWeightG, bool weighed = true}) {
  final stock = _stock(_stockNutriments());
  return RecipeEntity(
    id: 'soup-1',
    name: 'Soup',
    description: null,
    ingredients: [
      RecipeIngredientEntity(
        snapshotMeal: weighed ? stock : stock.asCountedInServings(),
        amount: 800,
        unit: 'g',
        convertedAmountG: 800,
      ),
    ],
    totalWeightG: totalWeightG,
    aggregatedNutrimentsPer100: MealNutrimentsEntity.empty(),
    createdAt: DateTime.utc(2026, 9, 1),
    updatedAt: DateTime.utc(2026, 9, 1),
    servingsCount: null,
  );
}

Widget _app(RecipeEntity? existing, {ThemeData? theme}) {
  return ChangeNotifierProvider<EnergyUnitProvider>(
    create: (_) => EnergyUnitProvider(),
    child: MaterialApp(
      theme: theme,
      localizationsDelegates: const [S.delegate],
      supportedLocales: S.supportedLocales,
      onGenerateRoute: (_) => MaterialPageRoute(
        settings: RouteSettings(
          arguments: RecipeBuilderArguments(existing: existing),
        ),
        builder: (_) => const RecipeBuilderScreen(),
      ),
    ),
  );
}

/// The total-weight field's two states (#1277, PR #1280 review): a weight
/// typed in by hand has to say so, and has to have a way back to the sum.
void main() {
  setUpAll(() async {
    // The app's own font: the test font is wider and would wrap sooner. Loaded
    // here because Flutter 3.50 fails a test that still has the "fonts changed"
    // frame pending when it ends.
    final nunito = File('fonts/Nunito.ttf').readAsBytesSync();
    await (FontLoader('Nunito')
          ..addFont(Future.value(ByteData.sublistView(nunito))))
        .load();
  });

  /// The bloc of the screen on show.
  late RecipeBuilderBloc builderBloc;

  setUpAll(() {
    final compute = ComputeRecipeNutritionUseCase();
    GetIt.instance.registerFactory<RecipeBuilderBloc>(
      () => builderBloc = RecipeBuilderBloc(
        compute,
        SaveRecipeUseCase(_FakeRecipeRepository(), compute),
      ),
    );
  });

  tearDownAll(() => GetIt.instance.reset());

  Finder reset() => find.bySemanticsIdentifier('recipe-builder-weight-reset');

  /// The weight field sits below the fold of a lazily built list, so on the
  /// default test screen it is never built at all. A tall view builds the
  /// whole form.
  Future<void> pumpBuilder(WidgetTester tester, RecipeEntity existing) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(existing));
    await tester.pumpAndSettle();
  }

  Finder weightField() => find.widgetWithText(
        TextField,
        l10nEn.recipeTotalWeightLabel,
      );

  testWidgets('a weight that stands on an unweighed food says so (#1751)', (
    tester,
  ) async {
    await pumpBuilder(tester, _soup(totalWeightG: 800, weighed: false));
    expect(find.text(l10nEn.recipeTotalWeightUnknownHelper), findsOneWidget);

    await tester.enterText(weightField(), '720');
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.recipeTotalWeightUnknownHelper), findsNothing);
    expect(find.text(l10nEn.recipeTotalWeightManualHelper), findsOneWidget);
  });

  testWidgets('a typed weight says so, and Use ingredient total undoes it', (
    tester,
  ) async {
    await pumpBuilder(tester, _soup(totalWeightG: 720));

    expect(find.text(l10nEn.recipeTotalWeightManualHelper), findsOneWidget);
    expect(
      tester.widget<TextField>(weightField()).controller!.text,
      '720',
    );

    await tester.ensureVisible(reset());
    await tester.tap(reset());
    await tester.pumpAndSettle();

    expect(
      find.text(l10nEn.recipeTotalWeightCalculatedHelper),
      findsOneWidget,
    );
    expect(
      tester.widget<TextField>(weightField()).controller!.text,
      '800',
    );
    expect(reset(), findsNothing, reason: 'nothing left to undo');
  });

  testWidgets('a calculated weight says so, with nothing to undo', (
    tester,
  ) async {
    await pumpBuilder(tester, _soup(totalWeightG: 800));

    expect(
      find.text(l10nEn.recipeTotalWeightCalculatedHelper),
      findsOneWidget,
    );
    expect(reset(), findsNothing);
  });

  testWidgets('typing a weight switches the field to entered manually', (
    tester,
  ) async {
    await pumpBuilder(tester, _soup(totalWeightG: 800));

    await tester.ensureVisible(weightField());
    await tester.enterText(weightField(), '650');
    await tester.pumpAndSettle();

    expect(find.text(l10nEn.recipeTotalWeightManualHelper), findsOneWidget);
    expect(reset(), findsOneWidget);
  });

  /// Pushed over a blank page, as the recipe detail screen opens it, so
  /// that Back has somewhere to go.
  Future<void> pumpPushedBuilder(
    WidgetTester tester,
    RecipeEntity existing,
  ) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          navigatorKey: navigator,
          localizationsDelegates: const [S.delegate],
          supportedLocales: S.supportedLocales,
          home: const Scaffold(),
        ),
      ),
    );
    navigator.currentState!.push(
      MaterialPageRoute<void>(
        settings: RouteSettings(
          arguments: RecipeBuilderArguments(existing: existing),
        ),
        builder: (_) => const RecipeBuilderScreen(),
      ),
    );
    await tester.pumpAndSettle();
  }

  // #1443: an opened recipe is never empty, so Back asked to discard
  // changes even when nothing had been touched.
  for (final totalWeightG in [800.0, 720.0]) {
    testWidgets(
        'Back leaves an unedited recipe without asking '
        '(total ${totalWeightG.toStringAsFixed(0)} g)', (tester) async {
      await pumpPushedBuilder(tester, _soup(totalWeightG: totalWeightG));
      expect(find.byType(RecipeBuilderScreen), findsOneWidget);

      // What Android's back gesture delivers.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.text(l10nEn.discardChangesTitle), findsNothing);
      expect(find.byType(RecipeBuilderScreen), findsNothing);
    });
  }

  testWidgets('Back still asks once the recipe was edited', (tester) async {
    await pumpPushedBuilder(tester, _soup(totalWeightG: 800));

    await tester.enterText(
      find.widgetWithText(TextField, l10nEn.recipeNameLabel),
      'Soup with leeks',
    );
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text(l10nEn.discardChangesTitle), findsOneWidget);
    expect(find.byType(RecipeBuilderScreen), findsOneWidget);
  });

  // Back compares what Save would write, not the whole state: a failed save
  // leaves `saveError` behind, and the content is back to what was loaded.
  testWidgets('Back leaves without asking once a failed save is undone',
      (tester) async {
    await pumpPushedBuilder(tester, _soup(totalWeightG: 800));
    final name = find.widgetWithText(TextField, l10nEn.recipeNameLabel);

    await tester.enterText(name, '');
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nEn.recipeSaveLabel));
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.recipeNameRequiredLabel), findsOneWidget);

    await tester.enterText(name, 'Soup');
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text(l10nEn.discardChangesTitle), findsNothing);
    expect(find.byType(RecipeBuilderScreen), findsNothing);
  });

  // Save writes a blank description as null, so a description typed into
  // and cleared again is no change.
  testWidgets('Back leaves without asking once a typed description is cleared',
      (tester) async {
    await pumpPushedBuilder(tester, _soup(totalWeightG: 800));
    final description =
        find.widgetWithText(TextField, l10nEn.recipeDescriptionLabel);

    await tester.enterText(description, 'Hearty');
    await tester.pumpAndSettle();
    await tester.enterText(description, '');
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text(l10nEn.discardChangesTitle), findsNothing);
    expect(find.byType(RecipeBuilderScreen), findsNothing);
  });

  /// The soup with its only ingredient removed and added again, as a user
  /// does after correcting the food: the recipe keeps its own copy of it.
  Future<void> readdStock(
    WidgetTester tester,
    RecipeEntity soup,
    MealNutrimentsEntity nutriments,
  ) async {
    await pumpPushedBuilder(tester, soup);
    await tester.tap(find.byTooltip(l10nEn.removeIngredientLabel));
    await tester.pumpAndSettle();
    // The food picker needs the whole search stack; this is what it sends.
    builderBloc.add(
      AddIngredientEvent(
        meal: _stock(nutriments),
        amount: 800,
        unit: 'g',
      ),
    );
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  for (final (what, nutriments) in [
    ('sodium', _stockNutriments(sodium100: 400)),
    ('unknown fibre set to 0', _stockNutriments(fiber100: 0)),
    ('calories', _stockNutriments(energyKcal100: 60)),
  ]) {
    testWidgets('Back asks once a food was swapped for its corrected copy '
        '($what)', (tester) async {
      await readdStock(tester, _soup(totalWeightG: 800), nutriments);

      expect(find.text(l10nEn.discardChangesTitle), findsOneWidget);
      expect(find.byType(RecipeBuilderScreen), findsOneWidget);
    });
  }

  testWidgets('Back leaves without asking once the same food is back in', (
    tester,
  ) async {
    await readdStock(tester, _soup(totalWeightG: 800), _stockNutriments());

    expect(find.text(l10nEn.discardChangesTitle), findsNothing);
    expect(find.byType(RecipeBuilderScreen), findsNothing);
  });

  testWidgets('the servings hint is not cut off at a large font', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 3000);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      _app(_soup(totalWeightG: 720), theme: buildAppTheme(AppPalette.light)),
    );
    await tester.pumpAndSettle();

    final hint = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.text(l10nEn.recipeServingsCountHelper),
        matching: find.byType(RichText),
      ),
    );
    expect(hint.didExceedMaxLines, isFalse);
  });
}
