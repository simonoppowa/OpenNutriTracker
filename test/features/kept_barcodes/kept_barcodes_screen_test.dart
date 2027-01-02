import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/data/data_source/custom_meal_data_source.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/data/dbo/meal_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/favourite_meal_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/kept_barcode_repository.dart';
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
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_toggle_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/edit_meal/presentation/bloc/edit_meal_bloc.dart';
import 'package:opennutritracker/features/edit_meal/presentation/edit_meal_screen.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/kept_barcodes/presentation/bloc/kept_barcodes_bloc.dart';
import 'package:opennutritracker/features/kept_barcodes/presentation/kept_barcodes_screen.dart';
import 'package:opennutritracker/features/kept_barcodes/presentation/widgets/kept_barcodes_home_tile.dart';
import 'package:opennutritracker/features/kept_barcodes/util/look_up_pacer.dart';
import 'package:opennutritracker/features/meal_detail/meal_detail_screen.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/scanner/data/product_not_found_exception.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../helpers/fake_favourites.dart';
import '../../helpers/fake_kept_barcodes.dart';
import '../../helpers/test_l10n.dart';

/// #1692: Home row, list, the real detail and edit screens, and back.
void main() {
  const code = '4006381333931';
  final day = DateTime(2026, 12, 24, 23, 50);
  final getIt = GetIt.instance;
  late FakeKeptBarcodeRepository kept;
  late FakeBarcodeSearch search;
  late List<IntakeEntity> logged;
  late _FakeAddIntake addIntake;
  late _FakeProductsRepository products;

  setUp(() {
    kept = FakeKeptBarcodeRepository();
    search = FakeBarcodeSearch();
    logged = [];
    addIntake = _FakeAddIntake(logged);
    products = _FakeProductsRepository();
    getIt
      ..registerSingleton<KeptBarcodeRepository>(kept)
      ..registerFactory<KeptBarcodesBloc>(
        () => KeptBarcodesBloc(kept, search, FakeGetConfig(), LookUpPacer()),
      )
      ..registerFactory<MealDetailBloc>(
        () => MealDetailBloc(
          addIntake,
          _FakeAddTrackedDay(),
          _FakeGetKcalGoal(),
          _FakeGetMacroGoal(),
          _FakeGetTrackedDay(),
          products,
          _FakeCache(),
        ),
      )
      ..registerFactory<EditMealBloc>(
        () => EditMealBloc(
          FakeGetConfig(),
          _FakeCustomMeals(search),
          _FakeConfigRepository(),
          _FakeFavouriteRepository(),
          _FakeIntakeRepository(),
        ),
      )
      ..registerSingleton<GetConfigUsecase>(FakeGetConfig())
      ..registerSingleton<GetIntakeUsecase>(_FakeGetIntake())
      ..registerSingleton<CacheManager>(_FakeCacheManager())
      ..registerSingleton<HomeBloc>(_FakeHomeBloc())
      ..registerSingleton<DiaryBloc>(_FakeDiaryBloc())
      ..registerSingleton<CalendarDayBloc>(_FakeCalendarDayBloc());
    final favourites = FakeFavourites();
    getIt.registerFactory<FavouriteToggleBloc>(
      () => FavouriteToggleBloc(favourites.get, favourites.toggle),
    );
  });

  tearDown(() => getIt.reset());

  Future<void> keep({double? amount, bool ounces = false}) => kept.keep(
    barcode: code,
    day: day,
    intakeType: IntakeTypeEntity.dinner,
    amount: amount,
    amountInOunces: ounces,
  );

  Future<void> pumpHome(
    WidgetTester tester, {
    Size size = const Size(1080, 2400),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          localizationsDelegates: const [
            S.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: S.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          initialRoute: NavigationOptions.mainRoute,
          routes: {
            NavigationOptions.mainRoute: (_) => const Scaffold(
              body: Column(children: [KeptBarcodesHomeTile()]),
            ),
            NavigationOptions.keptBarcodesRoute: (_) =>
                const KeptBarcodesScreen(),
            NavigationOptions.mealDetailRoute: (_) => const MealDetailScreen(),
            NavigationOptions.editMealRoute: (_) => const EditMealScreen(),
          },
        ),
      ),
    );
  }

  Future<void> openList(WidgetTester tester) async {
    await tester.tap(find.byType(KeptBarcodesHomeTile));
    await tester.pumpAndSettle();
  }

  testWidgets('Home shows the row only while something is kept, and looks '
      'nothing up', (tester) async {
    await pumpHome(tester);
    expect(find.byIcon(Icons.schedule_rounded), findsNothing);

    await keep();
    await keep();
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.keptBarcodesHomeLabel(2)), findsOneWidget);

    await kept.remove(0);
    await kept.remove(1);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.schedule_rounded), findsNothing);
    expect(search.requests, isEmpty);
  });

  testWidgets('a found product is logged on its own day and meal with the '
      'kept amount, only after Add', (tester) async {
    await keep(amount: 150);
    await keep();
    search.answers[code] = offProduct(code, name: 'Rye bread');
    await pumpHome(tester);
    await openList(tester);

    expect(find.text('Rye bread'), findsNWidgets(2));
    expect(find.textContaining('Thu, Dec 24'), findsNWidgets(2));
    expect(find.textContaining('150 g/ml'), findsOneWidget);
    expect(logged, isEmpty);

    await tester.tap(find.text('Rye bread').first);
    await tester.pumpAndSettle();
    expect(logged, isEmpty);
    await tester.tap(find.widgetWithText(FilledButton, l10nEn.addLabel));
    await tester.pumpAndSettle();

    expect(logged.single.dateTime, day);
    expect(logged.single.type, IntakeTypeEntity.dinner);
    expect(logged.single.amount, 150);
    // Back on the list, with the other row left and no second request.
    expect(find.byType(KeptBarcodesScreen), findsOneWidget);
    expect(find.text('Rye bread'), findsOneWidget);
    expect(kept.getAll().single.amount, isNull);
    expect(search.requests, [code]);
  });

  testWidgets('leaving the detail screen without Add keeps the row', (
    tester,
  ) async {
    await keep();
    search.answers[code] = offProduct(code, name: 'Rye bread');
    await pumpHome(tester);
    await openList(tester);
    await tester.tap(find.text('Rye bread'));
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(MealDetailScreen))).pop();
    await tester.pumpAndSettle();

    expect(find.text('Rye bread'), findsOneWidget);
    expect(kept.getAll(), hasLength(1));
    expect(logged, isEmpty);
  });

  testWidgets('the row stays until the food is in the diary', (tester) async {
    addIntake.gate = Completer<void>();
    await keep();
    search.answers[code] = offProduct(code, name: 'Rye bread');
    await pumpHome(tester);
    await openList(tester);
    await tester.tap(find.text('Rye bread'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, l10nEn.addLabel));
    await tester.pump(const Duration(seconds: 1));
    expect(kept.getAll(), hasLength(1));

    addIntake.gate!.complete();
    await tester.pumpAndSettle();
    expect(logged, hasLength(1));
    expect(kept.getAll(), isEmpty);
    // The list has paced its own requests; logging adds none.
    expect(products.requests, isEmpty);
  });

  testWidgets('a row that cannot be removed does not undo the log', (
    tester,
  ) async {
    await keep();
    search.answers[code] = offProduct(code, name: 'Rye bread');
    await pumpHome(tester);
    await openList(tester);
    await tester.tap(find.text('Rye bread'));
    await tester.pumpAndSettle();
    kept.fails = true;
    await tester.tap(find.widgetWithText(FilledButton, l10nEn.addLabel));
    await tester.pumpAndSettle();

    expect(logged, hasLength(1));
    expect(find.byType(KeptBarcodesScreen), findsOneWidget);
  });

  for (final (unit, stored) in [('g', 141.75), ('ml', 147.87)]) {
    testWidgets('5 oz of a food in $unit is logged as $stored $unit', (
      tester,
    ) async {
      await keep(amount: 5, ounces: true);
      search.answers[code] = offProduct(code, name: 'Food', unit: unit);
      await pumpHome(tester);
      await openList(tester);
      await tester.tap(find.text('Food'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, l10nEn.addLabel));
      await tester.pumpAndSettle();

      expect(logged.single.amount, closeTo(stored, 0.05));
    });
  }

  testWidgets('a product that is not found is entered by hand with its '
      'barcode, day and amount', (tester) async {
    await keep(amount: 80);
    search.answers[code] = ProductNotFoundException();
    await pumpHome(tester);
    await openList(tester);

    await tester.tap(find.text(code));
    await tester.pumpAndSettle();
    expect(find.byType(EditMealScreen), findsOneWidget);
    expect(find.text(code), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, 'Market cheese');
    await tester.enterText(
      find.widgetWithText(
        TextFormField,
        l10nEn.customMealServingWeightLabel(l10nEn.gramUnit),
      ),
      '100',
    );
    await tester.tap(find.widgetWithText(FilledButton, l10nEn.buttonSaveLabel));
    await tester.pumpAndSettle();
    expect(find.byType(MealDetailScreen), findsOneWidget);
    expect(kept.getAll(), hasLength(1));

    await tester.tap(find.widgetWithText(FilledButton, l10nEn.addLabel));
    await tester.pumpAndSettle();
    expect(logged.single.meal.name, 'Market cheese');
    expect(logged.single.meal.code, code);
    expect(logged.single.amount, 80);
    expect(logged.single.dateTime, day);
    expect(find.text(l10nEn.keptBarcodesEmpty), findsOneWidget);
    expect(kept.getAll(), isEmpty);
  });

  // #2002
  testWidgets('a product entered by hand can be corrected by going back', (
    tester,
  ) async {
    await keep(amount: 80);
    search.answers[code] = ProductNotFoundException();
    await pumpHome(tester);
    await openList(tester);
    await tester.tap(find.text(code));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Market chese');
    await tester.tap(find.widgetWithText(FilledButton, l10nEn.buttonSaveLabel));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(EditMealScreen), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).first, 'Market cheese');
    await tester.tap(find.widgetWithText(FilledButton, l10nEn.buttonSaveLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, l10nEn.addLabel));
    await tester.pumpAndSettle();

    expect(logged.single.meal.name, 'Market cheese');
    expect(find.byType(KeptBarcodesScreen), findsOneWidget);
    expect(find.byType(EditMealScreen, skipOffstage: false), findsNothing);
    expect(kept.getAll(), isEmpty);
  });

  testWidgets('a kept weight is not read as servings of a food entered '
      'without one', (tester) async {
    await keep(amount: 80);
    search.answers[code] = ProductNotFoundException();
    await pumpHome(tester);
    await openList(tester);
    await tester.tap(find.text(code));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Market cheese');
    await tester.tap(find.widgetWithText(FilledButton, l10nEn.buttonSaveLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, l10nEn.addLabel));
    await tester.pumpAndSettle();

    // One serving, not 80 of them.
    expect(logged.single.meal.isCountedInServings, isTrue);
    expect(logged.single.unit, 'serving');
    expect(logged.single.amount, MealEntity.countedServing);
  });

  testWidgets('a row is removed only after the question', (tester) async {
    await keep();
    search.answers[code] = ProductNotFoundException();
    await pumpHome(tester);
    await openList(tester);

    await tester.tap(find.byIcon(Icons.delete_outline_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nEn.dialogCancelLabel));
    await tester.pumpAndSettle();
    expect(kept.getAll(), hasLength(1));

    await tester.tap(find.byIcon(Icons.delete_outline_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.keptBarcodesEmpty), findsOneWidget);
  });

  testWidgets('still offline, the list says so and Retry looks again', (
    tester,
  ) async {
    await keep();
    search.answers[code] = const SocketException('offline');
    await pumpHome(tester);
    await openList(tester);
    expect(find.text(l10nEn.scannerOfflineLabel), findsOneWidget);
    expect(
      find.textContaining(l10nEn.keptBarcodesWaitingLabel),
      findsOneWidget,
    );

    search.answers[code] = offProduct(code, name: 'Rye bread');
    await tester.tap(find.text(l10nEn.retryLabel));
    await tester.pumpAndSettle();
    expect(find.text('Rye bread'), findsOneWidget);
    expect(find.text(l10nEn.scannerOfflineLabel), findsNothing);
  });

  testWidgets('fits a small screen with large text and a long name', (
    tester,
  ) async {
    await keep(amount: 1234.5);
    await keep();
    search.answers[code] = offProduct(code, name: 'A very long name ' * 8);
    await pumpHome(tester, size: const Size(320, 568), textScale: 2);
    await openList(tester);

    expect(tester.takeException(), isNull);
    expect(find.byType(ListTile), findsWidgets);
    final name = tester.widget<Text>(find.textContaining('A very long').first);
    expect(name.maxLines, 2);
    expect(name.overflow, TextOverflow.ellipsis);
  });
}

