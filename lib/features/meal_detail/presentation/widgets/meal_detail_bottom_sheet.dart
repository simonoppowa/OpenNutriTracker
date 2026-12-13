import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/intake_date_time_field.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/serving_label_localizer.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/navigation_predicates.dart';
import 'package:opennutritracker/features/add_meal/presentation/log_time.dart';
import 'package:opennutritracker/features/add_meal/presentation/log_tray.dart';
import 'package:opennutritracker/features/add_meal/util/portion_unit.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/meal_detail/util/quick_serving_option.dart';
import 'package:opennutritracker/generated/l10n.dart';

class MealDetailBottomSheet extends StatefulWidget {
  final MealEntity product;

  /// The day the food is logged to, until the date or time chip changes
  /// it. Not read when a [logTime] is given.
  final DateTime day;

  /// When the food was eaten, shared with the screens around this sheet.
  /// Without one the sheet keeps its own, starting from [day].
  final LogTime? logTime;
  final IntakeTypeEntity intakeTypeEntity;
  final TextEditingController quantityTextController;
  final MealDetailBloc mealDetailBloc;

  final String selectedUnit;

  /// Whether the user chose imperial food units, which the serving entry's
  /// label follows like every other amount on the screen.
  final bool usesImperialUnits;

  final Function(String?, String?) onQuantityOrUnitChanged;

  /// The add-food screen's "To log" list, when the sheet was opened from it.
  ///
  /// While the list is empty the main button still logs this food at once,
  /// as it did before the list existed, and a second button starts a list
  /// instead (#1520). Once the list has items, the main button adds to it.
  final LogTray? logTray;

  /// The row of [logTray] being changed, when the sheet was opened by
  /// tapping it. The button then saves the new amount over that row.
  final LogTrayItem? editingTrayItem;

  const MealDetailBottomSheet({
    super.key,
    required this.product,
    required this.day,
    this.logTime,
    required this.intakeTypeEntity,
    required this.quantityTextController,
    required this.onQuantityOrUnitChanged,
    required this.mealDetailBloc,
    required this.selectedUnit,
    this.usesImperialUnits = false,
    this.logTray,
    this.editingTrayItem,
  }) : assert(
         editingTrayItem == null || logTray != null,
         'a row to edit needs the list it is on',
       );

  @override
  State<MealDetailBottomSheet> createState() => _MealDetailBottomSheetState();
}

class _MealDetailBottomSheetState extends State<MealDetailBottomSheet> {
  final _quantityFocusNode = FocusNode();

  late final LogTime _logTime = widget.logTime ?? LogTime(widget.day);

