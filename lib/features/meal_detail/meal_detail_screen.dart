import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/kept_barcode_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/ai_estimate_label.dart';
import 'package:opennutritracker/core/presentation/widgets/meal_value_unit_text.dart';
import 'package:opennutritracker/core/presentation/widgets/image_full_screen.dart';
import 'package:opennutritracker/core/presentation/widgets/user_image.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/utils/calc/unit_calc.dart';
import 'package:opennutritracker/core/utils/energy_display.dart';
import 'package:opennutritracker/core/utils/energy_macros_visibility.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/highlighted_nutrients.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/demo/unsplash_attribution.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/user_image_storage.dart';
import 'package:opennutritracker/features/add_meal/presentation/log_time.dart';
import 'package:opennutritracker/features/add_meal/presentation/log_tray.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/favourite_toggle_button.dart';
import 'package:opennutritracker/features/edit_meal/presentation/edit_meal_screen.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/daily_kcal_overview.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_detail_bottom_sheet.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_detail_macro_nutrients.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_detail_nutriments_table.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/food_source_attribution.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_info_button.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_placeholder.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_refresh_button.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_title_expanded.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/off_disclaimer.dart';
import 'package:opennutritracker/features/meal_detail/util/default_amount.dart';
import 'package:opennutritracker/features/meal_detail/util/last_portion.dart';
import 'package:opennutritracker/features/meal_detail/util/package_portion.dart';
import 'package:opennutritracker/features/trends/presentation/widgets/nutrient_trend_card.dart';
import 'package:opennutritracker/generated/l10n.dart';

class MealDetailScreen extends StatefulWidget {
  const MealDetailScreen({super.key});

  @override
  State<MealDetailScreen> createState() => _MealDetailScreenState();
}

class _MealDetailScreenState extends State<MealDetailScreen> {
  static const _containerSize = 350.0;

  final log = Logger('ItemDetailScreen');

  late MealDetailBloc _mealDetailBloc;
  final _scrollController = ScrollController();

  /// How tall the sheet with the amount and Add is right now.
  final _sheetHeight = ValueNotifier<double>(0);

  late MealEntity meal;

  /// When the food was eaten, which the sheet's date and time chips change.
  /// The add-food screen's own when this screen was opened from it, so a
  /// food sent to its list is logged with the time picked here; otherwise
  /// one of this screen's, starting from the day it was opened for.
  late LogTime _logTime;

  /// The [LogTime] this screen was handed, to hand on; null when
  /// [_logTime] is its own.
  LogTime? _sharedLogTime;
  late IntakeTypeEntity intakeTypeEntity;

  final quantityTextController = TextEditingController();
  late bool _usesImperialUnits;
  LogTray? _logTray;
  LogTrayItem? _editingTrayItem;
  KeptBarcodeEntity? _keptBarcode;
  TypedAmount? _typedAmount;
  bool _showMicronutrients = false;
  // #1126: preloaded from `ConfigEntity.defaultToRawFoodUnits`. False keeps
  // the pre-existing "serving wins whenever one exists" default; true
  // steers `_applyInitialSelection` to grams/oz (or ml/fl oz) instead.
  bool _defaultToRawFoodUnits = false;

  String _initialUnit = "";
  String _initialQuantity = "";

  /// The last time this food was logged (#1265), once the lookup returns.
  /// `_applyInitialSelection` opens on its amount when the food still
  /// offers its unit.
  IntakeEntity? _lastIntake;

  // Set on the first didChangeDependencies pass, which is the only one that
  // reads the route arguments and requests hydration (see there).
  bool _argumentsRead = false;

  /// The photographer of a demo food's stored photo, null for a user's own.
  Future<({String name, String profileUrl})?>? _photoCredit;
  bool _userChangedSelection = false;

