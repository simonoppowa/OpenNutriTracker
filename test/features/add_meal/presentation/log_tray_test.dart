import 'dart:async';

import 'package:flutter/material.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:provider/provider.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/quick_action/quick_action_base_route.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/search_products_usecase.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_screen.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/meal_search_bar.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/add_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_toggle_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/food_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/products_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/recent_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/log_tray.dart';
import 'package:opennutritracker/features/add_meal/presentation/screens/bulk_add_screen.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/log_tray_widgets.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/meal_detail_screen.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/scanner/scanner_screen.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../../../helpers/fake_favourites.dart';
import '../../../helpers/test_l10n.dart';

MealEntity _meal(
  String name, {
  double kcal100 = 200,
  String? mealUnit = 'g',
  double? servingQuantity,
  String? servingSize,
  bool complete = true,
  MealSourceEntity source = MealSourceEntity.custom,
  bool detailed = false,
  String? mealQuantity,
}) => MealEntity(
  code: name,
  name: name,
  url: null,
  mealQuantity: mealQuantity,
  mealUnit: mealUnit,
  servingQuantity: servingQuantity,
  servingUnit: 'g',
  servingSize: servingSize,
  nutriments: MealNutrimentsEntity(
    energyKcal100: kcal100,
    carbohydrates100: complete ? 10 : null,
    fat100: complete ? 5 : null,
    proteins100: complete ? 3 : null,
    sugars100: null,
    saturatedFat100: null,
    fiber100: null,
  ),
  source: source,
  detailed: detailed,
);

/// Shaped as Quick Add stores its entry: per 100 g/ml, no serving, and
/// only the macros that were typed (#1295).
MealEntity _quickAdded(
  String name, {
  double? kcal = 350,
  double? carbs,
  double? fat,
  double? protein,
}) => MealEntity(
  code: name,
  name: name,
  url: null,
  mealQuantity: '100',
  mealUnit: 'gml',
  servingQuantity: null,
  servingUnit: 'gml',
  servingSize: '',
  nutriments: MealNutrimentsEntity(
    energyKcal100: kcal,
    carbohydrates100: carbs,
    fat100: fat,
    proteins100: protein,
    sugars100: null,
    saturatedFat100: null,
    fiber100: null,
  ),
  source: MealSourceEntity.custom,
);

IntakeEntity _intake(MealEntity meal) => IntakeEntity(
  id: meal.name!,
  unit: 'g',
  amount: 100,
  type: IntakeTypeEntity.breakfast,
  meal: meal,
  dateTime: DateTime(2026, 10, 1),
);

class _FakeGetIntakeUsecase implements GetIntakeUsecase {
  final List<IntakeEntity> recent;

  _FakeGetIntakeUsecase(this.recent);

  @override
  Future<List<IntakeEntity>> getRecentIntake() async => recent;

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
  @override
  Future<SearchProductsResult> searchOFFProductsByString(
    String searchString, {
    bool skipRemote = false,
  }) async => const SearchProductsResult(meals: [], remoteSourceEmpty: true);

  @override
  Future<SearchProductsResult> searchFDCFoodByString(
    String searchString, {
    bool skipRemote = false,
    bool forResolution = false,
  }) async => const SearchProductsResult(meals: [], remoteSourceEmpty: true);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _FakeCache extends Fake implements RemoteSearchCacheDataSource {
  @override
  MealDBO? getDetailedByBarcode(String barcode) => null;

  @override
  Future<void> cache(MealDBO meal) async {}
}

/// Answers a barcode lookup with [full], or fails when it is null.
class _FakeProducts extends Fake implements ProductsRepository {
  MealEntity? full;
  var lookups = 0;

  /// When set, every lookup waits on it.
  Completer<void>? gate;

  @override
  Future<MealEntity> getOFFProductByBarcode(
    String barcode, {
    String? knownName,
  }) async {
    lookups++;
    await gate?.future;
    final meal = full;
    if (meal == null) throw StateError('offline');
    return meal;
  }
}

class _FakeMealDetailBloc extends Fake implements MealDetailBloc {
  final writes =
      <({String unit, String amount, String? name, MealEntity meal})>[];

  /// The day each of [writes] was logged with.
  final days = <DateTime>[];
  int? failAt;

  /// When set, every write waits on it.
  Completer<void>? gate;

  @override
  Future<bool> addIntake(
    BuildContext context,
    String unit,
    String amountText,
    IntakeTypeEntity intakeTypeEntity,
    MealEntity meal,
    DateTime day,
  ) async {
    if (failAt == writes.length) throw StateError('write failed');
    // Under the lock, as the real bloc writes: a profile switch can drop it.
    final written = await withTrackedDayLockOnProfile(() async {
      await gate?.future;
      writes.add((unit: unit, amount: amountText, name: meal.name, meal: meal));
      days.add(day);
      return true;
    });
    return written ?? false;
  }
}

class _FakeHomeBloc extends Fake implements HomeBloc {
  var refreshed = false;

  @override
  void add(HomeEvent event) => refreshed = true;
}

class _FakeDiaryBloc extends Fake implements DiaryBloc {
  @override
  void add(DiaryEvent event) {}
}

class _FakeCalendarDayBloc extends Fake implements CalendarDayBloc {
  @override
  void add(CalendarDayEvent event) {}
}

class _FakeTrendsBloc extends Fake implements TrendsBloc {
  @override
  void add(TrendsEvent event) {}
}

/// Quick add's direct write: records the intakes it stores.
class _RecordingAddIntakeUsecase extends Fake implements AddIntakeUsecase {
  final stored = <IntakeEntity>[];

