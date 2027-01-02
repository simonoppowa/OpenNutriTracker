import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:provider/provider.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/copy_dialog.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_estimate.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/search_products_usecase.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_screen.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/add_meal/presentation/log_tray.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/add_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_toggle_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/food_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/products_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/recent_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/screens/bulk_add_screen.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/yesterday_foods_dialog.dart';
import 'package:opennutritracker/features/add_meal/util/estimated_meal.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/add_food_methods.dart';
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
  final int offsetHours;
  final int offsetMinutes;
  final List<String> extraMeals;
  final List<String> mealOrder;

  _FakeGetConfigUsecase({
    this.imperial = false,
    this.offsetHours = 0,
    this.offsetMinutes = 0,
    this.extraMeals = const [],
    this.mealOrder = const [],
  });

  @override
  Future<ConfigEntity> getConfig() async => ConfigEntity(
    true,
    true,
    false,
    AppThemeEntity.system,
    usesImperialFoodUnits: imperial,
    dayStartOffsetHours: offsetHours,
    dayStartOffsetMinutes: offsetMinutes,
    extraMeals: extraMeals,
    mealOrder: mealOrder,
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

class _YesterdayIntakes extends Fake implements IntakeRepository {
  final List<IntakeEntity> intakes;
  final queries = <({DateTime day, int hours, int minutes})>[];
  bool fail = false;

  _YesterdayIntakes(this.intakes);

  @override
  Future<List<IntakeEntity>> getIntakeByDateAndType(
    IntakeTypeEntity type,
    DateTime date, {
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async {
    if (fail) throw StateError('read failed');
    queries.add((
      day: date,
      hours: dayStartOffsetHours,
      minutes: dayStartOffsetMinutes,
    ));
    return intakes.where((intake) => intake.type == type).toList();
  }

  @override
  Future<List<IntakeEntity>> getExtraMealIntakesByDate(
    DateTime date, {
    int dayStartOffsetHours = 0,
    int dayStartOffsetMinutes = 0,
  }) async {
    queries.add((
      day: date,
      hours: dayStartOffsetHours,
      minutes: dayStartOffsetMinutes,
    ));
    return intakes.where((intake) => intake.type.isExtra).toList();
  }
}

class _Copies extends Fake implements MealDetailBloc {
  final written = <IntakeEntity>[];
  Object? failure;

  @override
  Future<bool> copyIntakes(
    List<IntakeEntity> intakes,
    IntakeTypeEntity type,
    DateTime day, {
    required ProfileStamp startedOn,
  }) async {
    if (!startedOn.isCurrent) return false;
    if (failure case final failure?) throw failure;
    for (final intake in intakes) {
      written.add(
        IntakeEntity(
          id: 'copy-${written.length}',
          unit: intake.unit,
          amount: intake.amount,
          type: type,
          meal: intake.meal,
          dateTime: day,
        ),
      );
    }
    return true;
  }
}

class _HomeRefresh extends Fake implements HomeBloc {
  int reloads = 0;

  @override
  void add(HomeEvent event) => reloads++;
}

class _DiaryRefresh extends Fake implements DiaryBloc {
  @override
  void add(DiaryEvent event) {}
}

class _CalendarRefresh extends Fake implements CalendarDayBloc {
  @override
  void add(CalendarDayEvent event) {}
}

late _YesterdayIntakes _intakes;
late _Copies _copies;
late _HomeRefresh _home;

IntakeEntity _yesterdayFood(
  String id, {
  String unit = 'g',
  double amount = 123.45,
  IntakeTypeEntity type = IntakeTypeEntity.dinner,
  MealEntity? meal,
}) => IntakeEntity(
  id: id,
  unit: unit,
  amount: amount,
  type: type,
  meal:
      meal ??
      MealEntity(
        code: id,
        name: id,
        url: null,
        mealQuantity: null,
        mealUnit: 'g',
        servingQuantity: 30,
        servingUnit: 'g',
        servingSize: '1 slice (30 g)',
        nutriments: MealEntity.empty().nutriments,
        source: MealSourceEntity.custom,
      ),
  dateTime: DateTime(2026, 10, 17, 20),
);

Future<void> _openYesterday(WidgetTester tester) async {
  final entry = find.bySemanticsIdentifier('add-meal-reuse-yesterday');
  await tester.ensureVisible(entry);
  await tester.tap(entry);
  await tester.pumpAndSettle();
}

Future<void> _chooseMeal(
  WidgetTester tester,
  String identifier,
  String label,
) async {
  await tester.tap(find.bySemanticsIdentifier(identifier));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

Future<void> _confirm(WidgetTester tester) async {
  await tester.tap(find.text(l10nEn.dialogOKLabel));
  await tester.pumpAndSettle();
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

Future<void> _register({
  bool imperial = false,
  bool aiHidden = false,
  int offsetHours = 0,
  int offsetMinutes = 0,
  List<IntakeEntity> yesterday = const [],
  List<String> extraMeals = const [],
  List<String> mealOrder = const [],
}) async {
  await getIt.reset();
  if (aiHidden) {
    getIt.registerSingleton<AiCredentialStorage>(
      AiCredentialStorage(_HiddenAiStorage()),
    );
  }
  final config = _FakeGetConfigUsecase(
    imperial: imperial,
    offsetHours: offsetHours,
    offsetMinutes: offsetMinutes,
    extraMeals: extraMeals,
    mealOrder: mealOrder,
  );
  getIt.registerSingleton<GetConfigUsecase>(config);
  _intakes = _YesterdayIntakes(yesterday);
  getIt.registerSingleton<IntakeRepository>(_intakes);
  _copies = _Copies();
  getIt.registerSingleton<MealDetailBloc>(_copies);
  getIt.registerSingleton<HomeBloc>(_home = _HomeRefresh());
  getIt.registerSingleton<DiaryBloc>(_DiaryRefresh());
  getIt.registerSingleton<CalendarDayBloc>(_CalendarRefresh());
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
Widget _app(
  List<RouteSettings> pushed, {
  Locale? locale,
  double textScale = 1,
  DateTime? day,
  AddMealType mealType = AddMealType.breakfastType,
}) => MaterialApp(
  locale: locale,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(
      context,
    ).copyWith(textScaler: TextScaler.linear(textScale)),
    child: child!,
  ),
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
            mealType,
            day ?? DateTime(2026, 10, 18),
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
  setUp(() {
    DayBoundaryCalc.clock = () => DateTime(2026, 10, 18, 12);
  });

  tearDown(() {
    DayBoundaryCalc.clock = DateTime.now;
  });

  testWidgets(
    'yesterday Dinner copies only selected foods to confirmed today Lunch',
    (tester) async {
      final dinner = _yesterdayFood('Dinner food');
      await _register(
        yesterday: [dinner, _yesterdayFood('Not selected', amount: 50)],
      );
      final pushed = <RouteSettings>[];
      await tester.pumpWidget(
        ChangeNotifierProvider<EnergyUnitProvider>(
          create: (_) => EnergyUnitProvider(),
          child: _app(pushed),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsIdentifier('add-meal-method-barcode'));
      await tester.pumpAndSettle();
      final tray = (pushed.single.arguments as ScannerScreenArguments).logTray!;
      final pending = LogTrayItem(
        meal: _yesterdayFood('Pending food').meal,
        unit: 'g',
        amount: 75,
        amountLabel: '75 g',
      );
      tray.add(pending);
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
      await _openYesterday(tester);

      expect(_copies.written, isEmpty);
      expect(
        tester
            .widget<TextButton>(
              find.widgetWithText(TextButton, l10nEn.dialogOKLabel),
            )
            .onPressed,
        isNull,
      );
      await _chooseMeal(tester, 'yesterday-source-meal', l10nEn.dinnerLabel);
      expect(find.text('Dinner food'), findsOneWidget);
      expect(find.textContaining('123.45'), findsOneWidget);
      await tester.tap(find.text('Dinner food'));
      await tester.pump();
      await _confirm(tester);

      expect(_copies.written, isEmpty);
      expect(find.text('Copy to Sunday, October 18, 2026'), findsOneWidget);
      await _chooseMeal(tester, 'copy-destination-meal', l10nEn.lunchLabel);
      expect(_copies.written, isEmpty);
      await _confirm(tester);

      final copied = _copies.written.single;
      expect(copied.type, IntakeTypeEntity.lunch);
      expect(copied.dateTime, DateTime(2026, 10, 18));
      expect(copied.amount, 123.45);
      expect(copied.unit, dinner.unit);
      expect(copied.meal, same(dinner.meal));
      expect(tray.items, [same(pending)]);
      expect(find.text('Pending food'), findsOneWidget);
      expect(
        _intakes.queries.map((q) => q.day),
        everyElement(DateTime(2026, 10, 17)),
      );
    },
  );

  for (final cancelDestination in [false, true]) {
    testWidgets(
      'cancel ${cancelDestination ? 'destination' : 'source'} does not copy foods',
      (tester) async {
        await _register(yesterday: [_yesterdayFood('Dinner food')]);
        await tester.pumpWidget(_app([]));
        await tester.pumpAndSettle();
        await _openYesterday(tester);
        if (cancelDestination) {
          await _chooseMeal(
            tester,
            'yesterday-source-meal',
            l10nEn.dinnerLabel,
          );
          await tester.tap(find.text('Dinner food'));
          await tester.pump();
          await _confirm(tester);
        }
        await tester.tap(find.text(l10nEn.dialogCancelLabel));
        await tester.pumpAndSettle();
        expect(_copies.written, isEmpty);
        expect(find.byType(AlertDialog), findsNothing);
        // Cancellation does not leave the entry or the screen blocked.
        await _openYesterday(tester);
        expect(find.byType(AlertDialog), findsOneWidget);
      },
    );
  }

  testWidgets('empty yesterday is safe and cannot be confirmed', (
    tester,
  ) async {
    await _register();
    await tester.pumpWidget(_app([]));
    await tester.pumpAndSettle();
    await _openYesterday(tester);
    expect(find.text(l10nEn.nothingAddedLabel), findsOneWidget);
    expect(
      tester
          .widget<TextButton>(
            find.widgetWithText(TextButton, l10nEn.dialogOKLabel),
          )
          .onPressed,
      isNull,
    );
    expect(_copies.written, isEmpty);
    await tester.tap(find.text(l10nEn.dialogCancelLabel));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets(
    'all source categories are available and switching clears food selection',
    (tester) async {
      await _register(yesterday: [_yesterdayFood('Dinner food')]);
      await tester.pumpWidget(_app([]));
      await tester.pumpAndSettle();
      await _openYesterday(tester);
      for (final label in [
        l10nEn.breakfastLabel,
        l10nEn.lunchLabel,
        l10nEn.snackLabel,
      ]) {
        await _chooseMeal(tester, 'yesterday-source-meal', label);
        expect(find.text(l10nEn.nothingAddedLabel), findsOneWidget);
      }
      await _chooseMeal(tester, 'yesterday-source-meal', l10nEn.dinnerLabel);
      await tester.tap(find.text('Dinner food'));
      await tester.pump();
      await _chooseMeal(tester, 'yesterday-source-meal', l10nEn.lunchLabel);
      await _chooseMeal(tester, 'yesterday-source-meal', l10nEn.dinnerLabel);
      expect(
        tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
        isFalse,
      );
      expect(_copies.written, isEmpty);
    },
  );

  testWidgets('stored serving amounts are copied without scaling again', (
    tester,
  ) async {
    await _register(
      yesterday: [_yesterdayFood('Two slices', unit: 'serving', amount: 60)],
    );
    await tester.pumpWidget(_app([]));
    await tester.pumpAndSettle();
    await _openYesterday(tester);
    await _chooseMeal(tester, 'yesterday-source-meal', l10nEn.dinnerLabel);
    expect(find.text('60 g'), findsOneWidget);
    await tester.tap(find.text('Two slices'));
    await tester.pump();
    await _confirm(tester);
    await _confirm(tester);
    expect(_copies.written.single.amount, 60);
    expect(_copies.written.single.unit, 'serving');
    // Confirmation uses the logging context, not the source's Dinner.
    expect(_copies.written.single.type, IntakeTypeEntity.breakfast);
  });

  for (final scenario in [
    (
      now: DateTime(2026, 1, 1, 6, 29),
      hours: 6,
      minutes: 30,
      today: DateTime(2025, 12, 31),
      yesterday: DateTime(2025, 12, 30),
    ),
    (
      now: DateTime(2026, 1, 1, 6, 30),
      hours: 6,
      minutes: 30,
      today: DateTime(2026, 1, 1),
      yesterday: DateTime(2025, 12, 31),
    ),
    (
      now: DateTime(2026, 3, 30, 12),
      hours: 4,
      minutes: 0,
      today: DateTime(2026, 3, 30),
      yesterday: DateTime(2026, 3, 29),
    ),
    (
      now: DateTime(2026, 10, 26, 12),
      hours: 4,
      minutes: 0,
      today: DateTime(2026, 10, 26),
      yesterday: DateTime(2026, 10, 25),
    ),
  ]) {
    testWidgets('yesterday uses logical calendar days at ${scenario.now}', (
      tester,
    ) async {
      DayBoundaryCalc.clock = () => scenario.now;
      await _register(
        offsetHours: scenario.hours,
        offsetMinutes: scenario.minutes,
        yesterday: [_yesterdayFood('Dinner food')],
      );
      // Opened from Home, which hands over the moment.
      await tester.pumpWidget(_app([], day: scenario.now));
      await tester.pumpAndSettle();
      await _openYesterday(tester);
      expect(_intakes.queries, hasLength(5));
      expect(
        _intakes.queries.map((q) => q.day),
        everyElement(scenario.yesterday),
      );
      expect(
        _intakes.queries.map((q) => q.hours),
        everyElement(scenario.hours),
      );
      expect(
        _intakes.queries.map((q) => q.minutes),
        everyElement(scenario.minutes),
      );
      await _chooseMeal(tester, 'yesterday-source-meal', l10nEn.dinnerLabel);
      await tester.tap(find.text('Dinner food'));
      await tester.pump();
      await _confirm(tester);
      // A boundary passing while confirming must not silently change the date.
      DayBoundaryCalc.clock = () => DateTime(2027, 1, 1, 12);
      await _confirm(tester);
      // Logged with the moment, as any food added on this screen.
      expect(_copies.written.single.dateTime, scenario.now);
      expect(
        DayBoundaryCalc.logicalDayOfMinutes(
          scenario.now,
          scenario.hours * 60 + scenario.minutes,
        ),
        scenario.today,
      );
    });
  }

  testWidgets(
    'yesterday food selection scrolls with large text on a small screen',
    (tester) async {
      await _register(
        yesterday: List.generate(20, (i) => _yesterdayFood('Food $i')),
      );
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(_app([]));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'add-food');
      await _openYesterday(tester);
      expect(tester.takeException(), isNull, reason: 'source dialog');
      await _chooseMeal(tester, 'yesterday-source-meal', l10nEn.dinnerLabel);
      expect(tester.takeException(), isNull, reason: 'source foods');
      await tester.scrollUntilVisible(
        find.text('Food 19'),
        200,
        scrollable: find.descendant(
          of: find.bySemanticsIdentifier('yesterday-foods-list'),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.tap(find.text('Food 19'));
      await tester.pump();
      await _confirm(tester);
      expect(tester.takeException(), isNull);
      await _confirm(tester);
      expect(_copies.written.single.meal.name, 'Food 19');
    },
  );

  testWidgets('read failure reports an error and allows reopening', (
    tester,
  ) async {
    await _register();
    _intakes.fail = true;
    await tester.pumpWidget(_app([]));
    await tester.pumpAndSettle();
    await _openYesterday(tester);
    expect(find.text(l10nEn.reuseYesterdayLoadFailedLabel), findsOneWidget);
    expect(_copies.written, isEmpty);
    _intakes.fail = false;
    await _openYesterday(tester);
    expect(find.text(l10nEn.nothingAddedLabel), findsOneWidget);
  });

  /// Picks Dinner's [food] and confirms both dialogs.
  Future<void> copyDinner(WidgetTester tester, String food) async {
    await _openYesterday(tester);
    await _chooseMeal(tester, 'yesterday-source-meal', l10nEn.dinnerLabel);
    await tester.tap(find.text(food));
    await tester.pump();
    await _confirm(tester);
    await _confirm(tester);
  }

  testWidgets('a copy that was undone says that nothing was added', (
    tester,
  ) async {
    await _register(yesterday: [_yesterdayFood('Dinner food')]);
    _copies.failure = StateError('write failed');
    await tester.pumpWidget(_app([]));
    await tester.pumpAndSettle();
    await copyDinner(tester, 'Dinner food');

    expect(find.text(l10nEn.infoIntakeNotSavedLabel), findsOneWidget);
    expect(find.text(l10nEn.infoAddedIntakeLabel), findsNothing);
    expect(_home.reloads, 0);

    // The screen takes input again, and a second try copies.
    _copies.failure = null;
    await copyDinner(tester, 'Dinner food');
    expect(_copies.written, hasLength(1));
    expect(_home.reloads, 1);
  });

  testWidgets('a copy that could not be undone says so and is shown', (
    tester,
  ) async {
    await _register(yesterday: [_yesterdayFood('Dinner food')]);
    _copies.failure = CopyNotUndoneException(StateError('write failed'));
    await tester.pumpWidget(_app([]));
    await tester.pumpAndSettle();
    await copyDinner(tester, 'Dinner food');

    expect(find.text(l10nEn.copyToProfileFailedSnackbar), findsOneWidget);
    expect(_home.reloads, 1);
  });

  // The foods belong to the profile whose diary was read.
  for (final atDestination in [false, true]) {
    testWidgets('a profile switch while the '
        '${atDestination ? 'destination' : 'source'} is picked copies '
        'nothing', (tester) async {
      await _register(yesterday: [_yesterdayFood('Dinner food')]);
      await tester.pumpWidget(_app([]));
      await tester.pumpAndSettle();
      await _openYesterday(tester);
      await _chooseMeal(tester, 'yesterday-source-meal', l10nEn.dinnerLabel);
      await tester.tap(find.text('Dinner food'));
      await tester.pump();
      if (!atDestination) await withProfileSwitchLock(() async {});
      await _confirm(tester);
      if (atDestination) await withProfileSwitchLock(() async {});
      await _confirm(tester);

      expect(_copies.written, isEmpty);
      expect(find.text(l10nEn.infoIntakeProfileChangedLabel), findsOneWidget);
      expect(find.text(l10nEn.infoAddedIntakeLabel), findsNothing);
    });
  }

  testWidgets("yesterday's extra meals can be copied, also one taken off the "
      'list, and into an extra meal', (tester) async {
    final brunch = IntakeTypeEntity.extra('Brunch');
    final supper = IntakeTypeEntity.extra('Supper');
    await _register(
      extraMeals: ['Brunch', 'Tea'],
      yesterday: [
        _yesterdayFood('Waffles', type: brunch),
        _yesterdayFood('Soup', type: supper),
      ],
    );
    await tester.pumpWidget(_app([], mealType: AddMealType(brunch)));
    await tester.pumpAndSettle();

    await _openYesterday(tester);
    expect(find.text(l10nEn.nothingAddedLabel), findsNothing);
    await _chooseMeal(tester, 'yesterday-source-meal', 'Supper');
    expect(find.text('Waffles'), findsNothing);
    await tester.tap(find.text('Soup'));
    await tester.pump();
    await _confirm(tester);

    // The meal of the screen is the one offered first.
    expect(
      find.descendant(
        of: find.byType(CopyDialog),
        matching: find.text('Brunch'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.bySemanticsIdentifier('copy-destination-meal'));
    await tester.pumpAndSettle();
    expect(find.text('Supper'), findsNothing, reason: 'not a meal any more');
    await tester.tap(find.text('Tea').last);
    await tester.pumpAndSettle();
    await _confirm(tester);
    expect(_copies.written.single.meal.name, 'Soup');
    expect(_copies.written.single.type, IntakeTypeEntity.extra('Tea'));
  });

  testWidgets('yesterday lists the meals in the order of the user', (
    tester,
  ) async {
    await _register(
      extraMeals: ['Brunch'],
      mealOrder: ['breakfast', 'extra:brunch', 'lunch', 'dinner', 'snack'],
      yesterday: [
        _yesterdayFood('Waffles', type: IntakeTypeEntity.extra('Brunch')),
        // Taken off the list since.
        _yesterdayFood('Soup', type: IntakeTypeEntity.extra('Supper')),
      ],
    );
    await tester.pumpWidget(_app([]));
    await tester.pumpAndSettle();
    List<String> offered(String identifier) => [
      for (final item
          in tester
              .widget<DropdownButton<AddMealType>>(
                find.descendant(
                  of: find.bySemanticsIdentifier(identifier),
                  matching: find.byType(DropdownButton<AddMealType>),
                ),
              )
              .items!)
        item.value!.getIntakeType().key,
    ];
    final order = ['breakfast', 'extra:brunch', 'lunch', 'dinner', 'snack'];

    await _openYesterday(tester);
    expect(offered('yesterday-source-meal'), [...order, 'extra:supper']);
    await _chooseMeal(tester, 'yesterday-source-meal', 'Brunch');
    await tester.tap(find.text('Waffles'));
    await tester.pump();
    await _confirm(tester);
    expect(offered('copy-destination-meal'), order);
  });

  testWidgets('foods without a weight and AI estimates say what they are', (
    tester,
  ) async {
    final base = _yesterdayFood('base').meal;
    final quickAdd = MealEntity(
      code: 'quick',
      name: 'Bakery stop',
      url: null,
      mealQuantity: null,
      mealUnit: 'g',
      servingQuantity: null,
      servingUnit: null,
      servingSize: null,
      nutriments: base.nutriments,
      source: MealSourceEntity.custom,
      fixedTotals: true,
    );
    final estimate = estimatedMeal(
      const ParsedMealItem(query: 'kottu', quantity: 1, unit: null),
      const MealEstimate(kcal: 700, carbs: 80, fat: 25, protein: 30),
    );
    await _register(
      yesterday: [
        _yesterdayFood(
          'quick',
          meal: quickAdd,
          amount: MealEntity.fixedTotalsBasis,
        ),
        _yesterdayFood('kottu', meal: estimate, amount: 100),
      ],
    );
    await tester.pumpWidget(_app([]));
    await tester.pumpAndSettle();
    await _openYesterday(tester);
    await _chooseMeal(tester, 'yesterday-source-meal', l10nEn.dinnerLabel);

    final dialog = find.byType(YesterdayFoodsDialog);
    Finder shown(String text) =>
        find.descendant(of: dialog, matching: find.text(text));
    expect(shown(l10nEn.quickAddCardLabel), findsOneWidget);
    expect(shown(l10nEn.aiEstimateLabel), findsOneWidget);
    expect(shown('1 ${l10nEn.measureUnitServing(1)}'), findsOneWidget);
    expect(
      find.descendant(of: dialog, matching: find.textContaining('100')),
      findsNothing,
    );
  });

  testWidgets('two copies of one entry are picked one by one (#1357)', (
    tester,
  ) async {
    await _register(
      yesterday: [_yesterdayFood('Same'), _yesterdayFood('Same')],
    );
    await tester.pumpWidget(_app([]));
    await tester.pumpAndSettle();
    await _openYesterday(tester);
    await _chooseMeal(tester, 'yesterday-source-meal', l10nEn.dinnerLabel);
    await tester.tap(find.text('Same').first);
    await tester.pump();
    expect(
      tester
          .widgetList<CheckboxListTile>(find.byType(CheckboxListTile))
          .map((tile) => tile.value),
      [true, false],
    );
    await tester.tap(find.text('Same').last);
    await tester.pump();
    await _confirm(tester);
    await _confirm(tester);
    expect(_copies.written, hasLength(2));
  });

  group('Reuse yesterday shows only where the day is today:', () {
    Finder button() => find.bySemanticsIdentifier('add-meal-reuse-yesterday');

    for (final (name, day, hours, shown) in [
      ('the Diary on today', DateTime.utc(2026, 10, 18), 0, true),
      ('the Diary on yesterday', DateTime.utc(2026, 10, 17), 0, false),
      ('the Diary on tomorrow', DateTime.utc(2026, 10, 19), 0, false),
      ('Home just now', DateTime(2026, 10, 18, 2), 0, true),
      ('Home before the day starts', DateTime(2026, 10, 18, 2), 6, true),
      (
        'the Diary on the date, before the day starts',
        DateTime.utc(2026, 10, 18),
        6,
        false,
      ),
      (
        'the Diary on the day still running',
        DateTime.utc(2026, 10, 17),
        6,
        true,
      ),
    ]) {
      testWidgets(name, (tester) async {
        DayBoundaryCalc.clock = () => DateTime(2026, 10, 18, 2);
        await _register(offsetHours: hours);
        await tester.pumpWidget(_app([], day: day));
        await tester.pumpAndSettle();
        expect(button(), shown ? findsOneWidget : findsNothing);
      });
    }

    testWidgets('it follows the day picked on the screen', (tester) async {
      DayBoundaryCalc.clock = () => DateTime(2026, 10, 18, 12);
      await _register();
      await tester.pumpWidget(_app([], day: DateTime(2026, 10, 18, 12)));
      await tester.pumpAndSettle();
      expect(button(), findsOneWidget);

      Future<void> pick(String day) async {
        await tester.tap(find.bySemanticsIdentifier('add-meal-date'));
        await tester.pumpAndSettle();
        final picker = find.byType(DatePickerDialog);
        await tester.tap(find.descendant(of: picker, matching: find.text(day)));
        await tester.tap(
          find.descendant(of: picker, matching: find.text('OK')),
        );
        await tester.pumpAndSettle();
      }

      await pick('17');
      expect(button(), findsNothing);
      await pick('18');
      expect(button(), findsOneWidget);
    });

    testWidgets('it goes when the day has passed since', (tester) async {
      await _register(yesterday: [_yesterdayFood('Dinner food')]);
      await tester.pumpWidget(_app([]));
      await tester.pumpAndSettle();
      DayBoundaryCalc.clock = () => DateTime(2026, 10, 19, 0, 5);
      await _openYesterday(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(button(), findsNothing);
      expect(_copies.written, isEmpty);
    });
  });

  testWidgets('the three entry methods sit under the search field', (
    tester,
  ) async {
    await _register();
    await tester.pumpWidget(_app([]));
    await tester.pumpAndSettle();

    expect(
      find.bySemanticsIdentifier('add-meal-method-barcode'),
      findsOneWidget,
    );
    expect(find.bySemanticsIdentifier('add-meal-method-photo'), findsOneWidget);
    expect(
      find.bySemanticsIdentifier('add-meal-method-describe'),
      findsOneWidget,
    );
    expect(find.text(l10nEn.customMealBarcodeLabel), findsOneWidget);
    expect(
      find.bySemanticsIdentifier('add-meal-reuse-yesterday'),
      findsOneWidget,
    );
    expect(find.text(l10nEn.addMealSnapMealLabel), findsOneWidget);
    // The barcode moved from the field's suffix to its own tile, and the
    // second screen's app-bar icon is gone: both now start from here.
    expect(find.bySemanticsIdentifier('meal-search-barcode'), findsNothing);
    expect(find.bySemanticsIdentifier('add-meal-bulk-add'), findsNothing);
  });

  testWidgets('with the AI features hidden, Snap meal goes and Describe '
      'loses its AI badge (#1518)', (tester) async {
    await _register(aiHidden: true);
    await tester.pumpWidget(_app([]));
    await tester.pumpAndSettle();

    expect(find.bySemanticsIdentifier('add-meal-method-photo'), findsNothing);
    expect(find.text(l10nEn.addMealSnapMealLabel), findsNothing);
    expect(
      find.bySemanticsIdentifier('add-meal-method-barcode'),
      findsOneWidget,
    );
    expect(
      find.bySemanticsIdentifier('add-meal-method-describe'),
      findsOneWidget,
    );
    expect(find.text('AI'), findsNothing);
    expect(find.byIcon(Icons.auto_awesome_rounded), findsNothing);
  });

  testWidgets('Barcode opens the scanner for this meal', (tester) async {
    await _register();
    final pushed = <RouteSettings>[];
    await tester.pumpWidget(_app(pushed));
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsIdentifier('add-meal-method-barcode'));
    await tester.pumpAndSettle();

    expect(pushed.single.name, NavigationOptions.scannerRoute);
    expect(
      (pushed.single.arguments as ScannerScreenArguments).intakeTypeEntity,
      IntakeTypeEntity.breakfast,
    );
  });

  testWidgets('Describe opens a panel, and Find foods takes the text along', (
    tester,
  ) async {
    await _register(imperial: true);
    final pushed = <RouteSettings>[];
    await tester.pumpWidget(_app(pushed));
    await tester.pumpAndSettle();

    expect(find.bySemanticsIdentifier('add-meal-describe-input'), findsNothing);
    await tester.tap(find.bySemanticsIdentifier('add-meal-method-describe'));
    await tester.pumpAndSettle();

    // Nothing to find yet, so nothing to tap.
    final submit = find.descendant(
      of: find.bySemanticsIdentifier('add-meal-describe-submit'),
      matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
    );
    expect(tester.widget<ButtonStyleButton>(submit).onPressed, isNull);

    await tester.enterText(
      find.descendant(
        of: find.bySemanticsIdentifier('add-meal-describe-input'),
        matching: find.byType(TextField),
      ),
      '200g broccoli and 3 eggs',
    );
    await tester.pump();
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(pushed.single.name, NavigationOptions.bulkAddRoute);
    final args = pushed.single.arguments as BulkAddScreenArguments;
    expect(args.initialText, '200g broccoli and 3 eggs');
    expect(args.startWithPhoto, isFalse);
    expect(args.intakeTypeEntity, IntakeTypeEntity.breakfast);
    expect(args.usesImperialUnits, isTrue);
  });

  testWidgets('Snap meal goes to the review screen ready for a photo', (
    tester,
  ) async {
    await _register();
    final pushed = <RouteSettings>[];
    await tester.pumpWidget(_app(pushed));
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsIdentifier('add-meal-method-photo'));
    await tester.pumpAndSettle();

    expect(pushed.single.name, NavigationOptions.bulkAddRoute);
    final args = pushed.single.arguments as BulkAddScreenArguments;
    expect(args.startWithPhoto, isTrue);
    expect(args.initialText, isNull);
  });

  // Portrait and the landscape case #165 was about: the tiles and the open
  // panel scroll inside their own share rather than push the results off.
  for (final size in const [Size(360, 780), Size(780, 360)]) {
    testWidgets('the screen fits with Describe open at $size', (tester) async {
      await _register();
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app([]));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsIdentifier('add-meal-method-describe'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(
        find.bySemanticsIdentifier('add-meal-describe-input'),
        findsOneWidget,
      );
    });
  }

  testWidgets('the new custom food button says what it does', (tester) async {
    await _register();
    await tester.pumpWidget(_app([]));
    await tester.pumpAndSettle();

    expect(find.byTooltip(l10nEn.newCustomMealLabel), findsOneWidget);
  });

  // #641: scanning is how many people log, so the way in is a labelled tile
  // the width of a third of the screen, not an icon inside the search field.
  // Each case also opens the scanner, so a tile that fits but no longer
  // reaches its route still fails.
  for (final (locale, textScale, size) in const [
    (Locale('en'), 1.0, Size(360, 780)),
    (Locale('de'), 1.0, Size(360, 780)),
    (Locale('en'), 1.3, Size(360, 780)),
    (Locale('en'), 1.0, Size(320, 640)),
    (Locale('en'), 1.3, Size(320, 640)),
  ]) {
    testWidgets('the Barcode tile is a labelled 48 dp tap target that opens '
        'the scanner ($locale, text x$textScale, $size)', (tester) async {
      await _register();
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final pushed = <RouteSettings>[];
      await tester.pumpWidget(
        _app(pushed, locale: locale, textScale: textScale),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final tile = _expectLabelledBarcodeTile(tester, locale);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(pushed.single.name, NavigationOptions.scannerRoute);
    });
  }

  // German at 1.3x or on a 320 dp phone overflows the app bar's Quick add
  // label ("Schnelles Tracking"), a separate bug, so the tile row is checked
  // on its own there: 288 dp is a 320 dp screen less the 16 dp margins.
  for (final locale in const [Locale('de'), Locale('es')]) {
    testWidgets('the Barcode tile fits at 288 dp and text x1.3 ($locale)', (
      tester,
    ) async {
      var scans = 0;
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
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
            ).copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child!,
          ),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 288,
                child: AddFoodMethodTiles(
                  onBarcodePressed: () => scans++,
                  onSnapMealPressed: () {},
                  onDescribePressed: () {},
                  describeOpen: false,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final tile = _expectLabelledBarcodeTile(tester, locale);
      await tester.tap(tile);
      expect(scans, 1);
    });
  }
}

/// Checks the Barcode tile is at least 48x48 dp with its icon and its whole
/// label inside it, and returns it.
Finder _expectLabelledBarcodeTile(WidgetTester tester, Locale locale) {
  final tile = find.bySemanticsIdentifier('add-meal-method-barcode');
  final tileRect = tester.getRect(tile);
  expect(tileRect.width, greaterThanOrEqualTo(48));
  expect(tileRect.height, greaterThanOrEqualTo(48));

  final label = find.descendant(
    of: tile,
    matching: find.text(lookupS(locale).customMealBarcodeLabel),
  );
  expect(label, findsOneWidget);
  final labelRect = tester.getRect(label);
  expect(tileRect.contains(labelRect.topLeft), isTrue);
  expect(tileRect.contains(labelRect.bottomRight), isTrue);
  expect(
    tester.renderObject<RenderParagraph>(label).didExceedMaxLines,
    isFalse,
  );
  expect(
    find.descendant(of: tile, matching: find.byType(Icon)),
    findsOneWidget,
  );
  return tile;
}
