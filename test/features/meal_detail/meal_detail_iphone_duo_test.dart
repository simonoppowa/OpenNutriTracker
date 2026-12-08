import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/presentation/adaptive/device_layout.dart';
import 'package:opennutritracker/core/presentation/adaptive/vertical_bar.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_toggle_bloc.dart';
import 'package:opennutritracker/features/meal_detail/meal_detail_screen.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/daily_kcal_overview.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_detail_bottom_sheet.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_detail_macro_nutrients.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_detail_nutriments_table.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_title_expanded.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../helpers/fake_favourites.dart';
import '../../helpers/test_l10n.dart';

// iPhone Duo as the Xcode 27.2 simulator reports it. Held like a book: the
// strip on the right of a 951 pt window, its fold 40 pt wide including
// UIKit's touch margins, so the page is 867 pt with columns 455.5 | 371.5.
const _fold = Rect.fromLTWH(455.5, 0, 40, 669);
const _book = DeviceLayout(
  verticalBarSide: VerticalBarSide.right,
  folds: [DeviceFold(bounds: _fold, active: false)],
  occlusions: [Rect.fromLTWH(867, 0, 84, 124)],
);
const _stripLeft = 867.0;

void _bookWindow(WidgetTester tester) {
  tester.view.physicalSize = const Size(951, 669);
  tester.view.padding = const FakeViewPadding(right: 84, bottom: 34);
  tester.view.viewPadding = const FakeViewPadding(right: 84, bottom: 34);
}

/// Open in portrait: the phone layout, no strip and no split.
void _portraitWindow(WidgetTester tester) {
  tester.view.physicalSize = const Size(669, 951);
  tester.view.padding = const FakeViewPadding(top: 82, bottom: 34);
  tester.view.viewPadding = const FakeViewPadding(top: 82, bottom: 34);
}

// Single-digit macros, so their row fits the 371.5 pt column in the test
// font's square glyphs, as it fits a phone that narrow in a real font.
const _nutriments = MealNutrimentsEntity(
  energyKcal100: 100,
  carbohydrates100: 9,
  fat100: 5,
  proteins100: 5,
  sugars100: 2,
  saturatedFat100: 1,
  fiber100: 1,
);

const _meal = MealEntity(
  code: 'duo-test',
  name: 'Test product',
  url: null,
  mealQuantity: null,
  mealUnit: 'g',
  servingQuantity: null,
  servingUnit: 'g',
  servingSize: null,
  nutriments: _nutriments,
  source: MealSourceEntity.custom,
);

Finder _byIdentifier(String id) => find.byWidgetPredicate(
  (w) => w is Semantics && w.properties.identifier == id,
);

