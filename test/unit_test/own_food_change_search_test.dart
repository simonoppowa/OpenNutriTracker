import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/recipe_data_source.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/recipe_dbo.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/search_products_usecase.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/food_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/products_bloc.dart';

import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

/// One of the user's own foods changes while a search list is loaded, or is
/// still loading, over the real saved-foods box (in memory).
void main() {
  late CustomMealDataSource library;
  late _Servers servers;
  late _Diary diary;
  late SearchProductsUseCase search;
  var run = 0;

  setUpAll(registerHiveAdaptersOnce);

  setUp(() async {
    run++;
    final db = FakeHiveDBProvider(
      customMealBox: await Hive.openBox<MealDBO>(
        'own_food_custom_$run',
        bytes: Uint8List(0),
      ),
      recipeBox: await Hive.openBox<RecipeDBO>(
        'own_food_recipe_$run',
        bytes: Uint8List(0),
      ),
    );
    library = CustomMealDataSource(db);
    servers = _Servers();
    diary = _Diary();
    search = SearchProductsUseCase(
      servers,
      diary,
      library,
      _NoCache(),
      RecipeDataSource(db),
      _Config(),
    );
  });

  Future<void> save(double kcal, {String name = 'Soup'}) => library
      .saveCustomMeal(MealDBO.fromMealEntity(_meal('own-1', name, kcal)));

  final blocs = <String, _Searcher Function()>{
    'products': () {
      final bloc = ProductsBloc(
        search,
        _Config(),
        ownFoodChanges: search.watchOwnFoods(),
      );
      return _Searcher(
        bloc,
        (query) => bloc.add(LoadProductsEvent(searchString: query)),
        () => bloc.add(const RefreshProductsEvent()),
        (state) => state is ProductsLoadedState ? state.products : null,
      );
    },
    'food': () {
      final bloc = FoodBloc(
        search,
        _Config(),
        ownFoodChanges: search.watchOwnFoods(),
      );
      return _Searcher(
        bloc,
        (query) => bloc.add(LoadFoodEvent(searchString: query)),
        () => bloc.add(const RefreshFoodEvent()),
        (state) => state is FoodLoadedState ? state.food : null,
      );
    },
  };

  for (final MapEntry(key: name, value: open) in blocs.entries) {
    group('$name search', () {
      late _Searcher searcher;

      setUp(() {
        searcher = open();
        addTearDown(searcher.close);
      });

      test('follows an edit and a delete without asking the server', () async {
        await save(97);
        searcher.search('soup');
        await _settle();
        expect(searcher.kcals, [97, 10]);

        await save(105);
        await _settle();
        expect(searcher.kcals, [105, 10]);

        await library.deleteCustomMeal('own-1');
        await _settle();
        expect(searcher.kcals, [10]);
        expect(servers.searches, 1);
      });

      test('a slow answer that arrives after the edit lists the edited '
          'food', () async {
        await save(97);
        final answer = servers.gate = Completer<void>();
        searcher.search('soup');
        await _settle();
        await save(105);
        await _settle();
        expect(searcher.kcals, isNull);

        answer.complete();
        await _settle();
        expect(searcher.kcals, [105, 10]);
        expect(servers.searches, 1);
      });

      test('an edit that lands after the search has read the saved foods is '
          'listed too', () async {
        await save(97);
        // The diary is read after the saved foods.
        final read = diary.gate = Completer<void>();
        searcher.search('soup');
        await _settle();
        await save(105);
        await _settle();
        diary.gate = null;

        read.complete();
        await _settle();
        expect(searcher.kcals, [105, 10]);
        expect(servers.searches, 1);
      });

      test('a refresh that ends after a newer search does not bring the old '
          'list back', () async {
        await save(97);
        searcher.search('soup');
        await _settle();

        final read = diary.gate = Completer<void>();
        await save(105);
        await _settle();
        diary.gate = null;
        searcher.search('bread');
        await _settle();
        expect(searcher.kcals, [10]);

        read.complete();
        await _settle();
        expect(searcher.kcals, [10]);
      });

      for (final firstEndsFirst in [true, false]) {
        test('two edits in a row end on the last one, the '
            '${firstEndsFirst ? 'first' : 'second'} read ending '
            'first', () async {
          await save(97);
          searcher.search('soup');
          await _settle();

          final first = diary.gate = Completer<void>();
          await save(105);
          await _settle();
          final second = diary.gate = Completer<void>();
          await save(110);
          await _settle();
          for (final read
              in firstEndsFirst ? [first, second] : [second, first]) {
            read.complete();
            await _settle();
          }
          expect(searcher.kcals, [110, 10]);
        });
      }

      test('a refresh that cannot read the foods takes the old values off '
          'screen, and Retry loads them', () async {
        await save(97);
        searcher.search('soup');
        await _settle();

        diary.failing = true;
        await save(105);
        await _settle();
        expect(searcher.kcals, isNull);
        expect(
          searcher.state,
          anyOf(isA<ProductsFailedState>(), isA<FoodFailedState>()),
        );

        diary.failing = false;
        searcher.retry();
        await _settle();
        expect(searcher.kcals, [105, 10]);
      });

      test('a provider that was down stays marked as down', () async {
        await save(97);
        servers.down = true;
        searcher.search('soup');
        await _settle();
        servers.down = false;
        await save(105);
        await _settle();

        expect(searcher.kcals, [105]);
        final state = searcher.state;
        expect(
          state is ProductsLoadedState
              ? state.remoteSourceFailed
              : (state as FoodLoadedState).remoteSourceFailed,
          isTrue,
        );
      });

      test('a change with no list on screen starts nothing', () async {
        final before = searcher.state;
        await save(97);
        await _settle();
        expect(identical(searcher.state, before), isTrue);
        expect(servers.searches, 0);
      });

      test('a change after the screen is gone is ignored', () async {
        await save(97);
        searcher.search('soup');
        await _settle();
        await searcher.close();

        await save(105);
        await _settle();
        expect(searcher.kcals, [97, 10]);
      });
    });
  }
}

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 20));

