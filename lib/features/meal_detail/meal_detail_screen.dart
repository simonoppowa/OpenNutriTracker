import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/presentation/adaptive/fold_split.dart';
import 'package:opennutritracker/core/presentation/widgets/adaptive_app_bar.dart';
import 'package:opennutritracker/core/presentation/widgets/meal_value_unit_text.dart';
import 'package:opennutritracker/core/presentation/widgets/image_full_screen.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/utils/energy_display.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/demo/unsplash_attribution.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/add_meal/presentation/log_tray.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/widgets/favourite_toggle_button.dart';
import 'package:opennutritracker/features/edit_meal/presentation/edit_meal_screen.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/daily_kcal_overview.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_detail_bottom_sheet.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_detail_macro_nutrients.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_detail_nutriments_table.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_info_button.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_placeholder.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_title_expanded.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/off_disclaimer.dart';
import 'package:opennutritracker/generated/l10n.dart';

class MealDetailScreen extends StatefulWidget {
  const MealDetailScreen({super.key});

  @override
  State<MealDetailScreen> createState() => _MealDetailScreenState();
}

class _MealDetailScreenState extends State<MealDetailScreen> {
  static const _containerSize = 350.0;

  static const String _initialQuantityMetric = '100';
  static const String _initialQuantityImperial = '1';

  final log = Logger('ItemDetailScreen');

  late MealDetailBloc _mealDetailBloc;
  final _scrollController = ScrollController();

  // Keeps the bottom sheet's State (its focus, a save in flight) when the
  // device turns and the fold split moves it between the Scaffold's sheet
  // slot and the body.
  final _bottomSheetKey = GlobalKey();

  late MealEntity meal;
  late DateTime _day;
  late IntakeTypeEntity intakeTypeEntity;

  final quantityTextController = TextEditingController();
  late bool _usesImperialUnits;
  LogTray? _logTray;
  LogTrayItem? _editingTrayItem;
  bool _showMicronutrients = false;
  // #1126: preloaded from `ConfigEntity.defaultToRawFoodUnits`. False keeps
  // the pre-existing "serving wins whenever one exists" default; true
  // steers `_applyInitialSelection` to grams/oz (or ml/fl oz) instead.
  bool _defaultToRawFoodUnits = false;

  String _initialUnit = "";
  String _initialQuantity = "";

  // Set on the first didChangeDependencies pass, which is the only one that
  // reads the route arguments and requests hydration (see there).
  bool _argumentsRead = false;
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

  @override
  void initState() {
    _mealDetailBloc = locator<MealDetailBloc>();
    _loadDetailPreferences();
    _scrollController.addListener(_handleScroll);
    super.initState();
  }

  @override
  void dispose() {
    _scrollController.removeListener(_handleScroll);
    _scrollController.dispose();
    quantityTextController.dispose();
    super.dispose();
  }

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
      _day = args.day;
      intakeTypeEntity = args.intakeTypeEntity;
      _usesImperialUnits = args.usesImperialUnits;
      _logTray = args.logTray;
      _editingTrayItem = args.editingTrayItem;
      _argumentsRead = true;
      _applyEditedSelection();

