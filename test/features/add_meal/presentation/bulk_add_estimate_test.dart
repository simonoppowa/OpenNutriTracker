import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/shown_nutrients.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/core/utils/energy_macros_visibility.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_estimate.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/estimate_missed_meals_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/read_meal_photo_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/read_meal_text_usecase.dart';
import 'package:opennutritracker/features/add_meal/domain/usecase/resolve_parsed_meals_usecase.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/bulk_add_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_toggle_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/food_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/products_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/recent_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/log_tray.dart';
import 'package:opennutritracker/features/add_meal/presentation/screens/bulk_add_screen.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipe_ingredient_recent_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../../../helpers/fake_favourites.dart';
import '../../../helpers/test_l10n.dart';

const _estimate = MealEstimate(kcal: 520, carbs: 60, fat: 20, protein: 25);

/// Nothing stored: the screen's own questions about the key come back no.
class _EmptyStorage extends Fake implements FlutterSecureStorage {
  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => null;
}

/// Reads everything as [items].
class _Reader extends Fake implements ReadMealTextUseCase {
  final List<ParsedMealItem> items;

  _Reader(this.items);

  @override
  Future<MealTextReading> read(String text, {String? localeCode}) async =>
      MealTextReading(
        MealTextParseResult(items: items, errors: const []),
        usedModel: true,
      );
}

const _toast = ParsedMealItem(query: 'toast', quantity: 100, unit: 'g');

/// Has toast and nothing else.
class _Resolver extends Fake implements ResolveParsedMealsUseCase {
  @override
  Future<MealEntity?> fullOffRecord(MealEntity meal) async => null;

  @override
  Future<List<ResolvedMealItem>> resolve(List<ParsedMealItem> items) async => [
    for (final item in items)
      ResolvedMealItem(
        parsed: item,
        candidates: [
          if (item == _toast)
            MealEntity(
              code: 'toast',
              name: 'Toast',
              url: null,
              mealQuantity: null,
              mealUnit: 'g',
              servingQuantity: null,
              servingUnit: null,
              servingSize: null,
              nutriments: MealNutrimentsEntity.empty(),
              source: MealSourceEntity.off,
            ),
        ],
        selectedIndex: 0,
        confidence: 1,
      ),
  ];
}

class _Photo extends Fake implements ReadMealPhotoUseCase {}

class _Estimates extends Fake implements EstimateMissedMealsUseCase {
  final Map<int, MealEstimate> answer;

  _Estimates(this.answer);

  @override
  Future<Map<int, MealEstimate>> estimate(List<ParsedMealItem> foods) async =>
      answer;
}

class _Recent extends Fake implements RecipeIngredientRecentBloc {
  final MealEntity meal;

  _Recent(this.meal);

  @override
  RecentMealState get state => RecentMealLoadedState(recentMeals: [meal]);

  @override
  Stream<RecentMealState> get stream => const Stream.empty();

  @override
  void add(RecentMealEvent event) {}

  @override
  Future<void> close() async {}
}

class _Products extends Fake implements ProductsBloc {
  @override
  ProductsState get state => ProductsInitial();

  @override
  Stream<ProductsState> get stream => const Stream.empty();

  @override
  void add(ProductsEvent event) {}

  @override
  Future<void> close() async {}
}

class _Foods extends Fake implements FoodBloc {
  @override
  FoodState get state => FoodInitial();

  @override
  Stream<FoodState> get stream => const Stream.empty();

  @override
  void add(FoodEvent event) {}

  @override
  Future<void> close() async {}
}

class _Favourites extends Fake implements FavouriteMealBloc {
  @override
  Future<void> close() async {}
}

