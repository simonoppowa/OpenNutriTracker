import 'package:flutter/material.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/presentation/widgets/empty_hint.dart';
import 'package:opennutritracker/core/presentation/widgets/error_dialog.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/navigation_predicates.dart';
import 'package:opennutritracker/features/add_meal/data/basic_foods/basic_food_catalogue.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/add_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/screens/bulk_add_screen.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/food_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/recent_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/search_debounce.dart';
import 'package:opennutritracker/features/add_meal/presentation/log_tray.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/food_tile_grid.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/log_tray_widgets.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/default_results_widget.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/meal_search_bar.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/no_results_widget.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/partial_results_notice.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/quick_add_bottom_sheet.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/products_bloc.dart';
import 'package:opennutritracker/features/add_meal/util/meal_relevance_ranker.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/edit_meal/presentation/edit_meal_screen.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/meal_detail_screen.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/meal_detail/util/hydrate_off_meal.dart';
import 'package:opennutritracker/features/scanner/scanner_screen.dart';
import 'package:opennutritracker/features/scanner/util/barcode_check_digit.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The add-food screen: one search field, the foods as tiles, and Cook at
/// the bottom.
///
/// With the field empty it shows Recent or Favourites; typing searches
/// every source at once. A tile's tap puts the food on the "To log" list
/// at its default amount, a long press opens it. Barcode and photo sit in
/// the field; Quick add and Describe are in the app bar's menu.
class AddMealScreen extends StatefulWidget {
  const AddMealScreen({super.key});

  @override
  State<AddMealScreen> createState() => _AddMealScreenState();
}

class _AddMealScreenState extends State<AddMealScreen> {
  final _log = Logger('AddMealScreen');
  final ValueNotifier<String> _searchStringListener = ValueNotifier('');

  late AddMealType _mealType;
  late DateTime _day;

  late ProductsBloc _productsBloc;
  late FoodBloc _foodBloc;
  late RecentMealBloc _recentMealBloc;
  late FavouriteMealBloc _favouriteMealBloc;
  late AddMealBloc _addMealBloc;

  /// Bundled basic foods searched offline on every keystroke. Absent in
  /// tests that register none, where the search runs without it.
  BasicFoodCatalogue? _basicFoodCatalogue;

  /// Whether the user hid the AI features (#1518): no photo icon, and
  /// Describe without its AI icon, since the offline parser reads it then.
  /// Starts from the value read at app start, so the icon does not show
  /// for a frame and vanish.
  bool _aiHidden = false;

  /// What every entry method on this screen adds to, and the one button at
  /// the bottom logs. Handed to the screens this one opens.
  final _logTray = LogTray();
  bool _logging = false;

  /// Codes whose tile is still fetching the full record.
  final _quickAdding = <String>{};

  final _searchBarKey = GlobalKey();

  /// What the empty field shows. Opens on Recent (fast re-logging).
  _HomeTab _tab = _HomeTab.recent;

  @override
  void initState() {
    _productsBloc = locator<ProductsBloc>();
    _foodBloc = locator<FoodBloc>();
    _recentMealBloc = locator<RecentMealBloc>();
    _favouriteMealBloc = locator<FavouriteMealBloc>();
    // Held, not looked up where it is read: a factory registration hands out
    // a fresh instance per lookup, whose state would always be initial.
    _addMealBloc = locator<AddMealBloc>()..add(InitializeAddMealEvent());
    super.initState();
    _refreshAiHidden();
    _loadBasicFoods();
  }

  Future<void> _loadBasicFoods() async {
    if (!locator.isRegistered<BasicFoodCatalogue>()) return;
    final catalogue = locator<BasicFoodCatalogue>();
    await catalogue.load();
    if (mounted) setState(() => _basicFoodCatalogue = catalogue);
  }

  List<MealEntity> _basicFoodsFor(String query) =>
      _basicFoodCatalogue?.search(
        query,
        languageCode: Localizations.localeOf(context).languageCode,
      ) ??
      const [];