      // Thin OFF search results get hydrated to the full product record
      // (serving fields + micronutrients) once, in the background; the
      // listener in build() swaps the displayed meal in when it arrives.
      _mealDetailBloc.add(HydrateMealEvent(meal));
    }

    _mealDetailBloc.add(LoadDailyTotalsEvent(_day));

    _applyInitialSelection();

    super.didChangeDependencies();
  }

  /// Opened from a row on the To-log list: start from that row's amount, and
  /// mark it as the user's choice so neither the raw-units preference nor
  /// hydration replaces it with a default.
  ///
  /// A unit the dropdown does not list for this food — a Describe row's
  /// second portion — opens as its weight in g/ml instead, which is the same
  /// amount and keeps the dropdown valid.
  void _applyEditedSelection() {
    final item = _editingTrayItem;
    if (item == null || !item.canChangeAmount) return;
    var unit = item.selectedUnit!;
    var quantity = item.quantity!;
    if (!offersUnit(meal, unit)) {
      unit = _baseUnitFor(meal);
      quantity = item.amount;
    }
    _initialUnit = unit;
    _initialQuantity = _formatQuantity(quantity);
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

  /// The g, ml or g/ml unit the dropdown always offers for [meal].
  static String _baseUnitFor(MealEntity meal) => meal.isLiquid
      ? UnitDropdownItem.ml.toString()
      : meal.isSolid
      ? UnitDropdownItem.g.toString()
      : UnitDropdownItem.gml.toString();

  static String _formatQuantity(double value) {
    final rounded = (value * 100).round() / 100;
    return rounded == rounded.roundToDouble()
        ? rounded.toStringAsFixed(0)
        : rounded.toString();
  }

  /// Pick the default unit and quantity from the meal's shape. Serving-based
  /// meals default to 1 serving; otherwise to 100 g/ml (or 1 oz/fl oz in
  /// imperial). Guarded so it only runs while the user hasn't chosen yet, and
  /// re-run after hydration reveals serving values.
  void _applyInitialSelection() {
    // #1126: when the user has opted into raw units in Settings, the
    // scalable-serving branch is skipped so grams/oz (or ml/fl oz)
    // becomes the very first render's default. `hasScalableServing`
    // stays the classifier — a record with no parseable serving still
    // falls through to weight/volume the same way it always did.
    final preferServing =
        meal.scalableServingQuantity != null && !_defaultToRawFoodUnits;

    _applyingInitialSelection = true;
    try {
      if (_initialUnit == "") {
        // `scalableServingQuantity`, not `hasServingValues` (#629): the latter
        // is true for a record whose serving is unparseable text, and nothing
        // can scale those — they defaulted to "1 serving" and logged 1 g.
        if (preferServing) {
          _initialUnit = UnitDropdownItem.serving.toString();
        } else if (meal.isLiquid) {
          _initialUnit = _usesImperialUnits
              ? UnitDropdownItem.flOz.toString()
              : UnitDropdownItem.ml.toString();
        } else if (meal.isSolid) {
          _initialUnit = _usesImperialUnits
              ? UnitDropdownItem.oz.toString()
              : UnitDropdownItem.g.toString();
        } else {
          _initialUnit = UnitDropdownItem.gml.toString();
        }
        _mealDetailBloc.add(
          UpdateKcalEvent(meal: meal, selectedUnit: _initialUnit),
        );
      }

      if (_initialQuantity == "") {
        // Gated the same way as the unit above, so a bare "1" can never end
        // up beside a weight unit.
        if (preferServing) {
          _initialQuantity = "1";
          quantityTextController.text = "1";
        } else if (_usesImperialUnits) {
          _initialQuantity = _initialQuantityImperial;
          quantityTextController.text = _initialQuantityImperial;
        } else {
          _initialQuantity = _initialQuantityMetric;
          quantityTextController.text = _initialQuantityMetric;
        }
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

  /// Apply the hydrated full product to the screen. If the user hasn't touched
  /// the quantity/unit yet, re-pick the defaults (so serving becomes the
  /// default now that serving data exists); otherwise just recompute totals
  /// against the fuller nutriments while keeping the user's selection.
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
          : _formatQuantity(amount);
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

  @override
  Widget build(BuildContext context) {
    return BlocListener<MealDetailBloc, MealDetailState>(
      bloc: _mealDetailBloc,
      listenWhen: (prev, curr) =>
          curr.hydratedMeal != null && curr.hydratedMeal != prev.hydratedMeal,
      listener: (context, state) => _onMealHydrated(state.hydratedMeal!),
      child: SafeArea(
        child: FoldColumnsBuilder(
          builder: (context, columns) {
            final body = BlocBuilder<MealDetailBloc, MealDetailState>(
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
                    state.dayKcalGoal,
                    state.isHydrating,
                    columns,
                  );
                }
                return const Center(child: CircularProgressIndicator());
              },
            );
            final bottomSheet =
                BlocSelector<MealDetailBloc, MealDetailState, String>(
                  key: _bottomSheetKey,
                  bloc: _mealDetailBloc,
                  selector: (state) => state.selectedUnit,
                  builder: (context, selectedUnit) {
                    return MealDetailBottomSheet(
                      product: meal,
                      day: _day,
                      intakeTypeEntity: intakeTypeEntity,
                      selectedUnit: selectedUnit,
                      usesImperialUnits: _usesImperialUnits,
                      mealDetailBloc: _mealDetailBloc,
                      quantityTextController: quantityTextController,
                      onQuantityOrUnitChanged: onQuantityOrUnitChanged,
                      logTray: _logTray,
                      editingTrayItem: _editingTrayItem,
                    );
                  },
                );
            return Scaffold(
              backgroundColor:
                  (Theme.of(context).brightness == Brightness.dark
                          ? AppPalette.dark
                          : AppPalette.light)
                      .canvas,
              // The body keeps its place in the tree either way, so turning
              // the device keeps its scroll position.
              body: Stack(
                children: [
                  body,
                  // iPhone Duo held like a book: the sheet sits under the
                  // trailing column instead of across the fold, so the
                  // energy and macros it changes stay in view beside it,
                  // keyboard up or not.
                  if (columns != null)
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: columns.row(
                        context,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        leading: const SizedBox.shrink(),
                        trailing: bottomSheet,
                      ),
                    ),
                ],
              ),
              // Kept filled while split, so the Scaffold doesn't animate its
              // sheet slot closed and open when the device turns.
              bottomSheet: columns == null
                  ? bottomSheet
                  : const SizedBox.shrink(),
            );
          },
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
    FoldColumns? columns,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    // iPhone Duo held like a book: the app bar stays full width, but its
    // text sits above the leading column, clear of the fold.
    Widget aboveLeading(
      Widget child, {
      CrossAxisAlignment crossAxisAlignment = CrossAxisAlignment.stretch,
    }) => columns == null
        ? child
        : columns.row(
            context,
            crossAxisAlignment: crossAxisAlignment,
            leading: child,
            trailing: const SizedBox.shrink(),
          );
    final title = Text(
      meal.name ?? '',
      style: Theme.of(
        context,
      ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
      overflow: TextOverflow.ellipsis,
    );
    final image = Center(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(80),
        child: GestureDetector(
          child: Hero(
            tag: ImageFullScreen.fullScreenHeroTag,
            child: CachedNetworkImage(
              width: 250,
              height: 250,
              cacheManager: locator<CacheManager>(),
              imageUrl: meal.mainImageUrl ?? "",
              fit: BoxFit.cover,
              placeholder: (context, string) => const MealPlaceholder(),
              errorWidget: (context, url, error) => const MealPlaceholder(),
            ),
          ),
          onTap: () {
            Navigator.of(context).pushNamed(
              NavigationOptions.imageFullScreenRoute,
              arguments: ImageFullScreenArguments(meal.mainImageUrl ?? ""),
            );
          },
        ),
      ),
    );
    // What the amount in the sheet changes: the energy and the macros.
    final summary = <Widget>[
      Row(
        children: [
          Text(
            // A value the food lacks shows as missing, not as
            // the bloc's 0 (#1474).
            meal.nutriments.energyKcal100 == null
                ? missingNutrientPlaceholder
                : EnergyDisplay.formatWithUnit(context, totalKcal),
            style: Theme.of(
              context,
            ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
          ),
          MealValueUnitText(
            value: double.parse(totalQuantity),
            meal: meal,
            displayUnit: selectedUnit == UnitDropdownItem.serving.toString()
                ? meal.servingUnit
                : selectedUnit,
            usesImperialUnits: _usesImperialUnits,
            textStyle: Theme.of(context).textTheme.bodyMedium,
            prefix: ' / ',
          ),
        ],
      ),
      const SizedBox(height: Dimens.spacing16),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          MealDetailMacroNutrients(
            typeString: S.of(context).carbsLabel,
            value: meal.nutriments.carbohydrates100 == null ? null : totalCarbs,
            color: palette.carbs,
          ),
          MealDetailMacroNutrients(
            typeString: S.of(context).fatLabel,
            value: meal.nutriments.fat100 == null ? null : totalFat,
            color: palette.fat,
          ),
          MealDetailMacroNutrients(
            typeString: S.of(context).proteinLabel,
            value: meal.nutriments.proteins100 == null ? null : totalProtein,
            color: palette.protein,
          ),
        ],
      ),
    ];
    final details = <Widget>[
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
        source: meal.source,
        backendSource: meal.backendSource,
      ),
      meal.source == MealSourceEntity.off
          ? const Column(children: [SizedBox(height: 32), OffDisclaimer()])
          : const SizedBox(),
      const SizedBox(height: 200.0), // height added to scroll
    ];
    return CustomScrollView(
      controller: _scrollController,
      slivers: [
        AdaptiveSliverAppBar(
          pinned: true,
          backgroundColor: palette.surface,
          surfaceTintColor: Colors.transparent,
          expandedHeight: dayKcalGoal > 0 ? 268 : 200,
          // The real toolbar title slot, not FlexibleSpaceBar.title: that
          // widget bottom-anchors itself within the whole flexible-space
          // stack (which includes the `bottom` bar's height), so with the
          // DailyKcalOverview bottom bar present it renders underneath that
          // bar instead of in the visible toolbar row.
          title: AnimatedOpacity(
            opacity: _showAppBarTitle ? 1.0 : 0.0,
            duration: const Duration(milliseconds: 200),
            child: columns == null
                ? title
                // Fills the toolbar, so centring can't move it onto the
                // fold, and ends before the leading column does.
                : Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: _foldTitleMaxWidth(context, columns),
                      ),
                      child: title,
                    ),
                  ),
          ),
          bottom: PreferredSize(
            preferredSize: Size.fromHeight(dayKcalGoal > 0 ? 68 : 0),
            child: aboveLeading(
              DailyKcalOverview(
                dayKcalConsumed: dayKcalConsumed,
                dayKcalGoal: dayKcalGoal,
                currentSelectionKcal: totalKcal,
              ),
              crossAxisAlignment: CrossAxisAlignment.start,
            ),
          ),
          flexibleSpace: FlexibleSpaceBar(
            background: Padding(
              padding: EdgeInsets.only(bottom: dayKcalGoal > 0 ? 68 : 0),
              child: aboveLeading(
                MealTitleExpanded(
                  meal: meal,
                  usesImperialUnits: _usesImperialUnits,
                ),
              ),
            ),
          ),
          actions: [
            StripAction(
              child: FavouriteToggleButton(
                meal: meal,
                semanticsIdentifier: 'meal-detail-favourite',
              ),
            ),
            StripAction(
              // The strip's buttons need a tooltip: VoiceOver reads it.
              stripChild: Semantics(
                identifier: 'meal-detail-edit',
                child: IconButton(
                  tooltip: S.of(context).editMealLabel,
                  onPressed: _onEditPressed,
                  icon: const Icon(Icons.edit_rounded),
                ),
              ),
              child: Semantics(
                identifier: 'meal-detail-edit',
                child: IconButton(
                  onPressed: _onEditPressed,
                  icon: const Icon(Icons.edit_rounded),
                ),
              ),
            ),
          ],
        ),
        if (columns == null)
          SliverList(
            delegate: SliverChildListDelegate([
              const SizedBox(height: 16),
              image,
              UnsplashCreditLine(imageUrl: meal.mainImageUrl),
              Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  children: [
                    ...summary,
                    const SizedBox(height: Dimens.spacing24),
                    Divider(color: palette.border, height: Dimens.hairline),
                    const SizedBox(height: Dimens.spacing24),
                    ...details,
                  ],
                ),
              ),
            ]),
          )
        else
          // The food and what this amount of it adds up to on the leading
          // side; the full nutrient table on the other, above the sheet.
          columns.sliverRow(
            context,
            leading: SliverList(
              delegate: SliverChildListDelegate([
                const SizedBox(height: 16),
                image,
                UnsplashCreditLine(imageUrl: meal.mainImageUrl),
                Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(children: summary),
                ),
              ]),
            ),
            trailing: SliverList(
              delegate: SliverChildListDelegate([
                Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(children: details),
                ),
              ]),
            ),
          ),
      ],
    );
  }


  void _onEditPressed() {
    Navigator.of(context).pushNamed(
      NavigationOptions.editMealRoute,
      arguments: EditMealScreenArguments(
        _day,
        meal,
        intakeTypeEntity,
        _usesImperialUnits,
        logTray: _logTray,
        editingTrayItem: _editingTrayItem,
      ),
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

/// The widest a toolbar title can be and still end before iPhone Duo's
/// fold: the leading column, less the toolbar's spacing either side of the
/// title and room for a Back button, for when Back stays in the bar.
double _foldTitleMaxWidth(BuildContext context, FoldColumns columns) {
  final leading = Directionality.of(context) == TextDirection.rtl
      ? columns.right
      : columns.left;
  return leading - kToolbarHeight - 2 * NavigationToolbar.kMiddleSpacing;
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

  MealDetailScreenArguments(
    this.mealEntity,
    this.intakeTypeEntity,
    this.day,
    this.usesImperialUnits, {
    this.logTray,
    this.editingTrayItem,
  });
}