  @override
  Future<void> addIntake(IntakeEntity intakeEntity) async =>
      stored.add(intakeEntity);
}

/// A day that already has its row, so Quick add only adds to its totals.
class _ExistingDayAddTrackedDayUsecase extends Fake
    implements AddTrackedDayUsecase {
  @override
  Future<bool> hasTrackedDay(DateTime day) async => true;

  @override
  Future<void> addDayCaloriesTracked(
    DateTime day,
    double caloriesTracked,
  ) async {}

  @override
  Future<void> addDayMacrosTracked(
    DateTime day, {
    double? carbsTracked,
    double? fatTracked,
    double? proteinTracked,
  }) async {}
}

/// Quick add reads the totals only to put them back after a failed write.
class _NoTotals extends Fake implements GetTrackedDayUsecase {
  @override
  Future<TrackedDayEntity?> getTrackedDay(DateTime day) async => null;
}

final getIt = GetIt.instance;
FakeFavourites? _favourites;
late _FakeMealDetailBloc _mealDetailBloc;
late _FakeHomeBloc _homeBloc;
late _FakeProducts _products;

Future<void> _register(List<MealEntity> recent) async {
  await getIt.reset();
  final config = _FakeGetConfigUsecase();
  final search = _FakeSearch();
  _mealDetailBloc = _FakeMealDetailBloc();
  _homeBloc = _FakeHomeBloc();
  getIt.registerFactory<AddMealBloc>(() => AddMealBloc(config));
  getIt.registerFactory<ProductsBloc>(() => ProductsBloc(search, config));
  getIt.registerFactory<FoodBloc>(() => FoodBloc(search, config));
  getIt.registerFactory<RecentMealBloc>(
    () => RecentMealBloc(
      _FakeGetIntakeUsecase(recent.map(_intake).toList()),
      config,
    ),
  );
  await _favourites?.dispose();
  final favourites = _favourites = FakeFavourites();
  getIt.registerFactory<FavouriteMealBloc>(
    () => FavouriteMealBloc(favourites.get, config),
  );
  getIt.registerFactory<FavouriteToggleBloc>(
    () => FavouriteToggleBloc(favourites.get, favourites.toggle),
  );
  getIt.registerFactory<MealDetailBloc>(() => _mealDetailBloc);
  getIt.registerFactory<HomeBloc>(() => _homeBloc);
  getIt.registerFactory<DiaryBloc>(() => _FakeDiaryBloc());
  getIt.registerFactory<CalendarDayBloc>(() => _FakeCalendarDayBloc());
  getIt.registerFactory<TrendsBloc>(() => _FakeTrendsBloc());
  _products = _FakeProducts();
  getIt.registerSingleton<RemoteSearchCacheDataSource>(_FakeCache());
  getIt.registerSingleton<ProductsRepository>(_products);
}

/// Main at the bottom, the add-food screen pushed over it, and a recording
/// stub for every other route.
Widget _app(List<RouteSettings> pushed) => ChangeNotifierProvider(
  create: (_) => EnergyUnitProvider(usesKilojoules: false),
  child: MaterialApp(
    localizationsDelegates: const [
      S.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: S.supportedLocales,
    initialRoute: NavigationOptions.mainRoute,
    onGenerateRoute: (settings) {
      if (settings.name == NavigationOptions.mainRoute) {
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => const Scaffold(key: Key('main'), body: SizedBox()),
        );
      }
      if (settings.name == NavigationOptions.addMealRoute) {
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
  ),
);

Future<void> _openAddMeal(
  WidgetTester tester,
  List<RouteSettings> pushed,
) async {
  tester.view.physicalSize = const Size(412, 915);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_app(pushed));
  await tester.pumpAndSettle();
  tester
      .state<NavigatorState>(find.byType(Navigator))
      .pushNamed(NavigationOptions.addMealRoute);
  await tester.pumpAndSettle();
}

Finder _plusOn(String name) => find.descendant(
  of: find.ancestor(of: _card(name), matching: find.byType(Row)).first,
  matching: find.bySemanticsIdentifier('meal-item-add'),
);

Finder _card(String name) =>
    find.textContaining(name, findRichText: true).first;

/// Scrolls the result into view first: once the list has items, the log
/// button takes the bottom of the screen and the results scroll above it.
Future<void> _tapPlus(WidgetTester tester, String name) async {
  await tester.ensureVisible(_plusOn(name));
  await tester.pumpAndSettle();
  await tester.tap(_plusOn(name));
}

Finder _logButton() => find.bySemanticsIdentifier('add-meal-tray-log');

void main() {
  group('LogTray', () {
    test('sums energy and keeps order through removals', () {
      final tray = LogTray();
      addTearDown(tray.dispose);
      var notified = 0;
      tray.addListener(() => notified++);

      final a = _meal('A', kcal100: 200);
      final b = _meal('B', kcal100: 50);
      tray.add(LogTrayItem(meal: a, unit: 'g', amount: 150, amountLabel: ''));
      tray.addAll([
        LogTrayItem(meal: b, unit: 'g', amount: 200, amountLabel: ''),
        LogTrayItem(meal: a, unit: 'g', amount: 50, amountLabel: ''),
      ]);
      expect(tray.length, 3);
      expect(tray.totalKcal, closeTo(300 + 100 + 100, 0.001));

      tray.removeAt(0);
      expect(tray.items.map((i) => i.meal.name), ['B', 'A']);

      // By identity: an equal-looking entry that was not named stays.
      final again = LogTrayItem(
        meal: b,
        unit: 'g',
        amount: 200,
        amountLabel: '',
      );
      tray.add(again);
      tray.removeAll([tray.items.first]);
      expect(tray.items.map((i) => i.meal.name), ['A', 'B']);
      expect(identical(tray.items.last, again), isTrue);
      tray.clear();
      expect(tray.isEmpty, isTrue);
      expect(notified, 6);
    });

    test('a food on its way counts as collecting before it arrives', () {
      final tray = LogTray();
      addTearDown(tray.dispose);
      var notified = 0;
      tray.addListener(() => notified++);
      expect(tray.collects, isFalse);

      tray.beginPending();
      expect(tray.isEmpty, isTrue);
      expect(tray.collects, isTrue);

      // A lookup that ends without adding anything (a food the detail
      // screen has to open instead) leaves the list as it was.
      tray.endPending();
      expect(tray.collects, isFalse);

      tray.add(
        LogTrayItem(meal: _meal('A'), unit: 'g', amount: 1, amountLabel: ''),
      );
      expect(tray.collects, isTrue);
      expect(notified, 3);
    });

    test('replace swaps one entry in place, by identity', () {
      final tray = LogTray();
      addTearDown(tray.dispose);
      final a = LogTrayItem(
        meal: _meal('A'),
        unit: 'g',
        amount: 100,
        amountLabel: '',
      );
      final b = LogTrayItem(
        meal: _meal('B'),
        unit: 'g',
        amount: 100,
        amountLabel: '',
      );
      // Two helpings of B: only the one named changes.
      final b2 = LogTrayItem(
        meal: b.meal,
        unit: 'g',
        amount: 100,
        amountLabel: '',
      );
      tray.addAll([a, b, b2]);
      var notified = 0;
      tray.addListener(() => notified++);

      final bigger = LogTrayItem(
        meal: b.meal,
        unit: 'g',
        amount: 300,
        amountLabel: '',
      );
      tray.replace(b2, bigger);

      expect(tray.items.map((i) => i.amount), [100, 100, 300]);
      expect(identical(tray.items[1], b), isTrue);
      expect(identical(tray.items[2], bigger), isTrue);
      expect(notified, 1);
    });

    test('replace adds the new entry when the old one is gone', () {
      final tray = LogTray();
      addTearDown(tray.dispose);
      final gone = LogTrayItem(
        meal: _meal('A'),
        unit: 'g',
        amount: 100,
        amountLabel: '',
      );
      final edited = LogTrayItem(
        meal: _meal('A'),
        unit: 'g',
        amount: 40,
        amountLabel: '',
      );
      tray.replace(gone, edited);
      expect(tray.items.single, same(edited));
    });
  });

  group('the log button', () {
    Future<void> pumpButton(WidgetTester tester, int items) async {
      final tray = LogTray();
      addTearDown(tray.dispose);
      for (var i = 0; i < items; i++) {
        tray.add(
          LogTrayItem(
            meal: _meal('M$i'),
            unit: 'g',
            amount: 100,
            amountLabel: '',
          ),
        );
      }
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => EnergyUnitProvider(usesKilojoules: false),
          child: MaterialApp(
            localizationsDelegates: const [
              S.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
            ],
            supportedLocales: S.supportedLocales,
            home: Scaffold(
              body: LogTrayLogButton(tray: tray, onPressed: () {}),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    // #1470: one item read "Log 1 items".
    testWidgets('one item reads singular', (tester) async {
      await pumpButton(tester, 1);
      expect(find.text('Log 1 item'), findsOneWidget);
    });

    testWidgets('two items read plural', (tester) async {
      await pumpButton(tester, 2);
      expect(find.text('Log 2 items'), findsOneWidget);
    });

    test('the review screen\'s add-to-list label agrees', () {
      expect(l10nEn.bulkAddToListLabel(1), 'Add 1 item');
      expect(l10nEn.bulkAddToListLabel(2), 'Add 2 items');
    });
  });

  group('the default amount behind the +', () {
    Future<LogTrayItem?> resolve(
      WidgetTester tester,
      MealEntity meal, {
      bool imperial = false,
      bool raw = false,
    }) async {
      LogTrayItem? item;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          supportedLocales: S.supportedLocales,
          home: Builder(
            builder: (context) {
              item = defaultLogTrayItem(
                context,
                meal,
                usesImperialUnits: imperial,
                defaultToRawFoodUnits: raw,
              );
              return const SizedBox();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      return item;
    }

    testWidgets('a food with a serving goes on as one serving', (tester) async {
      final item = await resolve(
        tester,
        _meal('Bread', servingQuantity: 38, servingSize: '1 slice (38 g)'),
      );
      expect(item!.unit, 'serving');
      expect(item.amount, 38);
      // What the detail screen reopens with when the row is tapped.
      expect(item.quantity, 1);
      expect(item.selectedUnit, 'serving');
    });

    testWidgets('raw units win over the serving when the user prefers them', (
      tester,
    ) async {
      final item = await resolve(
        tester,
        _meal('Bread', servingQuantity: 38),
        raw: true,
      );
      expect(item!.unit, 'g');
      expect(item.amount, 100);
      expect(item.amountLabel, '100 ${l10nEn.gramUnit}');
      expect(item.quantity, 100);
      expect(item.selectedUnit, 'g');
    });

    testWidgets('imperial starts at one ounce', (tester) async {
      final item = await resolve(tester, _meal('Rice'), imperial: true);
      expect(item!.unit, 'oz');
      expect(item.amount, closeTo(28.35, 0.01));
      expect(item.quantity, 1);
      expect(item.selectedUnit, 'oz');
    });

    group('a small package without a serving size (#1755)', () {
      MealEntity bar({double? servingQuantity, String package = '42'}) => _meal(
        'Bar',
        source: MealSourceEntity.off,
        mealQuantity: package,
        servingQuantity: servingQuantity,
      );

      testWidgets('goes on as one package, stored as its weight', (
        tester,
      ) async {
        for (final imperial in [false, true]) {
          final item = await resolve(tester, bar(), imperial: imperial);
          expect(item!.unit, 'g');
          expect(item.amount, 42);
          expect(item.amountLabel, '1 package');
          // What the detail screen reopens with when the row is tapped.
          expect(item.quantity, 1);
          expect(item.selectedUnit, 'g#package');
        }
      });

      testWidgets('but not with raw units, a serving or a large package', (
        tester,
      ) async {
        final raw = await resolve(tester, bar(), raw: true);
        expect(raw!.amount, 100);
        final serving = await resolve(tester, bar(servingQuantity: 21));
        expect(serving!.unit, 'serving');
        expect(serving.amount, 21);
        final large = await resolve(tester, bar(package: '500'));
        expect(large!.amount, 100);
        final zero = await resolve(
          tester,
          bar(package: '500', servingQuantity: 0),
        );
        expect(zero!.unit, 'g');
        expect(zero.amount, 100);
      });
    });

    testWidgets('a database food missing a macro has no default', (
      tester,
    ) async {
      expect(
        await resolve(
          tester,
          _meal('Odd', complete: false, source: MealSourceEntity.fdc),
        ),
        isNull,
      );
    });

    testWidgets('a Quick Add entry with only energy goes on as entered', (
      tester,
    ) async {
      final item = await resolve(tester, _quickAdded('Cake'));
      expect(item!.unit, 'g/ml');
      expect(item.amount, 100);
      expect(item.kcal, 350);
    });

    // 1 is the imperial default for an ounce; a Quick Add entry has no such
    // unit, and 1 g of it is a hundredth of what was entered.
    testWidgets('a Quick Add entry goes on as entered in imperial too', (
      tester,
    ) async {
      final item = await resolve(tester, _quickAdded('Cake'), imperial: true);
      expect(item!.unit, 'g/ml');
      expect(item.amount, 100);
      expect(item.kcal, 350);
    });

    testWidgets('a Quick Add entry with some macros goes on as entered', (
      tester,
    ) async {
      final item = await resolve(tester, _quickAdded('Cake', carbs: 40));
      expect(item!.amount, 100);
      expect(item.kcal, 350);
    });

    testWidgets('a food the user made without energy has no default', (
      tester,
    ) async {
      expect(
        await resolve(
          tester,
          _quickAdded('Odd', kcal: null, carbs: 1, fat: 1, protein: 1),
        ),
        isNull,
      );
    });
  });

  group('the add-food screen', () {
    testWidgets('+ adds at the default amount, and the list can be edited', (
      tester,
    ) async {
      await _register([_meal('Oats', kcal100: 380), _meal('Milk')]);
      await _openAddMeal(tester, []);

      expect(_logButton(), findsNothing);
      await _tapPlus(tester, 'Oats');
      await tester.pumpAndSettle();
      await _tapPlus(tester, 'Milk');
      await tester.pumpAndSettle();

      expect(find.text(l10nEn.logTrayTitle(2).toUpperCase()), findsOneWidget);
      expect(find.text(l10nEn.bulkAddSubmitLabel(2)), findsOneWidget);
      expect(find.text('580 kcal'), findsOneWidget);

      await tester.tap(find.byTooltip(l10nEn.logTrayRemoveLabel).first);
      await tester.pumpAndSettle();
      expect(find.text(l10nEn.bulkAddSubmitLabel(1)), findsOneWidget);

      await tester.tap(find.bySemanticsIdentifier('add-meal-tray-clear'));
      await tester.pumpAndSettle();
      expect(_logButton(), findsNothing);
      expect(_mealDetailBloc.writes, isEmpty);
    });

    testWidgets('tapping a row opens its amount to change', (tester) async {
      await _register([_meal('Oats', kcal100: 380), _meal('Milk')]);
      final pushed = <RouteSettings>[];
      await _openAddMeal(tester, pushed);

      await _tapPlus(tester, 'Oats');
      await tester.pumpAndSettle();
      await _tapPlus(tester, 'Milk');
      await tester.pumpAndSettle();
      expect(pushed, isEmpty);

      final rows = find.bySemanticsIdentifier('add-meal-tray-edit');
      expect(rows, findsNWidgets(2));
      await tester.ensureVisible(rows.last);
      await tester.tap(rows.last);
      await tester.pumpAndSettle();

      final args = pushed.single.arguments as MealDetailScreenArguments;
      expect(pushed.single.name, NavigationOptions.mealDetailRoute);
      expect(args.mealEntity.name, 'Milk');
      expect(args.editingTrayItem, isNotNull);
      expect(args.editingTrayItem!.quantity, 100);
      expect(args.editingTrayItem!.selectedUnit, 'g');
      expect(args.logTray!.items.last, same(args.editingTrayItem));
      expect(args.intakeTypeEntity, IntakeTypeEntity.breakfast);
      expect(args.day, DateTime(2026, 10, 18));
    });

    testWidgets('a Quick add row has no amount to open', (tester) async {
      await _register([_meal('Oats')]);
      final pushed = <RouteSettings>[];
      await _openAddMeal(tester, pushed);

      // With the list empty, Quick add logs at once (#1520); one food on it
      // first makes Quick add join the list.
      await _tapPlus(tester, 'Oats');
      await tester.pumpAndSettle();

      await tester.tap(find.bySemanticsIdentifier('add-meal-quick-add'));
      await tester.pumpAndSettle();
      Finder field(String id) => find.descendant(
        of: find.bySemanticsIdentifier(id),
        matching: find.byType(TextField),
      );
      await tester.enterText(field('quick-add-title'), 'Cake');
      await tester.enterText(field('quick-add-energy'), '350');
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsIdentifier('quick-add-submit'));
      await tester.pumpAndSettle();

      expect(find.text(l10nEn.bulkAddSubmitLabel(2)), findsOneWidget);
      // Only the Oats row opens; the Quick add row has no food behind it.
      expect(find.bySemanticsIdentifier('add-meal-tray-edit'), findsOneWidget);
      expect(pushed, isEmpty);
    });

    testWidgets('one button logs the whole list and returns to the day', (
      tester,
    ) async {
      await _register([_meal('Oats', kcal100: 380), _meal('Milk')]);
      await _openAddMeal(tester, []);
      await _tapPlus(tester, 'Oats');
      await tester.pumpAndSettle();
      await _tapPlus(tester, 'Milk');
      await tester.pumpAndSettle();

      await tester.tap(_logButton());
      await tester.pumpAndSettle();

      expect(_mealDetailBloc.writes.map((w) => w.name), ['Oats', 'Milk']);
      expect(_mealDetailBloc.writes.first.unit, 'g');
      expect(_mealDetailBloc.writes.first.amount, '100.0');
      expect(_homeBloc.refreshed, isTrue);
      expect(find.byKey(const Key('main')), findsOneWidget);
    });

    testWidgets('a failed write keeps only what was not logged', (
      tester,
    ) async {
      await _register([_meal('Oats'), _meal('Milk')]);
      await _openAddMeal(tester, []);
      await _tapPlus(tester, 'Oats');
      await tester.pumpAndSettle();
      await _tapPlus(tester, 'Milk');
      await tester.pumpAndSettle();
      _mealDetailBloc.failAt = 1;

      await tester.tap(_logButton());
      await tester.pumpAndSettle();

      expect(find.text(l10nEn.logTrayLogFailedLabel), findsOneWidget);
      // Oats is in the diary; retrying must not write it a second time.
      expect(find.text(l10nEn.bulkAddSubmitLabel(1)), findsOneWidget);
      _mealDetailBloc.failAt = null;
      await tester.tap(_logButton());
      await tester.pumpAndSettle();
      expect(_mealDetailBloc.writes.map((w) => w.name), ['Oats', 'Milk']);
    });

    /// Two foods on the list, ready to log.
    Future<void> listOatsAndMilk(WidgetTester tester) async {
      await _register([_meal('Oats'), _meal('Milk')]);
      await _openAddMeal(tester, []);
      await _tapPlus(tester, 'Oats');
      await tester.pumpAndSettle();
      await _tapPlus(tester, 'Milk');
      await tester.pumpAndSettle();
    }

    testWidgets('a profile switch that overtakes the first item logs nothing '
        'and keeps the list', (tester) async {
      await listOatsAndMilk(tester);
      final otherWrite = Completer<void>();
      final writing = withTrackedDayLock(() => otherWrite.future);
      final switching = withProfileSwitchLock(() async {});

      await tester.tap(_logButton());
      await tester.pump();
      otherWrite.complete();
      await tester.pumpAndSettle();
      await writing;
      await switching;

      // Milk used to be written to the profile switched to.
      expect(_mealDetailBloc.writes, isEmpty);
      expect(find.text(l10nEn.infoIntakeProfileChangedLabel), findsOneWidget);
      expect(find.text(l10nEn.infoAddedIntakeLabel), findsNothing);
      expect(find.text(l10nEn.bulkAddSubmitLabel(2)), findsOneWidget);
      expect(_homeBloc.refreshed, isFalse);

      await tester.tap(_logButton());
      await tester.pumpAndSettle();
      expect(_mealDetailBloc.writes.map((w) => w.name), ['Oats', 'Milk']);
      expect(find.byKey(const Key('main')), findsOneWidget);
    });

    testWidgets('a list logged while a switch is running logs nothing', (
      tester,
    ) async {
      await listOatsAndMilk(tester);
      final release = Completer<void>();
      final switching = withProfileSwitchLock(() => release.future);
      await tester.pump();

      await tester.tap(_logButton());
      await tester.pump();
      release.complete();
      await tester.pumpAndSettle();
      await switching;

      expect(_mealDetailBloc.writes, isEmpty);
      expect(find.text(l10nEn.infoIntakeProfileChangedLabel), findsOneWidget);
      expect(find.text(l10nEn.bulkAddSubmitLabel(2)), findsOneWidget);
    });

    testWidgets('a profile switch between two items keeps the second one', (
      tester,
    ) async {
      await listOatsAndMilk(tester);
      final gate = _mealDetailBloc.gate = Completer<void>();

      await tester.tap(_logButton());
      await tester.pump();
      final switching = withProfileSwitchLock(() async {});
      gate.complete();
      await tester.pumpAndSettle();
      await switching;

      expect(_mealDetailBloc.writes.map((w) => w.name), ['Oats']);
      expect(find.text(l10nEn.infoIntakeProfileChangedLabel), findsOneWidget);
      expect(find.text(l10nEn.bulkAddSubmitLabel(1)), findsOneWidget);
      expect(_homeBloc.refreshed, isTrue, reason: 'Oats was stored');

      await tester.tap(_logButton());
      await tester.pumpAndSettle();
      expect(_mealDetailBloc.writes.map((w) => w.name), ['Oats', 'Milk']);
    });

    testWidgets('leaving with items on the list asks first', (tester) async {
      await _register([_meal('Oats')]);
      await _openAddMeal(tester, []);
      await _tapPlus(tester, 'Oats');
      await tester.pumpAndSettle();

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text(l10nEn.discardChangesTitle), findsOneWidget);
      await tester.tap(find.text(l10nEn.dialogCancelLabel));
      await tester.pumpAndSettle();
      expect(find.byType(AddMealScreen), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10nEn.discardChangesConfirmLabel));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('main')), findsOneWidget);
      expect(_mealDetailBloc.writes, isEmpty);
    });

    testWidgets('every screen it opens is handed the same list', (
      tester,
    ) async {
      await _register([_meal('Oats')]);
      final pushed = <RouteSettings>[];
      await _openAddMeal(tester, pushed);

      await tester.tap(_card('Oats'));
      await tester.pumpAndSettle();
      final detail = pushed.last.arguments as MealDetailScreenArguments;
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.bySemanticsIdentifier('add-meal-method-barcode'));
      await tester.pumpAndSettle();
      final scanner = pushed.last.arguments as ScannerScreenArguments;
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.bySemanticsIdentifier('add-meal-method-photo'));
      await tester.pumpAndSettle();
      final review = pushed.last.arguments as BulkAddScreenArguments;

      expect(detail.logTray, isNotNull);
      expect(scanner.logTray, same(detail.logTray));
      expect(review.logTray, same(detail.logTray));
    });

    Future<void> fillQuickAdd(WidgetTester tester) async {
      await tester.tap(find.bySemanticsIdentifier('add-meal-quick-add'));
      await tester.pumpAndSettle();
      Finder field(String id) => find.descendant(
        of: find.bySemanticsIdentifier(id),
        matching: find.byType(TextField),
      );
      await tester.enterText(field('quick-add-title'), 'Cake');
      await tester.enterText(field('quick-add-energy'), '350');
      await tester.pumpAndSettle();
    }

    testWidgets('Quick add\'s Add to list puts its entry on the list', (
      tester,
    ) async {
      await _register([]);
      await _openAddMeal(tester, []);

      await fillQuickAdd(tester);
      // With nothing on the list yet, Add itself logs at once (#1520), so
      // starting a list is the second button.
      await tester.tap(find.bySemanticsIdentifier('quick-add-add-to-list'));
      await tester.pumpAndSettle();

      expect(find.byType(AddMealScreen), findsOneWidget);
      expect(find.text(l10nEn.bulkAddSubmitLabel(1)), findsOneWidget);
      expect(find.text('350 kcal'), findsWidgets);
      expect(_mealDetailBloc.writes, isEmpty);

      await tester.tap(_logButton());
      await tester.pumpAndSettle();
      expect(_mealDetailBloc.writes.single.name, 'Cake');
    });

    testWidgets('with nothing on the list, Quick add\'s Add logs at once', (
      tester,
    ) async {
      await _register([]);
      final addIntake = _RecordingAddIntakeUsecase();
      getIt
        ..registerSingleton<AddIntakeUsecase>(addIntake)
        ..registerSingleton<AddTrackedDayUsecase>(
          _ExistingDayAddTrackedDayUsecase(),
        )
        ..registerSingleton<GetTrackedDayUsecase>(_NoTotals());
      await _openAddMeal(tester, []);

      await fillQuickAdd(tester);
      await tester.tap(find.bySemanticsIdentifier('quick-add-submit'));
      await tester.pumpAndSettle();

      // Logged and back on the day, as before the list existed (#1520).
      expect(addIntake.stored.single.meal.name, 'Cake');
      expect(find.byKey(const Key('main')), findsOneWidget);
      expect(_mealDetailBloc.writes, isEmpty);
    });

    testWidgets('opened from the widget over a form, Quick add\'s Add returns '
        'to that form (#832)', (tester) async {
      await _register([]);
      getIt
        ..registerSingleton<AddIntakeUsecase>(_RecordingAddIntakeUsecase())
        ..registerSingleton<AddTrackedDayUsecase>(
          _ExistingDayAddTrackedDayUsecase(),
        )
        ..registerSingleton<GetTrackedDayUsecase>(_NoTotals());
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app([]));
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: TextField()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'half a soup');
      navigator.push(QuickActionBaseRoute());
      navigator.pushNamed(NavigationOptions.addMealRoute);
      await tester.pumpAndSettle();

      await fillQuickAdd(tester);
      await tester.tap(find.bySemanticsIdentifier('quick-add-submit'));
      await tester.pumpAndSettle();

      expect(find.byType(AddMealScreen), findsNothing);
      expect(find.text('half a soup'), findsOneWidget);
      expect(QuickActionBaseRoute.isOpen, isFalse);
    });

