import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/usecase/compute_recipe_nutrition_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_all_recipes_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/save_recipe_usecase.dart';
import 'package:opennutritracker/core/utils/energy_macros_visibility.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/schema_org_recipe_parser.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipe_import_review_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipes_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipe_file_import_screen.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipe_import_review_screen.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/export_import_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/widgets/import_custom_food_data_dialog.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../../helpers/recipe_import_fakes.dart';
import '../../../../helpers/test_l10n.dart';

class _ImportBloc extends Fake implements ExportImportBloc {
  _ImportBloc(RecipeFileContent content)
    : state = RecipeFileReviewState(content);

  @override
  final ExportImportState state;

  @override
  Stream<ExportImportState> get stream => const Stream.empty();
}

class _HomeBloc extends Fake implements HomeBloc {}

class _DiaryBloc extends Fake implements DiaryBloc {}

class _CalendarDayBloc extends Fake implements CalendarDayBloc {}

/// The import from the dialog's result to the saved recipe (#503).
void main() {
  late FakeRecipeRepository repository;
  late FakeResolver resolver;

  setUp(() {
    repository = FakeRecipeRepository();
    resolver = FakeResolver({
      'flour': importFood('Flour', kcal: 350),
      'eggs': importFood('Egg', kcal: 150, serving: 50),
    });
    final compute = ComputeRecipeNutritionUseCase();
    final getAll = GetAllRecipesUseCase(repository);
    locator
      ..registerSingleton<HomeBloc>(_HomeBloc())
      ..registerSingleton<DiaryBloc>(_DiaryBloc())
      ..registerSingleton<CalendarDayBloc>(_CalendarDayBloc())
      ..registerSingleton<GetAllRecipesUseCase>(getAll)
      // Lazy, so that its events run on the test's clock.
      ..registerLazySingleton<RecipesBloc>(() => RecipesBloc(getAll))
      ..registerFactoryParam<RecipeImportReviewBloc, SchemaOrgRecipe, void>(
        (recipe, _) => RecipeImportReviewBloc(
          resolver,
          compute,
          getAll,
          SaveRecipeUseCase(repository, compute),
          recipe,
        ),
      );
  });

  tearDown(locator.reset);

  Future<void> pumpDialog(
    WidgetTester tester,
    String json, {
    double textScale = 1,
    bool showsEnergy = true,
  }) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    locator.registerSingleton<ExportImportBloc>(
      _ImportBloc(SchemaOrgRecipeParser.parse(json)!),
    );
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => EnergyUnitProvider()),
          ChangeNotifierProvider(
            create: (_) => EnergyMacrosVisibilityProvider(shown: showsEnergy),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: const [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const [Locale('en')],
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const Scaffold(body: ImportCustomFoodDataDialog()),
          routes: {
            NavigationOptions.recipeFileImportRoute: (_) =>
                const RecipeFileImportScreen(),
            NavigationOptions.recipeImportReviewRoute: (_) =>
                const RecipeImportReviewScreen(),
          },
        ),
      ),
    );
  }

  Future<void> openRecipe(WidgetTester tester, String name) async {
    await tester.ensureVisible(find.text(l10nEn.recipeFileImportCheckAction));
    await tester.tap(find.text(l10nEn.recipeFileImportCheckAction));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining(name));
    await tester.pumpAndSettle();
  }

  FilledButton saveButton(WidgetTester tester) =>
      tester.widget(find.widgetWithText(FilledButton, l10nEn.recipeSaveLabel));

  const soup =
      '{"@type": "Recipe", "name": "Soup", "recipeYield": "2 bowls", '
      '"recipeIngredient": ["200 g flour", "2 eggs", "1 pinch saffron"]}';

  testWidgets('dialog, list, check, save, and the mark on the list', (
    tester,
  ) async {
    await pumpDialog(tester, soup);
    expect(find.text(l10nEn.recipeFileImportFound(1)), findsOneWidget);
    // Said before anything is searched for.
    expect(find.text(l10nEn.recipeFileImportSearchNote), findsOneWidget);
    expect(resolver.queries, isEmpty);

    await openRecipe(tester, 'Soup');
    expect(resolver.queries, ['flour', 'eggs', 'pinch saffron']);
    expect(find.text('200 g flour'), findsOneWidget);
    expect(find.text('200 g · 700 kcal'), findsOneWidget);
    expect(find.text(l10nEn.recipeFileImportYield('2 bowls')), findsOneWidget);
    expect(find.text(l10nEn.recipeFileImportOpenRows(2)), findsOneWidget);
    expect(saveButton(tester).onPressed, isNull);

    await tester.ensureVisible(find.text(l10nEn.recipeFileImportConfirmAction));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nEn.recipeFileImportConfirmAction));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -1000));
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.bulkAddNoMatchLabel), findsOneWidget);
    await tester.tap(find.text(l10nEn.bulkAddSkipLabel).last);
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.recipeFileImportLeftOut), findsOneWidget);

    await tester.tap(find.text(l10nEn.recipeSaveLabel));
    await tester.pumpAndSettle();
    expect(
      repository.recipes.single.description,
      '${l10nEn.recipeFileImportNotCounted}\n- 1 pinch saffron',
    );
    expect(
      find.textContaining(l10nEn.recipeFileImportAlreadySaved),
      findsOneWidget,
    );
  });

  testWidgets('a second import asks, and cancelling saves nothing', (
    tester,
  ) async {
    const bread =
        '{"@type": "Recipe", "name": "Bread", '
        '"recipeIngredient": ["200 g flour"]}';
    await pumpDialog(tester, bread);
    await openRecipe(tester, 'Bread');
    await tester.tap(find.text(l10nEn.recipeSaveLabel));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Bread'));
    await tester.pumpAndSettle();
    for (final answer in [
      l10nEn.dialogCancelLabel,
      l10nEn.recipeFileImportDuplicateAction,
    ]) {
      expect(repository.recipes, hasLength(1));
      await tester.tap(find.text(l10nEn.recipeSaveLabel));
      await tester.pumpAndSettle();
      expect(
        find.text(l10nEn.recipeFileImportDuplicateContent('Bread')),
        findsOneWidget,
      );
      await tester.tap(find.text(answer));
      await tester.pumpAndSettle();
    }
    expect(repository.recipes, hasLength(2));
  });

  testWidgets('names no energy while calories are hidden (#1312)', (
    tester,
  ) async {
    await pumpDialog(
      tester,
      '{"@type": "Recipe", "name": "Bread", "recipeYield": 4, '
      '"recipeIngredient": ["200 g flour"], '
      '"nutrition": {"calories": "320 kcal"}}',
      showsEnergy: false,
    );
    await openRecipe(tester, 'Bread');
    expect(find.text('200 g'), findsOneWidget);
    expect(find.text(l10nEn.recipeFileImportUseFile), findsOneWidget);
    expect(find.textContaining('kcal'), findsNothing);
  });

  testWidgets("the file's own figures ask for the serving weight", (
    tester,
  ) async {
    await pumpDialog(
      tester,
      '{"@type": "Recipe", "name": "Stew", "recipeYield": 4, '
      '"recipeIngredient": ["1 cup beans"], '
      '"nutrition": {"calories": "320 kcal"}}',
    );
    await openRecipe(tester, 'Stew');
    await tester.tap(find.text(l10nEn.recipeFileImportUseFile));
    await tester.pumpAndSettle();
    expect(
      find.text(l10nEn.recipeFileImportFileFigures('320 kcal')),
      findsOneWidget,
    );
    expect(saveButton(tester).onPressed, isNull);

    await tester.enterText(find.byType(TextField).last, '400');
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nEn.recipeSaveLabel));
    await tester.pumpAndSettle();

    final saved = repository.recipes.single;
    expect(saved.totalWeightG, 1600);
    expect(saved.aggregatedNutrimentsPer100.energyKcal100, 80);
    expect(
      saved.ingredients.single.snapshotMeal.name,
      l10nEn.recipeFileImportFileFood('Stew'),
    );
  });

  testWidgets('a slip while typing the serving weight keeps what is there', (
    tester,
  ) async {
    await pumpDialog(
      tester,
      '{"@type": "Recipe", "name": "Stew", "recipeYield": 4, '
      '"recipeIngredient": ["1 cup beans"], '
      '"nutrition": {"calories": "320 kcal"}}',
    );
    await openRecipe(tester, 'Stew');
    await tester.tap(find.text(l10nEn.recipeFileImportUseFile));
    await tester.pumpAndSettle();

    final field = find.byType(TextField).last;
    String typed() => tester.widget<TextField>(field).controller!.text;
    for (final slip in ['12,5,', '12.5.', '12.5-', '12.555']) {
      await tester.enterText(field, '12.5');
      await tester.enterText(field, slip);
      expect(typed(), '12.5', reason: slip);
    }
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nEn.recipeSaveLabel));
    await tester.pumpAndSettle();
    expect(repository.recipes.single.totalWeightG, 50);
  });

  testWidgets('servings out of range are named on the field', (tester) async {
    await pumpDialog(tester, soup);
    await openRecipe(tester, 'Soup');
    final message = l10nEn.recipeFileImportServingsInvalid(1000);
    for (final (text, shown) in [
      ('0', findsOneWidget),
      ('99999999999999999999', findsOneWidget),
      ('4', findsNothing),
      ('', findsNothing),
    ]) {
      await tester.enterText(find.byType(TextField).first, text);
      await tester.pumpAndSettle();
      expect(find.text(message), shown, reason: text);
    }
  });

  testWidgets('leaving after a change asks first', (tester) async {
    await pumpDialog(tester, soup);
    await openRecipe(tester, 'Soup');
    await tester.enterText(find.byType(TextField).first, '3');
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.discardChangesTitle), findsOneWidget);
    await tester.tap(find.text(l10nEn.discardChangesConfirmLabel));
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.recipeFileImportTitle), findsOneWidget);
    expect(repository.recipes, isEmpty);
  });

  testWidgets('many problems and large text fit a small screen', (
    tester,
  ) async {
    final damaged = List.filled(60, '"text"').join(',');
    await pumpDialog(
      tester,
      '[{"@type": "Recipe", "name": "${'Long name ' * 20}", '
      '"nutrition": {"calories": 100}, '
      '"recipeIngredient": ["200 g flour ${'very ' * 40}", "2 eggs"]}, '
      '$damaged]',
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
    await openRecipe(tester, 'Long name');
    expect(tester.takeException(), isNull);
    await tester.drag(find.byType(ListView), const Offset(0, -2000));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a file with only damaged entries offers nothing to open', (
    tester,
  ) async {
    await pumpDialog(tester, '{"@type": "Recipe", "name": "Empty"}');
    expect(
      find.text(l10nEn.recipeFileImportNoIngredients('Empty')),
      findsOneWidget,
    );
    expect(find.text(l10nEn.recipeFileImportCheckAction), findsNothing);
  });
}
