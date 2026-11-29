import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:opennutritracker/core/presentation/widgets/empty_hint.dart';
import 'package:opennutritracker/core/presentation/widgets/error_dialog.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/food_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/products_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/recent_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/search_debounce.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/default_results_widget.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/food_tile_grid.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/no_results_widget.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/partial_results_notice.dart';
import 'package:opennutritracker/features/add_meal/util/meal_relevance_ranker.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The pieces of a food search shown as tiles, shared by the add screen and
/// the recipe builder's ingredient picker so both find foods the same way:
/// Recent and Favourites while the field is empty, and one merged, ranked
/// set of results across every source once something is typed.
///
/// All of them are slivers, for a page that scrolls as one.

/// Builds the tile for [meal]; what a tap does is up to the screen.
typedef FoodTileBuilder =
    Widget Function(MealEntity meal, bool usesImperialUnits);

enum FoodHomeTab { recent, favourites }

/// Recent | Favourites, shown while the search field is empty.
class FoodHomeTabs extends StatelessWidget {
  final FoodHomeTab selected;
  final ValueChanged<FoodHomeTab> onSelected;

  /// Prefix of the tabs' identifiers: `<prefix>-tab-recent`,
  /// `<prefix>-tab-favourites`.
  final String identifierPrefix;

  const FoodHomeTabs({
    super.key,
    required this.selected,
    required this.onSelected,
    required this.identifierPrefix,
  });

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    // maxLines + ellipsis: the segments split the width evenly, and a long
    // translation or a large font must not overflow its half.
    Widget label(String identifier, String text) => Semantics(
      identifier: identifier,
      child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
    return SegmentedButton<FoodHomeTab>(
      expandedInsets: EdgeInsets.zero,
      showSelectedIcon: false,
      segments: [
        ButtonSegment(
          value: FoodHomeTab.recent,
          icon: const Icon(Icons.history_rounded),
          label: label('$identifierPrefix-tab-recent', s.recentlyAddedLabel),
        ),
        ButtonSegment(
          value: FoodHomeTab.favourites,
          icon: const Icon(Icons.star_rounded),
          label: label('$identifierPrefix-tab-favourites', s.favouritesLabel),
        ),
      ],
      selected: {selected},
      onSelectionChanged: (selection) => onSelected(selection.first),
    );
  }
}

/// Fixed-size and top-aligned, so a short page does not stretch it.
const foodSearchPendingSpinner = SliverToBoxAdapter(
  child: Align(
    alignment: Alignment.topCenter,
    child: Padding(
      padding: EdgeInsets.only(top: 32),
      child: SizedBox(
        width: 36,
        height: 36,
        child: CircularProgressIndicator(),
      ),
    ),
  ),
);

/// What the user logged lately, as tiles.
class RecentFoodsSliver extends StatelessWidget {
  final RecentMealBloc bloc;
  final FoodTileBuilder tileBuilder;
  final String gridIdentifier;

  const RecentFoodsSliver({
    super.key,
    required this.bloc,
    required this.tileBuilder,
    required this.gridIdentifier,
  });

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<RecentMealBloc, RecentMealState>(
      bloc: bloc,
      builder: (context, state) {
        if (state is RecentMealInitial) {
          bloc.add(const LoadRecentMealEvent(searchString: ''));
          return const SliverToBoxAdapter(child: SizedBox());
        } else if (state is RecentMealLoadingState) {
          return foodSearchPendingSpinner;
        } else if (state is RecentMealLoadedState) {
          if (state.recentMeals.isNotEmpty) {
            return FoodTileGrid(
              semanticsIdentifier: gridIdentifier,
              itemCount: state.recentMeals.length,
              itemBuilder: (context, index) => tileBuilder(
                state.recentMeals[index],
                state.usesImperialUnits,
              ),
            );
          }
          return SliverToBoxAdapter(
            child: EmptyHint(
              icon: Icons.history_rounded,
              title: S.of(context).noMealsRecentlyAddedLabel,
            ),
          );
        } else if (state is RecentMealFailedState) {
          return SliverToBoxAdapter(
            child: ErrorDialog(
              errorText: S.of(context).noMealsRecentlyAddedLabel,
              onRefreshPressed: () =>
                  bloc.add(const LoadRecentMealEvent(searchString: '')),
            ),
          );
        }
        return const SliverToBoxAdapter(child: SizedBox());
      },
    );
  }
}