  /// Absent in tests that register no AI store, where nothing is hidden.
  Future<void> _refreshAiHidden() async {
    if (!locator.isRegistered<AiCredentialStorage>()) return;
    final storage = locator<AiCredentialStorage>();
    final known = storage.hiddenIfKnown;
    if (known != null) _aiHidden = known;
    final hidden = await storage.isHidden();
    if (mounted && hidden != _aiHidden) setState(() => _aiHidden = hidden);
  }

  @override
  void didChangeDependencies() {
    final args =
        ModalRoute.of(context)?.settings.arguments as AddMealScreenArguments;
    _mealType = args.mealType;
    _day = args.day;
    super.didChangeDependencies();
  }

  @override
  void dispose() {
    _searchStringListener.dispose();
    _favouriteMealBloc.close();
    _addMealBloc.close();
    _logTray.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    return ListenableBuilder(
      listenable: _logTray,
      builder: (context, _) => PopScope(
        // Leaving with items on the list would drop them without a word.
        canPop: _logTray.isEmpty,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && !_logging) _confirmDiscardTray();
        },
        // Nothing on the screen takes input while the list is being
        // written: an item added or removed mid-write would be dropped by
        // the return to the day, or logged after being removed.
        child: AbsorbPointer(
          absorbing: _logging,
          child: _withLogButtonAboveKeyboard(
            context,
            _buildScaffold(context, palette),
          ),
        ),
      ),
    );
  }

  Widget _buildScaffold(BuildContext context, AppPalette palette) {
    return Scaffold(
      // Let the keyboard overlay the page rather than compress the body.
      // In landscape the space above the keyboard is shorter than the
      // search field alone (#165); the page scrolls under it instead.
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        title: Text(_mealType.getTypeName(context)),
        actions: [_buildMoreMenu(context)],
      ),
      // Below the tiles rather than over them, so the last row stays
      // reachable. While the keyboard is up it would sit under it (the body
      // does not resize, see above), so then only the log button shows,
      // floating just above the keyboard (#1520).
      bottomNavigationBar: MediaQuery.viewInsetsOf(context).bottom > 0
          ? null
          : SafeArea(top: false, child: _buildBottomBar(context)),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, constraints) => _buildPage(
            context,
            palette,
            // Pinned only where it leaves the tiles room: on a landscape
            // phone, or with a large font, it scrolls away with them (#165).
            pinSearch: constraints.maxHeight >= _pinSearchMinHeight,
          ),
        ),
      ),
    );
  }

  /// Below this body height the search field scrolls with the tiles.
  static const double _pinSearchMinHeight = 480;

  /// One scroll view for the whole page: the search field, the "To log"
  /// list, the tabs or the results header, and the tiles. Nothing above
  /// the tiles is fixed, so a short screen cannot squeeze them to nothing.
  ///
  /// Rebuilt on every keystroke so the empty-state logic can tell "no
  /// results for this query" apart from "a newer query is still
  /// debouncing/searching" — the latter shows a spinner. Under the
  /// AddMealBloc too: the default amount on each tile follows the raw-units
  /// preference it loads.
  Widget _buildPage(
    BuildContext context,
    AppPalette palette, {
    required bool pinSearch,
  }) {
    final searchBar = ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          Dimens.spacing16,
          Dimens.spacing8,
          Dimens.spacing16,
          Dimens.spacing8,
        ),
        child: MealSearchBar(
          // Keeps the field and its text when a rotation moves it between
          // the pinned and the scrolling header.
          key: _searchBarKey,
          searchStringListener: _searchStringListener,
          onSearchSubmit: _onSearchSubmit,
          onSearchChanged: _onSearchChanged,
          onBarcodePressed: _onBarcodeIconPressed,
          // Only a model can read a photo, so it goes with the AI features
          // (#1518).
          onPhotoPressed: _aiHidden
              ? null
              : () => _openBulkAdd(startWithPhoto: true),
        ),
      ),
    );
    // The keyboard overlays the page (see resizeToAvoidBottomInset), and
    // the log button floats over it while it is up: room for both, so the
    // last row can still be scrolled into view.
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final bottomInset =
        Dimens.spacing16 +
        (keyboard > 0 ? keyboard + (_logTray.isEmpty ? 0 : 86) : 0);
    return BlocBuilder<AddMealBloc, AddMealState>(
      bloc: _addMealBloc,
      builder: (context, _) => ValueListenableBuilder<String>(
        valueListenable: _searchStringListener,
        builder: (context, query, _) => CustomScrollView(
          slivers: [
            pinSearch
                ? PinnedHeaderSliver(child: searchBar)
                : SliverToBoxAdapter(child: searchBar),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                Dimens.spacing16,
                Dimens.spacing12,
                Dimens.spacing16,
                bottomInset,
              ),
              sliver: _buildBody(context, palette, query),
            ),
          ],
        ),
      ),
    );
  }

  /// Quick add and Describe: still here for those who use them, out of the
  /// way of everyone else.
  Widget _buildMoreMenu(BuildContext context) {
    final s = S.of(context);
    Widget item(IconData icon, String label) => Row(
      children: [
        Icon(icon),
        const SizedBox(width: Dimens.spacing12),
        Flexible(
          child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ],
    );
    return Semantics(
      identifier: 'add-meal-more',
      child: PopupMenuButton<_MoreAction>(
        tooltip: s.customMealsRowMoreTooltip,
        onSelected: (action) => switch (action) {
          _MoreAction.quickAdd => _onQuickAddPressed(),
          _MoreAction.describe => _openBulkAdd(),
        },
        itemBuilder: (context) => [
          PopupMenuItem(
            value: _MoreAction.quickAdd,
            child: Semantics(
              identifier: 'add-meal-quick-add',
              child: item(Icons.bolt_rounded, s.quickAddCardLabel),
            ),
          ),
          PopupMenuItem(
            value: _MoreAction.describe,
            child: Semantics(
              identifier: 'add-meal-describe',
              child: item(
                // The sparkle reads as AI, so it goes when AI is hidden.
                _aiHidden ? Icons.notes_rounded : Icons.auto_awesome_rounded,
                s.addMealDescribeLabel,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Cook always; once the list has items, the list as a row of chips
  /// above, and the log button beside Cook, which then shrinks to its icon
  /// so the log button's label and total keep one line.
  Widget _buildBottomBar(BuildContext context) {
    final label = S.of(context).addMealCookLabel;
    final hasList = !_logTray.isEmpty;
    final cook = Semantics(
      identifier: 'add-meal-cook-mode',
      child: hasList
          ? IconButton.filledTonal(
              onPressed: _onCookPressed,
              tooltip: label,
              icon: const Icon(Icons.soup_kitchen_rounded),
              style: IconButton.styleFrom(minimumSize: const Size(54, 54)),
            )
          : FilledButton.tonalIcon(
              onPressed: _onCookPressed,
              icon: const Icon(Icons.soup_kitchen_rounded),
              label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(54),
                padding: const EdgeInsets.symmetric(
                  horizontal: Dimens.spacing16,
                ),
                shape: const StadiumBorder(),
              ),
            ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Dimens.spacing16,
        Dimens.spacing8,
        Dimens.spacing16,
        Dimens.spacing16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (hasList) ...[
            LogTrayChips(tray: _logTray),
            const SizedBox(height: Dimens.spacing8),
          ],
          Row(
            children: [
              if (hasList) ...[
                cook,
                const SizedBox(width: Dimens.spacing12),
                Expanded(child: _logButton()),
              ] else
                Expanded(child: cook),
            ],
          ),
        ],
      ),
    );
  }

  Widget _logButton() => LogTrayLogButton(
    tray: _logTray,
    // Also waits for a tile still fetching its food: that item would land
    // on the list mid-write, miss the write, and be cleared with the rest.
    onPressed: _logging || _quickAdding.isNotEmpty ? null : _logAll,
  );

  /// [screen] with the log button laid over it just above the keyboard,
  /// while the keyboard is up and the list has items (#1520).
  ///
  /// Over the tiles rather than below them: making room for it would
  /// shrink the body with the keyboard, which is what overflows a landscape
  /// phone (#165). It goes back to the bottom bar when the keyboard closes.
  ///
  /// The Stack is there whether or not the button is: wrapping the screen
  /// only while the keyboard is up would rebuild the search field under a
  /// new parent, drop its focus and close the very keyboard that caused it.
  Widget _withLogButtonAboveKeyboard(BuildContext context, Widget screen) {
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    return Stack(
      children: [
        Positioned.fill(child: screen),
        if (!_logTray.isEmpty && keyboardInset > 0)
          Positioned(
            left: 0,
            right: 0,
            bottom: keyboardInset,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                Dimens.spacing16,
                Dimens.spacing8,
                Dimens.spacing16,
                Dimens.spacing16,
              ),
              child: _logButton(),
            ),
          ),
      ],
    );
  }

  void _onProductsRefreshButtonPressed() {
    _productsBloc.add(const RefreshProductsEvent());
  }

  void _onFoodRefreshButtonPressed() {
    _foodBloc.add(const RefreshFoodEvent());
  }

  void _onAllSourcesRefreshButtonPressed() {
    _onProductsRefreshButtonPressed();
    _onFoodRefreshButtonPressed();
  }

  void _onRecentMealsRefreshButtonPressed() {
    _recentMealBloc.add(const LoadRecentMealEvent(searchString: ""));
  }

  void _onFavouritesRefreshButtonPressed() {
    _favouriteMealBloc.add(const LoadFavouriteMealEvent(searchString: ''));
  }

  void _onSearchSubmit(String inputText) {
    final trimmed = inputText.trim();
    if (trimmed.isEmpty) {
      _reloadTab();
      return;
    }
    // A scannable barcode jumps straight to the scanner.
    if (isValidBarcodeCheckDigit(trimmed)) {
      Navigator.of(context).pushNamed(
        NavigationOptions.scannerRoute,
        arguments: ScannerScreenArguments(
          _day,
          _mealType.getIntakeType(),
          initialBarcode: trimmed,
          logTray: _logTray,
        ),
      );
      return;
    }
    _productsBloc.add(LoadProductsEvent(searchString: inputText));
    _foodBloc.add(LoadFoodEvent(searchString: inputText));
  }

  /// Debounced search-as-you-type across products and food at once; the
  /// sources debounce via their own *InputChanged events. Clearing the
  /// field goes back to the tab, refreshed: a star set on a search result
  /// should be there on Favourites.
  void _onSearchChanged(String inputText) {
    if (inputText.trim().isEmpty) {
      _reloadTab();
      return;
    }
    _productsBloc.add(SearchInputChangedEvent(searchString: inputText));
    _foodBloc.add(SearchFoodInputChangedEvent(searchString: inputText));
  }

  void _reloadTab() {
    switch (_tab) {
      case _HomeTab.recent:
        // Filters the history already in memory rather than re-reading the
        // whole intake box.
        _recentMealBloc.add(
          const RecentMealSearchChangedEvent(searchString: ''),
        );
      case _HomeTab.favourites:
        _favouriteMealBloc.add(const LoadFavouriteMealEvent(searchString: ''));
    }
  }

  void _selectTab(_HomeTab tab) {
    if (tab == _tab) return;
    setState(() => _tab = tab);
    switch (tab) {
      case _HomeTab.recent:
        _recentMealBloc.add(const LoadRecentMealEvent(searchString: ''));
      case _HomeTab.favourites:
        _favouriteMealBloc.add(const LoadFavouriteMealEvent(searchString: ''));
    }
  }

  /// The page below the search field and the list, as a sliver.
  Widget _buildBody(BuildContext context, AppPalette palette, String query) {
    if (query.trim().isNotEmpty) {
      return _buildSearchResults(context, palette, query);
    }
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(child: _buildTabs(context)),
        const SliverToBoxAdapter(child: SizedBox(height: Dimens.spacing12)),
        switch (_tab) {
          _HomeTab.recent => _buildRecentTiles(context),
          _HomeTab.favourites => _buildFavouriteTiles(context),
        },
      ],
    );
  }

  Widget _buildTabs(BuildContext context) {
    final s = S.of(context);
    // maxLines + ellipsis: the segments split the width evenly, and a long
    // translation or a large font must not overflow its half.
    Widget label(String identifier, String text) => Semantics(
      identifier: identifier,
      child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
    return SegmentedButton<_HomeTab>(
      expandedInsets: EdgeInsets.zero,
      showSelectedIcon: false,
      segments: [
        ButtonSegment(
          value: _HomeTab.recent,
          icon: const Icon(Icons.history_rounded),
          label: label('add-meal-tab-recent', s.recentlyAddedLabel),
        ),
        ButtonSegment(
          value: _HomeTab.favourites,
          icon: const Icon(Icons.star_rounded),
          label: label('add-meal-tab-favourites', s.favouritesLabel),
        ),
      ],
      selected: {_tab},
      onSelectionChanged: (selection) => _selectTab(selection.first),
    );
  }

  Widget _resultsHeader(BuildContext context, AppPalette palette) => Container(
    padding: const EdgeInsets.only(bottom: Dimens.spacing8),
    alignment: Alignment.centerLeft,
    child: Text(
      S.of(context).searchResultsLabel,
      style: Theme.of(context).textTheme.titleMedium?.copyWith(
        fontWeight: FontWeight.w700,
        color: palette.textMuted,
      ),
    ),
  );

  /// True while the results carried by [state] lag behind [query]: the
  /// search for the current input is still debouncing or in flight. Empty
  /// views show a spinner in that window instead of a premature "no
  /// results". Sub-threshold input never searches, so it is never pending;
  /// failed states return false so the error stays visible.
  static bool _productsPending(ProductsState state, String query) {
    if (state is ProductsLoadingState) return true;
    if (query.trim().length < minQueryLength) return false;
    if (state is ProductsInitial) return true;
    if (state is ProductsLoadedState) return state.query != query;
    return false;
  }

  static bool _foodPending(FoodState state, String query) {
    if (state is FoodLoadingState) return true;
    if (query.trim().length < minQueryLength) return false;
    if (state is FoodInitial) return true;
    if (state is FoodLoadedState) return state.query != query;
    return false;
  }

  static const _pendingSpinner = SliverToBoxAdapter(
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

  /// One merged set of tiles across every source; each tile names its
  /// brand or database, so provenance stays clear.
  Widget _buildSearchResults(
    BuildContext context,
    AppPalette palette,
    String query,
  ) {
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(child: _resultsHeader(context, palette)),
        BlocBuilder<ProductsBloc, ProductsState>(
          bloc: _productsBloc,
          builder: (context, ps) {
            return BlocBuilder<FoodBloc, FoodState>(
              bloc: _foodBloc,
              builder: (context, fs) =>
                  _searchResultsSliver(context, query, ps, fs),
            );
          },
        ),
      ],
    );
  }

  Widget _searchResultsSliver(
    BuildContext context,
    String query,
    ProductsState ps,
    FoodState fs,
  ) {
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
    final basics = _basicFoodsFor(query);
    final productsPending = _productsPending(ps, query);
    final foodPending = _foodPending(fs, query);
    final foods = fs is FoodLoadedState ? fs.food : const <MealEntity>[];
    final referenceFirst =
        basics.isNotEmpty || referenceFoodsLead(foods, query);
    final waiting = referenceFirst
        ? foodPending && basics.isEmpty
        : foodPending || productsPending;
    if (waiting) return _pendingSpinner;
    final stillLoading = foodPending || productsPending;
    // A provider timeout or rate limit doesn't fail the bloc: the use case
    // falls back to local matches and flags the gap on the loaded state
    // instead.
    final productsFailed =
        ps is ProductsFailedState ||
        (ps is ProductsLoadedState && ps.remoteSourceFailed);
    final foodFailed =
        fs is FoodFailedState ||
        (fs is FoodLoadedState && fs.remoteSourceFailed);
    final VoidCallback retryFailed = productsFailed && foodFailed
        ? _onAllSourcesRefreshButtonPressed
        : (productsFailed
              ? _onProductsRefreshButtonPressed
              : _onFoodRefreshButtonPressed);
    final products = ps is ProductsLoadedState
        ? ps.products
        : const <MealEntity>[];
    final merged = mergeAndRankMeals(
      products,
      [...basics, ...foods],
      query,
      referenceFirst: referenceFirst,
    );
    final imperial = ps is ProductsLoadedState
        ? ps.usesImperialUnits
        : (fs is FoodLoadedState ? fs.usesImperialUnits : false);
    if (merged.isEmpty) {
      // A source still answering may have something, so "no results" would
      // be premature.
      if (stillLoading) return _pendingSpinner;
      if (ps is ProductsInitial && fs is FoodInitial) {
        return const SliverToBoxAdapter(child: DefaultsResultsWidget());
      }
      if (productsFailed && foodFailed) {
        return SliverToBoxAdapter(
          child: ErrorDialog(
            errorText: S.of(context).errorFetchingProductData,
            onRefreshPressed: _onAllSourcesRefreshButtonPressed,
            retryIdentifier: 'search-all-retry',
          ),
        );
      }
      final noResults = NoResultsWidget(
        onScanBarcode: _onBarcodeIconPressed,
        onCreateCustomFood: () => _onCustomAddButtonPressed(imperial),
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
          semanticsIdentifier: 'add-meal-all-list',
          itemCount: merged.length,
          itemBuilder: (context, index) => _tile(merged[index], imperial),
        ),
        if (stillLoading)
          const SliverToBoxAdapter(child: _MoreProductsLoadingRow()),
      ],
    );
  }

  Widget _buildRecentTiles(BuildContext context) {
    return BlocBuilder<RecentMealBloc, RecentMealState>(
      bloc: _recentMealBloc,
      builder: (context, state) {
        if (state is RecentMealInitial) {
          _recentMealBloc.add(const LoadRecentMealEvent(searchString: ""));
          return const SliverToBoxAdapter(child: SizedBox());
        } else if (state is RecentMealLoadingState) {
          return _pendingSpinner;
        } else if (state is RecentMealLoadedState) {
          if (state.recentMeals.isNotEmpty) {
            return FoodTileGrid(
              semanticsIdentifier: 'add-meal-recent-list',
              itemCount: state.recentMeals.length,
              itemBuilder: (context, index) =>
                  _tile(state.recentMeals[index], state.usesImperialUnits),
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
              onRefreshPressed: _onRecentMealsRefreshButtonPressed,
            ),
          );
        }
        return const SliverToBoxAdapter(child: SizedBox());
      },
    );
  }

  Widget _buildFavouriteTiles(BuildContext context) {
    return BlocBuilder<FavouriteMealBloc, FavouriteMealState>(
      bloc: _favouriteMealBloc,
      builder: (context, state) {
        if (state is FavouriteMealInitial) {
          _favouriteMealBloc.add(
            const LoadFavouriteMealEvent(searchString: ''),
          );
          return const SliverToBoxAdapter(child: SizedBox());
        } else if (state is FavouriteMealLoadingState) {
          return _pendingSpinner;
        } else if (state is FavouriteMealLoadedState) {
          if (state.favourites.isNotEmpty) {
            return FoodTileGrid(
              semanticsIdentifier: 'add-meal-favourites-list',
              itemCount: state.favourites.length,
              itemBuilder: (context, index) =>
                  _tile(state.favourites[index], state.usesImperialUnits),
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
              onRefreshPressed: _onFavouritesRefreshButtonPressed,
              retryIdentifier: 'add-meal-favourites-retry',
            ),
          );
        }
        return const SliverToBoxAdapter(child: SizedBox());
      },
    );
  }

  /// A food as a tile, wired to this screen's list: a tap adds the default
  /// amount, a long press opens the food to pick another.
  Widget _tile(MealEntity meal, bool usesImperialUnits) {
    final item = defaultLogTrayItem(
      context,
      meal,
      usesImperialUnits: usesImperialUnits,
      defaultToRawFoodUnits: _defaultToRawFoodUnits,
    );
    return FoodTile(
      meal: meal,
      energyLabel: item == null ? null : logTrayKcalLabel(context, item.kcal),
      amountLabel: item?.amountLabel,
      countOnList: _countOnList(meal),
      busy: _quickAdding.contains(meal.code ?? ''),
      onTap: () => _onQuickAddToTray(meal, usesImperialUnits),
      onLongPress: () => _openMealDetail(meal, usesImperialUnits),
    );
  }

  bool get _defaultToRawFoodUnits {
    final state = _addMealBloc.state;
    return state is AddMealLoadedState && state.defaultToRawFoodUnits;
  }

  /// Entries of [meal] already on the list. Matched by code and source:
  /// the same digits from Open Food Facts and the backend are two foods.
  int _countOnList(MealEntity meal) {
    final code = meal.code;
    if (code == null) return 0;
    return _logTray.items
        .where((i) => i.meal.code == code && i.meal.source == meal.source)
        .length;
  }

  void _onBarcodeIconPressed() {
    Navigator.of(context).pushNamed(
      NavigationOptions.scannerRoute,
      arguments: ScannerScreenArguments(
        _day,
        _mealType.getIntakeType(),
        logTray: _logTray,
      ),
    );
  }

  void _openMealDetail(MealEntity meal, bool usesImperialUnits) {
    Navigator.of(context).pushNamed(
      NavigationOptions.mealDetailRoute,
      arguments: MealDetailScreenArguments(
        meal,
        _mealType.getIntakeType(),
        _day,
        usesImperialUnits,
        logTray: _logTray,
      ),
    );
  }

  Future<void> _onQuickAddToTray(
    MealEntity meal,
    bool usesImperialUnits,
  ) async {
    final code = meal.code ?? '';
    // A second tap while the first is still fetching would add it twice.
    if (_quickAdding.contains(code)) return;
    // Through setState: the log button waits for these (see build).
    setState(() => _quickAdding.add(code));
    // So a sheet open meanwhile adds to the list rather than logging on its
    // own and leaving before this food arrives (LogTray.collects).
    _logTray.beginPending();
    try {
      meal = await _detailedForQuickAdd(meal);
    } finally {
      // Not once the screen has gone: it disposes the list with it, and a
      // disposed notifier must not be told anything.
      if (mounted) {
        _logTray.endPending();
        setState(() => _quickAdding.remove(code));
      }
    }
    if (!mounted) return;
    final item = defaultLogTrayItem(
      context,
      meal,
      usesImperialUnits: usesImperialUnits,
      defaultToRawFoodUnits: _defaultToRawFoodUnits,
    );
    if (item == null) {
      // Missing the values an amount needs; the detail screen says so.
      _openMealDetail(meal, usesImperialUnits);
      return;
    }
    // No snackbar: the count on the tile and the log button is the
    // confirmation, and a snackbar would sit over the next tile someone is
    // about to tap.
    _logTray.add(item);
  }

  /// The full record behind a thin Open Food Facts search hit, so the tap
  /// picks the serving the detail screen would pick. Falls back to the thin
  /// record when the fetch fails, as the detail screen does.
  Future<MealEntity> _detailedForQuickAdd(MealEntity meal) async {
    try {
      return await fetchDetailedOffMeal(
            meal,
            locator<RemoteSearchCacheDataSource>(),
            locator<ProductsRepository>(),
          ) ??
          meal;
    } catch (e, stackTrace) {
      _log.warning('Quick-add hydration failed', e, stackTrace);
      return meal;
    }
  }

  /// Writes the whole list, then returns to the day it was logged to.
  Future<void> _logAll() async {
    if (_logging || _quickAdding.isNotEmpty || _logTray.isEmpty) return;
    // The screen ignores input until this returns (see build), so the list
    // cannot change under the writes below.
    setState(() => _logging = true);
    final mealDetailBloc = locator<MealDetailBloc>();
    final type = _mealType.getIntakeType();
    final written = <LogTrayItem>[];
    try {
      // Sequential, not concurrent: the tracked-day totals are a
      // read-modify-write, and overlapping writes would lose updates.
      for (final item in _logTray.items) {
        await mealDetailBloc.addIntake(
          context,
          item.unit,
          item.amount.toString(),
          type,
          item.meal,
          _day,
        );
        written.add(item);
      }
    } catch (e, stackTrace) {
      _log.severe('Logging the to-log list failed', e, stackTrace);
      if (!mounted) return;
      // What was written stays written; only the rest waits for a retry,
      // so trying again cannot log anything twice.
      _logTray.removeAll(written);
      setState(() => _logging = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(S.of(context).logTrayLogFailedLabel)),
      );
      return;
    } finally {
      _refreshLoggedDays(written.length);
    }
    if (!mounted) return;
    _logTray.clear();
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(S.of(context).infoAddedIntakeLabel)));
    Navigator.of(
      context,
    ).popUntil(namedRouteOrFirst(NavigationOptions.mainRoute));
  }

  void _refreshLoggedDays(int written) {
    if (written == 0) return;
    locator<HomeBloc>().add(const LoadItemsEvent());
    locator<DiaryBloc>().add(const LoadDiaryYearEvent());
    locator<CalendarDayBloc>().add(const RefreshCalendarDayEvent());
  }

  Future<void> _confirmDiscardTray() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(S.of(dialogContext).discardChangesTitle),
        content: Text(S.of(dialogContext).discardChangesContent),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(S.of(dialogContext).dialogCancelLabel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(S.of(dialogContext).discardChangesConfirmLabel),
          ),
        ],
      ),
    );
    if (discard != true || !mounted) return;
    _logTray.clear();
    Navigator.of(context).pop();
  }

  /// The photo icon and Describe both end on the review screen: a photo or
  /// a description becomes rows the user checks before anything is logged.
  Future<void> _openBulkAdd({bool startWithPhoto = false}) async {
    final state = _addMealBloc.state;
    await Navigator.of(context).pushNamed(
      NavigationOptions.bulkAddRoute,
      arguments: BulkAddScreenArguments(
        _mealType.getIntakeType(),
        _day,
        state is AddMealLoadedState && state.usesImperialUnits,
        startWithPhoto: startWithPhoto,
        logTray: _logTray,
      ),
    );
    // The review screen can open the AI settings, where the features can be
    // hidden or shown again.
    await _refreshAiHidden();
  }

  /// Starts a new recipe. Logging it from here follows with the cook mode
  /// (docs/plans/hinzufuegen-kochen-ki-foto.md, phase 3).
  Future<void> _onCookPressed() async {
    await Navigator.of(context).pushNamed(NavigationOptions.recipeBuilderRoute);
  }

  void _onQuickAddPressed() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => QuickAddBottomSheet(
        intakeType: _mealType.getIntakeType(),
        day: _day,
        logTray: _logTray,
      ),
    );
  }

  void _onCustomAddButtonPressed(bool usesImperialUnits) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text(S.of(context).createCustomDialogTitle),
          content: Text(S.of(context).createCustomDialogContent),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(), // close dialog
              child: Text(S.of(context).dialogCancelLabel),
            ),
            TextButton(
              onPressed: () {
                Navigator.of(context).pop(); // Close dialog
                _openEditMealScreen(usesImperialUnits);
              },
              child: Text(S.of(context).buttonYesLabel),
            ),
          ],
        );
      },
    );
  }

  void _openEditMealScreen(bool usesImperialUnits) {
    Navigator.of(context).pushNamed(
      NavigationOptions.editMealRoute,
      arguments: EditMealScreenArguments(
        _day,
        MealEntity.empty(),
        _mealType.getIntakeType(),
        usesImperialUnits,
        logTray: _logTray,
      ),
    );
  }
}

class AddMealScreenArguments {
  final AddMealType mealType;
  final DateTime day;

  AddMealScreenArguments(this.mealType, this.day);
}

enum _HomeTab { recent, favourites }

enum _MoreAction { quickAdd, describe }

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