/// Opens the review screen on one missed food and returns the list its
/// button adds to.
Future<LogTray> _open(
  WidgetTester tester, {
  ParsedMealItem item = const ParsedMealItem(
    query: 'kottu roti',
    quantity: 2,
    unit: null,
  ),
  Map<int, MealEstimate> answer = const {0: _estimate},
  bool withToast = false,
  EnergyUnit energyUnit = EnergyUnit.kcal,
  bool showEnergyAndMacros = true,
  ShownNutrients? nutrients,
  Locale? locale,
  double textScale = 1,
}) async {
  final getIt = GetIt.instance;
  await getIt.reset();
  addTearDown(getIt.reset);
  getIt.registerSingleton(AiCredentialStorage(_EmptyStorage()));
  getIt.registerSingleton<BulkAddBloc>(
    BulkAddBloc(
      _Resolver(),
      _Reader([item, if (withToast) _toast]),
      _Photo(),
      estimateMissedMeals: _Estimates(answer),
    ),
  );
  final tray = LogTray();
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) => EnergyUnitProvider(energyUnit: energyUnit),
        ),
        ChangeNotifierProvider(
          create: (_) => EnergyMacrosVisibilityProvider.of(
            nutrients ?? ShownNutrients.ofSwitch(showEnergyAndMacros),
          ),
        ),
      ],
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: const [
          S.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: S.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        initialRoute: NavigationOptions.mainRoute,
        onGenerateRoute: (settings) => MaterialPageRoute<void>(
          settings: RouteSettings(
            name: settings.name,
            arguments: BulkAddScreenArguments(
              IntakeTypeEntity.breakfast,
              DateTime(2026, 8, 10),
              false,
              initialText: 'kottu roti',
              logTray: tray,
            ),
          ),
          builder: (_) => settings.name == '/bulk'
              ? const BulkAddScreen()
              : const Scaffold(body: SizedBox()),
        ),
      ),
    ),
  );
  tester.state<NavigatorState>(find.byType(Navigator)).pushNamed('/bulk');
  await tester.pumpAndSettle();
  return tray;
}

Finder _button(String identifier) => find.descendant(
  of: find.bySemanticsIdentifier(identifier),
  matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
);

/// A button of the one row on screen, found by its words: the list is what
/// carries an identifier, not its rows.
Finder _rowButton(String label) => find.descendant(
  of: find.bySemanticsIdentifier('bulk-add-row-list'),
  matching: find.ancestor(
    of: find.text(label),
    matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
  ),
);

Finder _submit() => _button('bulk-add-submit');

bool _enabled(WidgetTester tester, Finder button) =>
    tester.widget<ButtonStyleButton>(button).enabled;