/// The user's starred foods, as tiles.
class FavouriteFoodsSliver extends StatelessWidget {
  final FavouriteMealBloc bloc;
  final FoodTileBuilder tileBuilder;
  final String gridIdentifier;
  final String retryIdentifier;

  const FavouriteFoodsSliver({
    super.key,
    required this.bloc,
    required this.tileBuilder,
    required this.gridIdentifier,
    required this.retryIdentifier,
  });

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<FavouriteMealBloc, FavouriteMealState>(
      bloc: bloc,
      builder: (context, state) {
        if (state is FavouriteMealInitial) {
          bloc.add(const LoadFavouriteMealEvent(searchString: ''));
          return const SliverToBoxAdapter(child: SizedBox());
        } else if (state is FavouriteMealLoadingState) {
          return foodSearchPendingSpinner;
        } else if (state is FavouriteMealLoadedState) {
          if (state.favourites.isNotEmpty) {
            return FoodTileGrid(
              semanticsIdentifier: gridIdentifier,
              itemCount: state.favourites.length,
              itemBuilder: (context, index) =>
                  tileBuilder(state.favourites[index], state.usesImperialUnits),
            );
          }
          return SliverToBoxAdapter(
            child: EmptyHint(
              icon: Icons.star_outline_rounded,
              title: S.of(context).favouritesEmptyTitle,
              subtitle: S.of(context).favouritesEmptySubtitle,
            ),
          );
        } else if (state is FavouriteMealFailedState) {
          return SliverToBoxAdapter(
            child: ErrorDialog(
              errorText: S.of(context).errorLoadingFavourites,
              onRefreshPressed: () =>
                  bloc.add(const LoadFavouriteMealEvent(searchString: '')),
              retryIdentifier: retryIdentifier,
            ),
          );
        }
        return const SliverToBoxAdapter(child: SizedBox());
      },
    );
  }
}

/// One merged set of tiles across every source for [query]; each tile
/// names its brand or database, so provenance stays clear.
class FoodSearchResultsSliver extends StatelessWidget {
  final String query;
  final ProductsBloc productsBloc;
  final FoodBloc foodBloc;

  /// The bundled basic foods matching [query], searched offline by the
  /// caller.
  final List<MealEntity> basicFoods;

  final FoodTileBuilder tileBuilder;
  final String gridIdentifier;

  /// Shown on a zero-result answer, when the screen offers them.
  final VoidCallback? onScanBarcode;
  final void Function(bool usesImperialUnits)? onCreateCustomFood;

  const FoodSearchResultsSliver({
    super.key,
    required this.query,
    required this.productsBloc,
    required this.foodBloc,
    required this.basicFoods,
    required this.tileBuilder,
    required this.gridIdentifier,
    this.onScanBarcode,
    this.onCreateCustomFood,
  });

  /// True while the results carried by [state] lag behind [query]: the
  /// search for the current input is still debouncing or in flight. Empty
  /// views show a spinner in that window instead of a premature "no
  /// results". Sub-threshold input never searches, so it is never pending;
  /// failed states return false so the error stays visible.
  static bool productsPending(ProductsState state, String query) {
    if (state is ProductsLoadingState) return true;
    if (query.trim().length < minQueryLength) return false;
    if (state is ProductsInitial) return true;
    if (state is ProductsLoadedState) return state.query != query;
    return false;
  }

