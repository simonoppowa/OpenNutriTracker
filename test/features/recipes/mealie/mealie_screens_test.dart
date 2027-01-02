import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/usecase/compute_recipe_nutrition_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_all_recipes_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/save_recipe_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/schema_org_recipe_parser.dart';
import 'package:opennutritracker/features/recipes/data/mealie_client.dart';
import 'package:opennutritracker/features/recipes/data/mealie_connection_storage.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/mealie_recipes_cubit.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipe_import_review_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipes_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/mealie_connection_screen.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/mealie_recipes_screen.dart';
import 'package:opennutritracker/features/recipes/presentation/screens/recipe_import_review_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../helpers/recipe_import_fakes.dart';
import '../../../helpers/test_l10n.dart';
import '../../settings/daily_totals/daily_totals_harness.dart';
import 'fake_mealie_client.dart';

/// Holds a change back until [gate] completes.
class SlowKeystore extends MemoryKeystore {
  Completer<void>? gate;

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    await gate?.future;
    await super.write(key: key, value: value);
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    await gate?.future;
    await super.delete(key: key);
  }
}

void main() {
  late SlowKeystore keystore;
  late MealieConnectionStorage storage;
  late FakeMealieClient client;
  late FakeRecipeRepository repository;
  late FakeResolver resolver;

  setUp(() {
    keystore = SlowKeystore();
    storage = MealieConnectionStorage(keystore);
    client = FakeMealieClient()..names.addAll(['Bread', 'Cake', 'Soup']);
    repository = FakeRecipeRepository();
    resolver = FakeResolver({'flour': importFood('Flour', kcal: 350)});
    final compute = ComputeRecipeNutritionUseCase();
    final getAll = GetAllRecipesUseCase(repository);
    locator
      ..registerLazySingleton<RecipesBloc>(() => RecipesBloc(getAll))
      ..registerFactory(() => MealieRecipesCubit(storage, client, 'p'))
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

  Future<void> connected([String url = 'https://m.example']) => storage.write(
    'p',
    MealieConnection(url: Uri.parse(url), token: 'saved-token'),
  );

  Future<void> pump(
    WidgetTester tester, {
    double textScale = 1,
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          theme: ThemeData(brightness: brightness),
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
          home: const MealieRecipesScreen(),
          routes: {
            NavigationOptions.mealieConnectionRoute: (_) =>
                MealieConnectionScreen(
                  storage: storage,
                  client: client,
                  profileId: 'p',
                ),
            NavigationOptions.recipeImportReviewRoute: (_) =>
                const RecipeImportReviewScreen(),
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextField, label);
  final address = field(l10nEn.aiAssistEndpointFieldLabel);
  final token = field(l10nEn.mealieTokenFieldLabel);

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.pumpAndSettle();
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  Future<void> openConnection(WidgetTester tester) async {
    await tester.tap(find.byTooltip(l10nEn.mealieConnectionLabel));
    await tester.pumpAndSettle();
  }

  Future<void> submit(
    WidgetTester tester, {
    String? url,
    String? newToken,
  }) async {
    if (url != null) await tester.enterText(address, url);
    if (newToken != null) await tester.enterText(token, newToken);
    // The page scrolls to the field first.
    await tester.pumpAndSettle();
    await tapText(tester, l10nEn.mealieSubmitLabel);
  }

  group('connecting', () {
    testWidgets('from nothing to the list', (tester) async {
      await pump(tester);
      expect(find.text(l10nEn.mealieIntro), findsOneWidget);
      expect(client.searches, isEmpty);

      await tapText(tester, l10nEn.mealieConnectAction);
      await submit(
        tester,
        url: 'https://m.example/g/home',
        newToken: ' t0ken ',
      );
      expect(find.text(l10nEn.mealieConnectedLabel('v3.33.0')), findsOneWidget);
      expect(find.text('Bread'), findsOneWidget);
      final saved = (await storage.read('p'))!;
      expect('${saved.url}', 'https://m.example');
      expect(saved.token, 't0ken');
    });

    testWidgets('needs a usable address and token', (tester) async {
      await pump(tester);
      await tapText(tester, l10nEn.mealieConnectAction);
      await submit(tester, url: 'm.example');
      expect(find.text(l10nEn.aiAssistEndpointInvalidLabel), findsOneWidget);
      expect(find.text(l10nEn.mealieTokenRequired), findsOneWidget);
      await submit(tester, url: 'https://a:b@m.example', newToken: 'a b');
      expect(find.text(l10nEn.mealieAddressPassword), findsOneWidget);
      expect(find.text(l10nEn.dailyTotalsSecretInvalidLabel), findsOneWidget);
      expect(client.probed, isEmpty);
    });

    testWidgets('that fails says why and saves nothing', (tester) async {
      await pump(tester);
      await tapText(tester, l10nEn.mealieConnectAction);
      for (final (error, text) in [
        (MealieError.unreachable, l10nEn.dailyTotalsErrorUnreachable),
        (MealieError.timeout, l10nEn.dailyTotalsErrorTimeout),
        (MealieError.certificate, l10nEn.dailyTotalsErrorCertificate),
        (
          MealieError.insecureDestination,
          l10nEn.aiAssistEndpointPublicPlaintextLabel,
        ),
        (MealieError.redirected, l10nEn.mealieErrorRedirected),
        (MealieError.notMealie, l10nEn.mealieErrorNotMealie),
        (MealieError.unsupportedVersion, l10nEn.mealieErrorUnsupportedVersion),
        (MealieError.serverError, l10nEn.dailyTotalsErrorServer),
        (MealieError.tooLarge, l10nEn.mealieErrorTooLarge),
      ]) {
        client.versionError = error;
        await submit(tester, url: 'https://m.example', newToken: 't0ken');
        expect(find.text(text), findsOneWidget, reason: '$error');
      }
      // Not one of these requests carried the token.
      expect(client.tokens, isEmpty);

      client.versionError = null;
      client.listError = MealieError.unauthorized;
      await submit(tester);
      expect(find.text(l10nEn.mealieErrorUnauthorized), findsOneWidget);
      expect(keystore.store, isEmpty);
    });

    testWidgets('without encryption asks before the token goes', (
      tester,
    ) async {
      await pump(tester);
      await tapText(tester, l10nEn.mealieConnectAction);
      await submit(tester, url: 'http://192.168.1.5:9925', newToken: 't');
      expect(find.text(l10nEn.mealiePlaintextBody), findsOneWidget);
      expect(client.tokens, isEmpty);
      await tapText(tester, l10nEn.dialogCancelLabel);
      expect(client.tokens, isEmpty);
      expect(keystore.store, isEmpty);

      await submit(tester);
      await tapText(tester, l10nEn.mealiePlaintextAction);
      expect((await storage.read('p'))!.token, 't');
    });

    testWidgets('left during the test saves nothing', (tester) async {
      await pump(tester);
      await tapText(tester, l10nEn.mealieConnectAction);
      client.versionGate = Completer();
      await tester.enterText(address, 'https://m.example');
      await tester.enterText(token, 't0ken');
      await tester.ensureVisible(find.text(l10nEn.mealieSubmitLabel));
      await tester.tap(find.text(l10nEn.mealieSubmitLabel));
      await tester.pump();
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      // Not settled: the progress bar of the page moves until it is gone.
      await tester.pump(const Duration(seconds: 1));
      client.versionGate!.complete();
      await tester.pumpAndSettle();
      expect(client.tokens, isEmpty);
      expect(keystore.store, isEmpty);
      expect(find.text(l10nEn.mealieIntro), findsOneWidget);
    });

    testWidgets('that cannot be stored says so', (tester) async {
      await pump(tester);
      await tapText(tester, l10nEn.mealieConnectAction);
      keystore.broken = true;
      await submit(tester, url: 'https://m.example', newToken: 't0ken');
      expect(find.text(l10nEn.dailyTotalsSaveFailed), findsOneWidget);
    });

    testWidgets('again keeps the token for the same server only', (
      tester,
    ) async {
      await connected();
      await pump(tester);
      await openConnection(tester);
      expect(find.text('https://m.example'), findsOneWidget);
      expect(find.textContaining('saved-token'), findsNothing);
      expect(find.text(l10nEn.mealieTokenKeepHelper), findsOneWidget);

      client.tokens.clear();
      for (final other in ['https://other.example', 'http://m.example']) {
        await submit(tester, url: other);
        expect(find.text(l10nEn.mealieTokenRequiredAgain), findsOneWidget);
      }
      expect(client.tokens, isEmpty);

      await submit(tester, url: 'https://m.example/');
      expect(client.tokens, everyElement('saved-token'));
      expect((await storage.read('p'))!.token, 'saved-token');
    });

    testWidgets('again asks for the token when only the path changes', (
      tester,
    ) async {
      await connected('https://home.example/mealie-a');
      await pump(tester);
      await openConnection(tester);
      client.tokens.clear();
      for (final other in [
        'https://home.example/mealie-b',
        'https://home.example/mealie-a/b',
        'https://home.example/Mealie-a',
        'https://home.example',
      ]) {
        await submit(tester, url: other);
        expect(
          find.text(l10nEn.mealieTokenRequiredAgain),
          findsOneWidget,
          reason: other,
        );
      }
      expect(client.tokens, isEmpty);
      expect(client.probed, isEmpty);
      expect(
        '${(await storage.read('p'))!.url}',
        'https://home.example/mealie-a',
      );

      // A page of the same Mealie.
      await submit(tester, url: 'https://home.example/mealie-a/g/home');
      expect(client.tokens, isNotEmpty);
      expect(client.tokens, everyElement('saved-token'));
    });

    testWidgets('and leaving while it is stored still shows the list', (
      tester,
    ) async {
      await pump(tester);
      await tapText(tester, l10nEn.mealieConnectAction);
      keystore.gate = Completer();
      await tester.enterText(address, 'https://m.example');
      await tester.enterText(token, 't0ken');
      await tester.ensureVisible(find.text(l10nEn.mealieSubmitLabel));
      await tester.tap(find.text(l10nEn.mealieSubmitLabel));
      await tester.pump();
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pump(const Duration(seconds: 1));
      keystore.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Bread'), findsOneWidget);
    });

    testWidgets('undone and left at once uses the token no more', (
      tester,
    ) async {
      await connected();
      await pump(tester);
      await openConnection(tester);
      client.tokens.clear();
      keystore.gate = Completer();
      await tester.ensureVisible(find.text(l10nEn.mealieRemoveLabel));
      await tester.tap(find.text(l10nEn.mealieRemoveLabel));
      await tester.pump();
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pump(const Duration(seconds: 1));
      keystore.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.text(l10nEn.mealieIntro), findsOneWidget);
      expect(client.tokens, isEmpty);
    });

    testWidgets('can be undone', (tester) async {
      await connected();
      await pump(tester);
      await openConnection(tester);
      keystore.broken = true;
      await tapText(tester, l10nEn.mealieRemoveLabel);
      expect(find.text(l10nEn.dailyTotalsTurnOffFailed), findsOneWidget);

      // The message covers the button until it goes.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      keystore.broken = false;
      await tapText(tester, l10nEn.mealieRemoveLabel);
      expect(keystore.store, isEmpty);
      expect(find.text(l10nEn.mealieIntro), findsOneWidget);
      expect(find.text('Bread'), findsNothing);
    });
  });

  group('the list', () {
    testWidgets('shows more on request, and searches', (tester) async {
      await connected();
      await pump(tester);
      expect(find.text('Soup'), findsNothing);
      expect(find.text(l10nEn.mealieShownLabel(2, 3)), findsOneWidget);
      await tapText(tester, l10nEn.mealieShowMoreLabel);
      expect(find.text('Soup'), findsOneWidget);
      expect(find.text(l10nEn.mealieShowMoreLabel), findsNothing);

      await tester.drag(find.byType(ListView), const Offset(0, 1000));
      await tester.enterText(find.byType(TextField), 'Ca');
      await tester.enterText(find.byType(TextField), 'Cake');
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ListTile, 'Cake'), findsOneWidget);
      expect(find.text('Bread'), findsNothing);
      // One request for the pause in typing, not one per letter.
      expect(client.searches.last, ('Cake', 1));
      expect(client.searches, isNot(contains(('Ca', 1))));

      await tester.enterText(find.byType(TextField), 'nothing');
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text(l10nEn.noResultsFound), findsOneWidget);
    });

    testWidgets('of an empty server says so', (tester) async {
      client.names.clear();
      await connected();
      await pump(tester);
      expect(find.text(l10nEn.mealieEmptyLabel), findsOneWidget);
    });

    testWidgets('with nothing usable on its first page still goes on', (
      tester,
    ) async {
      client.unusable.addAll(['Bread', 'Cake']);
      await connected();
      await pump(tester);
      expect(find.text(l10nEn.mealieEmptyLabel), findsNothing);
      expect(find.text(l10nEn.mealieShownLabel(0, 3)), findsOneWidget);

      client.listError = MealieError.timeout;
      await tapText(tester, l10nEn.mealieShowMoreLabel);
      expect(find.text(l10nEn.dailyTotalsErrorTimeout), findsOneWidget);
      client.listError = null;
      await tapText(tester, l10nEn.mealieShowMoreLabel);
      expect(find.text('Soup'), findsOneWidget);
    });

    testWidgets('with nothing usable on any page ends, and is not called '
        'empty', (tester) async {
      client.names.addAll(['Stew', 'Tart']);
      client.unusable.addAll(client.names);
      await connected();
      await pump(tester);
      await tapText(tester, l10nEn.mealieShowMoreLabel);
      await tapText(tester, l10nEn.mealieShowMoreLabel);
      expect(find.text(l10nEn.mealieShowMoreLabel), findsNothing);
      expect(find.text(l10nEn.mealieShownLabel(0, 5)), findsOneWidget);
      expect(find.text(l10nEn.mealieEmptyLabel), findsNothing);
    });

    testWidgets('that fails gives the reason and a way on', (tester) async {
      client.listError = MealieError.unauthorized;
      await connected();
      await pump(tester);
      expect(find.text(l10nEn.mealieErrorUnauthorized), findsOneWidget);
      client.listError = null;
      await tapText(tester, l10nEn.retryLabel);
      expect(find.text('Bread'), findsOneWidget);
    });

    testWidgets('whose next page fails keeps what is there', (tester) async {
      await connected();
      await pump(tester);
      client.listError = MealieError.timeout;
      await tapText(tester, l10nEn.mealieShowMoreLabel);
      expect(find.text(l10nEn.dailyTotalsErrorTimeout), findsOneWidget);
      expect(find.text('Bread'), findsOneWidget);
      client.listError = null;
      await tapText(tester, l10nEn.mealieShowMoreLabel);
      expect(find.text('Soup'), findsOneWidget);
    });
  });

  group('a recipe', () {
    const bread =
        '{"name": "Bread", "recipeServings": 0, "recipeIngredient": '
        '[{"quantity": 200, "unit": {"name": "g"}, "food": {"name": "flour"}}]}';

    testWidgets('is checked before it is saved, and then marked', (
      tester,
    ) async {
      client.content = SchemaOrgRecipeParser.parse(bread);
      await connected();
      await pump(tester);
      expect(resolver.queries, isEmpty);

      await tester.tap(find.text('Bread'));
      await tester.pumpAndSettle();
      expect(find.text(l10nEn.recipeFileImportReviewTitle), findsOneWidget);
      expect(find.text(l10nEn.recipeFileImportNoServings), findsOneWidget);
      expect(resolver.queries, ['flour']);
      expect(repository.recipes, isEmpty);

      await tester.tap(find.text(l10nEn.recipeSaveLabel));
      await tester.pumpAndSettle();
      expect(repository.recipes.single.name, 'Bread');
      expect(find.text(l10nEn.recipeFileImportAlreadySaved), findsOneWidget);
    });

    testWidgets('that cannot be read stays closed and says why', (
      tester,
    ) async {
      await connected();
      await pump(tester);
      client.recipeError = MealieError.recipeGone;
      await tester.tap(find.text('Bread'));
      await tester.pumpAndSettle();
      expect(find.text(l10nEn.mealieErrorRecipeGone), findsOneWidget);

      client
        ..recipeError = null
        ..content = SchemaOrgRecipeParser.parse(
          '{"name": "Cake", "recipeIngredient": []}',
        );
      await tester.tap(find.text('Cake'));
      await tester.pumpAndSettle();
      expect(
        find.text(l10nEn.recipeFileImportNoIngredients('Cake')),
        findsOneWidget,
      );
      expect(find.text(l10nEn.recipeFileImportReviewTitle), findsNothing);
    });

    /// Taps [name] and leaves the answer to [FakeMealieClient.recipeGate].
    Future<void> tapRecipe(WidgetTester tester, String name) async {
      await tester.tap(find.text(name));
      await tester.pump();
    }

    testWidgets('is opened one at a time', (tester) async {
      client.content = SchemaOrgRecipeParser.parse(bread);
      client.recipeGate = Completer();
      await connected();
      await pump(tester);
      await tapRecipe(tester, 'Bread');
      await tapRecipe(tester, 'Cake');
      await tapRecipe(tester, 'Bread');
      expect(client.opened, ['bread']);
      client.recipeGate!.complete();
      await tester.pumpAndSettle();
      expect(find.text(l10nEn.recipeFileImportReviewTitle), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text(l10nEn.mealieLabel), findsOneWidget);
    });

    testWidgets('that lands on another page does not cover it', (tester) async {
      client.content = SchemaOrgRecipeParser.parse(bread);
      client.recipeGate = Completer();
      await connected();
      await pump(tester);
      await tapRecipe(tester, 'Bread');
      await tester.tap(find.byTooltip(l10nEn.mealieConnectionLabel));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      client.recipeGate!.complete();
      await tester.pumpAndSettle();
      expect(find.text(l10nEn.recipeFileImportReviewTitle), findsNothing);
      expect(find.text(l10nEn.mealieConnectionDescription), findsOneWidget);
    });

    testWidgets('of a removed connection does not open', (tester) async {
      client.content = SchemaOrgRecipeParser.parse(bread);
      client.recipeGate = Completer();
      await connected();
      await pump(tester);
      await tapRecipe(tester, 'Bread');
      await tester.tap(find.byTooltip(l10nEn.mealieConnectionLabel));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.ensureVisible(find.text(l10nEn.mealieRemoveLabel));
      await tester.tap(find.text(l10nEn.mealieRemoveLabel));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      client.recipeGate!.complete();
      await tester.pumpAndSettle();
      expect(find.text(l10nEn.recipeFileImportReviewTitle), findsNothing);
      expect(find.text(l10nEn.mealieIntro), findsOneWidget);
    });
  });

  testWidgets('everything fits a small screen with large text', (tester) async {
    client.names.insert(0, 'A recipe with quite a long name ' * 4);
    client.listError = MealieError.certificate;
    await connected();
    for (final brightness in Brightness.values) {
      await pump(tester, textScale: 2.5, brightness: brightness);
      expect(find.text(l10nEn.dailyTotalsErrorCertificate), findsOneWidget);
    }
    client.listError = null;
    await tapText(tester, l10nEn.retryLabel);
    await openConnection(tester);
    client.versionError = MealieError.notMealie;
    await tapText(tester, l10nEn.mealieSubmitLabel);
    expect(find.text(l10nEn.mealieErrorNotMealie), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