/// The two search blocs behind one face, so each case runs on both.
class _Searcher {
  _Searcher(this._bloc, this.search, this.retry, this._listed);

  final BlocBase<Object?> _bloc;
  final void Function(String query) search;
  final void Function() retry;
  final List<MealEntity>? Function(Object?) _listed;

  Object? get state => _bloc.state;

  /// The energy of each food listed, null when no list is loaded.
  List<double?>? get kcals =>
      _listed(state)?.map((meal) => meal.nutriments.energyKcal100).toList();

  Future<void> close() => _bloc.close();
}

MealEntity _meal(
  String code,
  String name,
  double kcal, {
  MealSourceEntity source = MealSourceEntity.custom,
}) => MealEntity(
  code: code,
  name: name,
  url: null,
  mealQuantity: '100',
  mealUnit: 'g',
  servingQuantity: null,
  servingUnit: 'g',
  servingSize: null,
  nutriments: MealNutrimentsEntity(
    energyKcal100: kcal,
    carbohydrates100: null,
    fat100: null,
    proteins100: null,
    sugars100: null,
    saturatedFat100: null,
    fiber100: null,
  ),
  source: source,
);

/// Each server lists one food of its own, 10 kcal, for any search.
class _Servers extends Fake implements ProductsRepository {
  int searches = 0;
  bool down = false;
  Completer<void>? gate;

  Future<List<MealEntity>> _answer(MealSourceEntity source) async {
    searches++;
    await gate?.future;
    if (down) throw StateError('offline');
    return [_meal('remote-1', 'Soup in a can', 10, source: source)];
  }

  @override
  Future<List<MealEntity>> getOFFProductsByString(String searchString) =>
      _answer(MealSourceEntity.off);

  @override
  Future<List<MealEntity>> getSupabaseFoodsByString(
    String searchString, {
    bool forResolution = false,
  }) => _answer(MealSourceEntity.fdc);
}

class _Diary extends Fake implements GetIntakeUsecase {
  Completer<void>? gate;
  bool failing = false;

  @override
  Future<List<IntakeEntity>> getRecentIntakeIncludingHidden() async {
    await gate?.future;
    if (failing) throw StateError('unreadable');
    return const [];
  }
}

class _NoCache extends Fake implements RemoteSearchCacheDataSource {
  @override
  List<MealDBO> getAllByMostRecentlyTouched() => const [];

  @override
  Future<void> cacheFromSearch(Iterable<MealDBO> incoming) async {}
}

class _Config extends Fake implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);
}