    testWidgets('once the list has items, Quick add\'s Add joins it', (
      tester,
    ) async {
      await _register([_meal('Oats')]);
      await _openAddMeal(tester, []);
      await _tapPlus(tester, 'Oats');
      await tester.pumpAndSettle();

      await fillQuickAdd(tester);
      expect(find.bySemanticsIdentifier('quick-add-add-to-list'), findsNothing);
      await tester.tap(find.bySemanticsIdentifier('quick-add-submit'));
      await tester.pumpAndSettle();

      expect(find.byType(AddMealScreen), findsOneWidget);
      expect(find.text(l10nEn.bulkAddSubmitLabel(2)), findsOneWidget);
      expect(_mealDetailBloc.writes, isEmpty);
    });

    testWidgets(
      'with a + still fetching, Quick add\'s Add joins the list instead of '
      'leaving without that food',
      (tester) async {
        await _register([_meal('Granola', source: MealSourceEntity.off)]);
        final addIntake = _RecordingAddIntakeUsecase();
        getIt
          ..registerSingleton<AddIntakeUsecase>(addIntake)
          ..registerSingleton<AddTrackedDayUsecase>(
            _ExistingDayAddTrackedDayUsecase(),
          )
          ..registerSingleton<GetTrackedDayUsecase>(_NoTotals());
        _products.full = _meal(
          'Granola',
          source: MealSourceEntity.off,
          servingQuantity: 45,
          servingSize: '45 g',
          detailed: true,
        );
        await _openAddMeal(tester, []);
        final gate = _products.gate = Completer<void>();
        await _tapPlus(tester, 'Granola');
        await tester.pump();

        await fillQuickAdd(tester);
        // The list is still empty, but Granola is on its way onto it.
        expect(
          find.bySemanticsIdentifier('quick-add-add-to-list'),
          findsNothing,
        );
        await tester.tap(find.bySemanticsIdentifier('quick-add-submit'));
        await tester.pumpAndSettle();
        expect(addIntake.stored, isEmpty);
        expect(find.byType(AddMealScreen), findsOneWidget);

        gate.complete();
        await tester.pumpAndSettle();
        await tester.tap(_logButton());
        await tester.pumpAndSettle();
        expect(_mealDetailBloc.writes.map((w) => w.name), ['Cake', 'Granola']);
      },
    );

