import 'dart:math';

import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/material.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/domain/entity/config_entity.dart';
import 'package:opennutritracker/core/domain/entity/extra_meal_section.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/hide_recent_meal_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/copy_dialog.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/yesterday_foods_dialog.dart';
import 'package:opennutritracker/core/presentation/widgets/empty_hint.dart';
import 'package:opennutritracker/core/presentation/widgets/error_dialog.dart';
import 'package:opennutritracker/core/presentation/widgets/intake_date_time_field.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/data/data_source/remote_search_cache_data_source.dart';
import 'package:opennutritracker/core/utils/ai_credential_storage.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/navigation_predicates.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/add_meal/data/repository/products_repository.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/add_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/screens/bulk_add_screen.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/favourite_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/food_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/recent_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/recipe_meal_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/bloc/search_debounce.dart';
import 'package:opennutritracker/features/add_meal/presentation/log_time.dart';
import 'package:opennutritracker/features/add_meal/presentation/log_tray.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/log_tray_widgets.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/add_food_methods.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/create_custom_food_dialog.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/default_results_widget.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/meal_search_bar.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/no_results_widget.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/meal_item_card.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/partial_results_notice.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/quick_add_action.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/quick_add_bottom_sheet.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/remove_from_recent_dialog.dart';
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

class AddMealScreen extends StatefulWidget {
  const AddMealScreen({super.key});

  @override
  State<AddMealScreen> createState() => _AddMealScreenState();
}

class _AddMealScreenState extends State<AddMealScreen> {
  final _log = Logger('AddMealScreen');
  final ValueNotifier<String> _searchStringListener = ValueNotifier('');

  late AddMealType _mealType;

  /// When the food added from this screen was eaten: the day the screen was
  /// opened for, until the date or time chip changes it. Handed to every
  /// screen this one opens, which show and change the same value.
  LogTime? _logTime;

  /// What every write on this screen is dated with.
  DateTime get _day => _logTime!.value;

  late ProductsBloc _productsBloc;
  late FoodBloc _foodBloc;
  late RecentMealBloc _recentMealBloc;
  late FavouriteMealBloc _favouriteMealBloc;
  late AddMealBloc _addMealBloc;

  /// The Recipes source (#1284), made the first time it is picked: most
  /// visits never open it, and it watches the recipe box while it lives.
  RecipeMealBloc? _recipeMealBlocOrNull;
  RecipeMealBloc get _recipeMealBloc =>
      _recipeMealBlocOrNull ??= locator<RecipeMealBloc>();

  /// Whether the Describe tile's panel is open under the tiles.
  bool _describeOpen = false;

  /// Whether the user hid the AI features (#1518): no Snap meal tile, and
  /// Describe without its AI badge, since the offline parser reads it then.
  /// Starts from the value read at app start, so the tile does not show for
  /// a frame and vanish.
  bool _aiHidden = false;

  /// What every entry method on this screen adds to, and the one button at
  /// the bottom logs. Handed to the screens this one opens.
  final _logTray = LogTray();
  bool _logging = false;

  /// Codes whose + is still fetching the full record.
  final _quickAdding = <String>{};

  // Single smart search: one field, one results list, and source-filter chips.
  // Opens on Recent (fast re-logging), which typing filters; "Search all"
  // and the other chips are one tap away (#576).
  _SearchSource _source = _SearchSource.recent;