  /// Set from the first tap on Add until its submission ends. The save can
  /// wait for the tracked-day lock (#1317) with the sheet still open, and
  /// a second tap would pass the duplicate check again and log the meal
  /// twice.
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    widget.quantityTextController.addListener(_onQuantityChanged);
    _quantityFocusNode.addListener(_onQuantityFocusChanged);
    // "Add" or "Add to list" follows the list, which a food arriving from
    // a + on the add-food screen changes while this sheet is open.
    widget.logTray?.addListener(_onTrayChanged);
  }

  @override
  void dispose() {
    widget.logTray?.removeListener(_onTrayChanged);
    // Its own only; one it was handed belongs to the screen that made it.
    if (widget.logTime == null) _logTime.dispose();
    _quantityFocusNode.removeListener(_onQuantityFocusChanged);
    _quantityFocusNode.dispose();
    widget.quantityTextController.removeListener(_onQuantityChanged);
    super.dispose();
  }

  void _onTrayChanged() => setState(() {});

  /// Whether Add puts the food on the list rather than logging it: the list
  /// holds something or a food is on its way onto it (LogTray.collects).
  /// The row being edited — only with a list to save it to, so a release
  /// build that broke the pairing logs as a normal Add, label included.
  LogTrayItem? get _editing =>
      widget.logTray == null ? null : widget.editingTrayItem;

  bool get _addsToList {
    final logTray = widget.logTray;
    return logTray != null && logTray.collects;
  }

  void _onQuantityFocusChanged() {
    if (_quantityFocusNode.hasFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_quantityFocusNode.hasFocus) return;
        _selectAllQuantityText();
      });
    }
  }

  void _selectAllQuantityText() {
    final text = widget.quantityTextController.text;
    widget.quantityTextController.selection = TextSelection(
      baseOffset: 0,
      extentOffset: text.length,
    );
  }

  void _onQuantityChanged() {
    widget.onQuantityOrUnitChanged(
      widget.quantityTextController.text,
      widget.selectedUnit,
    );
  }

  void _onQuickServingSelected(QuickServingOption option) {
    final quantityText = _formatQuantity(option.quantity);
    // Detach the change listener before the programmatic write, otherwise
    // setting the controller's text fires _onQuantityChanged with the OLD
    // unit before the callback below applies option.unit — so every chip
    // tap emitted a stale-unit UpdateKcalEvent (100 g briefly computed as
    // 100 servings) before landing on the right one.
    widget.quantityTextController.removeListener(_onQuantityChanged);
    widget.quantityTextController.text = quantityText;
    widget.quantityTextController.addListener(_onQuantityChanged);
    widget.onQuantityOrUnitChanged(quantityText, option.unit);
  }

  String _formatQuantity(double value) {
    if (value == value.roundToDouble()) {
      return value.toInt().toString();
    }
    return value.toString();
  }

  @override
  Widget build(BuildContext context) {
    final productMissingRequiredInfo = _hasRequiredProductInfoMissing();
    // A row already on the list (the review screen accepts a food with a
    // value missing) keeps the warning but can still change its amount.
    final amountLocked = productMissingRequiredInfo && _editing == null;
    final logTray = widget.logTray;
    final addsToList = _addsToList;
    final canSubmit = !amountLocked && !_submitting;
    final missingFieldsText = S.of(
      context,
    ).missingProductInfoFields(_missingRequiredProductInfo().join(', '));
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    return BottomSheet(
      elevation: 0,
      onClosing: () {},
      enableDrag: false,
      builder: (context) {
        // Quick-quantity presets — one tap to a common portion instead of
        // typing. Uses the food's own serving when it has one and 100 g
        // for solids. Computed once so the collection-if below can drop
        // the row entirely when nothing applies (no orphan SizedBox).
        final quickOptions = amountLocked
            ? const <QuickServingOption>[]
            : quickServingOptionsFor(
                widget.product,
                S.of(context).gramUnit,
              );
        return Container(
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(color: palette.border, width: Dimens.hairline),
            ),
            color: palette.surface,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(Dimens.radiusL),
              topRight: Radius.circular(Dimens.radiusL),
            ),
          ),
          child: SafeArea(
            top: false,
            child: Wrap(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16.0, 32.0, 16.0, 8.0),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              enabled: !amountLocked,
                              controller: widget.quantityTextController,
                              focusNode: _quantityFocusNode,
                              onTap: _selectAllQuantityText,
                              keyboardType: TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(
                                  RegExp(r'^\d+([.,]\d{0,2})?$'),
                                ),
                              ],
                              decoration: InputDecoration(
                                border: const OutlineInputBorder(
                                  borderRadius: Dimens.borderRadiusM,
                                ),
                                labelText: S.of(context).quantityLabel,
                              ),
                            ),
                          ),
                          const SizedBox(width: 16.0),
                          Expanded(
                            child: DropdownButtonFormField(
                              isExpanded: true,
                              itemHeight: null,
                              // A dense field keeps the chosen serving to one
                              // line, cutting off its weight at a large font.
                              // The 4 pt padding keeps it as tall as the
                              // quantity field at the default size.
                              isDense: false,
                              initialValue: widget.selectedUnit,
                              key: ValueKey(widget.selectedUnit),
                              decoration: InputDecoration(
                                border: const OutlineInputBorder(
                                  borderRadius: Dimens.borderRadiusM,
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 4,
                                ),
                                labelText: S.of(context).unitLabel,
                              ),
                              items: <DropdownMenuItem<String>>[
                                // #629: a serving the app cannot scale
                                // is a no-op dressed as a unit.
                                if (offersServingUnit(widget.product))
                                  _getServingDropdownItem(context),
                                if (offersSolidUnits(widget.product))
                                  ..._getSolidUnitDropdownItems(context),
                                if (offersLiquidUnits(widget.product))
                                  ..._getLiquidUnitDropdownItems(context),
                                ..._getOtherDropdownItems(context),
                              ],
                              onChanged: (value) {
                                widget.onQuantityOrUnitChanged(
                                  widget.quantityTextController.text,
                                  value,
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                      // The portion presets, and when the food was eaten:
                      // now, unless it is being logged after the fact. On
                      // one line where both fit, presets at the start and
                      // the date and time at the end, so the sheet is no
                      // taller for it; the date and time drop to a line of
                      // their own where they do not.
                      Padding(
                        padding: const EdgeInsets.only(top: Dimens.spacing12),
                        child: SizedBox(
                          width: double.infinity,
                          child: Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            spacing: Dimens.spacing8,
                            children: [
                              if (quickOptions.isNotEmpty)
                                Wrap(
                                  spacing: Dimens.spacing8,
                                  children: [
                                    for (final option in quickOptions)
                                      Semantics(
                                        identifier:
                                            'meal-detail-chip-${option.id}',
                                        child: ActionChip(
                                          label: Text(option.label),
                                          onPressed: () =>
                                              _onQuickServingSelected(option),
                                        ),
                                      ),
                                  ],
                                ),
                              ValueListenableBuilder<DateTime>(
                                valueListenable: _logTime,
                                builder: (context, eatenAt, _) =>
                                    IntakeDateTimeField(
                                      value: eatenAt,
                                      onChanged: (value) =>
                                          _logTime.value = value,
                                      identifierPrefix: 'meal-detail',
                                      enabled: !_submitting,
                                    ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: Dimens.spacing16),
                      Semantics(
                        identifier: 'meal-detail-add',
                        child: SizedBox(
                          width: double.infinity, // Make button full width
                          child: FilledButton.icon(
                            onPressed: canSubmit
                                ? () => onAddButtonPressed(
                                    context,
                                    toList: _addsToList,
                                  )
                                : null,
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                vertical: Dimens.spacing16,
                              ),
                              shape: const RoundedRectangleBorder(
                                borderRadius: Dimens.borderRadiusM,
                              ),
                            ),
                            icon: const Icon(Icons.add_rounded),
                            label: Text(
                              _editing != null
                                  ? S.of(context).buttonSaveLabel
                                  : addsToList
                                  ? S.of(context).addToListLabel
                                  : S.of(context).addLabel,
                            ),
                          ),
                        ),
                      ),
                      if (logTray != null && !addsToList)
                        Padding(
                          padding: const EdgeInsets.only(top: Dimens.spacing8),
                          child: Semantics(
                            identifier: 'meal-detail-add-to-list',
                            child: SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                onPressed: canSubmit
                                    ? () => onAddButtonPressed(
                                        context,
                                        toList: true,
                                      )
                                    : null,
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: Dimens.spacing12,
                                  ),
                                  shape: const RoundedRectangleBorder(
                                    borderRadius: Dimens.borderRadiusM,
                                  ),
                                ),
                                icon: const Icon(Icons.playlist_add_rounded),
                                label: Text(S.of(context).addToListLabel),
                              ),
                            ),
                          ),
                        ),
                      productMissingRequiredInfo
                          ? Text(
                              '${S.of(context).missingProductInfo}\n'
                              '$missingFieldsText',
                              style: Theme.of(context).textTheme.bodyMedium
                                  ?.copyWith(
                                    color: Theme.of(context).colorScheme.error,
                                  ),
                            )
                          : const SizedBox(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  bool _hasRequiredProductInfoMissing() =>
      _missingRequiredProductInfo().isNotEmpty;

  /// The labels of the required values the product lacks, so the warning
  /// can say which one is missing (#1474).
  List<String> _missingRequiredProductInfo() {
    final productNutriments = widget.product.nutriments;
    final s = S.of(context);
    return [
      if (productNutriments.energyKcal100 == null) s.energyLabel,
      if (productNutriments.carbohydrates100 == null) s.carbohydrateLabel,
      if (productNutriments.fat100 == null) s.fatLabel,
      if (productNutriments.proteins100 == null) s.proteinLabel,
    ];
  }

  /// Logs the food, or with [toList] puts it on the add-food screen's list.
  Future<void> onAddButtonPressed(
    BuildContext context, {
    bool toList = false,
  }) async {
    // Checked here, not only through the disabled button: a second tap
    // can land before the rebuild that disables it.
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      await _submit(context, toList: toList);
    } finally {
      // A save that succeeds leaves the sheet; a rejected quantity, a
      // cancelled duplicate or a failed save lets the user try again.
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _submit(BuildContext context, {required bool toList}) async {
    // Validate quantity (#209, #210)
    final quantityText = widget.quantityTextController.text.replaceAll(
      ',',
      '.',
    );
    final quantity = double.tryParse(quantityText);

    if (quantity == null || quantity <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${S.of(context).quantityLabel} must be greater than 0',
          ),
        ),
      );
      return;
    }

    // Reasonable maximum limit per meal (#210)
    if (quantity > 10000) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${S.of(context).quantityLabel} seems unrealistically high',
          ),
        ),
      );
      return;
    }

    final editing = _editing;

    // Check for duplicate additions (#212). Changing the amount of a row
    // already on the list adds nothing, so there is nothing to ask.
    final isDuplicate = editing == null && await _checkForDuplicate(context);
    if (!context.mounted) return;
    if (isDuplicate) {
      final shouldAdd = await _showDuplicateDialog(context);
      if (!context.mounted) return;
      if (shouldAdd != true) return;
    }

    final logTray = widget.logTray;
    // Asked again rather than taken from the press: a food can reach the
    // list during the checks above, and logging on its own would leave it.
    // An edited row goes back on the list even if the list emptied
    // meanwhile; it was never meant to be logged on its own.
    if (logTray != null && (toList || editing != null || logTray.collects)) {
      // Onto the list, with exactly what `addIntake` below would have been
      // given; the add-food screen writes it when the list is logged.
      final state = widget.mealDetailBloc.state;
      final item = LogTrayItem(
        meal: widget.product,
        unit: storedUnit(state.selectedUnit),
        amount: double.parse(state.totalQuantityConverted.replaceAll(',', '.')),
        amountLabel: logTrayAmountLabel(
          context,
          quantity,
          state.selectedUnit,
          widget.product,
        ),
        quantity: quantity,
        selectedUnit: state.selectedUnit,
      );
      if (editing != null) {
        // The row itself shows the new amount; no snackbar needed.
        logTray.replace(editing, item);
      } else {
        logTray.add(item);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(S.of(context).logTrayAddedLabel)),
        );
      }
      // Back to the list, past the scanner too when that is how the user
      // came: it replaced itself with this screen.
      Navigator.of(
        context,
      ).popUntil(namedRouteOrFirst(NavigationOptions.addMealRoute));
      return;
    }

    // The refreshes below only see the intake once it is stored, which
    // can wait for the tracked-day lock (#1317).
    await widget.mealDetailBloc.addIntake(
      context,
      widget.mealDetailBloc.state.selectedUnit,
      widget.mealDetailBloc.state.totalQuantityConverted,
      widget.intakeTypeEntity,
      widget.product,
      _logTime.value,
    );

    // Refresh Home Page
    locator<HomeBloc>().add(const LoadItemsEvent());

    // Refresh Diary Page - Pass the day to preserve selection (#154)
    locator<DiaryBloc>().add(const LoadDiaryYearEvent());
    locator<CalendarDayBloc>().add(const RefreshCalendarDayEvent());

    if (!context.mounted) return;
    // Show snackbar and return to dashboard
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(S.of(context).infoAddedIntakeLabel)));
    Navigator.of(
      context,
    ).popUntil(namedRouteOrFirst(NavigationOptions.mainRoute));
  }

  // #212: Check if this meal was already added today for the same meal type
  Future<bool> _checkForDuplicate(BuildContext context) async {
    final getIntakeUsecase = locator<GetIntakeUsecase>();
    // The day it is being logged to, which the date chip may have changed.
    final day = _logTime.value;
    final List<IntakeEntity> todayIntakes;

    switch (widget.intakeTypeEntity) {
      case IntakeTypeEntity.breakfast:
        todayIntakes = await getIntakeUsecase.getBreakfastIntakeByDay(
          day,
        );
        break;
      case IntakeTypeEntity.lunch:
        todayIntakes = await getIntakeUsecase.getLunchIntakeByDay(day);
        break;
      case IntakeTypeEntity.dinner:
        todayIntakes = await getIntakeUsecase.getDinnerIntakeByDay(day);
        break;
      case IntakeTypeEntity.snack:
        todayIntakes = await getIntakeUsecase.getSnackIntakeByDay(day);
        break;
    }

    // Check if meal with same code or name already exists
    return todayIntakes.any(
      (intake) =>
          (widget.product.code != null &&
              intake.meal.code == widget.product.code) ||
          (widget.product.name != null &&
              intake.meal.name == widget.product.name),
    );
  }

  // #212: Show confirmation dialog for duplicate meals
  Future<bool?> _showDuplicateDialog(BuildContext context) {
    return showDialog<bool>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: Text(S.of(context).warningLabel),
          content: Text(S.of(context).duplicateMealDialogContent),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(S.of(context).dialogCancelLabel),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(S.of(context).addLabel),
            ),
          ],
        );
      },
    );
  }

  DropdownMenuItem<String> _getServingDropdownItem(BuildContext context) {
    // Custom meals are seeded from MealEntity.empty(), which carries an empty
    // servingSize string rather than null. An empty (or whitespace-only)
    // description should fall through to the constructed label so the option
    // doesn't render blank — otherwise '' wins over the ?? fallback (#495).
    final servingSize = widget.product.servingSize;
    // Serving labels are stored in English (see MealEntity._spServingLabel);
    // translate the common household units at display time.
    final servingLabel = (servingSize != null && servingSize.trim().isNotEmpty)
        ? localizeServingLabel(S.of(context), servingSize)
        : '${S.of(context).servingLabel} (${widget.product.servingQuantity} ${widget.product.servingUnit})';
    // The label is the food's own text, in grams or millilitres (#1368).
    final servingText = widget.usesImperialUnits
        ? imperialServingLabel(S.of(context), servingLabel)
        : servingLabel;
    return DropdownMenuItem(
      value: UnitDropdownItem.serving.toString(),
      // The serving's weight ends the text; at a large font it wraps
      // rather than being cut off.
      child: Text(servingText, overflow: TextOverflow.ellipsis, maxLines: 3),
    );
  }

  List<DropdownMenuItem<String>> _getSolidUnitDropdownItems(
    BuildContext context,
  ) {
    return [
      DropdownMenuItem(
        value: UnitDropdownItem.g.toString(),
        child: Text(
          S.of(context).gramUnit,
          overflow: TextOverflow.ellipsis,
          maxLines: 1,
        ),
      ),
      DropdownMenuItem(
        value: UnitDropdownItem.oz.toString(),
        child: Text(
          S.of(context).ozUnit,
          overflow: TextOverflow.ellipsis,
          maxLines: 1,
        ),
      ),
    ];
  }

  List<DropdownMenuItem<String>> _getLiquidUnitDropdownItems(
    BuildContext context,
  ) {
    return [
      DropdownMenuItem(
        value: UnitDropdownItem.ml.toString(),
        child: Text(
          S.of(context).milliliterUnit,
          overflow: TextOverflow.ellipsis,
          maxLines: 1,
        ),
      ),
      DropdownMenuItem(
        value: UnitDropdownItem.flOz.toString(),
        child: Text(
          S.of(context).flOzUnit,
          overflow: TextOverflow.ellipsis,
          maxLines: 1,
        ),
      ),
    ];
  }

  List<DropdownMenuItem<String>> _getOtherDropdownItems(BuildContext context) {
    return [
      DropdownMenuItem(
        value: UnitDropdownItem.gml.toString(),
        child: Text(
          "${S.of(context).notAvailableLabel} (${S.of(context).gramMilliliterUnit})",
          overflow: TextOverflow.ellipsis,
          maxLines: 1,
        ),
      ),
    ];
  }
}

