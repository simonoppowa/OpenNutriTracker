import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/edit_dialog.dart';
import 'package:opennutritracker/core/presentation/widgets/intake_card.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_estimate.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_toggle_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/food_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/products_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/recent_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/log_tray.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/log_tray_widgets.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/meal_item_card.dart';
import 'package:opennutritracker/features/add_meal/util/estimated_meal.dart';
import 'package:opennutritracker/features/add_meal/util/meal_text_parser.dart';
import 'package:opennutritracker/features/recipes/presentation/bloc/recipe_ingredient_recent_bloc.dart';
import 'package:opennutritracker/features/recipes/presentation/widgets/food_search_tab_view.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

import '../helpers/fake_favourites.dart';
import '../helpers/test_l10n.dart';

/// Every list an AI estimate can appear in says so, and no other food does
/// (#1640).

final _estimate = estimatedMeal(
  const ParsedMealItem(query: 'kottu roti', quantity: 2, unit: null),
  const MealEstimate(kcal: 520, carbs: 60, fat: 20, protein: 25),
);

final _database = MealEntity(
  code: 'db',
  name: 'Toast',
  url: null,
  mealQuantity: null,
  mealUnit: 'g',
  servingQuantity: null,
  servingUnit: null,
  servingSize: null,
  nutriments: MealNutrimentsEntity.empty(),
  source: MealSourceEntity.custom,
);

IntakeEntity _intake(MealEntity meal) => IntakeEntity(
  id: meal.name!,
  unit: 'serving',
  amount: 200,
  type: IntakeTypeEntity.dinner,
  meal: meal,
  dateTime: DateTime(2026, 1, 1),
);

class _Recent extends Fake implements RecipeIngredientRecentBloc {
  @override
  RecentMealState get state =>
      RecentMealLoadedState(recentMeals: [_estimate, _database]);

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

Future<void> _pump(WidgetTester tester, Widget child) => tester.pumpWidget(
  ChangeNotifierProvider(
    create: (_) => EnergyUnitProvider(usesKilojoules: false),
    child: MaterialApp(
      localizationsDelegates: const [
        S.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: S.supportedLocales,
      home: Scaffold(body: child),
    ),
  ),
);

void main() {
  final getIt = GetIt.instance;
  late FakeFavourites favourites;

  setUp(() {
    favourites = FakeFavourites();
    getIt.registerFactory<FavouriteToggleBloc>(
      () => FavouriteToggleBloc(favourites.get, favourites.toggle),
    );
  });

  tearDown(() async {
    await getIt.reset();
    await favourites.dispose();
  });

  final surfaces = <String, Widget Function(MealEntity)>{
    'the Diary card': (meal) => SizedBox(
      width: 320,
      child: IntakeCard(
        key: const ValueKey('card'),
        intake: _intake(meal),
        firstListElement: false,
        usesImperialUnits: false,
      ),
    ),
    'the Recents and Favourites card': (meal) => MealItemCard(
      day: DateTime(2026, 1, 1),
      mealEntity: meal,
      addMealType: AddMealType.lunchType,
      usesImperialUnits: false,
    ),
    'the To log list': (meal) => ListView(
      children: [
        LogTrayList(
          tray: LogTray()
            ..add(
              LogTrayItem(
                meal: meal,
                unit: 'serving',
                amount: 200,
                amountLabel: '2',
              ),
            ),
        ),
      ],
    ),
  };

  for (final MapEntry(key: name, value: build) in surfaces.entries) {
    testWidgets('$name marks an estimate, and nothing else', (tester) async {
      await _pump(tester, build(_estimate));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text(l10nEn.aiEstimateLabel), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp(l10nEn.aiEstimateLabel)),
        findsWidgets,
      );

      await _pump(tester, build(_database));
      await tester.pump();
      expect(find.text(l10nEn.aiEstimateLabel), findsNothing);
    });
  }

  testWidgets('a counted estimate shows servings, not a weight', (
    tester,
  ) async {
    await _pump(tester, surfaces['the Diary card']!(_estimate));
    expect(find.text('2 ${l10nEn.measureUnitServing(2)}'), findsOneWidget);
    expect(find.textContaining('200'), findsNothing);
  });

  testWidgets('its logged amount is edited in servings', (tester) async {
    IntakeEdit? result;
    await _pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () async => result = await showDialog<IntakeEdit>(
            context: context,
            builder: (_) => EditDialog(
              intakeEntity: _intake(_estimate),
              usesImperialUnits: true,
            ),
          ),
          child: const Text('open'),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('2'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '1,5');
    await tester.tap(find.text(l10nEn.dialogOKLabel));
    await tester.pumpAndSettle();
    expect(result?.amount, 150);
    expect(result?.unit, 'serving');
  });

  testWidgets('a recipe is not offered one as an ingredient', (tester) async {
    // A recipe adds its ingredients up into one food without a mark.
    getIt.registerSingleton<RecipeIngredientRecentBloc>(_Recent());
    getIt.registerSingleton<ProductsBloc>(_Products());
    getIt.registerSingleton<FoodBloc>(_Foods());
    getIt.registerSingleton<FavouriteMealBloc>(_Favourites());
    await _pump(tester, FoodSearchTabView(onMealSelected: (_) {}));
    await tester.tap(find.text(l10nEn.recentlyAddedLabel));
    await tester.pumpAndSettle();
    expect(find.textContaining('Toast', findRichText: true), findsOneWidget);
    expect(find.textContaining('kottu', findRichText: true), findsNothing);
  });
}