  // #576: once the user explicitly taps the Recent chip, typing keeps
  // filtering it even while there is nothing to filter, which is the one
  // case where Recent as the opening default gives way to All.
  bool _stickOnRecent = false;
  bool? _wasCurrentRoute;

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
  }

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
    // Once: this runs again whenever a route is pushed over the screen,
    // and re-reading the day would undo a date the user picked.
    _logTime = args.logTime;
    final isCurrent = ModalRoute.isCurrentOf(context);
    // Save can replace Detail repeatedly; refresh when the picker returns.
    if (_wasCurrentRoute == false &&
        isCurrent == true &&
        _resolveSource(_searchStringListener.value.trim()) ==
            _SearchSource.recent) {
      _recentMealBloc.add(
        LoadRecentMealEvent(searchString: _searchStringListener.value),
      );
    }
    _wasCurrentRoute = isCurrent;
    super.didChangeDependencies();
  }

  @override
  void dispose() {
    _searchStringListener.dispose();
    _productsBloc.close();
    _foodBloc.close();
    _favouriteMealBloc.close();
    _recipeMealBlocOrNull?.close();
    _addMealBloc.close();
    _logTray.dispose();
    _logTime?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    return ListenableBuilder(
      // The day too: what only today offers comes and goes with it.
      listenable: Listenable.merge([_logTray, _logTime]),
      builder: (context, _) => PopScope(
        // Leaving with items on the list would drop them without a word.
        canPop: _logTray.isEmpty && !_logging,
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
      // Let the keyboard overlay the results rather than compress the body.
      // In landscape the space above the keyboard is shorter than the pinned
      // search bar + tab bar, which otherwise overflows (issue #165 testing).
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        title: LayoutBuilder(builder: _buildTitle),
        actions: [
          QuickAddAction(
            identifier: 'add-meal-quick-add',
            title: _mealType.getTypeName(context),
            barWidth:
                MediaQuery.sizeOf(context).width -
                MediaQuery.paddingOf(context).horizontal,
            onPressed: _onQuickAddPressed,
          ),
          BlocBuilder<AddMealBloc, AddMealState>(
            bloc: _addMealBloc,
            builder: (BuildContext context, AddMealState state) {
              if (state is AddMealLoadedState) {
                return Semantics(
                  identifier: 'add-meal-custom-add',
                  child: IconButton(
                    onPressed: () =>
                        _onCustomAddButtonPressed(state.usesImperialUnits),
                    icon: const Icon(Icons.add_circle_outline),
                    tooltip: S.of(context).newCustomMealLabel,
                  ),
                );
              }
              return const SizedBox();
            },
          ),
        ],
      ),
      // Below the results rather than over them, so the last result stays
      // reachable while the list is waiting. While the keyboard is up it
      // would sit under it (the body does not resize, see above), so then
      // the button floats just above the keyboard instead (#1520).
      bottomNavigationBar:
          _logTray.isEmpty || MediaQuery.viewInsetsOf(context).bottom > 0
          ? null
          : SafeArea(top: false, child: _buildLogButton()),
      body: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Dimens.spacing16),
          child: LayoutBuilder(
            builder: (context, constraints) => Column(
              children: [
                const SizedBox(height: Dimens.spacing8),
                // The entry block is bounded and scrolls past its ceiling: the
                // tiles and the open describe panel are taller than what a
                // landscape phone leaves above the keyboard, and the results
                // below must keep a share of the screen (#165).
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: constraints.maxHeight * 0.5,
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // The barcode lives on its own tile now, so the field
                        // carries no suffix icon of its own.
                        MealSearchBar(
                          searchStringListener: _searchStringListener,
                          onSearchSubmit: _onSearchSubmit,
                          onSearchChanged: _onSearchChanged,
                          onBarcodePressed: null,
                        ),
                        const SizedBox(height: Dimens.spacing12),
                        AddFoodMethodTiles(
                          onBarcodePressed: _onBarcodeIconPressed,
                          onSnapMealPressed: () =>
                              _openBulkAdd(startWithPhoto: true),
                          onDescribePressed: () =>
                              setState(() => _describeOpen = !_describeOpen),
                          describeOpen: _describeOpen,
                          showAi: !_aiHidden,
                        ),
                        BlocBuilder<AddMealBloc, AddMealState>(
                          bloc: _addMealBloc,
                          builder: (context, state) =>
                              state is AddMealLoadedState &&
                                  _isToday(state.dayStartOffsetMinutes)
                              ? Semantics(
                                  identifier: 'add-meal-reuse-yesterday',
                                  child: TextButton.icon(
                                    onPressed: _logging
                                        ? null
                                        : _reuseYesterday,
                                    icon: const Icon(Icons.history_rounded),
                                    label: Text(
                                      S.of(context).reuseYesterdayLabel,
                                    ),
                                  ),
                                )
                              : const SizedBox.shrink(),
                        ),
                        if (_describeOpen) ...[
                          const SizedBox(height: Dimens.spacing12),
                          DescribeMealPanel(
                            onFindFoods: (text) =>
                                _openBulkAdd(initialText: text),
                          ),
                        ],
                        if (!_logTray.isEmpty) ...[
                          const SizedBox(height: Dimens.spacing16),
                          LogTrayList(tray: _logTray, onEdit: _onEditTrayItem),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: Dimens.spacing12),
                _buildSourceChips(context, palette),
                const SizedBox(height: Dimens.spacing12),
                // Rebuild on every keystroke so the empty-state logic can tell
                // "no results for this query" apart from "a newer query is
                // still debouncing/searching" — the latter shows a spinner.
                Expanded(
                  child: ValueListenableBuilder<String>(
                    valueListenable: _searchStringListener,
                    builder: (context, query, _) =>
                        _buildResults(context, palette, query),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The meal, and under it when the food was eaten. In the title rather
  /// than on a row of its own: the body's height is rationed (#165).
  ///
  /// The date line shrinks to the width the bar leaves; the meal's name is cut
  /// there as before. At a large font both shrink together, where the two
  /// lines outgrow the toolbar.
  Widget _buildTitle(BuildContext context, BoxConstraints constraints) =>
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: constraints.maxWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _mealType.getTypeName(context),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: IntakeDateTimeField(
                  value: _day,
                  onChanged: (value) => _logTime!.value = value,
                  identifierPrefix: 'add-meal',
                  compact: true,
                ),
              ),
            ],
          ),
        ),
      );

  /// The button that writes the list, padded the way it sits under the
  /// results.
  Widget _buildLogButton() => Padding(
    padding: const EdgeInsets.fromLTRB(
      Dimens.spacing16,
      Dimens.spacing8,
      Dimens.spacing16,
      Dimens.spacing16,
    ),
    child: LogTrayLogButton(
      tray: _logTray,
      // Also waits for a + still fetching its food: that item would land
      // on the list mid-write, miss the write, and be cleared with the
      // rest.
      onPressed: _logging || _quickAdding.isNotEmpty ? null : _logAll,
    ),
  );

  /// [screen] with the log button laid over it just above the keyboard,
  /// while the keyboard is up and the list has items (#1520).
  ///
  /// Over the results rather than below them: making room for it would
  /// shrink the body with the keyboard, which is what overflows a landscape
  /// phone (#165). It goes back below the results when the keyboard closes.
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
            child: _buildLogButton(),
          ),
      ],
    );
  }

  /// About what the log button covers above the keyboard: its padding and
  /// one line of text, which grows with the font. 0 while it is not there.
  double _logButtonHeightAboveKeyboard(BuildContext context) {
    if (_logTray.isEmpty || MediaQuery.viewInsetsOf(context).bottom == 0) {
      return 0;
    }
    const lineHeight = 54.0;
    final scaled = MediaQuery.textScalerOf(context).scale(lineHeight);
    return Dimens.spacing8 + max(lineHeight, scaled) + Dimens.spacing16;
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
    _recentMealBloc.add(
      LoadRecentMealEvent(searchString: _searchStringListener.value.trim()),
    );
  }

  void _onFavouritesRefreshButtonPressed() {
    _favouriteMealBloc.add(
      LoadFavouriteMealEvent(searchString: _searchStringListener.value),
    );
  }

  void _onRecipesRefreshButtonPressed() {
    _recipeMealBloc.add(
      LoadRecipeMealEvent(searchString: _searchStringListener.value),
    );
  }

  /// Resolves the source to search for a query: an empty query returns to
  /// Recent, and typing keeps the selected source. Keeps the chip selection
  /// and the results in sync. Two exceptions: Favourites and Recipes are
  /// chosen lists, so clearing the field keeps the user on them too, and
  /// Recent gives way to All when it has nothing to filter (see
  /// [_recentHasNothingToFilter]).
  _SearchSource _resolveSource(String trimmed) {
    if (_source == _SearchSource.favourites) return _SearchSource.favourites;
    if (_source == _SearchSource.recipes) return _SearchSource.recipes;
    if (trimmed.isEmpty) return _SearchSource.recent;
    if (_source == _SearchSource.recent) {
      return _stickOnRecent || !_recentHasNothingToFilter
          ? _SearchSource.recent
          : _SearchSource.all;
    }
    // An explicit Products / Food choice narrows that merged list.
    return _source;
  }

  /// True when filtering Recent could only ever come up empty: nothing is
  /// logged yet, or the history could not be read. A new user's first search
  /// would otherwise be a "No results found" (#576).
  bool get _recentHasNothingToFilter {
    final state = _recentMealBloc.state;
    return state is RecentMealFailedState ||
        (state is RecentMealLoadedState && state.historyIsEmpty);
  }

  /// True when Recent lists nothing for a query long enough for All.
  bool _recentHasNoMatch(String trimmed) {
    final state = _recentMealBloc.state;
    return trimmed.length >= minQueryLength &&
        state is RecentMealLoadedState &&
        state.recentMeals.isEmpty;
  }

  bool _searchesProducts(_SearchSource s) =>
      s == _SearchSource.all || s == _SearchSource.products;
  bool _searchesFood(_SearchSource s) =>
      s == _SearchSource.all || s == _SearchSource.food;

  void _onSearchSubmit(String inputText) {
    final trimmed = inputText.trim();
    var source = _resolveSource(trimmed);
    // Search pressed on a query Recent has already come up empty for: the
    // same answer again is no use, so it does what "Search all" does.
    if (source == _SearchSource.recent && _recentHasNoMatch(trimmed)) {
      source = _SearchSource.all;
    }
    if (source != _source) setState(() => _source = source);
    // A scannable barcode jumps straight to the scanner. From Recent too: it
    // is the source the screen opens on, and it matches names, not barcodes.
    if ((_searchesProducts(source) || source == _SearchSource.recent) &&
        isValidBarcodeCheckDigit(trimmed)) {
      Navigator.of(context).pushNamed(
        NavigationOptions.scannerRoute,
        arguments: ScannerScreenArguments(
          _day,
          _mealType.getIntakeType(),
          initialBarcode: trimmed,
          logTray: _logTray,
          logTime: _logTime,
        ),
      );
      return;
    }
    if (_searchesProducts(source)) {
      _productsBloc.add(LoadProductsEvent(searchString: inputText));
    }
    if (_searchesFood(source)) {
      _foodBloc.add(LoadFoodEvent(searchString: inputText));
    }
    if (source == _SearchSource.recent) {
      // Trimmed, as the other sources do it themselves: phone keyboards add
      // a space after an accepted suggestion.
      _recentMealBloc.add(LoadRecentMealEvent(searchString: trimmed));
    }
    if (source == _SearchSource.favourites) {
      _favouriteMealBloc.add(LoadFavouriteMealEvent(searchString: inputText));
    }
    if (source == _SearchSource.recipes) {
      _recipeMealBloc.add(LoadRecipeMealEvent(searchString: inputText));
    }
  }

  /// Debounced search-as-you-type. Recent filters local intake history; the
  /// remote sources debounce via their own *InputChanged events. "All" searches
  /// products and food together into one merged list.
  void _onSearchChanged(String inputText) {
    final trimmed = inputText.trim();
    final source = _resolveSource(trimmed);
    if (source != _source) setState(() => _source = source);
    if (_searchesProducts(source)) {
      _productsBloc.add(SearchInputChangedEvent(searchString: inputText));
    }
    if (_searchesFood(source)) {
      _foodBloc.add(SearchFoodInputChangedEvent(searchString: inputText));
    }
    if (source == _SearchSource.recent) {
      // Filters the history already in memory rather than re-reading the
      // whole intake box on every keystroke.
      _recentMealBloc.add(RecentMealSearchChangedEvent(searchString: trimmed));
    }
    if (source == _SearchSource.favourites) {
      _favouriteMealBloc.add(LoadFavouriteMealEvent(searchString: inputText));
    }
    if (source == _SearchSource.recipes) {
      _recipeMealBloc.add(LoadRecipeMealEvent(searchString: inputText));
    }
  }

  void _selectSource(_SearchSource source) {
    setState(() {
      _source = source;
      _stickOnRecent = source == _SearchSource.recent;
    });
    final query = _searchStringListener.value;
    if (_searchesProducts(source)) {
      _productsBloc.add(LoadProductsEvent(searchString: query));
    }
    if (_searchesFood(source)) {
      _foodBloc.add(LoadFoodEvent(searchString: query));
    }
    if (source == _SearchSource.recent) {
      _recentMealBloc.add(LoadRecentMealEvent(searchString: query.trim()));
    }
    if (source == _SearchSource.favourites) {
      _favouriteMealBloc.add(LoadFavouriteMealEvent(searchString: query));
    }
    if (source == _SearchSource.recipes) {
      _recipeMealBloc.add(LoadRecipeMealEvent(searchString: query));
    }
  }

  // #576: "Search all" CTA on a filtered-Recent result — switches to the All
  // chip without the user having to find and tap it themselves.
  void _onSearchAllPressed() => _selectSource(_SearchSource.all);

  Widget _buildSourceChips(BuildContext context, AppPalette palette) {
    Widget chip(_SearchSource source, String label) => Padding(
      padding: const EdgeInsets.only(right: Dimens.spacing8),
      child: ChoiceChip(
        label: Text(label),
        selected: _source == source,
        showCheckmark: false,
        onSelected: (_) => _selectSource(source),
      ),
    );
    return Align(
      alignment: Alignment.centerLeft,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            chip(_SearchSource.recent, S.of(context).recentlyAddedLabel),
            Semantics(
              identifier: 'add-meal-source-favourites',
              child: chip(
                _SearchSource.favourites,
                S.of(context).favouritesLabel,
              ),
            ),
            Semantics(
              identifier: 'add-meal-source-recipes',
              child: chip(_SearchSource.recipes, S.of(context).recipesLabel),
            ),
            chip(_SearchSource.all, S.of(context).allItemsLabel),
            chip(_SearchSource.products, S.of(context).searchProductsPage),
            chip(_SearchSource.food, S.of(context).searchFoodPage),
          ],
        ),
      ),
    );
  }

  Widget _resultsHeader(BuildContext context, AppPalette palette) => Container(
    padding: const EdgeInsets.symmetric(vertical: Dimens.spacing4),
    alignment: Alignment.centerLeft,
    // One line at any font size: a second one takes the space of the results.
    child: AutoSizeText(
      S.of(context).searchResultsLabel,
      maxLines: 1,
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

  // Fixed-size and top-aligned: the "All" view returns this inside an
  // Expanded, whose tight constraints would otherwise stretch the
  // indicator across the whole results area.
  static const _pendingSpinner = Align(
    alignment: Alignment.topCenter,
    child: Padding(
      padding: EdgeInsets.only(top: 32),
      child: SizedBox(
        width: 36,
        height: 36,
        child: CircularProgressIndicator(),
      ),
    ),
  );

  Widget _buildResults(BuildContext context, AppPalette palette, String query) {
    switch (_source) {
      case _SearchSource.all:
        // One merged list across product sources; each card already shows its
        // own brand/source, so provenance stays clear.
        return Column(
          children: [
            _resultsHeader(context, palette),
            Expanded(
              child: BlocBuilder<ProductsBloc, ProductsState>(
                bloc: _productsBloc,
                builder: (context, ps) {
                  return BlocBuilder<FoodBloc, FoodState>(
                    bloc: _foodBloc,
                    builder: (context, fs) {
                      // Wait for BOTH sources (OFF and the Supabase backend)
                      // before rendering the merged list — showing whichever
                      // lands first would make results pop in and shift when
                      // the second source arrives. A failed source counts as
                      // answered so one outage doesn't block the other's
                      // results, but it is tracked separately from a genuine
                      // zero-result answer so the two never look the same.
                      if (_productsPending(ps, query) ||
                          _foodPending(fs, query)) {
                        return _pendingSpinner;
                      }
                      // A provider timeout or rate limit doesn't fail the
                      // bloc: the use case falls back to local matches and
                      // flags the gap on the loaded state instead.
                      final productsFailed = ps is ProductsFailedState ||
                          (ps is ProductsLoadedState && ps.remoteSourceFailed);
                      final foodFailed = fs is FoodFailedState ||
                          (fs is FoodLoadedState && fs.remoteSourceFailed);
                      final VoidCallback retryFailed =
                          productsFailed && foodFailed
                          ? _onAllSourcesRefreshButtonPressed
                          : (productsFailed
                                ? _onProductsRefreshButtonPressed
                                : _onFoodRefreshButtonPressed);
                      final products = ps is ProductsLoadedState
                          ? ps.products
                          : const <MealEntity>[];
                      final foods = fs is FoodLoadedState
                          ? fs.food
                          : const <MealEntity>[];
                      // What the user has logged ranks above the rest of
                      // the page, as in each source's own list (#576).
                      final merged = mergeAndRankMeals(
                        products,
                        foods,
                        query,
                        recentlyLogged: {
                          if (ps is ProductsLoadedState)
                            ...ps.recentlyLoggedKeys,
                          if (fs is FoodLoadedState) ...fs.recentlyLoggedKeys,
                        },
                        genericFirst: true,
                        dedupeByValues: true,
                      );
                      final imperial = ps is ProductsLoadedState
                          ? ps.usesImperialUnits
                          : (fs is FoodLoadedState
                                ? fs.usesImperialUnits
                                : false);
                      if (merged.isEmpty) {
                        if (ps is ProductsInitial && fs is FoodInitial) {
                          return const DefaultsResultsWidget();
                        }
                        if (productsFailed && foodFailed) {
                          // Scrollable for the same reason as the partial
                          // branch below: on a landscape phone the space
                          // left in this Expanded is shorter than the error,
                          // which would overflow and push Retry off screen.
                          return SingleChildScrollView(
                            child: ErrorDialog(
                              errorText:
                                  S.of(context).errorFetchingProductData,
                              onRefreshPressed:
                                  _onAllSourcesRefreshButtonPressed,
                              retryIdentifier: 'search-all-retry',
                            ),
                          );
                        }
                        // Exactly one source failed: the other genuinely has
                        // zero matches, so this is not a hard error, but it
                        // is not a confirmed "no results" from both sources
                        // either — say so instead of only offering the
                        // scan/create actions a real zero-result state gets.
                        if (productsFailed || foodFailed) {
                          // SingleChildScrollView, not a plain Column: this
                          // sits directly inside the Expanded above, and
                          // NoResultsWidget alone already relies on its own
                          // internal scroll view to stay overflow-safe on a
                          // short viewport (see the landscape overflow this
                          // screen hit in #165). Stacking a second widget on
                          // top of it without that same protection would
                          // reintroduce that overflow.
                          return SingleChildScrollView(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                PartialResultsNotice(onRetry: retryFailed),
                                NoResultsWidget(
                                  onScanBarcode: _onBarcodeIconPressed,
                                  onCreateCustomFood: () =>
                                      _onCustomAddButtonPressed(imperial),
                                ),
                              ],
                            ),
                          );
                        }
                        return NoResultsWidget(
                          onScanBarcode: _onBarcodeIconPressed,
                          onCreateCustomFood: () =>
                              _onCustomAddButtonPressed(imperial),
                        );
                      }
                      return Column(
                        children: [
                          // Both down with local matches left: say nothing
                          // online answered, not that one source is missing.
                          if (productsFailed || foodFailed)
                            PartialResultsNotice(
                              onRetry: retryFailed,
                              allSourcesDown: productsFailed && foodFailed,
                            ),
                          Expanded(
                            child: Semantics(
                              identifier: 'add-meal-all-list',
                              container: true,
                              child: ListView.builder(
                                itemCount: merged.length,
                                itemBuilder: (context, index) =>
                                    _mealCard(merged[index], imperial),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  );
                },
              ),
            ),
          ],
        );
      case _SearchSource.products:
        return Column(
          children: [
            _resultsHeader(context, palette),
            BlocBuilder<ProductsBloc, ProductsState>(
              bloc: _productsBloc,
              builder: (context, state) {
                if (state is ProductsInitial) {
                  return _productsPending(state, query)
                      ? _pendingSpinner
                      : const Flexible(
                          child: SingleChildScrollView(
                            child: DefaultsResultsWidget(),
                          ),
                        );
                } else if (state is ProductsLoadingState) {
                  return _pendingSpinner;
                } else if (state is ProductsLoadedState) {
                  if (state.products.isEmpty) {
                    return Flexible(
                      child: _productsPending(state, query)
                          ? _pendingSpinner
                          : NoResultsWidget(
                              onScanBarcode: _onBarcodeIconPressed,
                              onCreateCustomFood: () =>
                                  _onCustomAddButtonPressed(
                                    state.usesImperialUnits,
                                  ),
                            ),
                    );
                  }
                  return Flexible(
                    child: Semantics(
                      identifier: 'add-meal-products-list',
                      container: true,
                      child: ListView.builder(
                        itemCount:
                            state.products.length +
                            (state.remoteSourceEmpty ? 1 : 0),
                        itemBuilder: (context, index) {
                          if (index == state.products.length) {
                            return const NoResultsWidget();
                          }
                          return _mealCard(
                            state.products[index],
                            state.usesImperialUnits,
                          );
                        },
                      ),
                    ),
                  );
                } else if (state is ProductsFailedState) {
                  return Flexible(
                    child: ErrorDialog(
                      errorText: S.of(context).errorFetchingProductData,
                      onRefreshPressed: _onProductsRefreshButtonPressed,
                    ),
                  );
                }
                return const SizedBox();
              },
            ),
          ],
        );
      case _SearchSource.food:
        return Column(
          children: [
            _resultsHeader(context, palette),
            BlocBuilder<FoodBloc, FoodState>(
              bloc: _foodBloc,
              builder: (context, state) {
                if (state is FoodInitial) {
                  return _foodPending(state, query)
                      ? _pendingSpinner
                      : const Flexible(
                          child: SingleChildScrollView(
                            child: DefaultsResultsWidget(),
                          ),
                        );
                } else if (state is FoodLoadingState) {
                  return _pendingSpinner;
                } else if (state is FoodLoadedState) {
                  if (state.food.isEmpty) {
                    return Flexible(
                      child: _foodPending(state, query)
                          ? _pendingSpinner
                          : NoResultsWidget(
                              onScanBarcode: _onBarcodeIconPressed,
                              onCreateCustomFood: () =>
                                  _onCustomAddButtonPressed(
                                    state.usesImperialUnits,
                                  ),
                            ),
                    );
                  }
                  return Flexible(
                    child: Semantics(
                      identifier: 'add-meal-food-list',
                      container: true,
                      child: ListView.builder(
                        itemCount:
                          state.food.length + (state.remoteSourceEmpty ? 1 : 0),
                        itemBuilder: (context, index) {
                          if (index == state.food.length) {
                            return const NoResultsWidget();
                          }
                          return _mealCard(
                            state.food[index],
                            state.usesImperialUnits,
                          );
                        },
                      ),
                    ),
                  );
                } else if (state is FoodFailedState) {
                  return Flexible(
                    child: ErrorDialog(
                      errorText: S.of(context).errorFetchingProductData,
                      onRefreshPressed: _onFoodRefreshButtonPressed,
                    ),
                  );
                }
                return const SizedBox();
              },
            ),
          ],
        );
      case _SearchSource.favourites:
        return _buildFavouriteResults(context, query);
      case _SearchSource.recipes:
        return _buildRecipeResults(context, query);
      case _SearchSource.recent:
        return BlocBuilder<RecentMealBloc, RecentMealState>(
          bloc: _recentMealBloc,
          builder: (context, state) {
            if (state is RecentMealInitial) {
              _recentMealBloc.add(const LoadRecentMealEvent(searchString: ""));
              return const SizedBox();
            } else if (state is RecentMealLoadingState) {
              return const Padding(
                padding: EdgeInsets.only(top: 32),
                child: CircularProgressIndicator(),
              );
            } else if (state is RecentMealLoadedState) {
              // All skips queries below minQueryLength, so only offer it
              // once the query is long enough to actually search.
              final onSearchAll = query.trim().length >= minQueryLength
                  ? _onSearchAllPressed
                  : null;
              if (state.recentMeals.isNotEmpty) {
                return Semantics(
                  identifier: 'add-meal-recent-list',
                  container: true,
                  child: ListView.builder(
                    // The keyboard lies over the list (see build), so its
                    // end has to scroll clear of it, and of the log button
                    // that stands on the keyboard while the list has items.
                    padding: EdgeInsets.only(
                      bottom:
                          MediaQuery.viewInsetsOf(context).bottom +
                          _logButtonHeightAboveKeyboard(context),
                    ),
                    itemCount:
                        state.recentMeals.length +
                        (onSearchAll == null ? 0 : 1),
                    itemBuilder: (context, index) {
                      if (index == state.recentMeals.length) {
                        return _searchAllRow(onSearchAll!);
                      }
                      final meal = state.recentMeals[index];
                      return _mealCard(
                        meal,
                        state.usesImperialUnits,
                        // Nothing of this profile's stands behind a shared
                        // food, so there is nothing to remove (#1198).
                        onLongPress: state.sharedMeals.contains(meal)
                            ? null
                            : () => _onRecentMealLongPressed(meal),
                      );
                    },
                  ),
                );
              }
              if (query.trim().isEmpty) {
                // Scrollable: the entry tiles above leave a landscape phone
                // less height here than the hint needs (#165).
                return SingleChildScrollView(
                  child: EmptyHint(
                    icon: Icons.history_rounded,
                    title: S.of(context).noMealsRecentlyAddedLabel,
                  ),
                );
              }
              return NoResultsWidget(
                onScanBarcode: _onBarcodeIconPressed,
                onCreateCustomFood: () =>
                    _onCustomAddButtonPressed(state.usesImperialUnits),
                onSearchAll: onSearchAll,
              );
            } else if (state is RecentMealFailedState) {
              return ErrorDialog(
                errorText: S.of(context).noMealsRecentlyAddedLabel,
                onRefreshPressed: _onRecentMealsRefreshButtonPressed,
              );
            }
            return const SizedBox();
          },
        );
    }
  }

  /// The way on from recent matches that are not the food being looked for:
  /// without it, a short list looks like all there is (#576).
  Widget _searchAllRow(VoidCallback onPressed) => Padding(
    padding: const EdgeInsets.symmetric(vertical: Dimens.spacing8),
    child: Center(
      child: Semantics(
        identifier: 'add-meal-recent-search-all',
        child: OutlinedButton.icon(
          onPressed: onPressed,
          icon: const Icon(Icons.manage_search_rounded),
          label: Text(S.of(context).noResultsSearchAll),
        ),
      ),
    ),
  );

  Widget _buildFavouriteResults(BuildContext context, String query) {
    return BlocBuilder<FavouriteMealBloc, FavouriteMealState>(
      bloc: _favouriteMealBloc,
      builder: (context, state) {
        if (state is FavouriteMealInitial) {
          _favouriteMealBloc.add(LoadFavouriteMealEvent(searchString: query));
          return const SizedBox();
        } else if (state is FavouriteMealLoadingState) {
          return const Padding(
            padding: EdgeInsets.only(top: 32),
            child: CircularProgressIndicator(),
          );
        } else if (state is FavouriteMealLoadedState) {
          if (state.favourites.isNotEmpty) {
            return Semantics(
              identifier: 'add-meal-favourites-list',
              container: true,
              child: ListView.builder(
                itemCount: state.favourites.length,
                itemBuilder: (context, index) =>
                    _mealCard(state.favourites[index], state.usesImperialUnits),
              ),
            );
          }
          if (query.trim().isEmpty) {
            // Scrollable for the same reason as the empty Recent hint.
            return SingleChildScrollView(
              child: EmptyHint(
                icon: Icons.star_outline_rounded,
                title: S.of(context).favouritesEmptyTitle,
                subtitle: S.of(context).favouritesEmptySubtitle,
              ),
            );
          }
          return NoResultsWidget(
            onScanBarcode: _onBarcodeIconPressed,
            onCreateCustomFood: () =>
                _onCustomAddButtonPressed(state.usesImperialUnits),
          );
        } else if (state is FavouriteMealFailedState) {
          return ErrorDialog(
            errorText: S.of(context).errorLoadingFavourites,
            onRefreshPressed: _onFavouritesRefreshButtonPressed,
            retryIdentifier: 'add-meal-favourites-retry',
          );
        }
        return const SizedBox();
      },
    );
  }

  /// Every saved recipe, A to Z (#1284); the query filters it. A row is the
  /// same card search shows, so tapping it opens the same detail page.
  Widget _buildRecipeResults(BuildContext context, String query) {
    return BlocBuilder<RecipeMealBloc, RecipeMealState>(
      bloc: _recipeMealBloc,
      builder: (context, state) {
        if (state is RecipeMealInitial) {
          _recipeMealBloc.add(LoadRecipeMealEvent(searchString: query));
          return const SizedBox();
        } else if (state is RecipeMealLoadingState) {
          return const Padding(
            padding: EdgeInsets.only(top: 32),
            child: CircularProgressIndicator(),
          );
        } else if (state is RecipeMealLoadedState) {
          if (state.recipes.isNotEmpty) {
            return Semantics(
              identifier: 'add-meal-recipes-list',
              container: true,
              child: ListView.builder(
                // Clear of the keyboard and the log button, as in Recently.
                padding: EdgeInsets.only(
                  bottom:
                      MediaQuery.viewInsetsOf(context).bottom +
                      _logButtonHeightAboveKeyboard(context),
                ),
                itemCount: state.recipes.length,
                itemBuilder: (context, index) =>
                    _mealCard(state.recipes[index], state.usesImperialUnits),
              ),
            );
          }
          if (query.trim().isEmpty) {
            // Scrollable for the same reason as the empty Recent hint.
            return SingleChildScrollView(
              child: EmptyHint(
                icon: Icons.menu_book_rounded,
                title: S.of(context).recipesEmptyLabel,
                subtitle: S.of(context).recipesEmptyHint,
              ),
            );
          }
          return NoResultsWidget(
            onScanBarcode: _onBarcodeIconPressed,
            onCreateCustomFood: () =>
                _onCustomAddButtonPressed(state.usesImperialUnits),
          );
        } else if (state is RecipeMealFailedState) {
          return ErrorDialog(
            errorText: S.of(context).recipesLoadErrorLabel,
            onRefreshPressed: _onRecipesRefreshButtonPressed,
            retryIdentifier: 'add-meal-recipes-retry',
          );
        }
        return const SizedBox();
      },
    );
  }

  void _onBarcodeIconPressed() {
    Navigator.of(context).pushNamed(
      NavigationOptions.scannerRoute,
      arguments: ScannerScreenArguments(
        _day,
        _mealType.getIntakeType(),
        logTray: _logTray,
        logTime: _logTime,
      ),
    );
  }

  /// A search result, wired to this screen's list: opening it adds there,
  /// and its + adds the default amount without opening it.
  Widget _mealCard(
    MealEntity meal,
    bool usesImperialUnits, {
    VoidCallback? onLongPress,
  }) => MealItemCard(
    day: _day,
    mealEntity: meal,
    addMealType: _mealType,
    usesImperialUnits: usesImperialUnits,
    logTray: _logTray,
    onQuickAdd: () => _onQuickAddToTray(meal, usesImperialUnits),
    onLongPress: onLongPress,
    logTime: _logTime,
  );

  /// #1198: a long press on a Recently row offers to take the food off the
  /// list, the way a long press on a diary entry offers to delete it. Only
  /// the row goes — see [HideRecentMealUsecase].
  Future<void> _onRecentMealLongPressed(MealEntity meal) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => const RemoveFromRecentDialog(),
    );
    if (confirmed != true || !mounted) return;
    try {
      await locator<HideRecentMealUsecase>().hide(meal);
    } catch (e, stackTrace) {
      _log.severe('Removing a food from Recently failed', e, stackTrace);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(S.of(context).recentRemoveFailedLabel)),
      );
      return;
    }
    if (!mounted) return;
    _recentMealBloc.add(
      LoadRecentMealEvent(searchString: _searchStringListener.value),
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
    final state = _addMealBloc.state;
    final item = defaultLogTrayItem(
      context,
      meal,
      usesImperialUnits: usesImperialUnits,
      defaultToRawFoodUnits:
          state is AddMealLoadedState && state.defaultToRawFoodUnits,
    );
    if (item == null) {
      // Missing the values an amount needs; the detail screen says so.
      Navigator.of(context).pushNamed(
        NavigationOptions.mealDetailRoute,
        arguments: MealDetailScreenArguments(
          meal,
          _mealType.getIntakeType(),
          _day,
          usesImperialUnits,
          logTray: _logTray,
          logTime: _logTime,
        ),
      );
      return;
    }
    // No snackbar: the count on the log button is the confirmation, and a
    // snackbar would sit over the next result someone is about to tap.
    _logTray.add(item);
  }

  /// Reopens a row's food with its amount; saving there changes the row.
  void _onEditTrayItem(LogTrayItem item) {
    final state = _addMealBloc.state;
    final usesImperialUnits =
        state is AddMealLoadedState && state.usesImperialUnits;
    Navigator.of(context).pushNamed(
      NavigationOptions.mealDetailRoute,
      arguments: MealDetailScreenArguments(
        item.meal,
        _mealType.getIntakeType(),
        _day,
        usesImperialUnits,
        logTray: _logTray,
        editingTrayItem: item,
        logTime: _logTime,
      ),
    );
  }

  /// The full record behind a thin Open Food Facts search hit, so the +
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
    final messenger = ScaffoldMessenger.of(context);
    final s = S.of(context);
    final written = <LogTrayItem>[];
    // One stamp for the whole list: `addIntake` takes its own per item, so
    // after a switch the items left would go to the other profile.
    final startedOn = ProfileStamp.now();
    var profileChanged = false;
    try {
      // Sequential, not concurrent: the tracked-day totals are a
      // read-modify-write, and overlapping writes would lose updates.
      for (final item in _logTray.items) {
        if (!startedOn.isCurrent ||
            !await mealDetailBloc.addIntake(
              context,
              item.unit,
              item.amount.toString(),
              type,
              item.meal,
              _day,
            )) {
          profileChanged = true;
          break;
        }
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
    if (profileChanged) {
      // Said even if the switch has already replaced this screen.
      messenger
        ..removeCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(s.infoIntakeProfileChangedLabel)),
        );
      if (!mounted) return;
      _logTray.removeAll(written);
      setState(() => _logging = false);
      return;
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

  /// Snap meal and Describe both end on the review screen: a photo or a
  /// description becomes rows the user checks before anything is logged.
  Future<void> _openBulkAdd({
    String? initialText,
    bool startWithPhoto = false,
  }) async {
    final state = _addMealBloc.state;
    final before = _logTray.length;
    await Navigator.of(context).pushNamed(
      NavigationOptions.bulkAddRoute,
      arguments: BulkAddScreenArguments(
        _mealType.getIntakeType(),
        _day,
        state is AddMealLoadedState && state.usesImperialUnits,
        initialText: initialText,
        startWithPhoto: startWithPhoto,
        logTray: _logTray,
        logTime: _logTime,
      ),
    );
    // The review screen can open the AI settings, where the features can be
    // hidden or shown again.
    await _refreshAiHidden();
    // The description has become rows on the list; the panel that held it
    // has done its job.
    if (mounted && _logTray.length > before && _describeOpen) {
      setState(() => _describeOpen = false);
    }
  }

  /// Whether this screen adds to today, with days that start
  /// [dayStartOffsetMinutes] after midnight.
  bool _isToday(int dayStartOffsetMinutes) =>
      DayBoundaryCalc.isMomentInLogicalDayMinutes(
        DayBoundaryCalc.currentLogicalDayMinutes(dayStartOffsetMinutes),
        _day,
        dayStartOffsetMinutes,
      );

  /// Copies foods of yesterday into a meal of today: all that were picked, or
  /// none.
  Future<void> _reuseYesterday() async {
    // The profile the foods belong to, before the dialogs give a profile
    // switch the chance to land.
    final startedOn = ProfileStamp.now();
    final messenger = ScaffoldMessenger.of(context);
    final s = S.of(context);
    void report(String message) =>
        messenger.showSnackBar(SnackBar(content: Text(message)));
    setState(() => _logging = true);
    try {
      final config = await locator<GetConfigUsecase>().getConfig();
      // The day can have passed since the button was drawn; this hides it.
      if (!mounted || !_isToday(config.dayStartOffsetTotalMinutes)) return;
      final day = _day;
      final today = DayBoundaryCalc.currentLogicalDayMinutes(
        config.dayStartOffsetTotalMinutes,
      );
      // Calendar arithmetic, not 24 hours: yesterday can span a DST change.
      final yesterday = DateTime(today.year, today.month, today.day - 1);
      final intakes = await _intakesOf(yesterday, config);
      if (!mounted) return;
      final selected = await showDialog<List<IntakeEntity>>(
        context: context,
        builder: (_) => YesterdayFoodsDialog(
          day: yesterday,
          intakes: intakes,
          usesImperialUnits: config.usesImperialFoodUnits,
        ),
      );
      if (selected == null || selected.isEmpty || !mounted) return;
      final destination = await showDialog<AddMealType>(
        context: context,
        builder: (_) => CopyDialog(
          initialValue: _mealType,
          destinationDay: today,
          extraMealTypes: [
            for (final name in config.extraMeals)
              AddMealType(IntakeTypeEntity.extra(name)),
          ],
        ),
      );
      if (destination == null || !mounted) return;
      await _copyToToday(selected, destination, day, startedOn, report, s);
    } catch (error, stackTrace) {
      _log.warning('Reading the foods of yesterday failed', error, stackTrace);
      report(s.reuseYesterdayLoadFailedLabel);
    } finally {
      if (mounted) setState(() => _logging = false);
    }
  }

  /// What was logged on [day] by meal, the extra meals (#1562) after the four
  /// usual ones.
  Future<Map<AddMealType, List<IntakeEntity>>> _intakesOf(
    DateTime day,
    ConfigEntity config,
  ) async {
    final repository = locator<IntakeRepository>();
    final extraMeals = ExtraMealSection.build(
      configured: config.extraMeals,
      dayIntakes: await repository.getExtraMealIntakesByDate(
        day,
        dayStartOffsetHours: config.dayStartOffsetHours,
        dayStartOffsetMinutes: config.dayStartOffsetMinutes,
      ),
    );
    return {
      for (final type in AddMealType.values)
        type: await repository.getIntakeByDateAndType(
          type.getIntakeType(),
          day,
          dayStartOffsetHours: config.dayStartOffsetHours,
          dayStartOffsetMinutes: config.dayStartOffsetMinutes,
        ),
      for (final meal in extraMeals) AddMealType(meal.type): meal.intakes,
    };
  }

  Future<void> _copyToToday(
    List<IntakeEntity> intakes,
    AddMealType destination,
    DateTime day,
    ProfileStamp startedOn,
    void Function(String message) report,
    S s,
  ) async {
    var stored = false;
    try {
      stored = await locator<MealDetailBloc>().copyIntakes(
        intakes,
        destination.getIntakeType(),
        day,
        startedOn: startedOn,
      );
      report(
        stored ? s.infoAddedIntakeLabel : s.infoIntakeProfileChangedLabel,
      );
    } catch (error, stackTrace) {
      _log.severe('Copying the foods of yesterday failed', error, stackTrace);
      // Some of the copies are still there.
      stored = error is CopyNotUndoneException;
      report(
        stored ? s.copyToProfileFailedSnackbar : s.infoIntakeNotSavedLabel,
      );
    }
    _refreshLoggedDays(stored ? intakes.length : 0);
  }

  void _onQuickAddPressed() {
    showQuickAddBottomSheet(
      context,
      intakeType: _mealType.getIntakeType(),
      day: _day,
      logTray: _logTray,
    );
  }

  void _onCustomAddButtonPressed(bool usesImperialUnits) {
    showCreateCustomFoodDialog(
      context,
      onConfirm: () => _openEditMealScreen(usesImperialUnits),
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
        logTime: _logTime,
      ),
    );
  }
}

class AddMealScreenArguments {
  final AddMealType mealType;
  final DateTime day;

  /// The moment the screen logs with: [day], until another is picked. Kept
  /// here so that others can see which day a screen left open is for; the
  /// screen disposes it.
  late final logTime = LogTime(day);

  AddMealScreenArguments(this.mealType, this.day);
}

enum _SearchSource { recent, favourites, recipes, all, products, food }
