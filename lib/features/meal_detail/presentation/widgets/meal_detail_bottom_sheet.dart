import 'package:flutter/material.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/dbo/intake_type_dbo.dart';
import 'package:opennutritracker/core/data/repository/kept_barcode_repository.dart';
import 'package:opennutritracker/core/presentation/widgets/bottom_sheet_safe_area.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/kept_barcode_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_or_null.dart';
import 'package:opennutritracker/core/domain/usecase/get_intake_usecase.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/custom_text_input_formatter.dart';
import 'package:opennutritracker/core/presentation/widgets/intake_date_time_field.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/serving_label_localizer.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/navigation_predicates.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/add_meal/presentation/log_time.dart';
import 'package:opennutritracker/features/add_meal/presentation/log_tray.dart';
import 'package:opennutritracker/features/add_meal/util/missing_nutrients_text.dart';
import 'package:opennutritracker/features/add_meal/util/portion_unit.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/presentation/bloc/meal_detail_bloc.dart';
import 'package:opennutritracker/features/meal_detail/util/package_portion.dart';
import 'package:opennutritracker/features/meal_detail/util/quick_serving_option.dart';
import 'package:opennutritracker/features/meal_detail/util/unit_change.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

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

  /// The row of the "look up later" list this food was found for. Logging
  /// takes it off that list and returns there.
  final KeptBarcodeEntity? keptBarcode;

  /// The most of one food that can be logged at once (#210).
  static const maxAmount = 10000;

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
    this.keptBarcode,
  }) : assert(
         editingTrayItem == null || logTray != null,
         'a row to edit needs the list it is on',
       );

  @override
  State<MealDetailBottomSheet> createState() => _MealDetailBottomSheetState();
}

class _MealDetailBottomSheetState extends State<MealDetailBottomSheet> {
  static final _log = Logger('MealDetailBottomSheet');

  final _quantityFocusNode = FocusNode();

  late final LogTime _logTime = widget.logTime ?? LogTime(widget.day);

  /// Set from the first tap on Add until its submission ends. The save can
  /// wait for the tracked-day lock (#1317) with the sheet still open, and
  /// a second tap would pass the duplicate check again and log the meal
  /// twice.
  bool _submitting = false;