class _FakeAddIntake extends Fake implements AddIntakeUsecase {
  final List<IntakeEntity> logged;
  Completer<void>? gate;

  _FakeAddIntake(this.logged);

  @override
  Future<void> addIntake(IntakeEntity intakeEntity) async {
    await gate?.future;
    logged.add(intakeEntity);
  }
}

class _FakeAddTrackedDay extends Fake implements AddTrackedDayUsecase {
  @override
  Future<bool> hasTrackedDay(DateTime day) async => true;

  @override
  Future<void> addDayCaloriesTracked(DateTime day, double kcal) async {}

  @override
  Future<void> addDayMacrosTracked(
    DateTime day, {
    double? carbsTracked,
    double? fatTracked,
    double? proteinTracked,
  }) async {}
}

class _FakeGetTrackedDay extends Fake implements GetTrackedDayUsecase {
  @override
  Future<TrackedDayEntity?> getTrackedDay(DateTime day) async =>
      TrackedDayEntity(day: day, calorieGoal: 2200, caloriesTracked: 800);
}

class _FakeGetIntake extends Fake implements GetIntakeUsecase {
  @override
  Future<List<IntakeEntity>> getDinnerIntakeByDay(
    DateTime day, {
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async => [];
}

class _FakeCustomMeals extends Fake implements CustomMealDataSource {
  final FakeBarcodeSearch search;

  _FakeCustomMeals(this.search);

  @override
  List<MealDBO> getAllCustomMeals() => [];

  @override
  Future<void> saveCustomMeal(MealDBO meal, {MealDBO? previous}) async =>
      search.stored[meal.code!] = MealEntity.fromMealDBO(meal);
}

class _FakeConfigRepository extends Fake implements ConfigRepository {
  @override
  Future<String?> getCustomMealFormMode() async =>
      CustomMealFormMode.simple.name;
}

class _FakeCache extends Fake implements RemoteSearchCacheDataSource {
  @override
  Future<void> touch(String code) async {}

  @override
  Future<void> cache(MealDBO meal) async {}
}

class _FakeGetKcalGoal extends Fake implements GetKcalGoalUsecase {}

class _FakeGetMacroGoal extends Fake implements GetMacroGoalUsecase {}

class _FakeProductsRepository extends Fake implements ProductsRepository {
  final requests = <String>[];

  @override
  Future<MealEntity> getOFFProductByBarcode(
    String barcode, {
    String? knownName,
  }) async {
    requests.add(barcode);
    return offProduct(barcode);
  }
}

class _FakeFavouriteRepository extends Fake implements FavouriteMealRepository {
  @override
  Future<void> moveFavourite(MealEntity previous, MealEntity updated) async {}
}

class _FakeIntakeRepository extends Fake implements IntakeRepository {}

class _FakeHomeBloc extends Fake implements HomeBloc {
  @override
  void add(HomeEvent event) {}
}

class _FakeDiaryBloc extends Fake implements DiaryBloc {
  @override
  void add(DiaryEvent event) {}
}

class _FakeCalendarDayBloc extends Fake implements CalendarDayBloc {
  @override
  void add(CalendarDayEvent event) {}
}

class _FakeCacheManager extends Fake implements CacheManager {
  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) => const Stream<FileResponse>.empty();
}