void main() {
  testWidgets('an estimate is marked, and waits to be accepted', (
    tester,
  ) async {
    final tray = await _open(tester);

    expect(find.text(l10nEn.bulkAddNoMatchLabel), findsOneWidget);
    expect(find.text(l10nEn.aiEstimateLabel), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp(l10nEn.aiEstimateLabel)),
      findsWidgets,
      reason: 'a screen reader has to hear the mark too',
    );
    expect(find.text('2 servings · 520 kcal'), findsOneWidget);
    expect(_enabled(tester, _submit()), isFalse);

    await tester.tap(_rowButton(l10nEn.aiEstimateUseLabel));
    await tester.pumpAndSettle();
    // Still marked, as the food of the row now.
    expect(find.text(l10nEn.aiEstimateLabel), findsOneWidget);
    expect(find.text(l10nEn.bulkAddNoMatchLabel), findsNothing);
    expect(find.text('520 kcal'), findsWidgets);
    // Nobody weighed it, so no weight is shown.
    expect(find.textContaining('≈'), findsNothing);

    await tester.tap(_submit());
    await tester.pumpAndSettle();
    final logged = tray.items.single;
    expect(logged.meal.source, MealSourceEntity.aiEstimate);
    expect(logged.unit, 'serving');
    expect(logged.kcal, closeTo(520, .01));
  });

  testWidgets('with calories and macros hidden it names only the amount and '
      'the protein, and can still be accepted (#1312)', (tester) async {
    final tray = await _open(tester, showEnergyAndMacros: false);
    void expectHidden() {
      expect(find.textContaining('520'), findsNothing);
      expect(find.textContaining(l10nEn.kcalLabel), findsNothing);
      expect(
        find.textContaining('${l10nEn.carbsLabelShort.toUpperCase()} 60'),
        findsNothing,
      );
      expect(
        find.textContaining('${l10nEn.fatLabelShort.toUpperCase()} 20'),
        findsNothing,
      );
    }

    expect(find.text(l10nEn.aiEstimateLabel), findsOneWidget);
    expect(find.text('2 servings'), findsOneWidget);
    expect(
      find.text('${l10nEn.proteinLabelShort.toUpperCase()} 25'),
      findsOneWidget,
    );
    expectHidden();

    await tester.tap(_rowButton(l10nEn.aiEstimateUseLabel));
    await tester.pumpAndSettle();
    expectHidden();
    await tester.tap(_submit());
    await tester.pumpAndSettle();
    expect(tray.items.single.kcal, closeTo(520, .01));
  });

  testWidgets('an estimate names only what is shown, and no empty line '
      '(#1312)', (tester) async {
    await _open(
      tester,
      nutrients: const ShownNutrients(carbs: false, fat: false, protein: false),
    );
    expect(find.textContaining('520'), findsWidgets);
    for (final short in [
      l10nEn.proteinLabelShort,
      l10nEn.carbsLabelShort,
      l10nEn.fatLabelShort,
    ]) {
      expect(
        find.textContaining(RegExp('\\b${short.toUpperCase()} \\d')),
        findsNothing,
      );
    }
    expect(find.text(''), findsNothing);
  });

  testWidgets('a row without an estimate offers none', (tester) async {
    await _open(tester, answer: const {});
    expect(find.text(l10nEn.bulkAddNoMatchLabel), findsOneWidget);
    expect(find.text(l10nEn.aiEstimateLabel), findsNothing);
    expect(find.text(l10nEn.aiEstimatePendingLabel), findsNothing);
    expect(_rowButton(l10nEn.aiEstimateUseLabel), findsNothing);
    expect(_enabled(tester, _submit()), isFalse);
  });

  testWidgets('skipping hides the offer and logs nothing', (tester) async {
    await _open(tester);
    await tester.tap(find.text(l10nEn.bulkAddSkipLabel));
    await tester.pumpAndSettle();
    expect(_rowButton(l10nEn.aiEstimateUseLabel), findsNothing);
    expect(_enabled(tester, _submit()), isFalse);
  });

  testWidgets('edited numbers are what gets logged, still marked', (
    tester,
  ) async {
    final tray = await _open(tester);
    await tester.tap(_rowButton(l10nEn.aiEstimateEditLabel));
    await tester.pumpAndSettle();

    Finder field(String name) => find.descendant(
      of: find.bySemanticsIdentifier('edit-estimate-$name'),
      matching: find.byType(TextField),
    );
    // An empty field is not a 0, and no energy is not an estimate.
    for (final (name, bad, good) in [
      ('fat', '', '30,5'),
      ('energy', '0', '700'),
      ('carbs', '20000', '61'),
    ]) {
      await tester.enterText(field(name), bad);
      await tester.pump();
      expect(_enabled(tester, _button('edit-estimate-use')), isFalse);
      await tester.enterText(field(name), good);
      await tester.pump();
    }
    await tester.tap(_button('edit-estimate-use'));
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.aiEstimateLabel), findsOneWidget);

    await tester.tap(_submit());
    await tester.pumpAndSettle();
    final logged = tray.items.single;
    expect(logged.meal.source, MealSourceEntity.aiEstimate);
    expect(logged.kcal, closeTo(700, .01));
    expect(logged.meal.nutriments.fat100! * logged.amount / 100, 30.5);
  });

  testWidgets('cancelling the edit accepts nothing', (tester) async {
    await _open(tester);
    await tester.tap(_rowButton(l10nEn.aiEstimateEditLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nEn.dialogCancelLabel));
    await tester.pumpAndSettle();
    expect(_enabled(tester, _submit()), isFalse);
  });

  testWidgets('a food the user searches for takes its place, unmarked', (
    tester,
  ) async {
    final tray = await _open(
      tester,
      item: const ParsedMealItem(query: 'stew', quantity: 300, unit: 'g'),
    );
    final favourites = FakeFavourites();
    addTearDown(favourites.dispose);
    GetIt.instance
      ..registerSingleton<RecipeIngredientRecentBloc>(
        _Recent(
          MealEntity(
            code: 'db',
            name: 'Lentil soup',
            url: null,
            mealQuantity: null,
            mealUnit: 'g',
            servingQuantity: null,
            servingUnit: null,
            servingSize: null,
            nutriments: const MealNutrimentsEntity(
              energyKcal100: 60,
              carbohydrates100: 8,
              fat100: 1,
              proteins100: 4,
              sugars100: null,
              saturatedFat100: null,
              fiber100: null,
            ),
            source: MealSourceEntity.fdc,
          ),
        ),
      )
      ..registerSingleton<ProductsBloc>(_Products())
      ..registerSingleton<FoodBloc>(_Foods())
      ..registerSingleton<FavouriteMealBloc>(_Favourites())
      ..registerFactory<FavouriteToggleBloc>(
        () => FavouriteToggleBloc(favourites.get, favourites.toggle),
      );

    // Backing out of the search changes nothing.
    await tester.tap(_rowButton(l10nEn.searchLabel));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.aiEstimateLabel), findsOneWidget);

    await tester.tap(_rowButton(l10nEn.searchLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nEn.recentlyAddedLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Lentil soup', findRichText: true));
    await tester.pumpAndSettle();
    expect(find.text('Lentil soup'), findsOneWidget);
    expect(find.text(l10nEn.aiEstimateLabel), findsNothing);

    // The wrong one: undo brings the offer back, and it can be done again.
    await tester.tap(_rowButton(l10nEn.bulkAddUndoReplaceLabel));
    await tester.pumpAndSettle();
    expect(find.text('Lentil soup'), findsNothing);
    expect(find.text(l10nEn.aiEstimateLabel), findsOneWidget);
    expect(_rowButton(l10nEn.bulkAddUndoReplaceLabel), findsNothing);
    await tester.tap(_rowButton(l10nEn.searchLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10nEn.recentlyAddedLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Lentil soup', findRichText: true));
    await tester.pumpAndSettle();
    expect(find.text('Lentil soup'), findsOneWidget);
    expect(_rowButton(l10nEn.aiEstimateUseLabel), findsNothing);

    await tester.tap(_submit());
    await tester.pumpAndSettle();
    expect(tray.items.single.meal.source, MealSourceEntity.fdc);
    expect(tray.items.single.amount, 300);
  });

  testWidgets('in kJ, energy left alone does not drift', (tester) async {
    final tray = await _open(tester, energyUnit: EnergyUnit.kJ);
    await tester.tap(_rowButton(l10nEn.aiEstimateEditLabel));
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.quickAddEnergyLabelKj), findsOneWidget);
    await tester.tap(_button('edit-estimate-use'));
    await tester.pumpAndSettle();
    await tester.tap(_submit());
    await tester.pumpAndSettle();
    expect(tray.items.single.kcal, closeTo(520, 1e-9));
  });

  testWidgets('in Wh, energy left alone does not drift', (tester) async {
    final tray = await _open(tester, energyUnit: EnergyUnit.wh);
    await tester.tap(_rowButton(l10nEn.aiEstimateEditLabel));
    await tester.pumpAndSettle();
    expect(find.text(l10nEn.quickAddEnergyLabelWh), findsOneWidget);
    // 520 kcal is 604.4 Wh.
    expect(find.text('604'), findsOneWidget);
    await tester.tap(_button('edit-estimate-use'));
    await tester.pumpAndSettle();
    await tester.tap(_submit());
    await tester.pumpAndSettle();
    expect(tray.items.single.kcal, closeTo(520, 1e-9));
  });

  testWidgets('in Wh, typed energy is stored in kcal', (tester) async {
    final tray = await _open(tester, energyUnit: EnergyUnit.wh);
    await tester.tap(_rowButton(l10nEn.aiEstimateEditLabel));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '604'), '500');
    await tester.pumpAndSettle();
    await tester.tap(_button('edit-estimate-use'));
    await tester.pumpAndSettle();
    await tester.tap(_submit());
    await tester.pumpAndSettle();
    expect(tray.items.single.kcal, closeTo(1800 / 4.184, 1e-9));
  });

  testWidgets('in kJ, the largest estimate can be used', (tester) async {
    final tray = await _open(
      tester,
      energyUnit: EnergyUnit.kJ,
      answer: const {
        0: MealEstimate(kcal: 5000, carbs: 500, fat: 200, protein: 300),
      },
    );
    await tester.tap(_rowButton(l10nEn.aiEstimateEditLabel));
    await tester.pumpAndSettle();
    await tester.tap(_button('edit-estimate-use'));
    await tester.pumpAndSettle();
    await tester.tap(_submit());
    await tester.pumpAndSettle();
    expect(tray.items.single.kcal, closeTo(5000, 1e-9));
  });

  testWidgets('fits a narrow phone at large text in German', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _open(
      tester,
      locale: const Locale('de'),
      textScale: 2,
      // With nothing to add, the submit bar overflows at this size by itself.
      withToast: true,
      item: const ParsedMealItem(
        query: 'hausgemachter Linseneintopf mit Räucherwurst',
        quantity: 300,
        unit: 'g',
      ),
    );
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(_rowButton(l10nEn.aiEstimateEditLabel));
    await tester.pumpAndSettle();
    await tester.tap(_rowButton(l10nEn.aiEstimateEditLabel));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