  /// What the last unit change wrote, and the amount it was converted from.
  /// Null once the user types or picks another amount.
  ({String text, String unit, ({String text, String unit}) chosen})? _converted;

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
    if (widget.quantityTextController.text != _converted?.text) {
      _converted = null;
    }
    widget.onQuantityOrUnitChanged(
      widget.quantityTextController.text,
      widget.selectedUnit,
    );
  }

  void _onQuickServingSelected(QuickServingOption option) {
    _converted = null;
    _setQuantityAndUnit(_formatQuantity(option.quantity), option.unit);
  }

  /// Switches to [unit], keeping the amount of food rather than the number:
  /// 180 g becomes 1 serving, not 180 servings.
  void _onUnitSelected(String unit) {
    final shown = (
      text: widget.quantityTextController.text,
      unit: widget.selectedUnit,
    );
    if (unit == shown.unit) {
      // Nothing to convert, but still a choice: the page must know, or it
      // puts its own default here when the full record arrives.
      widget.onQuantityOrUnitChanged(shown.text, unit);
      return;
    }
    // Converted from the amount the user chose, not from the last converted
    // one, so going through several units does not add up their rounding and
    // going back gives the number that was typed.
    final converted = _converted;
    final chosen =
        converted != null &&
            converted.text == shown.text &&
            converted.unit == shown.unit
        ? converted.chosen
        : shown;
    final text = unit == chosen.unit
        ? chosen.text
        : amountInUnit(chosen.text, chosen.unit, unit, widget.product);
    if (text == null) {
      // No amount to convert: only the unit changes.
      _converted = null;
      widget.onQuantityOrUnitChanged(shown.text, unit);
      return;
    }
    _converted = (text: text, unit: unit, chosen: chosen);
    _setQuantityAndUnit(text, unit);
  }

  void _setQuantityAndUnit(String text, String unit) {
    // Detach the change listener before the programmatic write, otherwise
    // setting the controller's text fires _onQuantityChanged with the OLD
    // unit before the callback below applies the new one — so every chip
    // tap emitted a stale-unit UpdateKcalEvent (100 g briefly computed as
    // 100 servings) before landing on the right one.
    widget.quantityTextController.removeListener(_onQuantityChanged);
    widget.quantityTextController.text = text;
    widget.quantityTextController.addListener(_onQuantityChanged);
    widget.onQuantityOrUnitChanged(text, unit);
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
    // A row already on the list keeps the warning but can still change its
    // amount.
    final amountLocked = productMissingRequiredInfo && _editing == null;
    final logTray = widget.logTray;
    final addsToList = _addsToList;
    final canSubmit = !amountLocked && !_submitting;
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
                packageLabel: _packageLabel(context),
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
          child: BottomSheetSafeArea(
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
                              inputFormatters:
                                  CustomTextInputFormatter.doubleAsTyped(),
                              decoration: InputDecoration(
                                border: const OutlineInputBorder(
                                  borderRadius: Dimens.borderRadiusM,
                                ),
                                // 56 tall, as the unit field beside it.
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 16,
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
                              // The bloc follows a frame after the food, so
                              // its unit can be one this food does not list.
                              initialValue:
                                  offersUnit(
                                    widget.product,
                                    widget.selectedUnit,
                                  )
                                  ? widget.selectedUnit
                                  : null,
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
                                if (_packageLabel(context) case final label?)
                                  _getPackageDropdownItem(label),
                                if (offersSolidUnits(widget.product))
                                  ..._getSolidUnitDropdownItems(context),
                                if (offersLiquidUnits(widget.product))
                                  ..._getLiquidUnitDropdownItems(context),
                                if (offersBaseUnit(widget.product))
                                  ..._getOtherDropdownItems(context),
                              ],
                              onChanged: (value) {
                                if (value != null) _onUnitSelected(value);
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
                              missingNutrientsText(
                                context,
                                widget.product.missingRequiredNutrients,
                              ),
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
      widget.product.missingRequiredNutrients.isNotEmpty;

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
        SnackBar(content: Text(S.of(context).bulkAddRowQuantityTooSmall)),
      );
      return;
    }

    if (quantity > MealDetailBottomSheet.maxAmount) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(S.of(context).bulkAddRowQuantityTooLarge(10000)),
        ),
      );
      return;
    }

    final editing = _editing;

    // Check for duplicate additions (#212). Changing the amount of a row
    // already on the list adds nothing, so there is nothing to ask.
    final duplicate = editing == null ? await _checkForDuplicate() : null;
    if (!context.mounted) return;
    if (duplicate != null) {
      final shouldAdd = await _showDuplicateDialog(
        context,
        isToday: duplicate.isToday,
      );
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
      ).popUntil(bulkReviewOrNamedRoute(NavigationOptions.addMealRoute));
      return;
    }

    // The refreshes below only see the intake once it is stored, which
    // can wait for the tracked-day lock (#1317).
    //
    // A write that failed, or that a profile switch dropped, says so and
    // stays on the page so the user can try again; "Added" would claim a
    // food the diary does not have.
    final messenger = ScaffoldMessenger.of(context);
    final s = S.of(context);
    final bool written;
    try {
      written = await widget.mealDetailBloc.addIntake(
        context,
        widget.mealDetailBloc.state.selectedUnit,
        widget.mealDetailBloc.state.totalQuantityConverted,
        widget.intakeTypeEntity,
        widget.product,
        _logTime.value,
      );
    } catch (error, stackTrace) {
      _log.severe('Adding the intake failed', error, stackTrace);
      // Caught here, it no longer reaches crash reports on its own.
      Sentry.captureException(error, stackTrace: stackTrace);
      _showNotAdded(messenger, s.infoIntakeNotSavedLabel);
      return;
    }
    if (!written) {
      _showNotAdded(messenger, s.infoIntakeProfileChangedLabel);
      return;
    }
    await _takeOffKeptList();

    // Refresh Home Page
    locator<HomeBloc>().add(const LoadItemsEvent());

    // Refresh Diary Page - Pass the day to preserve selection (#154)
    locator<DiaryBloc>().add(const LoadDiaryYearEvent());
    locator<CalendarDayBloc>().add(const RefreshCalendarDayEvent());

    if (!context.mounted) return;
    // Show snackbar and return to dashboard. It names the meal, which a
    // large font can squeeze off the add screen's title.
    final mealName = AddMealExtension.fromIntakeTypeEntity(
      widget.intakeTypeEntity,
    ).getTypeName(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(S.of(context).quickAddAddedSnack(mealName))),
    );
    Navigator.of(context).popUntil(
      bulkReviewOrNamedRoute(
        widget.keptBarcode == null
            ? NavigationOptions.mainRoute
            : NavigationOptions.keptBarcodesRoute,
      ),
    );
  }

  /// Runs once the food is in the diary, so a row is never lost before that.
  /// A failure leaves the row on its list, where the user can remove it; it
  /// must not read as a failed log.
  Future<void> _takeOffKeptList() async {
    final kept = widget.keptBarcode;
    if (kept == null) return;
    try {
      await locator<KeptBarcodeRepository>().remove(kept.id);
    } catch (error, stackTrace) {
      _log.warning('Could not remove a kept barcode', error, stackTrace);
    }
  }

  void _showNotAdded(ScaffoldMessengerState messenger, String message) {
    messenger
      ..removeCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// #212: Looks for this food in the same meal of the day it would be
  /// logged to. Null when it is not there; otherwise whether that day is
  /// today, which the question names.
  ///
  /// [_logTime] holds a clock reading when the sheet was opened from Home or
  /// the + button or a time was picked, and a day label when it was opened
  /// from a day in the Diary. The queries take a label, so both go through the
  /// rule the Diary files the entry by.
  ///
  /// When the settings cannot be read, the day starts at midnight, as it does
  /// by default. That only decides whether to ask; the write reads the day
  /// start itself.
  Future<({bool isToday})?> _checkForDuplicate() async {
    final getIntakeUsecase = locator<GetIntakeUsecase>();
    final config = await locator<GetConfigUsecase>().getConfigOrNull();
    final hours = config?.dayStartOffsetHours ?? 0;
    final minutes = config?.dayStartOffsetMinutes ?? 0;
    final day = DayBoundaryCalc.dayLabelOf(
      _logTime.value,
      DayBoundaryCalc.totalMinutesOf(hours, minutes),
    );

    final type = widget.intakeTypeEntity;
    final getIntakeByDay = type.isExtra
        ? getIntakeUsecase.getExtraMealIntakesByDay
        : switch (type.storedType) {
            IntakeTypeDBO.breakfast => getIntakeUsecase.getBreakfastIntakeByDay,
            IntakeTypeDBO.lunch => getIntakeUsecase.getLunchIntakeByDay,
            IntakeTypeDBO.dinner => getIntakeUsecase.getDinnerIntakeByDay,
            IntakeTypeDBO.snack => getIntakeUsecase.getSnackIntakeByDay,
          };
    final dayIntakes = [
      for (final intake in await getIntakeByDay(
        day,
        dayStartOffsetHours: hours,
        dayStartOffsetMinutes: minutes,
      ))
        // The extra meals come in one list.
        if (!type.isExtra || intake.type == type) intake,
    ];

    // Check if meal with same code or name already exists
    final isDuplicate = dayIntakes.any(
      (intake) =>
          (widget.product.code != null &&
              intake.meal.code == widget.product.code) ||
          (widget.product.name != null &&
              intake.meal.name == widget.product.name),
    );
    if (!isDuplicate) return null;
    return (
      isToday: DateUtils.isSameDay(
        day,
        DayBoundaryCalc.currentLogicalDayLabel(hours, minutes),
      ),
    );
  }

  // #212: Show confirmation dialog for duplicate meals
  Future<bool?> _showDuplicateDialog(
    BuildContext context, {
    required bool isToday,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: Text(S.of(context).warningLabel),
          content: Text(
            isToday
                ? S.of(context).duplicateMealDialogContent
                : S.of(context).duplicateMealOtherDayDialogContent,
          ),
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
    final servingSize = widget.product.isCountedInServings
        ? S.of(context).servingLabel
        : widget.product.servingSize;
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

  String? _packageLabel(BuildContext context) => packageLabelFor(
    S.of(context),
    widget.product,
    usesImperialUnits: widget.usesImperialUnits,
  );

  DropdownMenuItem<String> _getPackageDropdownItem(String label) =>
      DropdownMenuItem(
        value: packageUnitFor(widget.product),
        // Wraps like the serving, so its weight is never cut off.
        child: Text(label, overflow: TextOverflow.ellipsis, maxLines: 3),
      );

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
    meal.isSolid || !meal.isLiquid && offersBaseUnit(meal);

/// Whether the unit dropdown lists ml and fl oz for [meal].
bool offersLiquidUnits(MealEntity meal) =>
    meal.isLiquid || !meal.isSolid && offersBaseUnit(meal);

/// Whether the unit dropdown lists g/ml for [meal]: always, except for a food
/// counted in servings, which has no weight to measure against (#1751).
bool offersBaseUnit(MealEntity meal) => !meal.isCountedInServings;

/// Whether [unit] is one of the values the unit dropdown offers for [meal].
/// A value it does not list would fail the dropdown's assertion.
bool offersUnit(MealEntity meal, String unit) {
  if (isPackageUnit(unit)) {
    return unit == packageUnitFor(meal) && packageAmountOf(meal) != null;
  }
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
  return unit == UnitDropdownItem.gml.toString() && offersBaseUnit(meal);
}