  static bool foodPending(FoodState state, String query) {
    if (state is FoodLoadingState) return true;
    if (query.trim().length < minQueryLength) return false;
    if (state is FoodInitial) return true;
    if (state is FoodLoadedState) return state.query != query;
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).brightness == Brightness.dark
        ? AppPalette.dark
        : AppPalette.light;
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Container(
            padding: const EdgeInsets.only(bottom: Dimens.spacing8),
            alignment: Alignment.centerLeft,
            child: Text(
              S.of(context).searchResultsLabel,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: palette.textMuted,
              ),
            ),
          ),
        ),
        BlocBuilder<ProductsBloc, ProductsState>(
          bloc: productsBloc,
          builder: (context, ps) => BlocBuilder<FoodBloc, FoodState>(
            bloc: foodBloc,
            builder: (context, fs) => _results(context, ps, fs),
          ),
        ),
      ],
    );
  }

  Widget _results(BuildContext context, ProductsState ps, FoodState fs) {
    // When reference foods answer the query (a bundled basic food matches,
    // or the backend's BLS/FDC records carry every query word), they lead
    // and are shown as soon as they are there: bundled ones at once,
    // backend ones without waiting for Open Food Facts, which is usually
    // the slower source. OFF products rank below every reference food
    // (mergeAndRankMeals referenceFirst), so they land under what is
    // already on screen. Otherwise — a brand, or nothing basic — wait for
    // BOTH sources as before, since then the two interleave by relevance
    // and showing one early would make results jump.
    // A failed source counts as answered so one outage doesn't block the
    // other's results, but it is tracked separately from a genuine
    // zero-result answer so the two never look the same.
    final isProductsPending = productsPending(ps, query);
    final isFoodPending = foodPending(fs, query);
    final foods = fs is FoodLoadedState ? fs.food : const <MealEntity>[];
    final referenceFirst =
        basicFoods.isNotEmpty || referenceFoodsLead(foods, query);
    final waiting = referenceFirst
        ? isFoodPending && basicFoods.isEmpty
        : isFoodPending || isProductsPending;
    if (waiting) return foodSearchPendingSpinner;
    final stillLoading = isFoodPending || isProductsPending;
    // A provider timeout or rate limit doesn't fail the bloc: the use case
    // falls back to local matches and flags the gap on the loaded state
    // instead.
    final productsFailed =
        ps is ProductsFailedState ||
        (ps is ProductsLoadedState && ps.remoteSourceFailed);
    final foodFailed =
        fs is FoodFailedState ||
        (fs is FoodLoadedState && fs.remoteSourceFailed);
    void retryFailed() {
      if (productsFailed) productsBloc.add(const RefreshProductsEvent());
      if (foodFailed) foodBloc.add(const RefreshFoodEvent());
    }

    final products = ps is ProductsLoadedState
        ? ps.products
        : const <MealEntity>[];
    final merged = mergeAndRankMeals(
      products,
      [...basicFoods, ...foods],
      query,
      referenceFirst: referenceFirst,
    );
    final imperial = ps is ProductsLoadedState
        ? ps.usesImperialUnits
        : (fs is FoodLoadedState ? fs.usesImperialUnits : false);
    if (merged.isEmpty) {
      // A source still answering may have something, so "no results" would
      // be premature.
      if (stillLoading) return foodSearchPendingSpinner;
      if (ps is ProductsInitial && fs is FoodInitial) {
        return const SliverToBoxAdapter(child: DefaultsResultsWidget());
      }
      if (productsFailed && foodFailed) {
        return SliverToBoxAdapter(
          child: ErrorDialog(
            errorText: S.of(context).errorFetchingProductData,
            onRefreshPressed: retryFailed,
            retryIdentifier: 'search-all-retry',
          ),
        );
      }
      final create = onCreateCustomFood;
      final noResults = NoResultsWidget(
        onScanBarcode: onScanBarcode,
        onCreateCustomFood: create == null ? null : () => create(imperial),
      );
      // Exactly one source failed: the other genuinely has zero matches,
      // so this is not a hard error, but it is not a confirmed "no
      // results" from both sources either — say so instead of only
      // offering the scan/create actions a real zero-result state gets.
      if (productsFailed || foodFailed) {
        return SliverToBoxAdapter(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              PartialResultsNotice(onRetry: retryFailed),
              noResults,
            ],
          ),
        );
      }
      return SliverToBoxAdapter(child: noResults);
    }
    return SliverMainAxisGroup(
      slivers: [
        // Both down with local matches left: say nothing online answered,
        // not that one source is missing.
        if (productsFailed || foodFailed)
          SliverToBoxAdapter(
            child: PartialResultsNotice(
              onRetry: retryFailed,
              allSourcesDown: productsFailed && foodFailed,
            ),
          ),
        FoodTileGrid(
          semanticsIdentifier: gridIdentifier,
          itemCount: merged.length,
          itemBuilder: (context, index) => tileBuilder(merged[index], imperial),
        ),
        if (stillLoading)
          const SliverToBoxAdapter(child: _MoreProductsLoadingRow()),
      ],
    );
  }
}

/// The last row of the search results while Open Food Facts is still
/// answering: the reference foods above it are final, more products land
/// below.
class _MoreProductsLoadingRow extends StatelessWidget {
  const _MoreProductsLoadingRow();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Dimens.spacing12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: Dimens.spacing8),
          // Flexible so a long translation or a large system font wraps
          // instead of overflowing the row.
          Flexible(
            child: Text(
              S.of(context).searchMoreProductsLoadingLabel,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}
