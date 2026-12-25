import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/toggle_favourite_meal_usecase.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/add_meal/data/dto/off/off_product_dto.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_toggle_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/meal_detail_screen.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_detail_bottom_sheet.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_refresh_button.dart';
import 'package:opennutritracker/features/scanner/data/product_not_found_exception.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../helpers/fake_favourites.dart';
import '../../helpers/test_l10n.dart';

const _code = '4311596498499';

/// The figures a food needs before it can be logged.
const _required = [
  'energy-kcal_100g',
  'carbohydrates_100g',
  'fat_100g',
  'proteins_100g',
];

/// The record as Open Food Facts has it, with 90 kcal unless corrected.
OFFProductDTO _product({
  num kcal = 90,
  num? servingQuantity = 50,
  String? nameEn = 'Oat drink',
  String? name = 'Oat drink',
  List<String> without = const [],
}) => OFFProductDTO.fromJson(<String, dynamic>{
  'code': _code,
  'product_name': name,
  'product_name_en': nameEn,
  'quantity': '500 g',
  'product_quantity': 500,
  'serving_quantity': servingQuantity,
  'serving_quantity_unit': servingQuantity == null ? null : 'g',
  'serving_size': servingQuantity == null ? null : '$servingQuantity g',
  'nutriments': {
    'energy-kcal_100g': kcal,
    'carbohydrates_100g': 7,
    'fat_100g': 1,
    'proteins_100g': 1,
  }..removeWhere((key, _) => without.contains(key)),
});

MealEntity _meal(OFFProductDTO product, {bool detailed = true}) =>
    MealEntity.fromOFFProduct(product, detailed: detailed);