void main() {
  final getIt = GetIt.instance;

  setUp(() {
    getIt.registerLazySingleton<MealDetailBloc>(
      () => MealDetailBloc(
        _UnusedAddIntakeUsecase(),
        _UnusedAddTrackedDayUsecase(),
        _UnusedGetKcalGoalUsecase(),
        _UnusedGetMacroGoalUsecase(),
        _FakeGetTrackedDayUsecase(),
        _UnusedProductsRepository(),
        _UnusedRemoteSearchCacheDataSource(),
      ),
    );
    getIt.registerLazySingleton<GetConfigUsecase>(_FakeGetConfigUsecase.new);
    getIt.registerLazySingleton<CacheManager>(_FakeCacheManager.new);
    final favourites = FakeFavourites();
    getIt.registerFactory<FavouriteToggleBloc>(
      () => FavouriteToggleBloc(favourites.get, favourites.toggle),
    );
  });

  tearDown(() => getIt.reset());

  /// Pumps the app as main.dart builds it on iOS, opens the meal's detail
  /// over a home route (so it has a Back button), and returns the layout so
  /// the test can turn the device.
  Future<ValueNotifier<DeviceLayout>> pumpDetail(
    WidgetTester tester, {
    required DeviceLayout layout,
    TextDirection direction = TextDirection.ltr,
  }) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final notifier = ValueNotifier(layout);
    addTearDown(notifier.dispose);
    final observer = VerticalBarRoutes();
    addTearDown(observer.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider<EnergyUnitProvider>(
        create: (_) => EnergyUnitProvider(),
        child: MaterialApp(
          // iOS, where AppBar centres a title with fewer than two actions.
          theme: ThemeData(platform: TargetPlatform.iOS),
          localizationsDelegates: const [S.delegate],
          supportedLocales: S.supportedLocales,
          navigatorObservers: [observer],
          builder: (context, child) => Directionality(
            textDirection: direction,
            child: DeviceLayoutScope(
              layout: notifier,
              child: VerticalBarHost(routes: observer, child: child!),
            ),
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).pushNamed(
                  NavigationOptions.mealDetailRoute,
                  arguments: MealDetailScreenArguments(
                    _meal,
                    IntakeTypeEntity.breakfast,
                    DateTime(2026, 12, 8),
                    false,
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
          onGenerateRoute: (settings) => MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => settings.name == NavigationOptions.mealDetailRoute
                ? const MealDetailScreen()
                : Scaffold(body: Text('route ${settings.name}')),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return notifier;
  }

  bool inStrip(WidgetTester tester, Finder finder) =>
      tester.getRect(finder).left >= _stripLeft;

  /// Expects no text, tap target or text field on the page to reach into
  /// the fold band, the app bar's included.
  void expectClearOfFold(WidgetTester tester) {
    final checked = find.descendant(
      of: find.byType(MealDetailScreen),
      matching: find.byWidgetPredicate(
        (w) => w is RichText || w is InkWell || w is EditableText,
      ),
    );
    expect(checked, findsWidgets);
    for (final element in checked.evaluate()) {
      final box = element.renderObject! as RenderBox;
      // Through the full transform: a floating label is scaled down.
      final rect = MatrixUtils.transformRect(
        box.getTransformTo(null),
        Offset.zero & box.size,
      );
      expect(
        rect.right <= _fold.left || rect.left >= _fold.right,
        isTrue,
        reason: '${element.widget.runtimeType} at $rect reaches into the fold',
      );
    }
  }

  testWidgets('beside the strip, Back, favourite and edit move into it', (
    tester,
  ) async {
    _bookWindow(tester);
    await pumpDetail(tester, layout: _book);

    expect(inStrip(tester, find.byType(BackButton)), isTrue);
    final favourite = find.byTooltip(l10nEn.favouriteAddTooltip);
    final edit = find.byTooltip(l10nEn.editMealLabel);
    expect(inStrip(tester, favourite), isTrue);
    expect(inStrip(tester, edit), isTrue);
    // In the HIG's order, top first.
    expect(
      tester.getCenter(find.byType(BackButton)).dy,
      lessThan(tester.getCenter(favourite).dy),
    );
    expect(tester.getCenter(favourite).dy, lessThan(tester.getCenter(edit).dy));
    // Each identifier once, on the strip's button.
    expect(_byIdentifier('meal-detail-favourite'), findsOneWidget);
    expect(_byIdentifier('meal-detail-edit'), findsOneWidget);
    expect(inStrip(tester, _byIdentifier('meal-detail-edit')), isTrue);

    await tester.tap(edit);
    await tester.pumpAndSettle();
    expect(find.text('route ${NavigationOptions.editMealRoute}'), findsOne);
  });

  testWidgets('held like a book, the body splits along the fold', (
    tester,
  ) async {
    _bookWindow(tester);
    await pumpDetail(tester, layout: _book);

    // Leading: the header, the day's total, the energy and macros.
    for (final finder in [
      find.byType(MealTitleExpanded),
      find.byType(DailyKcalOverview),
      find.byType(MealDetailMacroNutrients).last,
    ]) {
      expect(tester.getRect(finder).right, lessThanOrEqualTo(_fold.left));
    }
    // Trailing: the nutrient table, and the sheet that changes the amount.
    for (final finder in [
      find.byType(MealDetailNutrimentsTable),
      find.byType(MealDetailBottomSheet),
    ]) {
      final rect = tester.getRect(finder);
      expect(rect.left, greaterThanOrEqualTo(_fold.right));
      expect(rect.right, lessThanOrEqualTo(_stripLeft));
    }
    // The app bar still spans the page.
    expect(tester.getRect(find.byType(AppBar)).width, _stripLeft);
    expectClearOfFold(tester);

    // Collapsed, the toolbar title shows, still short of the fold.
    await tester.drag(
      find.byType(MealDetailMacroNutrients).first,
      const Offset(0, -300),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.text('Test product').hitTestable()).right,
      lessThanOrEqualTo(_fold.left),
    );
    expectClearOfFold(tester);
  });

  testWidgets('right to left, the leading column is on the right', (
    tester,
  ) async {
    _bookWindow(tester);
    await pumpDetail(tester, layout: _book, direction: TextDirection.rtl);

    expect(
      tester.getRect(find.byType(MealDetailMacroNutrients).last).left,
      greaterThanOrEqualTo(_fold.right),
    );
    for (final finder in [
      find.byType(MealDetailNutrimentsTable),
      find.byType(MealDetailBottomSheet),
    ]) {
      expect(tester.getRect(finder).right, lessThanOrEqualTo(_fold.left));
    }
    expectClearOfFold(tester);
  });

  testWidgets('a typed amount survives opening and turning the device', (
    tester,
  ) async {
    _portraitWindow(tester);
    final layout = await pumpDetail(tester, layout: DeviceLayout.compact);
    // The phone layout: the sheet centred across the page (Material caps it
    // at 640 pt), Back in the bar.
    expect(
      tester.getRect(find.byType(MealDetailBottomSheet)).center.dx,
      669 / 2,
    );
    expect(find.byType(BackButton), findsOneWidget);
    expect(inStrip(tester, find.byType(BackButton)), isFalse);

    final quantity = find.descendant(
      of: find.byType(MealDetailBottomSheet),
      matching: find.byType(EditableText),
    );
    await tester.enterText(quantity, '250');
    await tester.pumpAndSettle();
    final sheetState = tester.state(find.byType(MealDetailBottomSheet));
    bool focused() => tester.widget<EditableText>(quantity).focusNode.hasFocus;
    expect(focused(), isTrue);

    _bookWindow(tester);
    layout.value = _book;
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.byType(MealDetailBottomSheet)).left,
      greaterThanOrEqualTo(_fold.right),
    );
    expect(tester.widget<EditableText>(quantity).controller.text, '250');
    expect(find.byType(MealDetailBottomSheet), findsOneWidget);
    // The same sheet, moved: it keeps its State and the field its focus.
    expect(tester.state(find.byType(MealDetailBottomSheet)), sheetState);
    expect(focused(), isTrue);

    _portraitWindow(tester);
    layout.value = DeviceLayout.compact;
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.byType(MealDetailBottomSheet)).center.dx,
      669 / 2,
    );
    expect(tester.widget<EditableText>(quantity).controller.text, '250');
    expect(find.byType(MealDetailBottomSheet), findsOneWidget);
  });

  testWidgets('turning keeps the scroll position and the collapsed title', (
    tester,
  ) async {
    _portraitWindow(tester);
    final layout = await pumpDetail(tester, layout: DeviceLayout.compact);
    final scrollable = find
        .descendant(
          of: find.byType(MealDetailScreen),
          matching: find.byType(Scrollable),
        )
        .first;
    ScrollPosition position() =>
        tester.state<ScrollableState>(scrollable).position;
    position().jumpTo(300);
    await tester.pumpAndSettle();
    final title = find.text('Test product').hitTestable();
    expect(title, findsOneWidget);

    _bookWindow(tester);
    layout.value = _book;
    await tester.pumpAndSettle();
    expect(position().pixels, 300);
    // Still collapsed, so the toolbar title is still the one showing.
    expect(title, findsOneWidget);
    expect(tester.getRect(find.byType(AppBar)).height, lessThan(200));

    _portraitWindow(tester);
    layout.value = DeviceLayout.compact;
    await tester.pumpAndSettle();
    expect(position().pixels, 300);
    expect(title, findsOneWidget);
  });
}

/// Throws on any call the test doesn't expect.
mixin _Unexpected {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

class _UnusedAddIntakeUsecase with _Unexpected implements AddIntakeUsecase {}

class _UnusedAddTrackedDayUsecase
    with _Unexpected
    implements AddTrackedDayUsecase {}

class _UnusedGetKcalGoalUsecase
    with _Unexpected
    implements GetKcalGoalUsecase {}

class _UnusedGetMacroGoalUsecase
    with _Unexpected
    implements GetMacroGoalUsecase {}

class _UnusedProductsRepository
    with _Unexpected
    implements ProductsRepository {}

class _UnusedRemoteSearchCacheDataSource
    with _Unexpected
    implements RemoteSearchCacheDataSource {}

class _FakeGetConfigUsecase with _Unexpected implements GetConfigUsecase {
  @override
  Future<ConfigEntity> getConfig() async =>
      const ConfigEntity(true, true, false, AppThemeEntity.system);
}

class _FakeGetTrackedDayUsecase
    with _Unexpected
    implements GetTrackedDayUsecase {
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

class _FakeCacheManager with _Unexpected implements CacheManager {
  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) => const Stream<FileResponse>.empty();
}