  /// True while `_applyInitialSelection` is running. The bottom sheet's
  /// text-change listener echoes every write to `quantityTextController`
  /// back through [onQuantityOrUnitChanged], including the ones this
  /// method makes itself, and its `widget.selectedUnit` is the last
  /// rendered value — not the unit we're currently switching to. Without
  /// this guard the echo would (a) dispatch a stale-unit UpdateKcalEvent
  /// on top of the explicit one below, (b) flip [_userChangedSelection]
  /// to true although nobody touched anything, and (c) call
  /// `_scrollToCalorieText` on open — enough scroll to collapse the app
  /// bar and push the product image out of view.
  bool _applyingInitialSelection = false;

  // Scroll distance from expandedHeight down to the collapsed SliverAppBar
  // (toolbar + bottom bar): 268-124 with the DailyKcalOverview bottom bar,
  // 200-56 without it — always 144 either way, so no need to key it off
  // dayKcalGoal.
  static const double _collapseScrollThreshold = 144.0;
  bool _showAppBarTitle = false;

  /// How a refresh ended, until the user has been told.
  MealRefreshResult? _unreportedRefresh;

  @override
  void initState() {
    _mealDetailBloc = locator<MealDetailBloc>();
    _loadDetailPreferences();
    _scrollController.addListener(_handleScroll);
    super.initState();
  }

  @override
  void dispose() {
    if (_argumentsRead) {
      _logTime.removeListener(_onLogTimeChanged);
      // Its own only; the add-food screen's outlives this screen.
      if (_sharedLogTime == null) _logTime.dispose();
    }
    _scrollController.removeListener(_handleScroll);
    _scrollController.dispose();
    _sheetHeight.dispose();
    quantityTextController.dispose();
    super.dispose();
  }

  /// The banner counts the food against the day it will be logged to.
  void _onLogTimeChanged() =>
      _mealDetailBloc.add(LoadDailyTotalsEvent(_logTime.value));

  void _handleScroll() {
    final show = _scrollController.offset >= _collapseScrollThreshold - 4;
    if (show != _showAppBarTitle) {
      setState(() => _showAppBarTitle = show);
    }
  }

  Future<void> _loadDetailPreferences() async {
    final config = await locator<GetConfigUsecase>().getConfig();
    if (!mounted) return;
    final wasSelectionInitialised = _initialUnit != "";
    setState(() {
      _showMicronutrients = config.showMicronutrients;
      _defaultToRawFoodUnits = config.defaultToRawFoodUnits;
    });
    // #1126: the config read is async, so `_applyInitialSelection` may have
    // already run with the fallback default of "prefer serving". Re-pick
    // if the user hasn't touched selection yet, so opting into raw units
    // still switches the very first render's dropdown to grams/oz.
    if (wasSelectionInitialised &&
        _defaultToRawFoodUnits &&
        !_userChangedSelection) {
      _initialUnit = "";
      _initialQuantity = "";
      _applyInitialSelection();
    }
  }