/// #677: the button that fetches a product from Open Food Facts again, so a
/// correction made there shows without wiping the cache.
void main() {
  final getIt = GetIt.instance;
  late _FakeProductsRepository products;
  late _FakeCache cache;
  late FakeFavourites favourites;
  late ToggleFavouriteMealUsecase favouritesForRefresh;
  late MealDetailBloc bloc;

  setUp(() {
    products = _FakeProductsRepository();
    cache = _FakeCache();
    favourites = FakeFavourites();
    favouritesForRefresh = favourites.toggle;
    getIt.registerFactory<MealDetailBloc>(
      () => bloc = MealDetailBloc(
        _FakeAddIntakeUsecase(),
        _FakeAddTrackedDayUsecase(),
        _FakeGetKcalGoalUsecase(),
        _FakeGetMacroGoalUsecase(),
        _FakeGetTrackedDayUsecase(),
        products,
        cache,
        favourites: favouritesForRefresh,
      ),
    );
    getIt.registerLazySingleton<GetConfigUsecase>(_FakeGetConfigUsecase.new);
    getIt.registerLazySingleton<GetIntakeUsecase>(_FakeGetIntakeUsecase.new);
    getIt.registerLazySingleton<CacheManager>(_FakeCacheManager.new);
    getIt.registerFactory<FavouriteToggleBloc>(
      () => FavouriteToggleBloc(favourites.get, favourites.toggle),
    );
    getIt.registerLazySingleton<HomeBloc>(_FakeHomeBloc.new);
    getIt.registerLazySingleton<DiaryBloc>(_FakeDiaryBloc.new);
    getIt.registerLazySingleton<CalendarDayBloc>(_FakeCalendarDayBloc.new);
  });

  tearDown(() async {
    await getIt.reset();
    await favourites.dispose();
  });

  /// Opens [meal] over a page to go back to, with its record in the cache
  /// the way a scan leaves it.
  Future<void> open(WidgetTester tester, MealEntity meal) async {
    if (meal.detailed) cache.byCode[_code] = MealDBO.fromMealEntity(meal);
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          localizationsDelegates: const [S.delegate],
          supportedLocales: S.supportedLocales,
          onGenerateInitialRoutes: (_) => [
            MaterialPageRoute<void>(
              builder: (_) => const Scaffold(body: Text('page before')),
            ),
            MaterialPageRoute<void>(
              settings: RouteSettings(
                name: NavigationOptions.mealDetailRoute,
                arguments: MealDetailScreenArguments(
                  meal,
                  IntakeTypeEntity.snack,
                  DateTime(2026, 12, 24),
                  false,
                ),
              ),
              builder: (_) => const MealDetailScreen(),
            ),
          ],
          onGenerateRoute: (_) => null,
        ),
      ),
    );
    // Not pumpAndSettle: hydration's progress bar never settles.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  final button = find.widgetWithText(
    TextButton,
    l10nEn.mealDetailRefreshOffLabel,
  );

  bool enabled(WidgetTester tester) =>
      tester.widget<TextButton>(button).onPressed != null;

  Future<void> tapRefresh(WidgetTester tester) async {
    await tester.ensureVisible(button);
    await tester.pump();
    await tester.tap(button, warnIfMissed: false);
    await tester.pump();
  }

  MealEntity shown(WidgetTester tester) => tester
      .widget<MealDetailBottomSheet>(find.byType(MealDetailBottomSheet))
      .product;

  testWidgets('a correction replaces the figures shown and the cached copy', (
    tester,
  ) async {
    await open(tester, _meal(_product()));
    expect(bloc.state.totalKcal, 45); // One 50 g serving.

    await tapRefresh(tester);
    // Same barcode, same name: only the figures were corrected.
    products.last.complete(_product(kcal: 40));
    await tester.pumpAndSettle();

    expect(products.barcodes, [_code]);
    expect(shown(tester).nutriments.energyKcal100, 40);
    expect(bloc.state.totalKcal, 20);
    expect(cache.byCode[_code]!.nutriments.energyKcal100, 40);
    expect(cache.byCode, hasLength(1));
    expect(find.text(l10nEn.mealDetailRefreshedSnackbar), findsOneWidget);
    expect(enabled(tester), isTrue);
  });

  testWidgets('it shows progress and takes one tap at a time', (tester) async {
    await open(tester, _meal(_product()));
    expect(find.byType(CircularProgressIndicator), findsNothing);

    await tapRefresh(tester);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(enabled(tester), isFalse);
    await tapRefresh(tester);
    // Past the button too, as two taps within one frame would get.
    bloc.add(RefreshMealEvent(shown(tester)));
    await tester.pump();
    expect(products.lookups, hasLength(1));

    products.last.complete(_product());
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(enabled(tester), isTrue);
  });

  for (final (what, error, message) in [
    (
      'offline',
      const SocketException('Failed host lookup'),
      l10nEn.errorFetchingProductData,
    ),
    ('a timeout', TimeoutException('60 s'), l10nEn.errorFetchingProductData),
    (
      'a product deleted there',
      ProductNotFoundException(),
      l10nEn.errorProductNotFound,
    ),
  ]) {
    testWidgets('$what keeps the old copy and says so', (tester) async {
      final starred = _meal(_product());
      favourites.add(starred);
      await open(tester, starred);
      final before = cache.byCode[_code];

      await tapRefresh(tester);
      products.last.completeError(error);
      await tester.pumpAndSettle();

      expect(find.text(message), findsOneWidget);
      expect(shown(tester).nutriments.energyKcal100, 90);
      expect(bloc.state.totalKcal, 45);
      expect(identical(cache.byCode[_code], before), isTrue);
      expect(cache.touched, isEmpty);
      expect(favourites.stored(starred)!.nutriments.energyKcal100, 90);
      expect(enabled(tester), isTrue);
    });
  }

  testWidgets('a second failure is reported too, and a retry can succeed', (
    tester,
  ) async {
    await open(tester, _meal(_product()));

    for (var attempt = 0; attempt < 2; attempt++) {
      await tapRefresh(tester);
      products.last.completeError(const SocketException('offline'));
      await tester.pumpAndSettle();
      expect(find.text(l10nEn.errorFetchingProductData), findsOneWidget);
      // Let the message time out, so the next one is a new one.
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      expect(find.text(l10nEn.errorFetchingProductData), findsNothing);
    }

    await tapRefresh(tester);
    products.last.complete(_product(kcal: 40));
    await tester.pumpAndSettle();
    expect(shown(tester).nutriments.energyKcal100, 40);
  });

  for (final (what, without) in [
    ('a record emptied there', _required),
    for (final figure in _required)
      ('a record that lost its $figure', [figure]),
  ]) {
    testWidgets('$what does not replace one that can be logged', (
      tester,
    ) async {
      final starred = _meal(_product());
      favourites.add(starred);
      await open(tester, starred);
      final before = cache.byCode[_code];

      await tapRefresh(tester);
      products.last.complete(_product(kcal: 40, without: without));
      await tester.pumpAndSettle();

      expect(find.text(l10nEn.errorFetchingProductData), findsOneWidget);
      expect(shown(tester).nutriments.energyKcal100, 90);
      expect(bloc.state.totalKcal, 45);
      expect(identical(cache.byCode[_code], before), isTrue);
      expect(favourites.stored(starred)!.nutriments.energyKcal100, 90);
    });
  }

  testWidgets('a product that lacked a figure all along is still updated', (
    tester,
  ) async {
    await open(tester, _meal(_product(without: ['fat_100g'])));

    await tapRefresh(tester);
    products.last.complete(_product(kcal: 40, without: ['fat_100g']));
    await tester.pumpAndSettle();

    expect(find.text(l10nEn.mealDetailRefreshedSnackbar), findsOneWidget);
    expect(shown(tester).nutriments.energyKcal100, 40);
    expect(cache.byCode[_code]!.nutriments.energyKcal100, 40);
  });

  testWidgets('a cache that cannot be written is a failure, not an update', (
    tester,
  ) async {
    await open(tester, _meal(_product()));
    cache.writeError = const FileSystemException('disk full');

    await tapRefresh(tester);
    products.last.complete(_product(kcal: 40));
    await tester.pumpAndSettle();

    expect(find.text(l10nEn.errorFetchingProductData), findsOneWidget);
    expect(shown(tester).nutriments.energyKcal100, 90);
  });

  testWidgets('a favourite on the product takes the correction', (
    tester,
  ) async {
    final starred = _meal(_product());
    favourites.add(starred);
    await open(tester, starred);

    await tapRefresh(tester);
    products.last.complete(_product(kcal: 40));
    await tester.pumpAndSettle();

    expect(favourites.stored(starred)!.nutriments.energyKcal100, 40);
    expect(favourites.all, hasLength(1));
  });

  testWidgets('a product that is not a favourite does not become one', (
    tester,
  ) async {
    await open(tester, _meal(_product()));

    await tapRefresh(tester);
    products.last.complete(_product(kcal: 40));
    await tester.pumpAndSettle();

    expect(favourites.all, isEmpty);
  });

  testWidgets('a favourite that cannot be written does not cost the update', (
    tester,
  ) async {
    favouritesForRefresh = _FailingFavourites();
    await open(tester, _meal(_product()));

    await tapRefresh(tester);
    products.last.complete(_product(kcal: 40));
    await tester.pumpAndSettle();

    expect(find.text(l10nEn.mealDetailRefreshedSnackbar), findsOneWidget);
    expect(shown(tester).nutriments.energyKcal100, 40);
  });

  testWidgets('leaving the page while it runs still updates the cache', (
    tester,
  ) async {
    await open(tester, _meal(_product()));
    await tapRefresh(tester);

    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    expect(find.text('page before'), findsOneWidget);
    products.last.complete(_product(kcal: 40));
    await tester.pumpAndSettle();

    expect(cache.byCode[_code]!.nutriments.energyKcal100, 40);
    expect(find.byType(SnackBar), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final (what, finish, message, kcal) in [
    (
      'an update',
      (Completer<OFFProductDTO> lookup) => lookup.complete(_product(kcal: 40)),
      l10nEn.mealDetailRefreshedSnackbar,
      40,
    ),
    (
      'a failure',
      (Completer<OFFProductDTO> lookup) =>
          lookup.completeError(const SocketException('offline')),
      l10nEn.errorFetchingProductData,
      90,
    ),
  ]) {
    testWidgets('$what is reported on the page, not on one opened over it', (
      tester,
    ) async {
      await open(tester, _meal(_product()));
      await tapRefresh(tester);
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('page over it')),
        ),
      );
      // Not pumpAndSettle: the button's spinner never settles.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      finish(products.last);
      await tester.pumpAndSettle();
      expect(find.text('page over it'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);

      navigator.pop();
      await tester.pumpAndSettle();
      expect(find.text(message), findsOneWidget);
      expect(shown(tester).nutriments.energyKcal100, kcal);

      // Said once: a further page over it does not bring it back.
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
      await tester.pumpAndSettle();
      navigator.pop();
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
    });
  }

  testWidgets('leaving the page before it fails is quiet', (tester) async {
    await open(tester, _meal(_product()));
    await tapRefresh(tester);

    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    products.last.completeError(const SocketException('offline'));
    await tester.pumpAndSettle();

    expect(cache.byCode[_code]!.nutriments.energyKcal100, 90);
    expect(find.byType(SnackBar), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an amount the user typed is kept', (tester) async {
    await open(tester, _meal(_product()));
    await tester.enterText(find.byType(TextFormField), '3');
    await tester.pumpAndSettle();
    expect(bloc.state.totalKcal, 135);

    await tapRefresh(tester);
    products.last.complete(_product(kcal: 40, servingQuantity: 60));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(TextFormField, '3'), findsOneWidget);
    expect(bloc.state.totalKcal, 72); // 3 x 60 g
  });

  testWidgets('a serving removed there falls back to the weight', (
    tester,
  ) async {
    await open(tester, _meal(_product()));
    await tester.enterText(find.byType(TextFormField), '3');
    await tester.pumpAndSettle();

    await tapRefresh(tester);
    products.last.complete(_product(servingQuantity: null));
    await tester.pumpAndSettle();

    expect(bloc.state.selectedUnit, UnitDropdownItem.g.toString());
    expect(find.widgetWithText(TextFormField, '150'), findsOneWidget);
    expect(bloc.state.totalKcal, 135);
  });

  testWidgets('a corrected name shows, also without one in the app language', (
    tester,
  ) async {
    await open(tester, _meal(_product(nameEn: null, name: 'Boisson avione')));

    await tapRefresh(tester);
    products.last.complete(_product(nameEn: null, name: 'Boisson avoine'));
    await tester.pumpAndSettle();

    expect(shown(tester).name, 'Boisson avoine');
    expect(cache.byCode[_code]!.name, 'Boisson avoine');
  });

  testWidgets('a product without any name keeps the one shown', (tester) async {
    await open(tester, _meal(_product()));

    await tapRefresh(tester);
    products.last.complete(_product(nameEn: null, name: null, kcal: 40));
    await tester.pumpAndSettle();

    expect(shown(tester).name, 'Oat drink');
    expect(shown(tester).detailed, isTrue);
    expect(cache.byCode[_code]!.name, 'Oat drink');
  });

  testWidgets('it waits while the full record is still being fetched', (
    tester,
  ) async {
    await open(tester, _meal(_product(), detailed: false));
    expect(products.lookups, hasLength(1));
    expect(enabled(tester), isFalse);

    products.last.completeError(const SocketException('offline'));
    await tester.pumpAndSettle();
    expect(enabled(tester), isTrue);

    // The record that could not be fetched on opening can be fetched here.
    await tapRefresh(tester);
    products.last.complete(_product());
    await tester.pumpAndSettle();
    expect(shown(tester).detailed, isTrue);
  });

  group('only an Open Food Facts product with a barcode has the button', () {
    MealEntity food(MealSourceEntity source, String? code) => MealEntity(
      code: code,
      name: 'Oats',
      url: null,
      mealQuantity: '100',
      mealUnit: 'g',
      servingQuantity: null,
      servingUnit: 'g',
      servingSize: null,
      nutriments: MealNutrimentsEntity.empty(),
      source: source,
      detailed: true,
    );

    for (final (source, code, applies) in [
      (MealSourceEntity.off, _code, true),
      (MealSourceEntity.off, null, false),
      (MealSourceEntity.off, '', false),
      (MealSourceEntity.custom, _code, false),
      (MealSourceEntity.fdc, '171477', false),
      (MealSourceEntity.recipe, 'recipe-1', false),
      (MealSourceEntity.unknown, _code, false),
    ]) {
      testWidgets('${source.name}, code "$code": $applies', (tester) async {
        final meal = food(source, code);
        getIt<MealDetailBloc>().add(RefreshMealEvent(meal));
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: const [S.delegate],
            supportedLocales: S.supportedLocales,
            home: MealRefreshButton(meal: meal, bloc: bloc),
          ),
        );
        await tester.pump();
        expect(button, applies ? findsOneWidget : findsNothing);
        expect(products.lookups, hasLength(applies ? 1 : 0));
      });
    }
  });
}

