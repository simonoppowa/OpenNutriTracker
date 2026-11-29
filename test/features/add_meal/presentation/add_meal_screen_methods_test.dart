import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/recipe_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/photo_dish.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/resolve_photo_dish_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/search_products_usecase.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_screen.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/add_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_toggle_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/food_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/products_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/recent_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/screens/bulk_add_screen.dart';
import 'package:opennutritracker/features/meal_detail/meal_detail_screen.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipe_builder_screen.dart';
import 'package:opennutritracker/features/scanner/scanner_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../helpers/fake_favourites.dart';
import '../../../helpers/test_l10n.dart';

class _FakeGetIntakeUsecase implements GetIntakeUsecase {
  @override
  Future<List<IntakeEntity>> getRecentIntake() async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeGetConfigUsecase implements GetConfigUsecase {
  final bool imperial;

  _FakeGetConfigUsecase({this.imperial = false});

  @override
  Future<ConfigEntity> getConfig() async => ConfigEntity(
    true,
    true,
    false,
    AppThemeEntity.system,
    usesImperialFoodUnits: imperial,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeSearch implements SearchProductsUseCase {
  @override
  Future<SearchProductsResult> searchOFFProductsByString(
    String searchString, {
    bool skipRemote = false,
  }) async => const SearchProductsResult(
    meals: <MealEntity>[],
    remoteSourceEmpty: true,
  );

  @override
  Future<SearchProductsResult> searchFDCFoodByString(
    String searchString, {
    bool skipRemote = false,
    bool forResolution = false,
  }) async => const SearchProductsResult(
    meals: <MealEntity>[],
    remoteSourceEmpty: true,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

/// A keystore holding only the flag that hides the AI features (#1518).
class _HiddenAiStorage implements FlutterSecureStorage {
  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => key == 'AiAssistHiddenTag' ? 'true' : null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final getIt = GetIt.instance;
FakeFavourites? _favourites;

Future<void> _register({bool imperial = false, bool aiHidden = false}) async {
  await getIt.reset();
  if (aiHidden) {
    getIt.registerSingleton<AiCredentialStorage>(
      AiCredentialStorage(_HiddenAiStorage()),
    );
  }
  final config = _FakeGetConfigUsecase(imperial: imperial);
  final search = _FakeSearch();
  getIt.registerFactory<AddMealBloc>(() => AddMealBloc(config));
  getIt.registerFactory<ProductsBloc>(() => ProductsBloc(search, config));
  getIt.registerFactory<FoodBloc>(() => FoodBloc(search, config));
  getIt.registerFactory<RecentMealBloc>(
    () => RecentMealBloc(_FakeGetIntakeUsecase(), config),
  );
  await _favourites?.dispose();
  final favourites = _favourites = FakeFavourites();
  getIt.registerFactory<FavouriteMealBloc>(
    () => FavouriteMealBloc(favourites.get, config),
  );
  getIt.registerFactory<FavouriteToggleBloc>(
    () => FavouriteToggleBloc(favourites.get, favourites.toggle),
  );
}

/// The add-food screen at the root, and a stub for every route it pushes
/// that records what it was asked for.
Widget _app(List<RouteSettings> pushed) => MaterialApp(
  localizationsDelegates: const [
    S.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  supportedLocales: S.supportedLocales,
  onGenerateRoute: (settings) {
    if (settings.name == Navigator.defaultRouteName) {
      return MaterialPageRoute<void>(
        settings: RouteSettings(
          name: settings.name,
          arguments: AddMealScreenArguments(
            AddMealType.breakfastType,
            DateTime(2026, 10, 18),
          ),
        ),
        builder: (_) => const AddMealScreen(),
      );
    }
    pushed.add(settings);
    return MaterialPageRoute<void>(
      settings: settings,
      builder: (_) => const Scaffold(body: SizedBox()),
    );
  },
);

void main() {
  testWidgets('barcode and photo sit in the search field, the rest in the '
      'menu', (tester) async {
    await _register();
    await tester.pumpWidget(_app([]));
    await tester.pumpAndSettle();

    expect(find.bySemanticsIdentifier('meal-search-barcode'), findsOneWidget);
    expect(find.bySemanticsIdentifier('meal-search-photo'), findsOneWidget);
    expect(find.bySemanticsIdentifier('add-meal-cook-mode'), findsOneWidget);
    expect(find.bySemanticsIdentifier('add-meal-tab-recent'), findsOneWidget);
    expect(
      find.bySemanticsIdentifier('add-meal-tab-favourites'),
      findsOneWidget,
    );
    // The source chips, the method tiles and the describe panel are gone.
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.bySemanticsIdentifier('add-meal-method-barcode'), findsNothing);
    expect(find.bySemanticsIdentifier('add-meal-describe-input'), findsNothing);
    expect(find.bySemanticsIdentifier('add-meal-quick-add'), findsNothing);

    await tester.tap(find.bySemanticsIdentifier('add-meal-more'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsIdentifier('add-meal-quick-add'), findsOneWidget);
    expect(find.bySemanticsIdentifier('add-meal-describe'), findsOneWidget);
  });

  testWidgets('with the AI features hidden, the photo goes and Describe '
      'loses its AI icon (#1518)', (tester) async {
    await _register(aiHidden: true);
    await tester.pumpWidget(_app([]));
    await tester.pumpAndSettle();

    expect(find.bySemanticsIdentifier('meal-search-photo'), findsNothing);
    expect(find.bySemanticsIdentifier('meal-search-barcode'), findsOneWidget);

    await tester.tap(find.bySemanticsIdentifier('add-meal-more'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsIdentifier('add-meal-describe'), findsOneWidget);
    expect(find.byIcon(Icons.auto_awesome_rounded), findsNothing);
  });

  testWidgets('Barcode opens the scanner for this meal', (tester) async {
    await _register();
    final pushed = <RouteSettings>[];
    await tester.pumpWidget(_app(pushed));
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsIdentifier('meal-search-barcode'));
    await tester.pumpAndSettle();

    expect(pushed.single.name, NavigationOptions.scannerRoute);
    expect(
      (pushed.single.arguments as ScannerScreenArguments).intakeTypeEntity,
      IntakeTypeEntity.breakfast,
    );
  });

  testWidgets('Describe opens the review screen to type the meal', (
    tester,
  ) async {
    await _register(imperial: true);
    final pushed = <RouteSettings>[];
    await tester.pumpWidget(_app(pushed));
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsIdentifier('add-meal-more'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsIdentifier('add-meal-describe'));
    await tester.pumpAndSettle();

    expect(pushed.single.name, NavigationOptions.bulkAddRoute);
    final args = pushed.single.arguments as BulkAddScreenArguments;
    expect(args.initialText, isNull);
    expect(args.startWithPhoto, isFalse);
    expect(args.photoDish, isFalse);
    expect(args.intakeTypeEntity, IntakeTypeEntity.breakfast);
    expect(args.usesImperialUnits, isTrue);
  });

  testWidgets('the photo goes to the review screen ready for a photo', (
    tester,
  ) async {
    await _register();
    final pushed = <RouteSettings>[];
    await tester.pumpWidget(_app(pushed));
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsIdentifier('meal-search-photo'));
    await tester.pumpAndSettle();

    expect(pushed.single.name, NavigationOptions.bulkAddRoute);
    final args = pushed.single.arguments as BulkAddScreenArguments;
    expect(args.startWithPhoto, isTrue);
    expect(args.photoDish, isTrue);
    expect(args.initialText, isNull);
  });

  group('a photo read as a dish', () {
    MealEntity food(String name) => MealEntity(
      code: name,
      name: name,
      url: null,
      mealQuantity: null,
      mealUnit: 'g',
      servingQuantity: null,
      servingUnit: null,
      servingSize: null,
      nutriments: MealNutrimentsEntity.empty(),
      source: MealSourceEntity.fdc,
    );

    /// Takes the photo and has the review screen hand [draft] back.
    Future<List<RouteSettings>> returnDraft(
      WidgetTester tester,
      PhotoDishDraft draft,
    ) async {
      await _register();
      final pushed = <RouteSettings>[];
      await tester.pumpWidget(_app(pushed));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsIdentifier('meal-search-photo'));
      await tester.pumpAndSettle();
      tester.state<NavigatorState>(find.byType(Navigator)).pop(draft);
      await tester.pumpAndSettle();
      return pushed;
    }

    testWidgets('opens as a new recipe with every estimate marked', (
      tester,
    ) async {
      final egg = food('Ei');
      final butter = food('Butter');
      final pushed = await returnDraft(
        tester,
        PhotoDishDraft(
          name: 'Rührei',
          kind: PhotoDishKind.dish,
          matches: [
            PhotoDishMatch(
              ingredient: const PhotoDishIngredient(query: 'Ei', grams: 120),
              meal: egg,
            ),
            PhotoDishMatch(
              ingredient: const PhotoDishIngredient(query: 'Butter'),
              meal: butter,
            ),
            const PhotoDishMatch(
              ingredient: PhotoDishIngredient(query: 'Schnittlauch', grams: 2),
              meal: null,
            ),
          ],
        ),
      );

      expect(pushed.last.name, NavigationOptions.recipeBuilderRoute);
      final args = pushed.last.arguments as RecipeBuilderArguments;
      expect(args.saveAndLog, isTrue);
      expect(args.prefillName, 'Rührei');
      expect(args.prefillIngredients.map((i) => i.meal), [egg, butter]);
      // No believable estimate for the butter: a round start, marked too.
      expect(args.prefillIngredients.map((i) => i.grams), [120, 100]);
      expect(args.prefillUnmatched, ['Schnittlauch']);
    });

    testWidgets('one food on its own opens at the estimated amount', (
      tester,
    ) async {
      final apple = food('Apfel');
      final pushed = await returnDraft(
        tester,
        PhotoDishDraft(
          name: 'Apfel',
          kind: PhotoDishKind.single,
          matches: [
            PhotoDishMatch(
              ingredient: const PhotoDishIngredient(query: 'Apfel', grams: 180),
              meal: apple,
            ),
          ],
        ),
      );

      expect(pushed.last.name, NavigationOptions.mealDetailRoute);
      final args = pushed.last.arguments as MealDetailScreenArguments;
      expect(args.mealEntity, same(apple));
      expect(args.estimatedGrams, 180);
      expect(args.logTray, isNotNull);
    });

    testWidgets('nothing matched says so and opens nothing', (tester) async {
      final pushed = await returnDraft(
        tester,
        const PhotoDishDraft(
          name: 'Etwas',
          kind: PhotoDishKind.dish,
          matches: [
            PhotoDishMatch(
              ingredient: PhotoDishIngredient(query: 'Unbekannt'),
              meal: null,
            ),
          ],
        ),
      );

      expect(pushed.single.name, NavigationOptions.bulkAddRoute);
      expect(find.text(l10nEn.photoNothingMatchedLabel), findsOneWidget);
    });
  });

  testWidgets('Cook starts a new recipe', (tester) async {
    await _register();
    final pushed = <RouteSettings>[];
    await tester.pumpWidget(_app(pushed));
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsIdentifier('add-meal-cook-mode'));
    await tester.pumpAndSettle();

    expect(pushed.single.name, NavigationOptions.recipeBuilderRoute);
    expect(
      (pushed.single.arguments as RecipeBuilderArguments).saveAndLog,
      isTrue,
    );
  });

  testWidgets('the cooked recipe opens for logging to this meal', (
    tester,
  ) async {
    await _register();
    final pushed = <RouteSettings>[];
    await tester.pumpWidget(_app(pushed));
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsIdentifier('add-meal-cook-mode'));
    await tester.pumpAndSettle();
    final recipe = RecipeEntity(
      id: 'pancakes',
      name: 'Pancakes',
      description: null,
      ingredients: const [],
      totalWeightG: 600,
      aggregatedNutrimentsPer100: MealNutrimentsEntity.empty(),
      createdAt: DateTime(2026, 11, 29),
      updatedAt: DateTime(2026, 11, 29),
      servingsCount: null,
    );
    tester.state<NavigatorState>(find.byType(Navigator)).pop(recipe);
    await tester.pumpAndSettle();

    expect(pushed.last.name, NavigationOptions.mealDetailRoute);
    final args = pushed.last.arguments as MealDetailScreenArguments;
    expect(args.mealEntity.source, MealSourceEntity.recipe);
    expect(args.mealEntity.name, 'Pancakes');
    expect(args.intakeTypeEntity, IntakeTypeEntity.breakfast);
    expect(args.logTray, isNotNull);
  });

  testWidgets('leaving the builder without saving logs nothing', (
    tester,
  ) async {
    await _register();
    final pushed = <RouteSettings>[];
    await tester.pumpWidget(_app(pushed));
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsIdentifier('add-meal-cook-mode'));
    await tester.pumpAndSettle();
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();

    expect(pushed.single.name, NavigationOptions.recipeBuilderRoute);
  });

  testWidgets('the tabs switch between Recent and Favourites', (tester) async {
    await _register();
    await tester.pumpWidget(_app([]));
    await tester.pumpAndSettle();

    expect(find.text(l10nEn.noMealsRecentlyAddedLabel), findsOneWidget);
    await tester.tap(find.bySemanticsIdentifier('add-meal-tab-favourites'));
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.favouritesEmptyTitle), findsOneWidget);
    await tester.tap(find.bySemanticsIdentifier('add-meal-tab-recent'));
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.noMealsRecentlyAddedLabel), findsOneWidget);
  });

  // Portrait, the landscape case #165 was about, and a large system font.
  for (final (size, scale) in const [
    (Size(360, 780), 1.0),
    (Size(780, 360), 1.0),
    (Size(640, 360), 2.0),
    (Size(360, 780), 2.0),
  ]) {
    testWidgets('the screen fits at $size, text x$scale', (tester) async {
      await _register();
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(_app([]));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.bySemanticsIdentifier('add-meal-cook-mode'), findsOneWidget);
    });
  }
}
