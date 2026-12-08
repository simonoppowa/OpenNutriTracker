import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:provider/provider.dart';
import 'package:opennutritracker/core/domain/entity/app_theme_entity.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/presentation/adaptive/device_layout.dart';
import 'package:opennutritracker/core/presentation/adaptive/vertical_bar.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/search_products_usecase.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_screen.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/add_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_toggle_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/food_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/products_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/recent_meal_bloc.dart';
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
  @override
  Future<ConfigEntity> getConfig() async =>
      ConfigEntity(true, true, false, AppThemeEntity.system);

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

final getIt = GetIt.instance;
FakeFavourites? _favourites;

Future<void> _register() async {
  await getIt.reset();
  final config = _FakeGetConfigUsecase();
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

// iPhone Duo open like a book, as the Xcode 27.2 simulator reports it: the
// strip on the right, 84 pt wide, so the page is 867 pt wide; the fold
// (with UIKit's touch margins) from x 455.5 to 495.5.
const _book = DeviceLayout(
  verticalBarSide: VerticalBarSide.right,
  folds: [DeviceFold(bounds: Rect.fromLTWH(455.5, 0, 40, 669), active: false)],
  occlusions: [Rect.fromLTWH(867, 0, 84, 124)],
);
const _foldLeft = 455.5;
const _foldRight = 495.5;
const _pageWidth = 867.0;

void _bookWindow(WidgetTester tester) {
  tester.view.physicalSize = const Size(951, 669);
  tester.view.devicePixelRatio = 1;
  tester.view.padding = const FakeViewPadding(right: 84, bottom: 34);
  tester.view.viewPadding = const FakeViewPadding(right: 84, bottom: 34);
  addTearDown(tester.view.reset);
}

// Opened in portrait: no strip, no fold, horizontal bars.
void _portraitWindow(WidgetTester tester) {
  tester.view.physicalSize = const Size(669, 951);
  tester.view.devicePixelRatio = 1;
  tester.view.padding = const FakeViewPadding(top: 82, bottom: 34);
  tester.view.viewPadding = const FakeViewPadding(top: 82, bottom: 34);
  addTearDown(tester.view.reset);
}

/// The app as main.dart builds it on iOS, with the add-food screen pushed
/// over a stub home so it has a Back button.
Future<void> _pumpAddMeal(
  WidgetTester tester,
  ValueNotifier<DeviceLayout> layout,
) async {
  final observer = VerticalBarRoutes();
  addTearDown(observer.dispose);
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
        navigatorObservers: [observer],
        builder: (context, child) => DeviceLayoutScope(
          layout: layout,
          child: VerticalBarHost(routes: observer, child: child!),
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  settings: RouteSettings(
                    arguments: AddMealScreenArguments(
                      AddMealType.breakfastType,
                      DateTime(2026, 10, 18),
                    ),
                  ),
                  builder: (_) => const AddMealScreen(),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

bool _inStrip(WidgetTester tester, Finder finder) =>
    tester.getRect(finder).left >= _pageWidth;

bool _leading(WidgetTester tester, Finder finder) =>
    tester.getRect(finder).right <= _foldLeft;

bool _trailing(WidgetTester tester, Finder finder) {
  final rect = tester.getRect(finder);
  return rect.left >= _foldRight && rect.right <= _pageWidth;
}

void main() {
  testWidgets('beside the strip, Back and both actions move into it', (
    tester,
  ) async {
    await _register();
    _bookWindow(tester);
    final layout = ValueNotifier(_book);
    addTearDown(layout.dispose);
    await _pumpAddMeal(tester, layout);

    final back = find.byType(BackButton);
    final quickAdd = find.byTooltip(l10nEn.quickAddCardLabel);
    final customAdd = find.byTooltip(l10nEn.noResultsCreateCustomFood);
    for (final button in [back, quickAdd, customAdd]) {
      expect(button, findsOneWidget);
      expect(_inStrip(tester, button), isTrue);
    }
    // HIG order: Back first, then the actions as the bar had them.
    final tops = [
      for (final button in [back, quickAdd, customAdd])
        tester.getRect(button).top,
    ];
    expect(tops, orderedEquals([...tops]..sort()));
    // The text button gives way to its symbol; its identifier goes with it.
    expect(
      find.widgetWithText(TextButton, l10nEn.quickAddCardLabel),
      findsNothing,
    );
    expect(find.bySemanticsIdentifier('add-meal-quick-add'), findsOneWidget);
    expect(find.bySemanticsIdentifier('add-meal-custom-add'), findsOneWidget);
  });

  testWidgets('open like a book, entry block leading and results trailing, '
      'clear of the fold', (tester) async {
    await _register();
    _bookWindow(tester);
    final layout = ValueNotifier(_book);
    addTearDown(layout.dispose);
    await _pumpAddMeal(tester, layout);

    expect(
      _leading(tester, find.bySemanticsIdentifier('meal-search-field')),
      isTrue,
    );
    expect(
      _leading(tester, find.bySemanticsIdentifier('add-meal-method-barcode')),
      isTrue,
    );
    expect(
      _leading(tester, find.bySemanticsIdentifier('add-meal-method-describe')),
      isTrue,
    );
    // The chips filter the results, so they stay above them.
    expect(
      _trailing(
        tester,
        find.widgetWithText(ChoiceChip, l10nEn.recentlyAddedLabel),
      ),
      isTrue,
    );
    expect(
      _trailing(tester, find.text(l10nEn.noMealsRecentlyAddedLabel)),
      isTrue,
    );

    // Nothing readable or tappable on the fold, below the app bar.
    final appBarBottom = tester.getRect(find.byType(AppBar)).bottom;
    for (final finder in [
      find.byType(Text),
      find.byType(Icon),
      find.byType(EditableText),
    ]) {
      for (final element in finder.evaluate()) {
        final box = element.renderObject! as RenderBox;
        if (!box.hasSize || !box.attached) continue;
        final rect = box.localToGlobal(Offset.zero) & box.size;
        if (rect.bottom <= appBarBottom || rect.isEmpty) continue;
        expect(
          rect.right <= _foldLeft || rect.left >= _foldRight,
          isTrue,
          reason: '${element.widget} at $rect crosses the fold',
        );
      }
    }
  });

  testWidgets('what is typed survives the device opening into the book pose', (
    tester,
  ) async {
    await _register();
    _portraitWindow(tester);
    final layout = ValueNotifier(DeviceLayout.compact);
    addTearDown(layout.dispose);
    await _pumpAddMeal(tester, layout);

    // Portrait: the phone layout, actions in the horizontal bar.
    expect(
      find.widgetWithText(TextButton, l10nEn.quickAddCardLabel),
      findsOneWidget,
    );
    await tester.tap(find.bySemanticsIdentifier('add-meal-method-describe'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.bySemanticsIdentifier('meal-search-field'),
      'oat',
    );
    await tester.enterText(
      find.descendant(
        of: find.bySemanticsIdentifier('add-meal-describe-input'),
        matching: find.byType(EditableText),
      ),
      'two eggs',
    );
    await tester.pumpAndSettle();

    _bookWindow(tester);
    layout.value = _book;
    await tester.pumpAndSettle();

    expect(
      _leading(tester, find.bySemanticsIdentifier('meal-search-field')),
      isTrue,
    );
    expect(find.text('oat'), findsOneWidget);
    expect(find.text('two eggs'), findsOneWidget);
  });

  testWidgets('open like a book with the keyboard up, the log button stays '
      'under the "To log" list, clear of it and of the keyboard', (
    tester,
  ) async {
    await _register();
    _bookWindow(tester);
    final layout = ValueNotifier(_book);
    addTearDown(layout.dispose);
    await _pumpAddMeal(tester, layout);

    // Put one entry on the list through Quick add, from the strip.
    await tester.tap(find.byTooltip(l10nEn.quickAddCardLabel));
    await tester.pumpAndSettle();
    Finder field(String id) => find.descendant(
      of: find.bySemanticsIdentifier(id),
      matching: find.byType(TextField),
    );
    await tester.enterText(field('quick-add-title'), 'Stew');
    await tester.enterText(field('quick-add-energy'), '420');
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsIdentifier('quick-add-add-to-list'));
    await tester.pumpAndSettle();

    final logButton = find.bySemanticsIdentifier('add-meal-tray-log');
    expect(logButton, findsOneWidget);
    expect(_leading(tester, logButton), isTrue);
    expect(_leading(tester, find.text('Stew')), isTrue);

    // The keyboard comes up.
    const keyboard = 300.0;
    tester.view.viewInsets = const FakeViewPadding(bottom: keyboard);
    tester.view.padding = const FakeViewPadding(right: 84);
    await tester.pumpAndSettle();

    expect(logButton, findsOneWidget);
    final button = tester.getRect(logButton);
    expect(_leading(tester, logButton), isTrue);
    expect(button.bottom, lessThanOrEqualTo(669 - keyboard));
    // The list scrolls clear of the button rather than under it.
    await tester.ensureVisible(find.text('Stew'));
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.text('Stew')).bottom,
      lessThanOrEqualTo(tester.getRect(logButton).top),
    );
  });
}