/// Whether the unit dropdown lists a serving for [meal]. #629: a serving the
/// app cannot scale is a no-op dressed as a unit.
bool offersServingUnit(MealEntity meal) => meal.scalableServingQuantity != null;

/// Whether the unit dropdown lists g and oz for [meal].
bool offersSolidUnits(MealEntity meal) =>
    meal.isSolid || !meal.isLiquid && !meal.isSolid;

/// Whether the unit dropdown lists ml and fl oz for [meal].
bool offersLiquidUnits(MealEntity meal) =>
    meal.isLiquid || !meal.isLiquid && !meal.isSolid;

/// Whether [unit] is one of the values the unit dropdown offers for [meal].
/// A value it does not list would fail the dropdown's assertion.
bool offersUnit(MealEntity meal, String unit) {
  if (unit == UnitDropdownItem.serving.toString()) {
    return offersServingUnit(meal);
  }
  if (unit == UnitDropdownItem.g.toString() ||
      unit == UnitDropdownItem.oz.toString()) {
    return offersSolidUnits(meal);
  }
  if (unit == UnitDropdownItem.ml.toString() ||
      unit == UnitDropdownItem.flOz.toString()) {
    return offersLiquidUnits(meal);
  }
  return unit == UnitDropdownItem.gml.toString();
}