class _FakeGetConfigUsecase extends Fake implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);
}

class _FakeAddIntakeUsecase extends Fake implements AddIntakeUsecase {
  @override
  Future<void> addIntake(IntakeEntity intakeEntity) async {}
}

class _FakeAddTrackedDayUsecase extends Fake implements AddTrackedDayUsecase {}

class _FakeGetKcalGoalUsecase extends Fake implements GetKcalGoalUsecase {}

class _FakeGetMacroGoalUsecase extends Fake implements GetMacroGoalUsecase {}

class _FakeGetTrackedDayUsecase extends Fake implements GetTrackedDayUsecase {
  @override
  Future<TrackedDayEntity?> getTrackedDay(DateTime day) async =>
      TrackedDayEntity(
        day: day,
        calorieGoal: 2200,
        caloriesTracked: 800,
        carbsGoal: 250,
        carbsTracked: 100,
        fatGoal: 70,
        fatTracked: 30,
        proteinGoal: 120,
        proteinTracked: 50,
      );
}

/// Each lookup answers with the next future the test queued, parsed the way
/// the real repository parses it.
class _FakeProductsRepository extends Fake implements ProductsRepository {
  final lookups = <Completer<OFFProductDTO>>[];
  final barcodes = <String>[];

  Completer<OFFProductDTO> get last => lookups.last;