  @override
  void didChangeDependencies() {
    // `ModalRoute.of` re-runs this whenever a route is pushed over or popped
    // off this screen — the unit dropdown's own menu included — so the
    // arguments are read once. Re-reading `meal` on every pass handed the
    // thin search hit back to the sheet the moment the dropdown opened,
    // after hydration had already swapped in the full record: the serving
    // entry the user then tapped was no longer in the rebuilt list and the
    // button went blank (#1216).
    if (!_argumentsRead) {
      final args =
          ModalRoute.of(context)?.settings.arguments
              as MealDetailScreenArguments;
      meal = args.mealEntity;
      _sharedLogTime = args.logTime;
      _logTime = args.logTime ?? LogTime(args.day);
      _logTime.addListener(_onLogTimeChanged);
      intakeTypeEntity = args.intakeTypeEntity;
      _usesImperialUnits = args.usesImperialUnits;
      _logTray = args.logTray;
      _editingTrayItem = args.editingTrayItem;
      _keptBarcode = args.keptBarcode;
      if (_keptBarcode != null) _mealDetailBloc.readsAgainAfterLog = false;
      _typedAmount = args.typedAmount ?? args.keptBarcode?.typedAmount;
      _argumentsRead = true;
      final localImagePath = meal.localImagePath;
      if (localImagePath != null) {
        _photoCredit = UserImageStorage.readCredit(localImagePath);
      }
      _applyEditedSelection();

      // Thin OFF search results get hydrated to the full product record
      // (serving fields + micronutrients) once, in the background; the
      // listener in build() swaps the displayed meal in when it arrives.
      _mealDetailBloc.add(HydrateMealEvent(meal));

      // A row reopened from the To-log list already has its amount.
      if (_editingTrayItem == null) _loadLastIntake();
    }

    _mealDetailBloc.add(LoadDailyTotalsEvent(_logTime.value));

    _applyInitialSelection();

    if (_unreportedRefresh != null) {
      // A snackbar cannot be shown while the tree is being built.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _reportRefresh();
      });
    }

    super.didChangeDependencies();
  }

  /// Looks up the last time this food was logged and, if the user has not
  /// picked an amount meanwhile, re-picks the defaults so it opens on that
  /// amount instead (#1265).
  Future<void> _loadLastIntake() async {
    final last = await _mealDetailBloc.lastIntakeOf(meal);
    if (!mounted || last == null || _userChangedSelection) return;
    _lastIntake = last;
    _initialUnit = "";
    _initialQuantity = "";
    _applyInitialSelection();
  }

  /// Opened from a row on the To-log list, or for a barcode kept with an
  /// amount: start from that amount, and mark it as the user's choice so
  /// neither the raw-units preference nor hydration replaces it with a
  /// default.
  ///
  /// A unit the dropdown does not list for this food — a Describe row's
  /// second portion — opens as its weight in g/ml instead, which is the same
  /// amount and keeps the dropdown valid.
  void _applyEditedSelection() {
    final item = _editingTrayItem;
    String unit;
    double quantity;
    if (item != null && item.canChangeAmount) {
      unit = item.selectedUnit!;
      quantity = item.quantity!;
      if (!offersUnit(meal, unit)) {
        unit = _baseUnitFor(meal);
        // A row whose food has since lost its weight cannot be converted.
        quantity = meal.isCountedInServings ? 1 : item.amount;
      }
    } else if (_typedAmount case final typed?) {
      (unit, quantity) = _amountOf(typed);
    } else {
      return;
    }
    _initialUnit = unit;
    _initialQuantity = quantity.toQuantityText();
    _userChangedSelection = true;
    _applyingInitialSelection = true;
    try {
      quantityTextController.text = _initialQuantity;
    } finally {
      _applyingInitialSelection = false;
    }
    _mealDetailBloc.add(
      UpdateKcalEvent(
        meal: meal,
        totalQuantity: _initialQuantity,
        selectedUnit: _initialUnit,
      ),
    );
  }

  /// The amount of [typed] in a unit the dropdown offers for [meal]. Ounces
  /// become oz or fl oz with the food's shape; a food whose shape is unknown
  /// is measured in g/ml only. A food without a weight cannot take a weighed
  /// amount (#1751), so it opens on one serving.
  (String, double) _amountOf(TypedAmount typed) {
    final amount = typed.value;
    if (meal.isCountedInServings) return (_baseUnitFor(meal), 1);
    if (!typed.inOunces) return (_baseUnitFor(meal), amount);
    if (meal.isLiquid) return (UnitDropdownItem.flOz.toString(), amount);
    if (meal.isSolid) return (UnitDropdownItem.oz.toString(), amount);
    return (UnitDropdownItem.gml.toString(), UnitCalc.ozToG(amount));
  }

  /// The g, ml or g/ml unit the dropdown always offers for [meal], or a
  /// serving where that is the only unit it has.
  static String _baseUnitFor(MealEntity meal) => meal.isCountedInServings
      ? UnitDropdownItem.serving.toString()
      : meal.isLiquid
      ? UnitDropdownItem.ml.toString()
      : meal.isSolid
      ? UnitDropdownItem.g.toString()
      : UnitDropdownItem.gml.toString();

  /// Pick the default unit and quantity. A food logged before opens on the
  /// amount it was last logged with, when it still offers that unit (#1265).
  /// Otherwise, see [defaultAmountOf]. Guarded so it only runs while the user
  /// hasn't chosen yet, and re-run after hydration reveals serving values.
  void _applyInitialSelection() {
    final lastPortion = _initialUnit == "" && _initialQuantity == ""
        ? lastPortionFor(meal, _lastIntake)
        : null;
    if (lastPortion != null) {
      _initialUnit = lastPortion.unit;
      _initialQuantity = lastPortion.quantity;
      _applyingInitialSelection = true;
      try {
        quantityTextController.text = _initialQuantity;
      } finally {
        _applyingInitialSelection = false;
      }
      _mealDetailBloc.add(
        UpdateKcalEvent(
          meal: meal,
          totalQuantity: _initialQuantity,
          selectedUnit: _initialUnit,
        ),
      );
      return;
    }

    final initial = defaultAmountOf(
      meal,
      usesImperialUnits: _usesImperialUnits,
      defaultToRawFoodUnits: _defaultToRawFoodUnits,
    );

    _applyingInitialSelection = true;
    try {
      if (_initialUnit == "") {
        _initialUnit = initial.unit;
        _mealDetailBloc.add(
          UpdateKcalEvent(meal: meal, selectedUnit: _initialUnit),
        );
      }

      if (_initialQuantity == "") {
        _initialQuantity = initial.quantity.toQuantityText();
        quantityTextController.text = _initialQuantity;
        // The unit rides along, not just the quantity: on the re-pick after
        // hydration the bottom sheet is already listening to the controller,
        // and the write above echoes back through onQuantityOrUnitChanged
        // with the unit the sheet last rendered (#1216). That echo is also
        // what `_applyingInitialSelection` makes `onQuantityOrUnitChanged`
        // ignore, so neither the stale unit nor the phantom
        // `_userChangedSelection` flip nor the scroll reaches the screen.
        _mealDetailBloc.add(
          UpdateKcalEvent(
            meal: meal,
            totalQuantity: quantityTextController.text,
            selectedUnit: _initialUnit,
          ),
        );
      }
    } finally {
      _applyingInitialSelection = false;
    }
  }

  /// Apply the full product, hydrated or refreshed, to the screen. If the
  /// user hasn't touched the quantity/unit yet, re-pick the defaults (so
  /// serving becomes the default now that serving data exists); otherwise
  /// just recompute totals against the fuller nutriments while keeping the
  /// user's selection.
  void _onMealHydrated(MealEntity full) {
    final previous = _mealDetailBloc.state;
    setState(() => meal = full);
    if (_userChangedSelection && !offersUnit(meal, previous.selectedUnit)) {
      // The full record changed the food's shape — a thin hit read as a
      // solid turns out to be a drink — and the kept unit is no longer in
      // the dropdown. Keep the amount, in the unit it now offers.
      final amount = previous.totalQuantityConverted.toLenientDoubleOrNull();
      final unit = _baseUnitFor(meal);
      final quantity = amount == null
          ? quantityTextController.text
          : amount.toQuantityText();
      _applyingInitialSelection = true;
      try {
        quantityTextController.text = quantity;
      } finally {
        _applyingInitialSelection = false;
      }
      _mealDetailBloc.add(
        UpdateKcalEvent(
          meal: meal,
          totalQuantity: quantity,
          selectedUnit: unit,
        ),
      );
    } else if (_userChangedSelection) {
      _mealDetailBloc.add(
        UpdateKcalEvent(
          meal: meal,
          totalQuantity: quantityTextController.text,
          selectedUnit: _mealDetailBloc.state.selectedUnit,
        ),
      );
    } else {
      _initialUnit = "";
      _initialQuantity = "";
      _applyInitialSelection();
    }
  }

  /// Shows the record a refresh fetched (#677), keeping an amount the user
  /// picked, and says how the refresh ended. A failed one changes nothing.
  void _onRefreshEnded(MealRefreshResult result) {
    if (result is MealRefreshed) _onMealHydrated(result.meal);
    _unreportedRefresh = result;
    _reportRefresh();
  }

  /// Waits while something is open over the page: over the edit form, which
  /// still holds the old figures, "updated" would be about the wrong page.
  /// [didChangeDependencies] runs again when the page is back on top.
  void _reportRefresh() {
    final result = _unreportedRefresh;
    if (result == null || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
    _unreportedRefresh = null;

    final s = S.of(context);
    // It covers Add, which is what comes next after a correction, so success
    // is said for a shorter time than usual.
    final (message, seconds) = switch (result) {
      MealRefreshed() => (s.mealDetailRefreshedSnackbar, 2),
      MealRefreshNotFound() => (s.errorProductNotFound, 4),
      MealRefreshFailed() => (s.errorFetchingProductData, 4),
    };
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(duration: Duration(seconds: seconds), content: Text(message)),
      );
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<MealDetailBloc, MealDetailState>(
      bloc: _mealDetailBloc,
      listenWhen: (prev, curr) =>
          curr.refreshResult != null &&
          !identical(curr.refreshResult, prev.refreshResult),
      listener: (context, state) => _onRefreshEnded(state.refreshResult!),
      child: _buildPage(context),
    );
  }

  Widget _buildPage(BuildContext context) {
    // Built here rather than inside the Builder below, so the frames of the
    // keyboard animation reuse them instead of rebuilding the whole page.
    final body = SafeArea(
      top: false,
      child: BlocBuilder<MealDetailBloc, MealDetailState>(
        bloc: _mealDetailBloc,
        builder: (context, state) {
          if (state is MealDetailInitial) {
            return _getLoadedContent(
              context,
              state.totalQuantityConverted,
              state.totalKcal,
              state.totalCarbs,
              state.totalFat,
              state.totalProtein,
              state.selectedUnit,
              state.dayKcalConsumed,
              // Without a goal the bar with the day's calories and the
              // space it takes are left out.
              shownNutrients(context).energy ? state.dayKcalGoal : 0,
              state.isHydrating,
            );
          }
          return const Center(child: CircularProgressIndicator());
        },
      ),
    );
    final sheet = BlocSelector<MealDetailBloc, MealDetailState, String>(
      bloc: _mealDetailBloc,
      selector: (state) => state.selectedUnit,
      builder: (context, selectedUnit) {
        return MealDetailBottomSheet(
          product: meal,
          day: _logTime.value,
          logTime: _logTime,
          intakeTypeEntity: intakeTypeEntity,
          selectedUnit: selectedUnit,
          usesImperialUnits: _usesImperialUnits,
          mealDetailBloc: _mealDetailBloc,
          quantityTextController: quantityTextController,
          onQuantityOrUnitChanged: onQuantityOrUnitChanged,
          logTray: _logTray,
          editingTrayItem: _editingTrayItem,
          keptBarcode: _keptBarcode,
        );
      },
    );
    return BlocListener<MealDetailBloc, MealDetailState>(
      bloc: _mealDetailBloc,
      listenWhen: (prev, curr) =>
          curr.hydratedMeal != null && curr.hydratedMeal != prev.hydratedMeal,
      listener: (context, state) => _onMealHydrated(state.hydratedMeal!),
      // The Scaffold fills the screen so its canvas colour paints behind the
      // status bar and the home indicator. A SafeArea around it left those
      // insets unpainted, and they showed black. The pinned SliverAppBar
      // clears the status bar, and the SafeArea on the body keeps the content
      // clear of the side insets in landscape.
      //
      // The Builder takes the MediaQuery dependency the bottom sheet needs.
      // On this State's own context, every frame of the keyboard animation
      // would run didChangeDependencies and reload the day's totals.
      child: Builder(
        builder: (context) => Scaffold(
          backgroundColor:
              (Theme.of(context).brightness == Brightness.dark
                      ? AppPalette.dark
                      : AppPalette.light)
                  .canvas,
          body: body,
          // Scaffold strips the bottom padding from the bottom sheet's
          // MediaQuery, so the sheet's BottomSheetSafeArea would see none and
          // leave Add behind the home indicator. Hand it the screen's insets
          // back: its surface still paints behind the indicator, its content
          // sits above it.
          bottomSheet: MediaQuery(
            data: MediaQuery.of(context),
            child: _HeightReporter(height: _sheetHeight, child: sheet),
          ),
        ),
      ),
    );
  }

  Widget _getLoadedContent(
    BuildContext context,
    String totalQuantity,
    double totalKcal,
    double totalCarbs,
    double totalFat,
    double totalProtein,
    String selectedUnit,
    double dayKcalConsumed,
    double dayKcalGoal,
    bool isHydrating,
  ) {
    final double dayTotalHeight = dayKcalGoal > 0
        ? DailyKcalOverview.heightOf(context)
        : 0;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final shown = shownNutrients(context);
    final highlighted = highlightedNutrients(context);
    return CustomScrollView(
      controller: _scrollController,
      slivers: [
        SliverAppBar(
          pinned: true,
          backgroundColor: palette.surface,
          surfaceTintColor: Colors.transparent,
          expandedHeight: 200 + dayTotalHeight,
          // The real toolbar title slot, not FlexibleSpaceBar.title: that
          // widget bottom-anchors itself within the whole flexible-space
          // stack (which includes the `bottom` bar's height), so with the
          // DailyKcalOverview bottom bar present it renders underneath that
          // bar instead of in the visible toolbar row.
          title: AnimatedOpacity(
            opacity: _showAppBarTitle ? 1.0 : 0.0,
            duration: const Duration(milliseconds: 200),
            child: Text(
              meal.name ?? '',
              style: Theme.of(context)
                  .textTheme
                  .titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          bottom: PreferredSize(
            preferredSize: Size.fromHeight(dayTotalHeight),
            child: DailyKcalOverview(
              dayKcalConsumed: dayKcalConsumed,
              dayKcalGoal: dayKcalGoal,
              currentSelectionKcal: totalKcal,
            ),
          ),
          flexibleSpace: FlexibleSpaceBar(
            background: Padding(
              padding: EdgeInsets.only(bottom: dayTotalHeight),
              child: MealTitleExpanded(
                meal: meal,
                usesImperialUnits: _usesImperialUnits,
              ),
            ),
          ),
          actions: [
            FavouriteToggleButton(
              meal: meal,
              semanticsIdentifier: 'meal-detail-favourite',
            ),
            Semantics(
              identifier: 'meal-detail-edit',
              child: IconButton(
                // The editor saves what it is given as the full record, so it
                // must not open on a search hit that is still being filled in
                // (#1597). A failed load ends the wait too.
                onPressed: isHydrating
                    ? null
                    : () {
                        Navigator.of(context).pushNamed(
                          NavigationOptions.editMealRoute,
                          arguments: EditMealScreenArguments(
                            _logTime.value,
                            meal,
                            intakeTypeEntity,
                            _usesImperialUnits,
                            logTray: _logTray,
                            editingTrayItem: _editingTrayItem,
                            keptBarcode: _keptBarcode,
                            logTime: _sharedLogTime,
                          ),
                        );
                      },
                icon: const Icon(Icons.edit_rounded),
                tooltip: S.of(context).editMealLabel,
              ),
            ),
          ],
        ),
        SliverList(
          delegate: SliverChildListDelegate([
            const SizedBox(height: 16),
            Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(80),
                child: GestureDetector(
                  onTap: () {
                    Navigator.of(context).pushNamed(
                      NavigationOptions.imageFullScreenRoute,
                      arguments: ImageFullScreenArguments(
                        meal.mainImageUrl ?? "",
                        localImagePath: meal.localImagePath,
                      ),
                    );
                  },
                  child: Hero(
                    tag: ImageFullScreen.fullScreenHeroTag,
                    // A recipe's or custom meal's own photo fills the slot
                    // (#675).
                    child: meal.localImagePath != null
                        ? UserImage(
                            storedPath: meal.localImagePath!,
                            width: 250,
                            height: 250,
                            fallback: const MealPlaceholder(),
                          )
                        : CachedNetworkImage(
                            width: 250,
                            height: 250,
                            cacheManager: locator<CacheManager>(),
                            imageUrl: meal.mainImageUrl ?? "",
                            fit: BoxFit.cover,
                            placeholder: (context, string) =>
                                const MealPlaceholder(),
                            errorWidget: (context, url, error) =>
                                const MealPlaceholder(),
                          ),
                  ),
                ),
              ),
            ),
            if (_photoCredit case final credit?)
              UnsplashCreditFromSidecar(credit: credit)
            else
              UnsplashCreditLine(imageUrl: meal.mainImageUrl),
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                children: [
                  if (meal.isAiEstimate)
                    const Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: AiEstimateLabel(),
                    ),
                  // One line where both fit, else the amount goes below.
                  OverflowBar(
                    alignment: MainAxisAlignment.start,
                    children: [
                      if (shown.energy)
                        Text(
                          // A value the food lacks shows as missing, not as
                          // the bloc's 0 (#1474).
                          meal.nutriments.energyKcal100 == null
                              ? missingNutrientPlaceholder
                              : EnergyDisplay.formatWithUnit(context, totalKcal),
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      MealValueUnitText(
                        value: double.parse(totalQuantity),
                        meal: meal,
                        displayUnit:
                            selectedUnit == UnitDropdownItem.serving.toString()
                                ? meal.servingUnit
                                : isPackageUnit(selectedUnit)
                                ? null // its weight, in the user's units
                                : selectedUnit,
                        usesImperialUnits: _usesImperialUnits,
                        textStyle: Theme.of(context).textTheme.bodyMedium,
                        prefix: shown.energy ? ' / ' : '',
                      ),
                    ],
                  ),
                  const SizedBox(height: Dimens.spacing16),
                  // Side by side where they fit, else below each other.
                  OverflowBar(
                    alignment: MainAxisAlignment.spaceAround,
                    overflowAlignment: OverflowBarAlignment.center,
                    overflowSpacing: Dimens.spacing16,
                    children: [
                      if (shown.carbs)
                        MealDetailMacroNutrients(
                          typeString: S.of(context).carbsLabel,
                          value: meal.nutriments.carbohydrates100 == null
                              ? null
                              : totalCarbs,
                          color: palette.carbs,
                        ),
                      if (shown.fat)
                        MealDetailMacroNutrients(
                          typeString: S.of(context).fatLabel,
                          value: meal.nutriments.fat100 == null
                              ? null
                              : totalFat,
                          color: palette.fat,
                        ),
                      if (shown.protein)
                        MealDetailMacroNutrients(
                          typeString: S.of(context).proteinLabel,
                          value: meal.nutriments.proteins100 == null
                              ? null
                              : totalProtein,
                          color: palette.protein,
                        ),
                    ],
                  ),
                  if (highlighted.isNotEmpty) ...[
                    if (shown.showsAnyMacro)
                      const SizedBox(height: Dimens.spacing16),
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        alignment: WrapAlignment.spaceAround,
                        spacing: Dimens.spacing16,
                        runSpacing: Dimens.spacing16,
                        children: [
                          for (final nutrient in highlighted)
                            MealDetailMacroNutrients(
                              typeString: NutrientTrendCard.labelOf(
                                S.of(context),
                                nutrient,
                              ),
                              // Null, shown as missing, when the food lacks it.
                              value: switch (nutrient.per100(meal.nutriments)) {
                                final per100? =>
                                  double.parse(totalQuantity) * per100 / 100,
                                null => null,
                              },
                              unit: nutrient.unit,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: Dimens.spacing24),
                  Divider(color: palette.border, height: Dimens.hairline),
                  const SizedBox(height: Dimens.spacing24),
                  if (isHydrating)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 16.0),
                      child: LinearProgressIndicator(minHeight: 2),
                    ),
                  MealDetailNutrimentsTable(
                    product: meal,
                    usesImperialUnits: _usesImperialUnits,
                    servingQuantity: meal.servingQuantity,
                    servingUnit: meal.servingUnit,
                    showMicronutrients: _showMicronutrients,
                  ),
                  const SizedBox(height: 32.0),
                  MealInfoButton(
                    url: meal.url,
                    source: meal.creditedSource,
                    backendSource: meal.backendSource,
                  ),
                  FoodSourceAttribution(backendSource: meal.backendSource),
                  MealRefreshButton(meal: meal, bloc: _mealDetailBloc),
                  meal.creditedSource == MealSourceEntity.off
                      ? const Column(
                          children: [SizedBox(height: 32), OffDisclaimer()],
                        )
                      : const SizedBox(),
                  // Lets the page scroll clear of the sheet that covers its
                  // end, however many chips and buttons that has.
                  ValueListenableBuilder(
                    valueListenable: _sheetHeight,
                    builder: (_, height, _) => SizedBox(height: height),
                  ),
                ],
              ),
            ),
          ]),
        ),
      ],
    );
  }

  void onQuantityOrUnitChanged(String? quantityString, String? unit) {
    if (quantityString == null || unit == null) {
      return;
    }
    if (_applyingInitialSelection) {
      // Echo from `_applyInitialSelection`'s own controller.text write;
      // that method dispatches an authoritative UpdateKcalEvent itself.
      // Treating this as a user edit would collapse the app bar on open
      // via `_scrollToCalorieText` and record a phantom selection.
      return;
    }
    _userChangedSelection = true;
    _mealDetailBloc.add(
      UpdateKcalEvent(
        meal: meal,
        totalQuantity: quantityString,
        selectedUnit: unit,
      ),
    );
    _scrollToCalorieText();
  }

  void _scrollToCalorieText() {
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        _containerSize - 50,
        duration: const Duration(seconds: 1),
        curve: Curves.easeInOut,
      );
    }
  }
}

