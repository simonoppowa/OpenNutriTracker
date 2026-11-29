import 'package:flutter/material.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/add_meal/data/basic_foods/basic_food_catalogue.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/food_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/products_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/recent_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/log_tray.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/food_search_slivers.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/food_tile_grid.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/meal_search_bar.dart';
import 'package:opennutritracker/features/meal_detail/util/hydrate_off_meal.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The recipe builder's ingredient picker: the add screen's search, with a
/// tap picking the food instead of logging it.
///
/// With the field empty it shows Recent and Favourites as tiles; typing
/// searches every source at once, the bundled basic foods first (flour,
/// eggs, milk …), which is what recipes are mostly made of.
class FoodSearchTabView extends StatefulWidget {
  final void Function(MealEntity meal) onMealSelected;

  // When non-null, the search bar shows a barcode-scan suffix icon and
  // taps are forwarded here. The recipe builder uses this to push the
  // scanner in pick mode and feed the result back through [onMealSelected].
  final VoidCallback? onBarcodePressed;

  const FoodSearchTabView({
    super.key,
    required this.onMealSelected,
    this.onBarcodePressed,
  });

  @override
  State<FoodSearchTabView> createState() => _FoodSearchTabViewState();
}

class _FoodSearchTabViewState extends State<FoodSearchTabView> {
  static final _log = Logger('FoodSearchTabView');

  final ValueNotifier<String> _searchStringListener = ValueNotifier('');

  late ProductsBloc _productsBloc;
  late FoodBloc _foodBloc;
  late RecentMealBloc _recentMealBloc;
  late FavouriteMealBloc _favouriteMealBloc;

  /// Absent in tests that register none, where the search runs without it.
  BasicFoodCatalogue? _basicFoodCatalogue;

  FoodHomeTab _tab = FoodHomeTab.recent;

  /// Codes of picked search hits whose full record is still on its way.
  final _hydrating = <String>{};

  @override
  void initState() {
    super.initState();
    _productsBloc = locator<ProductsBloc>();
    _foodBloc = locator<FoodBloc>();
    _recentMealBloc = locator<RecentMealBloc>();
    _favouriteMealBloc = locator<FavouriteMealBloc>();
    _loadBasicFoods();
  }

  Future<void> _loadBasicFoods() async {
    if (!locator.isRegistered<BasicFoodCatalogue>()) return;
    final catalogue = locator<BasicFoodCatalogue>();
    await catalogue.load();
    if (mounted) setState(() => _basicFoodCatalogue = catalogue);
  }

  @override
  void dispose() {
    _searchStringListener.dispose();
    _favouriteMealBloc.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: _searchStringListener,
      builder: (context, query, _) => CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                Dimens.spacing16,
                Dimens.spacing8,
                Dimens.spacing16,
                Dimens.spacing12,
              ),
              child: MealSearchBar(
                searchStringListener: _searchStringListener,
                onSearchSubmit: _onSearchSubmit,
                onSearchChanged: _onSearchChanged,
                onBarcodePressed: widget.onBarcodePressed,
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              Dimens.spacing16,
              0,
              Dimens.spacing16,
              Dimens.spacing16,
            ),
            sliver: _buildBody(query),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(String query) {
    if (query.trim().isNotEmpty) {
      return FoodSearchResultsSliver(
        query: query,
        productsBloc: _productsBloc,
        foodBloc: _foodBloc,
        basicFoods:
            _basicFoodCatalogue?.search(
              query,
              languageCode: Localizations.localeOf(context).languageCode,
            ) ??
            const [],
        tileBuilder: _tile,
        gridIdentifier: 'recipe-ingredient-all-list',
        onScanBarcode: widget.onBarcodePressed,
      );
    }
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: FoodHomeTabs(
            selected: _tab,
            onSelected: (tab) => setState(() => _tab = tab),
            identifierPrefix: 'recipe-ingredient',
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: Dimens.spacing12)),
        switch (_tab) {
          FoodHomeTab.recent => RecentFoodsSliver(
            bloc: _recentMealBloc,
            tileBuilder: _tile,
            gridIdentifier: 'recipe-ingredient-recent-list',
          ),
          FoodHomeTab.favourites => FavouriteFoodsSliver(
            bloc: _favouriteMealBloc,
            tileBuilder: _tile,
            gridIdentifier: 'recipe-ingredient-favourites-list',
            retryIdentifier: 'recipe-ingredient-favourites-retry',
          ),
        },
      ],
    );
  }

  /// A tile shows the energy per 100 g (or ml): the amount comes next, in
  /// the quantity dialog.
  Widget _tile(MealEntity meal, bool usesImperialUnits) {
    final per100 = defaultLogTrayItem(
      context,
      meal,
      usesImperialUnits: usesImperialUnits,
      defaultToRawFoodUnits: true,
    );
    return FoodTile(
      meal: meal,
      energyLabel: per100 == null
          ? null
          : logTrayKcalLabel(context, per100.kcal),
      amountLabel: per100?.amountLabel,
      busy: _hydrating.contains(meal.code ?? ''),
      onTap: () => _pick(meal),
      onLongPress: () => _pick(meal),
    );
  }

  /// Picks [meal], fetching the full record first when it is a thin Open
  /// Food Facts search hit: the text search no longer carries nutriments,
  /// and an ingredient without them would count as nothing in the recipe.
  Future<void> _pick(MealEntity meal) async {
    final code = meal.code ?? '';
    if (_hydrating.contains(code)) return;
    var picked = meal;
    if (meal.source == MealSourceEntity.off && !meal.detailed) {
      setState(() => _hydrating.add(code));
      try {
        picked =
            await fetchDetailedOffMeal(
              meal,
              locator<RemoteSearchCacheDataSource>(),
              locator<ProductsRepository>(),
            ) ??
            meal;
      } catch (e, stackTrace) {
        _log.warning('Ingredient hydration failed', e, stackTrace);
      } finally {
        if (mounted) setState(() => _hydrating.remove(code));
      }
      if (!mounted) return;
    }
    final missing = _missingValues(picked);
    if (missing.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            S.of(context).missingProductInfoFields(missing.join(', ')),
          ),
        ),
      );
      return;
    }
    widget.onMealSelected(picked);
  }

  /// Energy is the one value an ingredient cannot do without. Missing
  /// macros are left to the recipe as before: a quick-add entry carries
  /// energy only, and stays usable as an ingredient.
  List<String> _missingValues(MealEntity meal) => [
    if (meal.nutriments.energyKcal100 == null) S.of(context).energyLabel,
  ];

  void _onSearchSubmit(String inputText) {
    if (inputText.trim().isEmpty) return;
    _productsBloc.add(LoadProductsEvent(searchString: inputText));
    _foodBloc.add(LoadFoodEvent(searchString: inputText));
  }

  /// Debounced search-as-you-type across products and food at once.
  void _onSearchChanged(String inputText) {
    if (inputText.trim().isEmpty) return;
    _productsBloc.add(SearchInputChangedEvent(searchString: inputText));
    _foodBloc.add(SearchFoodInputChangedEvent(searchString: inputText));
  }
}