  @override
  Future<MealEntity> getOFFProductByBarcode(
    String barcode, {
    String? knownName,
  }) async {
    barcodes.add(barcode);
    lookups.add(Completer<OFFProductDTO>());
    return MealEntity.fromOFFProduct(
      await lookups.last.future,
      detailed: true,
      knownName: knownName,
    );
  }
}

class _FakeCache extends Fake implements RemoteSearchCacheDataSource {
  final byCode = <String, MealDBO>{};
  final touched = <String>[];
  Object? writeError;

  @override
  MealDBO? getDetailedByBarcode(String barcode) => byCode[barcode];

  @override
  Future<void> cache(MealDBO meal) async {
    final error = writeError;
    if (error != null) throw error;
    byCode[meal.code!] = meal;
  }

  @override
  Future<void> touch(String code) async => touched.add(code);
}

class _FailingFavourites extends Fake implements ToggleFavouriteMealUsecase {
  @override
  Future<void> refreshDetailedSnapshot(MealEntity meal) async =>
      throw const FileSystemException('disk full');
}

class _FakeGetIntakeUsecase extends Fake implements GetIntakeUsecase {}

class _FakeHomeBloc extends Fake implements HomeBloc {}

class _FakeDiaryBloc extends Fake implements DiaryBloc {}

class _FakeCalendarDayBloc extends Fake implements CalendarDayBloc {}

/// The screen renders a [CachedNetworkImage] for the product photo; an
/// empty stream sends it straight to its placeholder.
class _FakeCacheManager extends Fake implements CacheManager {
  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) => const Stream<FileResponse>.empty();
}