/// Writes the laid-out height of [child] to [height].
class _HeightReporter extends SingleChildRenderObjectWidget {
  final ValueNotifier<double> height;

  const _HeightReporter({required this.height, required Widget super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderHeightReporter(height);
}

class _RenderHeightReporter extends RenderProxyBox {
  final ValueNotifier<double> _height;

  _RenderHeightReporter(this._height);

  @override
  void performLayout() {
    super.performLayout();
    if (size.height == _height.value) return;
    // Not during layout: the listener rebuilds a widget.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (attached) _height.value = size.height;
    });
  }
}

class MealDetailScreenArguments {
  final MealEntity mealEntity;
  final IntakeTypeEntity intakeTypeEntity;
  final DateTime day;
  final bool usesImperialUnits;

  /// The add-food screen's "To log" list. With one, the button adds the food
  /// to it and returns there instead of logging.
  final LogTray? logTray;

  /// The row of [logTray] being changed, when the screen was opened by
  /// tapping it: the screen opens with that row's amount, and its button
  /// saves over the row instead of adding another.
  final LogTrayItem? editingTrayItem;

  /// The row of the "look up later" list the food was found for. The screen
  /// opens with its amount, and logging takes the row off that list and
  /// returns there.
  final KeptBarcodeEntity? keptBarcode;

  /// Typed on the scanner before the food was known; the screen starts with
  /// it.
  final TypedAmount? typedAmount;

  /// The add-food screen's date and time, when the screen was opened from
  /// it. Takes the place of [day], and a change made here shows there.
  final LogTime? logTime;

  MealDetailScreenArguments(
    this.mealEntity,
    this.intakeTypeEntity,
    this.day,
    this.usesImperialUnits, {
    this.logTray,
    this.editingTrayItem,
    this.keptBarcode,
    this.typedAmount,
    this.logTime,
  });
}

