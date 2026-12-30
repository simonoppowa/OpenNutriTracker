import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/hidden_recent_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/recipe_data_source.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/data/data_source/shared_recent_foods_data_source.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/dbo/meal_nutriments_dbo.dart';
import 'package:opennutritracker/core/data/dbo/profile_dbo.dart';
import 'package:opennutritracker/core/data/dbo/recipe_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/recipe_repository.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_recent_ingredients_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/hide_recent_meal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/mix_in_shared_recent_foods_usecase.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/recent_meal_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipe_ingredient_recent_bloc.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import '../helpers/fake_hive_db_provider.dart';

/// #1250: foods logged in one profile also show under Recent in others,
/// when both turned it on. Runs on the real provider with encrypted files,
/// because most of what can go wrong is in opening and closing them.
class _TempPaths extends Fake
    with MockPlatformInterfaceMixin
    implements PathProviderPlatform {
  _TempPaths(this.path);

  final String path;

  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}

final _nutriments = MealNutrimentsDBO.fromProductNutrimentsEntity(
  MealNutrimentsEntity.empty(),
);

MealDBO _meal(
  String? code, {
  String? name,
  MealSourceDBO source = MealSourceDBO.off,
  String? photo,
}) => MealDBO(
  code: code,
  name: name ?? code,
  brands: null,
  thumbnailImageUrl: null,
  mainImageUrl: null,
  url: null,
  mealQuantity: null,
  mealUnit: 'g',
  servingQuantity: null,
  servingUnit: null,
  servingSize: null,
  nutriments: _nutriments,
  source: source,
  localImagePath: photo,
);

