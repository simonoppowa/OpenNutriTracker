import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/search_products_usecase.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_screen.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/add_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_toggle_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/food_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/products_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/recent_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/meal_item_card.dart';
import 'package:opennutritracker/features/scanner/scanner_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../helpers/fake_favourites.dart';
import '../../../helpers/test_l10n.dart';

/// Counts reads of recent history: each one copies and sorts the whole
/// intake box, so typing must not trigger one per keystroke (#1334 review).
class _FakeGetIntakeUsecase implements GetIntakeUsecase {
  final List<IntakeEntity> recent;
  int recentReads = 0;
  bool fails = false;

  _FakeGetIntakeUsecase(this.recent);

  @override
  Future<List<IntakeEntity>> getRecentIntake() async {
    recentReads++;
    if (fails) throw StateError('history unreadable');
    return recent;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeGetConfigUsecase implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeSearch implements SearchProductsUseCase {
  final List<String> offQueries = [];
  final List<String> fdcQueries = [];
  List<MealEntity> products = const [];
  List<MealEntity> food = const [];

  @override
  Future<SearchProductsResult> searchOFFProductsByString(
    String searchString, {
    bool skipRemote = false,
  }) async {
    offQueries.add(searchString);
    return SearchProductsResult(meals: products, remoteSourceEmpty: true);
  }

  @override
  Future<SearchProductsResult> searchFDCFoodByString(
    String searchString, {
    bool skipRemote = false,
    bool forResolution = false,
  }) async {
    fdcQueries.add(searchString);
    return SearchProductsResult(meals: food, remoteSourceEmpty: true);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

IntakeEntity _intake(String name) => IntakeEntity(
  id: name,
  unit: 'g',
  amount: 100,
  type: IntakeTypeEntity.lunch,
  meal: MealEntity(
    code: name,
    name: name,
    url: null,
    mealQuantity: null,
    mealUnit: 'g',
    servingQuantity: null,
    servingUnit: 'g',
    servingSize: null,
    nutriments: MealNutrimentsEntity.empty(),
    source: MealSourceEntity.custom,
  ),
  dateTime: DateTime(2026, 10, 1),
);

MealEntity _meal(String name, MealSourceEntity source) => MealEntity(
  code: name,
  name: name,
  url: null,
  mealQuantity: null,
  mealUnit: 'g',
  servingQuantity: null,
  servingUnit: 'g',
  servingSize: null,
  nutriments: MealNutrimentsEntity.empty(),
  source: source,
);

Finder _withIdentifier(String identifier) => find.byWidgetPredicate(
  (widget) => widget is Semantics && widget.properties.identifier == identifier,
);

final getIt = GetIt.instance;

late _FakeGetIntakeUsecase _intakeUsecase;
late _FakeSearch _search;
FakeFavourites? _favourites;

Future<void> _register(List<IntakeEntity> recent) async {
  await getIt.reset();
  _intakeUsecase = _FakeGetIntakeUsecase(recent);
  _search = _FakeSearch();
  final config = _FakeGetConfigUsecase();
  getIt.registerFactory<AddMealBloc>(() => AddMealBloc(config));
  getIt.registerFactory<ProductsBloc>(() => ProductsBloc(_search, config));
  getIt.registerFactory<FoodBloc>(() => FoodBloc(_search, config));
  getIt.registerFactory<RecentMealBloc>(
    () => RecentMealBloc(_intakeUsecase, config),
  );
  // #1307: the screen's Favourites source and the stars on its cards.
  await _favourites?.dispose();
  final favourites = _favourites = FakeFavourites();
  getIt.registerFactory<FavouriteMealBloc>(
    () => FavouriteMealBloc(favourites.get, config),
  );
  getIt.registerFactory<FavouriteToggleBloc>(
    () => FavouriteToggleBloc(favourites.get, favourites.toggle),
  );
}

/// The arguments of the last scanner route pushed, null when none was.
ScannerScreenArguments? _openedScanner;

Widget _app() => MaterialApp(
  localizationsDelegates: const [
    S.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  supportedLocales: S.supportedLocales,
  onGenerateRoute: (settings) {
    if (settings.name == NavigationOptions.scannerRoute) {
      _openedScanner = settings.arguments as ScannerScreenArguments;
      return MaterialPageRoute<void>(builder: (_) => const Scaffold());
    }
    return MaterialPageRoute<void>(
      settings: RouteSettings(
        name: settings.name,
        arguments: AddMealScreenArguments(
          AddMealType.lunchType,
          DateTime(2026, 10, 1),
        ),
      ),
      builder: (_) => const AddMealScreen(),
    );
  },
);

/// Opens the screen and types [query] without touching a chip first.
Future<void> _openAndType(WidgetTester tester, String query) async {
  await tester.pumpWidget(_app());
  await tester.pumpAndSettle();
  await _type(tester, query);
}

Future<void> _type(WidgetTester tester, String query) async {
  await tester.enterText(find.byType(TextField).first, query);
  await tester.pumpAndSettle();
}

void _expectSelected(WidgetTester tester, String chipLabel) {
  final selected = tester
      .widgetList<ChoiceChip>(find.byType(ChoiceChip))
      .where((chip) => chip.selected)
      .map((chip) => (chip.label as Text).data);
  expect(selected, [chipLabel]);
}

Finder _card(String name) => find.byWidgetPredicate(
  (widget) => widget is MealItemCard && widget.mealEntity.name == name,
);

Finder _searchAll() => find.text(l10nEn.noResultsSearchAll);

void main() {
  group('RecentMealBloc search-as-you-type', () {
    for (final failOld in [false, true]) {
      test(
        'an old load cannot replace a newer query; failure=$failOld',
        () async {
          final old = Completer<List<IntakeEntity>>();
          final usecase = _DelayedRecent(old.future, [_intake('Banana')]);
          final bloc = RecentMealBloc(usecase, _FakeGetConfigUsecase());
          addTearDown(bloc.close);
          bloc.add(const LoadRecentMealEvent(searchString: 'apple'));
          await Future<void>.delayed(Duration.zero);
          bloc.add(const LoadRecentMealEvent(searchString: 'ban'));
          await Future<void>.delayed(Duration.zero);
          if (failOld) {
            old.completeError(StateError('old read failed'));
          } else {
            old.complete([_intake('Apple')]);
          }
          await Future<void>.delayed(Duration.zero);
          expect(
            (bloc.state as RecentMealLoadedState).recentMeals.single.name,
            'Banana',
          );
          bloc.add(const RecentMealSearchChangedEvent(searchString: 'bana'));
          await Future<void>.delayed(Duration.zero);
          expect(usecase.recentReads, 2);
        },
      );
    }

    test('keystrokes filter the loaded history without re-reading storage',
        () async {
      final usecase = _FakeGetIntakeUsecase([
        _intake('Apple'),
        _intake('Banana'),
      ]);
      final bloc = RecentMealBloc(usecase, _FakeGetConfigUsecase());
      addTearDown(bloc.close);

      bloc.add(const LoadRecentMealEvent(searchString: ''));
      await Future<void>.delayed(Duration.zero);
      for (final query in ['a', 'ap', 'app', 'ban']) {
        bloc.add(RecentMealSearchChangedEvent(searchString: query));
        await Future<void>.delayed(Duration.zero);
      }

      expect(usecase.recentReads, 1);
      final state = bloc.state as RecentMealLoadedState;
      expect(state.recentMeals.map((m) => m.name), ['Banana']);
    });

    test('a keystroke before anything is loaded reads storage once', () async {
      final usecase = _FakeGetIntakeUsecase([_intake('Apple')]);
      final bloc = RecentMealBloc(usecase, _FakeGetConfigUsecase());
      addTearDown(bloc.close);

      bloc.add(const RecentMealSearchChangedEvent(searchString: 'a'));
      bloc.add(const RecentMealSearchChangedEvent(searchString: 'ap'));
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(usecase.recentReads, 1);
      final state = bloc.state as RecentMealLoadedState;
      expect(state.recentMeals.map((m) => m.name), ['Apple']);
    });

    test('an explicit load re-reads storage', () async {
      final usecase = _FakeGetIntakeUsecase([_intake('Apple')]);
      final bloc = RecentMealBloc(usecase, _FakeGetConfigUsecase());
      addTearDown(bloc.close);

      bloc.add(const LoadRecentMealEvent(searchString: ''));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const LoadRecentMealEvent(searchString: 'ap'));
      await Future<void>.delayed(Duration.zero);

      expect(usecase.recentReads, 2);
    });

    test('tells an empty history apart from a query without matches', () async {
      Future<RecentMealLoadedState> filtered(List<IntakeEntity> recent) async {
        final bloc = RecentMealBloc(
          _FakeGetIntakeUsecase(recent),
          _FakeGetConfigUsecase(),
        );
        addTearDown(bloc.close);
        bloc.add(const RecentMealSearchChangedEvent(searchString: 'zz'));
        await Future<void>.delayed(const Duration(milliseconds: 10));
        return bloc.state as RecentMealLoadedState;
      }

      final noMatch = await filtered([_intake('Apple')]);
      expect(noMatch.recentMeals, isEmpty);
      expect(noMatch.historyIsEmpty, isFalse);
      expect((await filtered([])).historyIsEmpty, isTrue);
    });
  });

  group('AddMealScreen sticky Recent search', () {
    tearDown(() async => getIt.reset());

    testWidgets('each meal result list identifies its parent surface', (
      tester,
    ) async {
      await _register([_intake('Apple')]);
      _search
        ..products = [_meal('Product', MealSourceEntity.off)]
        ..food = [_meal('Food', MealSourceEntity.fdc)];
      await _openAndType(tester, 'ap');
      await tester.tap(find.text(l10nEn.allItemsLabel));
      await tester.pumpAndSettle();
      expect(_withIdentifier('add-meal-all-list'), findsOneWidget);

      await tester.tap(find.text(l10nEn.searchProductsPage));
      await tester.pumpAndSettle();
      expect(_withIdentifier('add-meal-products-list'), findsOneWidget);

      await tester.tap(find.text(l10nEn.searchFoodPage));
      await tester.pumpAndSettle();
      expect(_withIdentifier('add-meal-food-list'), findsOneWidget);

      await tester.tap(find.text(l10nEn.recentlyAddedLabel));
      await tester.pumpAndSettle();
      expect(_withIdentifier('add-meal-recent-list'), findsOneWidget);
    });

    testWidgets(
        'Search all is offered only once the query is long enough to search, '
        'and typing never re-reads recent history', (tester) async {
      await _register([_intake('Apple')]);
      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();

      // Explicitly pick Recent so typing stays there (#576).
      await tester.tap(find.text(l10nEn.recentlyAddedLabel));
      await tester.pumpAndSettle();
      expect(_withIdentifier('add-meal-recent-list'), findsOneWidget);
      final readsBeforeTyping = _intakeUsecase.recentReads;

      // One character: All would refuse to search it, so no CTA.
      await tester.enterText(find.byType(TextField).first, 'z');
      await tester.pumpAndSettle();
      expect(find.text(l10nEn.noResultsFound), findsOneWidget);
      expect(_searchAll(), findsNothing);

      // Two characters: the CTA appears and runs the promised search.
      await tester.enterText(find.byType(TextField).first, 'zz');
      await tester.pumpAndSettle();
      expect(_searchAll(), findsOneWidget);
      expect(_intakeUsecase.recentReads, readsBeforeTyping);

      await tester.ensureVisible(_searchAll());
      await tester.pumpAndSettle();
      await tester.tap(_searchAll());
      await tester.pumpAndSettle();
      expect(_search.offQueries, contains('zz'));
      expect(_search.fdcQueries, contains('zz'));
      expect(find.text(l10nEn.noResultsFound), findsOneWidget);
    });
  });

  group('AddMealScreen opened on Recent (#576)', () {
    setUp(() => _openedScanner = null);
    tearDown(() async => getIt.reset());

    testWidgets('typing keeps Recent selected and searches nothing online', (
      tester,
    ) async {
      await _register([_intake('Apple'), _intake('Banana')]);
      _search.products = [_meal('Apple pie', MealSourceEntity.off)];
      await _openAndType(tester, 'app');

      _expectSelected(tester, l10nEn.recentlyAddedLabel);
      expect(_card('Apple'), findsOneWidget);
      expect(_card('Banana'), findsNothing);
      expect(_card('Apple pie'), findsNothing);
      expect(_search.offQueries, isEmpty);
      expect(_search.fdcQueries, isEmpty);
    });

    testWidgets('an empty result offers Search all, which searches the query', (
      tester,
    ) async {
      await _register([_intake('Apple')]);
      _search.products = [_meal('Zzz bar', MealSourceEntity.off)];
      await _openAndType(tester, 'zz');
      expect(find.text(l10nEn.noResultsFound), findsOneWidget);

      await tester.tap(_searchAll());
      await tester.pumpAndSettle();

      _expectSelected(tester, l10nEn.allItemsLabel);
      expect(_search.offQueries, ['zz']);
      expect(_search.fdcQueries, ['zz']);
      expect(_card('Zzz bar'), findsOneWidget);

      // Typing on stays on All; clearing the field goes back to Recent,
      // where the next query stays again.
      await _type(tester, 'zzz');
      _expectSelected(tester, l10nEn.allItemsLabel);
      await _type(tester, '');
      _expectSelected(tester, l10nEn.recentlyAddedLabel);
      await _type(tester, 'app');
      _expectSelected(tester, l10nEn.recentlyAddedLabel);
      expect(_card('Apple'), findsOneWidget);
    });

    testWidgets('Search all on an empty result is not behind the keyboard', (
      tester,
    ) async {
      // A small phone, 375 x 667, with a 260 high keyboard.
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(375, 667);
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      addTearDown(tester.view.reset);
      await _register([_intake('Apple')]);
      await _openAndType(tester, 'zz');

      expect(tester.getRect(_searchAll()).bottom, lessThan(667 - 260));
      await tester.tap(_searchAll());
      await tester.pumpAndSettle();
      _expectSelected(tester, l10nEn.allItemsLabel);
    });

    testWidgets('matches are followed by Search all, once All would search', (
      tester,
    ) async {
      await _register([_intake('Apple')]);
      _search.products = [_meal('Apple pie', MealSourceEntity.off)];
      await _openAndType(tester, '');
      expect(_searchAll(), findsNothing);

      await _type(tester, 'a');
      expect(_card('Apple'), findsOneWidget);
      expect(_searchAll(), findsNothing);

      await _type(tester, 'ap');
      expect(_card('Apple'), findsOneWidget);
      await tester.tap(_searchAll());
      await tester.pumpAndSettle();

      _expectSelected(tester, l10nEn.allItemsLabel);
      expect(_card('Apple pie'), findsOneWidget);
    });

    testWidgets('Search all below matches scrolls clear of the keyboard', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(375, 667);
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      addTearDown(tester.view.reset);
      await _register([_intake('Apple'), _intake('Apple pie')]);
      await _openAndType(tester, 'ap');

      await tester.drag(
        _withIdentifier('add-meal-recent-list'),
        const Offset(0, -600),
      );
      await tester.pumpAndSettle();
      expect(tester.getRect(_searchAll()).bottom, lessThan(667 - 260));
      await tester.tap(_searchAll());
      await tester.pumpAndSettle();
      _expectSelected(tester, l10nEn.allItemsLabel);
    });

    testWidgets('submitting a query Recent has no match for searches All', (
      tester,
    ) async {
      await _register([_intake('Apple')]);
      _search.products = [_meal('Mango', MealSourceEntity.off)];
      await _openAndType(tester, 'm');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      // One character: All would refuse to search it.
      _expectSelected(tester, l10nEn.recentlyAddedLabel);

      await _type(tester, 'mango');
      _expectSelected(tester, l10nEn.recentlyAddedLabel);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      _expectSelected(tester, l10nEn.allItemsLabel);
      expect(_search.offQueries, ['mango']);
      expect(_search.fdcQueries, ['mango']);
      expect(_card('Mango'), findsOneWidget);
    });

    testWidgets('a trailing space still finds the food', (tester) async {
      await _register([_intake('Apple')]);
      await _openAndType(tester, 'Apple ');
      expect(_card('Apple'), findsOneWidget);

      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      _expectSelected(tester, l10nEn.recentlyAddedLabel);
      expect(_card('Apple'), findsOneWidget);
    });

    testWidgets('with nothing logged yet, typing searches All', (tester) async {
      await _register([]);
      _search.products = [_meal('Apple pie', MealSourceEntity.off)];
      await _openAndType(tester, 'ap');

      _expectSelected(tester, l10nEn.allItemsLabel);
      expect(_card('Apple pie'), findsOneWidget);
    });

    testWidgets('with an unreadable history, typing searches All', (
      tester,
    ) async {
      await _register([]);
      _intakeUsecase.fails = true;
      _search.products = [_meal('Apple pie', MealSourceEntity.off)];
      await _openAndType(tester, 'ap');

      _expectSelected(tester, l10nEn.allItemsLabel);
      expect(_card('Apple pie'), findsOneWidget);
    });

    testWidgets('Retry after a failed read keeps the typed query', (
      tester,
    ) async {
      await _register([_intake('Apple'), _intake('Banana')]);
      _intakeUsecase.fails = true;
      await _openAndType(tester, 'ap');
      await tester.tap(find.text(l10nEn.recentlyAddedLabel));
      await tester.pumpAndSettle();

      _intakeUsecase.fails = false;
      await tester.tap(find.text(l10nEn.retryLabel));
      await tester.pumpAndSettle();
      expect(_card('Apple'), findsOneWidget);
      expect(_card('Banana'), findsNothing);
    });

    testWidgets('a submitted barcode still opens the scanner', (tester) async {
      await _register([_intake('Apple')]);
      await _openAndType(tester, '4006381333931');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      expect(_openedScanner?.initialBarcode, '4006381333931');
    });
  });
}

class _DelayedRecent extends _FakeGetIntakeUsecase {
  _DelayedRecent(this.first, super.recent);
  final Future<List<IntakeEntity>> first;

  @override
  Future<List<IntakeEntity>> getRecentIntake() async {
    recentReads++;
    return recentReads == 1 ? first : recent;
  }
}