    testWidgets('leaving while a + is still fetching does not throw', (
      tester,
    ) async {
      await _register([_meal('Granola', source: MealSourceEntity.off)]);
      _products.full = _meal(
        'Granola',
        source: MealSourceEntity.off,
        detailed: true,
      );
      await _openAddMeal(tester, []);
      final gate = _products.gate = Completer<void>();
      await _tapPlus(tester, 'Granola');
      await tester.pump();

      // The list is empty, so Back leaves at once and disposes it.
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
      expect(find.byType(AddMealScreen), findsNothing);

      gate.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('the log button stays above the keyboard (#1520)', (
      tester,
    ) async {
      await _register([_meal('Oats')]);
      await _openAddMeal(tester, []);
      await _tapPlus(tester, 'Oats');
      await tester.pumpAndSettle();

      final search = find.descendant(
        of: find.byType(MealSearchBar),
        matching: find.byType(TextField),
      );
      await tester.showKeyboard(search);
      const keyboard = 336.0;
      tester.view.viewInsets = const FakeViewPadding(bottom: keyboard);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();

      // Above the keyboard's top edge, where it can be seen and tapped.
      final screenHeight = tester.view.physicalSize.height;
      expect(_logButton(), findsOneWidget);
      expect(
        tester.getBottomLeft(_logButton()).dy,
        lessThanOrEqualTo(screenHeight - keyboard),
      );
      // Moving the button did not take the focus off the search field,
      // which would close the keyboard again.
      final editable = tester.widget<EditableText>(
        find.descendant(of: search, matching: find.byType(EditableText)),
      );
      expect(editable.focusNode.hasFocus, isTrue);

      await tester.tap(_logButton());
      await tester.pumpAndSettle();
      expect(_mealDetailBloc.writes.single.name, 'Oats');
    });

    testWidgets('"Search all" below recent matches scrolls clear of the log '
        'button above the keyboard', (tester) async {
      await _register([_meal('Oats'), _meal('Oat milk')]);
      await _openAddMeal(tester, []);
      await _tapPlus(tester, 'Oats');
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 336);
      await tester.enterText(
        find.descendant(
          of: find.byType(MealSearchBar),
          matching: find.byType(TextField),
        ),
        'oat',
      );
      await tester.pumpAndSettle();

      await tester.drag(
        find.bySemanticsIdentifier('add-meal-recent-list'),
        const Offset(0, -900),
      );
      await tester.pumpAndSettle();

      expect(
        tester
            .getBottomLeft(
              find.bySemanticsIdentifier('add-meal-recent-search-all'),
            )
            .dy,
        lessThanOrEqualTo(tester.getTopLeft(_logButton()).dy),
      );
    });

    testWidgets('+ on a thin search hit uses the full record\'s serving', (
      tester,
    ) async {
      await _register([_meal('Granola', source: MealSourceEntity.off)]);
      _products.full = _meal(
        'Granola',
        source: MealSourceEntity.off,
        servingQuantity: 45,
        servingSize: '45 g',
        detailed: true,
      );
      await _openAddMeal(tester, []);

      await _tapPlus(tester, 'Granola');
      await tester.pumpAndSettle();
      await tester.tap(_logButton());
      await tester.pumpAndSettle();

      expect(_products.lookups, 1);
      final write = _mealDetailBloc.writes.single;
      expect(write.unit, 'serving');
      expect(write.amount, '45.0');
    });

    testWidgets('+ keeps the thin record when the lookup fails', (
      tester,
    ) async {
      await _register([_meal('Granola', source: MealSourceEntity.off)]);
      await _openAddMeal(tester, []);

      await _tapPlus(tester, 'Granola');
      await tester.pumpAndSettle();
      await tester.tap(_logButton());
      await tester.pumpAndSettle();

      expect(_mealDetailBloc.writes.single.unit, 'g');
      expect(_mealDetailBloc.writes.single.amount, '100.0');
    });

    testWidgets('logging waits for a + that is still fetching its food', (
      tester,
    ) async {
      await _register([
        _meal('Oats'),
        _meal('Granola', source: MealSourceEntity.off),
      ]);
      _products.full = _meal(
        'Granola',
        source: MealSourceEntity.off,
        servingQuantity: 45,
        servingSize: '45 g',
        detailed: true,
      );
      await _openAddMeal(tester, []);
      await _tapPlus(tester, 'Oats');
      await tester.pumpAndSettle();
      final gate = _products.gate = Completer<void>();

      await _tapPlus(tester, 'Granola');
      await tester.pump();
      final log = find.descendant(
        of: _logButton(),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      );
      expect(tester.widget<ButtonStyleButton>(log).onPressed, isNull);

      gate.complete();
      await tester.pumpAndSettle();
      expect(tester.widget<ButtonStyleButton>(log).onPressed, isNotNull);
      await tester.tap(log);
      await tester.pumpAndSettle();

      expect(_mealDetailBloc.writes.map((w) => w.name), ['Oats', 'Granola']);
    });

    testWidgets('the list cannot change while it is being written', (
      tester,
    ) async {
      await _register([_meal('Oats'), _meal('Milk')]);
      await _openAddMeal(tester, []);
      await _tapPlus(tester, 'Oats');
      await tester.pumpAndSettle();
      await _tapPlus(tester, 'Milk');
      await tester.pumpAndSettle();
      final gate = _mealDetailBloc.gate = Completer<void>();

      await tester.tap(_logButton());
      await tester.pump();
      await tester.tap(
        find.bySemanticsIdentifier('add-meal-tray-remove').first,
        warnIfMissed: false,
      );
      await tester.tap(
        find.bySemanticsIdentifier('add-meal-tray-clear'),
        warnIfMissed: false,
      );
      await tester.pump();
      expect(find.text(l10nEn.bulkAddSubmitLabel(2)), findsOneWidget);

      gate.complete();
      await tester.pumpAndSettle();
      expect(_mealDetailBloc.writes.map((w) => w.name), ['Oats', 'Milk']);
      expect(find.byKey(const Key('main')), findsOneWidget);
    });

    testWidgets('a database food missing a macro opens its detail instead', (
      tester,
    ) async {
      await _register([
        _meal('Odd', complete: false, source: MealSourceEntity.fdc),
      ]);
      final pushed = <RouteSettings>[];
      await _openAddMeal(tester, pushed);

      await _tapPlus(tester, 'Odd');
      await tester.pumpAndSettle();

      expect(pushed.single.name, NavigationOptions.mealDetailRoute);
      expect(_logButton(), findsNothing);
    });

    // #1295: a Quick Add entry saved with only its energy sat in Recents
    // and could not be logged again.
    testWidgets('+ on a Quick Add entry with only energy logs it again', (
      tester,
    ) async {
      await _register([_quickAdded('Cake')]);
      final pushed = <RouteSettings>[];
      await _openAddMeal(tester, pushed);

      // It is in Recents, and its + no longer sends it to the detail
      // screen's "missing data" warning.
      expect(_card('Cake'), findsOneWidget);

      await _tapPlus(tester, 'Cake');
      await tester.pumpAndSettle();

      expect(pushed, isEmpty);
      expect(find.text(l10nEn.bulkAddSubmitLabel(1)), findsOneWidget);
      expect(find.text('350 kcal'), findsWidgets);

      await tester.tap(_logButton());
      await tester.pumpAndSettle();

      final write = _mealDetailBloc.writes.single;
      expect(write.name, 'Cake');
      expect(write.unit, 'g/ml');
      expect(write.amount, '100.0');
      // Still unknown, not 0 g, as the first Quick Add stored them.
      expect(write.meal.nutriments.carbohydrates100, isNull);
      expect(write.meal.nutriments.fat100, isNull);
      expect(write.meal.nutriments.proteins100, isNull);
      expect(write.meal.nutriments.energyKcal100, 350);
    });
  });
  group('when it was eaten', () {
    /// Picks [day] of October 2026, the month the screen was opened for,
    /// in the date picker the title's date button opens.
    Future<void> pickDay(
      WidgetTester tester,
      String identifier,
      int day,
    ) async {
      await tester.tap(find.bySemanticsIdentifier(identifier));
      await tester.pumpAndSettle();
      final picker = find.byType(DatePickerDialog);
      await tester.tap(
        find.descendant(of: picker, matching: find.text('$day')),
      );
      await tester.tap(find.descendant(of: picker, matching: find.text('OK')));
      await tester.pumpAndSettle();
    }

    testWidgets('untouched, the list is logged to the day the screen was '
        'opened for', (tester) async {
      await _register([_meal('Oats')]);
      await _openAddMeal(tester, []);
      await _tapPlus(tester, 'Oats');
      await tester.pumpAndSettle();

      await tester.tap(_logButton());
      await tester.pumpAndSettle();

      expect(_mealDetailBloc.days, [DateTime(2026, 10, 18)]);
    });

    testWidgets('a day picked under the title is the day the list is logged '
        'to', (tester) async {
      await _register([_meal('Oats'), _meal('Milk')]);
      await _openAddMeal(tester, []);
      await _tapPlus(tester, 'Oats');
      await tester.pumpAndSettle();

      // Picked after the first food was added: the list is dated when it
      // is logged, not food by food.
      await pickDay(tester, 'add-meal-date', 17);
      await _tapPlus(tester, 'Milk');
      await tester.pumpAndSettle();
      await tester.tap(_logButton());
      await tester.pumpAndSettle();

      expect(_mealDetailBloc.writes.map((w) => w.name), ['Oats', 'Milk']);
      expect(_mealDetailBloc.days, [
        DateTime(2026, 10, 17),
        DateTime(2026, 10, 17),
      ]);
    });

    testWidgets('every screen it opens is handed the same date and time', (
      tester,
    ) async {
      await _register([_meal('Oats')]);
      final pushed = <RouteSettings>[];
      await _openAddMeal(tester, pushed);
      await pickDay(tester, 'add-meal-date', 17);

      await tester.tap(_card('Oats'));
      await tester.pumpAndSettle();
      final detail = pushed.last.arguments as MealDetailScreenArguments;
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.bySemanticsIdentifier('add-meal-method-barcode'));
      await tester.pumpAndSettle();
      final scanner = pushed.last.arguments as ScannerScreenArguments;
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.bySemanticsIdentifier('add-meal-method-photo'));
      await tester.pumpAndSettle();
      final review = pushed.last.arguments as BulkAddScreenArguments;

      expect(detail.logTime, isNotNull);
      expect(detail.logTime!.value, DateTime(2026, 10, 17));
      expect(detail.day, DateTime(2026, 10, 17));
      expect(scanner.logTime, same(detail.logTime));
      expect(scanner.day, DateTime(2026, 10, 17));
      expect(review.logTime, same(detail.logTime));
      expect(review.eatenAt, DateTime(2026, 10, 17));

      // A day picked on one of those screens is the one this screen logs
      // its list with.
      detail.logTime!.value = DateTime(2026, 10, 16, 20);
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
      await _tapPlus(tester, 'Oats');
      await tester.pumpAndSettle();
      await tester.tap(_logButton());
      await tester.pumpAndSettle();
      expect(_mealDetailBloc.days, [DateTime(2026, 10, 16, 20)]);
    });

    testWidgets('Quick add logs on the day picked on its own sheet', (
      tester,
    ) async {
      await _register([]);
      final addIntake = _RecordingAddIntakeUsecase();
      getIt
        ..registerSingleton<AddIntakeUsecase>(addIntake)
        ..registerSingleton<AddTrackedDayUsecase>(
          _ExistingDayAddTrackedDayUsecase(),
        )
        ..registerSingleton<GetTrackedDayUsecase>(_NoTotals());
      await _openAddMeal(tester, []);

      await tester.tap(find.bySemanticsIdentifier('add-meal-quick-add'));
      await tester.pumpAndSettle();
      Finder field(String id) => find.descendant(
        of: find.bySemanticsIdentifier(id),
        matching: find.byType(TextField),
      );
      await tester.enterText(field('quick-add-title'), 'Cake');
      await tester.enterText(field('quick-add-energy'), '350');
      await tester.pumpAndSettle();
      await pickDay(tester, 'quick-add-date', 17);
      await tester.tap(find.bySemanticsIdentifier('quick-add-submit'));
      await tester.pumpAndSettle();

      expect(addIntake.stored.single.meal.name, 'Cake');
      expect(addIntake.stored.single.dateTime, DateTime(2026, 10, 17));
    });
  });
}