void main() {
  late Directory dir;
  late HiveDBProvider db;
  late ConfigDataSource config;
  late IntakeDataSource intakes;
  late RemoteSearchCacheDataSource products;
  late MixInSharedRecentFoodsUsecase mixIn;
  late GetIntakeUsecase getIntake;
  var entries = 0;

  Future<void> addProfile(String id) => db.profileBox.put(
    id,
    ProfileDBO(
      id: id,
      name: 'Name of $id',
      createdAt: DateTime(2026),
      boxSuffix: id == 'a' ? '' : id,
    ),
  );

  Future<void> switchTo(String id) async {
    await db.switchProfile(id, db.profileBox.get(id)!.boxSuffix);
    await config.initializeConfig();
  }

  /// Logs [meal] in the active profile; a higher [minute] is newer.
  ///
  /// A database food is in the product cache, as a search or scan leaves it,
  /// in the form [found]; null for one that is not there any more.
  Future<void> log(
    MealDBO meal,
    int minute, {
    MealDBO? Function()? found,
  }) async {
    final product = found == null ? meal : found();
    if (meal.source != MealSourceDBO.custom &&
        meal.source != MealSourceDBO.recipe &&
        product != null) {
      await products.cache(product);
    }
    await intakes.addIntake(
      IntakeDBO(
        id: 'entry-${entries++}',
        unit: 'g',
        amount: 123,
        type: IntakeTypeDBO.lunch,
        meal: meal,
        dateTime: DateTime(2026, 3, 1, 8, minute),
      ),
    );
  }

  /// A profile that logged [codes], the last one most recently.
  Future<void> setUpProfile(
    String id,
    List<String> codes, {
    required bool shares,
  }) async {
    await addProfile(id);
    await switchTo(id);
    for (final (minute, code) in codes.indexed) {
      await log(_meal(code), minute);
    }
    if (shares) await config.setConfigShareRecentFoods(true);
  }

  Future<List<MealEntity>> recentFoods() async => mixIn([
    for (final intake in await getIntake.getRecentIntake()) intake.meal,
  ]);

  Future<List<String?>> recent() async => [
    for (final food in await recentFoods()) food.code ?? food.name,
  ];

  File boxFile(String base, String id) =>
      File('${dir.path}/${base.toLowerCase()}_$id.hive');

  bool isOpen(String base, String id) =>
      Hive.isBoxOpen(HiveDBProvider.boxNameFor(base, id));

  void expectOthersClosed(List<String> ids) {
    for (final id in ids) {
      for (final base in HiveDBProvider.perProfileBoxNames) {
        expect(isOpen(base, id), isFalse, reason: '$base of $id left open');
      }
    }
  }

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    dir = Directory.systemTemp.createTempSync('shared_recent_foods');
    PathProviderPlatform.instance = _TempPaths(dir.path);
    db = HiveDBProvider();
    await db.initHiveDB(Uint8List.fromList(Hive.generateSecureKey()));
    config = ConfigDataSource(db);
    intakes = IntakeDataSource(db);
    products = RemoteSearchCacheDataSource(
      db.cachedOffMealBox,
      db.cachedOffMealTimestampsBox,
    );
    final recipes = RecipeRepository(RecipeDataSource(db));
    getIntake = GetIntakeUsecase(
      IntakeRepository(intakes),
      recipes,
      HiddenRecentDataSource(db),
    );
    mixIn = MixInSharedRecentFoodsUsecase(
      ConfigRepository(config),
      SharedRecentFoodsDataSource(db),
      CustomMealDataSource(db),
      recipes,
      products,
    );
    await addProfile('a');
    await db.openProfileBoxes('a', '');
    await config.initializeConfig();
  });

  tearDown(() async {
    await Hive.close();
    dir.deleteSync(recursive: true);
  });

  group('who sees what', () {
    test('off by default, on both sides', () async {
      await setUpProfile('b', ['bread'], shares: false);
      await setUpProfile('a', ['milk'], shares: false);

      expect((await config.getConfig()).shareRecentFoods, isNull);
      expect(await recent(), ['milk']);
      expectOthersClosed(['b']);
    });

    test('nothing shows while only one side has it on', () async {
      await setUpProfile('b', ['bread'], shares: false);
      await setUpProfile('a', ['milk'], shares: true);
      expect(await recent(), ['milk'], reason: 'b did not agree');

      await switchTo('b');
      expect(await recent(), ['bread'], reason: 'b did not ask for it');
    });

    test(
      'turning it on in one profile does not turn it on in others',
      () async {
        await setUpProfile('a', ['milk'], shares: true);
        await setUpProfile('b', ['bread'], shares: false);

        expect((await config.getConfig()).shareRecentFoods, isNull);
        // A later change to another setting must not carry the shared app
        // box's copy into this profile.
        await config.setConfigShowMealMacros(false);
        await switchTo('a');
        expect((await config.getConfig()).shareRecentFoods, isTrue);
        expect(await recent(), ['milk']);
      },
    );

    test('both on: foods take turns, own first, newest first', () async {
      await setUpProfile('b', ['b1', 'b2', 'b3'], shares: true);
      await setUpProfile('a', ['a1', 'a2'], shares: true);

      expect(await recent(), ['a2', 'b3', 'a1', 'b2', 'b1']);
      expectOthersClosed(['b']);

      await switchTo('b');
      expect(await recent(), ['b3', 'a2', 'b2', 'a1', 'b1']);
    });

    test('three profiles: only the two that agreed share', () async {
      await setUpProfile('b', ['b1', 'b2'], shares: true);
      await setUpProfile('c', ['c1', 'c2'], shares: true);
      await setUpProfile('d', ['d1'], shares: false);
      await setUpProfile('a', ['a1'], shares: true);

      expect(await recent(), ['a1', 'b2', 'c2', 'b1', 'c1']);
      expectOthersClosed(['b', 'c', 'd']);
    });

    test('a profile with nothing logged sees the shared foods', () async {
      await setUpProfile('b', ['bread'], shares: true);
      await setUpProfile('a', [], shares: true);
      expect(await recent(), ['bread']);
    });

    test('a food several profiles logged shows once, as the own one', () async {
      await setUpProfile('b', [], shares: true);
      await log(_meal('milk', name: 'Name in b'), 1);
      await log(_meal('bread'), 0);
      await setUpProfile('c', ['bread'], shares: true);
      await setUpProfile('a', [], shares: true);
      await log(_meal('milk', name: 'Name in a'), 0);

      final foods = await recentFoods();
      expect(foods.map((f) => f.code), ['milk', 'bread']);
      expect(foods.first.name, 'Name in a');
    });

    test('off again: gone at once, on both sides', () async {
      await setUpProfile('b', ['bread'], shares: true);
      await setUpProfile('a', ['milk'], shares: true);
      expect(await recent(), ['milk', 'bread']);

      await config.setConfigShareRecentFoods(false);
      expect(await recent(), ['milk']);
      await switchTo('b');
      expect(await recent(), ['bread']);

      await switchTo('a');
      await config.setConfigShareRecentFoods(true);
      expect(await recent(), ['milk', 'bread'], reason: 'on once more');
    });

    test('a deleted profile takes its foods with it', () async {
      await setUpProfile('b', ['bread'], shares: true);
      await setUpProfile('c', ['corn'], shares: true);
      await setUpProfile('a', ['milk'], shares: true);
      expect(await recent(), ['milk', 'bread', 'corn']);

      await db.deleteProfileBoxes('b');
      // Between the two steps of a deletion the profile is still listed.
      expect(await recent(), ['milk', 'corn']);
      expect(boxFile('IntakeBox', 'b').existsSync(), isFalse);

      await db.profileBox.delete('b');
      expect(await recent(), ['milk', 'corn']);
    });

    test('at most the newest $_max foods of a profile are shared', () async {
      await setUpProfile('b', [
        for (var i = 0; i < _max + 5; i++) 'b$i',
      ], shares: true);
      await setUpProfile('a', [], shares: true);

      final shown = await recent();
      expect(shown, hasLength(_max));
      expect(shown.first, 'b${_max + 4}');
      expect(shown, isNot(contains('b4')));
    });
  });

  group('which foods', () {
    test(
      'custom foods come from the shared library, as they are now',
      () async {
        await setUpProfile('b', [], shares: true);
        await log(_meal('soup', source: MealSourceDBO.custom), 2);
        await log(
          _meal(null, name: 'One-off note', source: MealSourceDBO.custom),
          1,
        );
        await db.customMealBox.add(
          _meal(
            'soup',
            name: 'Soup, corrected',
            source: MealSourceDBO.custom,
            photo: 'user_images/library.jpg',
          ),
        );
        await setUpProfile('a', [], shares: true);

        final foods = await recentFoods();
        expect(foods.map((f) => f.name), ['Soup, corrected']);
        expect(foods.single.localImagePath, 'user_images/library.jpg');

        await db.customMealBox.clear();
        expect(await recent(), isEmpty, reason: 'deleted from the library');
      },
    );

    test('recipes too, and a deleted recipe is not offered', () async {
      await setUpProfile('b', [], shares: true);
      await log(_meal('stew', source: MealSourceDBO.recipe), 2);
      await log(_meal('gone', source: MealSourceDBO.recipe), 1);
      await db.recipeBox.add(
        RecipeDBO(
          id: 'stew',
          name: 'Stew today',
          description: null,
          servingsCount: null,
          tags: null,
          imagePath: null,
          totalWeightG: 100,
          ingredients: const [],
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
          aggregatedNutrimentsPer100: _nutriments,
        ),
      );
      await setUpProfile('a', [], shares: true);

      expect((await recentFoods()).map((f) => f.name), ['Stew today']);
    });

    test('what a person changed on a database food stays with them', () async {
      await setUpProfile('b', [], shares: true);
      await log(
        _meal('bread', name: 'Private note', photo: 'user_images/mine.jpg'),
        0,
        found: () => _meal('bread', name: 'Rye bread'),
      );
      final own = (await recentFoods()).single;
      expect(own.name, 'Private note');
      expect(own.localImagePath, 'user_images/mine.jpg');
      await setUpProfile('a', [], shares: true);

      final shared = (await recentFoods()).single;
      expect(shared.code, 'bread');
      expect(shared.name, 'Rye bread');
      expect(shared.localImagePath, isNull);
    });

    test('a database food no longer in the cache is not shared', () async {
      await setUpProfile('b', [], shares: true);
      await log(_meal('bread', name: 'Private note'), 1, found: () => null);
      await log(_meal('butter'), 0);
      await setUpProfile('a', [], shares: true);
      expect(await recent(), ['butter']);
    });

    test('foods that are held back do not let older ones in', () async {
      await setUpProfile('b', ['older'], shares: true);
      for (var i = 1; i <= _max; i++) {
        await log(
          _meal(null, name: 'One-off $i', source: MealSourceDBO.custom),
          i,
        );
      }
      await setUpProfile('a', [], shares: true);
      expect(await recent(), isEmpty);
    });

    test('foods without an identity or a known source are left out', () async {
      await setUpProfile('b', [], shares: true);
      await log(_meal(null), 2);
      await log(
        _meal('old', source: MealSourceDBO.unknown),
        1,
        found: () => null,
      );
      await log(_meal('bread'), 0);
      await setUpProfile('a', [], shares: true);
      expect(await recent(), ['bread']);
    });
  });

  group('boxes', () {
    for (final base in [
      HiveDBProvider.intakeBoxName,
      HiveDBProvider.configBoxName,
    ]) {
      test('an unreadable $base costs only its own profile', () async {
        await setUpProfile('b', ['bread'], shares: true);
        await setUpProfile('c', ['corn'], shares: true);
        await setUpProfile('a', ['milk'], shares: true);
        final file = boxFile(base, 'b');
        final damaged = file.readAsBytesSync();
        damaged[damaged.length - 1] ^= 0xFF;
        file.writeAsBytesSync(damaged);

        expect(await recent(), ['milk', 'corn']);
        expectOthersClosed(['b', 'c']);
        expect(file.readAsBytesSync(), damaged, reason: 'left for recovery');
        // And again: the failure left nothing half-open.
        await switchTo('c');
        expect(await recent(), ['corn', 'milk']);
      });
    }

    test('a profile that was never opened gets no files', () async {
      await addProfile('new');
      await setUpProfile('a', ['milk'], shares: true);
      final before = dir.listSync().map((f) => f.path).toSet();
      expect(await recent(), ['milk']);
      expect(dir.listSync().map((f) => f.path).toSet(), before);
    });

    test('a failure outside the boxes leaves the own list', () async {
      final broken = MixInSharedRecentFoodsUsecase(
        ConfigRepository(config),
        // Has no profile registry, so any read throws.
        SharedRecentFoodsDataSource(FakeHiveDBProvider()),
        CustomMealDataSource(db),
        RecipeRepository(RecipeDataSource(db)),
        products,
      );
      await config.setConfigShareRecentFoods(true);
      final own = [MealEntity.fromMealDBO(_meal('milk'))];
      expect(await broken(own), own);
    });

    test('other logs are read once, and again after a write to them', () async {
      await setUpProfile('b', ['bread'], shares: true);
      await setUpProfile('a', ['milk'], shares: true);
      expect(await recent(), ['milk', 'bread']);

      final file = boxFile(HiveDBProvider.intakeBoxName, 'b');
      final content = file.readAsBytesSync();
      file.writeAsBytesSync([1, 2, 3]);
      expect(await recent(), ['milk', 'bread'], reason: 'from memory');
      file.writeAsBytesSync(content);

      await products.cache(_meal('copied'));
      // What "Copy to profile" and a renamed custom food do.
      final box = await db.openScopedBox<IntakeDBO>(
        HiveDBProvider.intakeBoxName,
        'b',
      );
      await box.add(
        IntakeDBO(
          id: 'copied',
          unit: 'g',
          amount: 1,
          type: IntakeTypeDBO.snack,
          meal: _meal('copied'),
          dateTime: DateTime(2027),
        ),
      );
      await db.closeScopedBox<IntakeDBO>(HiveDBProvider.intakeBoxName, 'b');
      expect(await recent(), ['milk', 'copied', 'bread']);
    });

    test('reading does not close a box a copy is writing to', () async {
      await setUpProfile('b', ['bread'], shares: true);
      await setUpProfile('a', ['milk'], shares: true);
      final box = await db.openScopedBox<IntakeDBO>(
        HiveDBProvider.intakeBoxName,
        'b',
      );
      expect(await recent(), ['milk', 'bread']);
      expect(box.isOpen, isTrue);
      await db.closeScopedBox<IntakeDBO>(HiveDBProvider.intakeBoxName, 'b');
      expect(box.isOpen, isFalse);
    });

    test('switching to a profile while it is read leaves it usable', () async {
      await setUpProfile('b', ['bread'], shares: true);
      await setUpProfile('a', ['milk'], shares: true);
      final reading = recent();
      await switchTo('b');
      await reading;
      await log(_meal('butter'), 9);
      expect(await recent(), ['butter', 'milk', 'bread']);

      // The same with a box held open across the switch.
      await db.openScopedBox<IntakeDBO>(HiveDBProvider.intakeBoxName, '');
      await switchTo('a');
      await db.closeScopedBox<IntakeDBO>(HiveDBProvider.intakeBoxName, '');
      expect(await recent(), ['milk', 'butter', 'bread']);
    });
  });

  test('Recent lists and searches the shared foods', () async {
    await setUpProfile('b', ['bread', 'butter'], shares: true);
    await setUpProfile('a', ['milk'], shares: true);
    final bloc = RecentMealBloc(
      getIntake,
      GetConfigUsecase(ConfigRepository(config)),
      mixInSharedFoods: mixIn,
    );
    addTearDown(bloc.close);

    Future<List<String?>> shown(RecentMealEvent event) async {
      bloc.add(event);
      final state = await bloc.stream.firstWhere(
        (s) => s is RecentMealLoadedState,
      );
      return [
        for (final food in (state as RecentMealLoadedState).recentMeals)
          food.code,
      ];
    }

    expect(await shown(const LoadRecentMealEvent(searchString: '')), [
      'milk',
      'butter',
      'bread',
    ]);
    expect(
      await shown(const RecentMealSearchChangedEvent(searchString: 'brea')),
      ['bread'],
    );
  });

  test('the recipe ingredient picker lists the shared foods too', () async {
    await setUpProfile('b', ['bread'], shares: true);
    await setUpProfile('a', ['milk'], shares: true);
    final bloc = RecipeIngredientRecentBloc(
      GetRecentIngredientsUsecase(
        getIntake,
        RecipeRepository(RecipeDataSource(db)),
        CustomMealDataSource(db),
      ),
      GetConfigUsecase(ConfigRepository(config)),
      mixInSharedFoods: mixIn,
    );
    addTearDown(bloc.close);

    bloc.add(const LoadRecentMealEvent(searchString: ''));
    final state = await bloc.stream.firstWhere(
      (s) => s is RecentMealLoadedState,
    );
    expect(
      [for (final f in (state as RecentMealLoadedState).recentMeals) f.code],
      ['milk', 'bread'],
    );
  });

  group('removing from Recently (#1198)', () {
    Future<RecentMealLoadedState> loaded() async {
      final bloc = RecentMealBloc(
        getIntake,
        GetConfigUsecase(ConfigRepository(config)),
        mixInSharedFoods: mixIn,
      );
      addTearDown(bloc.close);
      bloc.add(const LoadRecentMealEvent(searchString: ''));
      return await bloc.stream.firstWhere((s) => s is RecentMealLoadedState)
          as RecentMealLoadedState;
    }

    List<String?> codes(Iterable<MealEntity> foods) => [
      for (final food in foods) food.code,
    ];

    Future<void> remove(String code) async {
      final row = (await getIntake.getRecentIntake()).firstWhere(
        (intake) => intake.meal.code == code,
      );
      await HideRecentMealUsecase(
        IntakeRepository(intakes),
        HiddenRecentDataSource(db),
      ).hide(row.meal);
    }

    test('a shared food is marked, the own ones are not', () async {
      await setUpProfile('b', ['bread'], shares: true);
      await setUpProfile('a', ['milk'], shares: true);

      final state = await loaded();

      expect(codes(state.recentMeals), ['milk', 'bread']);
      expect(codes(state.sharedMeals), ['bread']);
    });

    test(
      'a removed food does not come back as another profile shares it',
      () async {
        await setUpProfile('b', ['milk', 'bread'], shares: true);
        await setUpProfile('a', ['milk', 'tea'], shares: true);

        await remove('milk');
        final state = await loaded();

        expect(codes(state.recentMeals), ['tea', 'bread']);
        expect(codes(state.sharedMeals), ['bread']);
      },
    );

    test('with nothing shared, no row is marked', () async {
      await setUpProfile('a', ['milk'], shares: false);

      final state = await loaded();

      expect(codes(state.recentMeals), ['milk']);
      expect(state.sharedMeals, isEmpty);
    });
  });

  test('logging a shared food writes to the active profile only', () async {
    await setUpProfile('b', ['bread'], shares: true);
    await setUpProfile('a', [], shares: true);
    final shared = (await recentFoods()).single;
    await log(MealDBO.fromMealEntity(shared), 5);

    expect(db.intakeBox.values.map((i) => i.meal.code), ['bread']);
    await switchTo('b');
    expect(db.intakeBox.values, hasLength(1));
  });
}

const _max = MixInSharedRecentFoodsUsecase.maxFoodsPerProfile;
