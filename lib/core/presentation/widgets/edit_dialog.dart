import 'package:flutter/material.dart';
import 'package:opennutritracker/core/presentation/widgets/logged_food_nutrients_sheet.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/intake_date_time_field.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/custom_text_input_formatter.dart';
import 'package:opennutritracker/core/utils/energy_display.dart';
import 'package:opennutritracker/core/utils/energy_macros_visibility.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_detail_macro_nutrients.dart';
import 'package:opennutritracker/features/meal_detail/presentation/widgets/meal_detail_nutriments_table.dart';
import 'package:opennutritracker/features/meal_detail/util/logged_amount_unit.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// What [EditDialog] hands back when it is confirmed: the entry's amount as it
/// is stored, see [storedAmount], the unit to store with it, and when it was
/// eaten.
class IntakeEdit {
  final double amount;
  final String unit;

  /// Null in [EditDialog.deleteResult] only.
  final DateTime? dateTime;

  const IntakeEdit({required this.amount, required this.unit, this.dateTime});

  /// The edit as the `fields` map the blocs' `updateIntakeItem` takes. The
  /// unit and the date are left out when they are still [intake]'s.
  Map<String, dynamic> fieldsFor(IntakeEntity intake) => {
    'amount': amount,
    if (unit != intake.unit) 'unit': unit,
    if (dateTime != null && dateTime != intake.dateTime) 'dateTime': dateTime,
  };
}

/// Changes how much of a logged food was eaten, in the unit it was logged in
/// (#1637), and when. Pops with an [IntakeEdit], which is [deleteResult] for
/// Delete, or with nothing when cancelled.
class EditDialog extends StatefulWidget {
  /// The amount field, for tests.
  static const amountFieldKey = Key('edit-dialog-amount');

  /// The field for what was left uneaten, for tests.
  static const leftoverFieldKey = Key('edit-dialog-leftover');

  /// The fractions offered for what was left uneaten.
  static const leftoverFractions = {
    '¼': 1 / 4,
    '⅓': 1 / 3,
    '½': 1 / 2,
    '¾': 3 / 4,
  };

  /// The macros stack once the text scale is above this (130 %), the same
  /// point at which the home macro rings stack (`MacroNutrientsView`).
  /// It is measured on 10 px text, so a non-linear scaler is judged by
  /// how it treats small labels like these.
  static const stackAboveTextScale = 1.3;

  /// What the dialog returns when the user taps Delete. OK never returns
  /// it: an amount of 0 or less is refused.
  static const deleteResult = IntakeEdit(amount: -1, unit: '');

  final IntakeEntity intakeEntity;
  final bool usesImperialUnits;

  const EditDialog({
    super.key,
    required this.intakeEntity,
    required this.usesImperialUnits,
  });

  @override
  State<StatefulWidget> createState() => _EditDialogState();
}

class _EditDialogState extends State<EditDialog> {
  final amountEditingController = TextEditingController();
  final leftoverEditingController = TextEditingController();

  late final List<String> _units = unitsForLogged(
    widget.intakeEntity,
    usesImperialUnits: widget.usesImperialUnits,
  );
  late final String _openedIn = openingUnitForLogged(
    widget.intakeEntity,
    usesImperialUnits: widget.usesImperialUnits,
  );
  late String _unit = _openedIn;

  /// The amount, as stored, that [_shownText] stands for. The text is rounded
  /// and this is not, so an amount nobody retyped is saved as it was however
  /// often the unit changes.
  late double _amount = widget.intakeEntity.amount;

  late DateTime _dateTime = widget.intakeEntity.dateTime;

  /// What the dialog itself wrote in the field, or null when the field holds
  /// only the user's text.
  String? _shownText;
  bool _showsError = false;

  @override
  void initState() {
    super.initState();
    _showAmount();
  }

  @override
  void dispose() {
    amountEditingController.dispose();
    leftoverEditingController.dispose();
    super.dispose();
  }

  void _showAmount() {
    final text = formatAmountInUnit(
      amountInUnit(_amount, _unit, widget.intakeEntity.meal),
    );
    _shownText = text;
    amountEditingController.text = text;
  }

  /// The amount in the field as it is stored, or null when it is empty, not a
  /// number, or not above 0.
  double? _enteredAmount() {
    final text = amountEditingController.text;
    if (text == _shownText) return _amount > 0 ? _amount : null;
    final typed = double.tryParse(text.replaceAll(',', '.'));
    if (typed == null || !typed.isFinite || typed <= 0) return null;
    final amount = storedAmount(typed, _unit, widget.intakeEntity.meal);
    return amount.isFinite ? amount : null;
  }

  /// Sets the amount to what was logged less [left], both as stored, so the
  /// new amount shows in its own field before it is saved.
  void _takeOff(double left) => setState(() {
    _amount = widget.intakeEntity.amount - left;
    _showsError = false;
    _showAmount();
  });

  /// A leftover that is no number, or more than was logged, takes nothing
  /// off: typing 400 goes through 40, which must not stay taken off.
  void _onLeftoverChanged(String text) {
    final left = _enteredLeftover();
    final fits = left != null && left <= widget.intakeEntity.amount;
    _takeOff(fits ? left : 0);
  }

  void _onLeftoverFraction(double fraction) {
    final left = widget.intakeEntity.amount * fraction;
    _showLeftover(left);
    _takeOff(left);
  }

  void _showLeftover(double left) => leftoverEditingController.text =
      formatAmountInUnit(amountInUnit(left, _unit, widget.intakeEntity.meal));

  /// The leftover in its field as it would be stored, or null for none.
  double? _enteredLeftover() {
    final typed = double.tryParse(
      leftoverEditingController.text.replaceAll(',', '.'),
    );
    if (typed == null || typed < 0) return null;
    final left = storedAmount(typed, _unit, widget.intakeEntity.meal);
    return left.isFinite ? left : null;
  }

  /// Keeps the amount of food and shows it in [unit]. A field without a
  /// usable amount is left as it is, to be read in the new unit.
  void _onUnitChanged(String? unit) {
    if (unit == null || unit == _unit) return;
    final amount = _enteredAmount();
    final left = _enteredLeftover();
    setState(() {
      _unit = unit;
      if (left != null) _showLeftover(left);
      if (amount == null) {
        _shownText = null;
      } else {
        _amount = amount;
        _showsError = false;
        _showAmount();
      }
    });
  }

  void _confirm() {
    final amount = _enteredAmount();
    if (amount == null) {
      setState(() => _showsError = true);
      return;
    }
    Navigator.of(context).pop(
      IntakeEdit(
        amount: amount,
        unit: _unitToStore(amount),
        dateTime: _dateTime,
      ),
    );
  }

  /// The entry's own unit unless the user picked another. An entry in grams
  /// shown in ounces because of the setting stays in grams. One logged as a
  /// serving that opened as its weight becomes a weight once [amount] is
  /// another one, if the dialog offers the serving too.
  String _unitToStore(double amount) {
    if (_unit != _openedIn) return _unit;
    final logged = widget.intakeEntity.unit;
    final isUnchanged = amount == widget.intakeEntity.amount;
    return isUnchanged || !_units.contains(logged) ? logged : _unit;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        children: [
          Expanded(child: Text(S.of(context).editItemDialogTitle)),
          // The dialog is where a tap on a logged food leads, so the food's
          // nutrients are one more tap from there (#811).
          Semantics(
            identifier: 'edit-item-nutrients',
            child: IconButton(
              icon: const Icon(Icons.info_outline_rounded),
              tooltip: S.of(context).nutritionInfoLabel,
              onPressed: () => showLoggedFoodNutrients(
                context,
                widget.intakeEntity,
                usesImperialUnits: widget.usesImperialUnits,
              ),
            ),
          ),
        ],
      ),
      // At a large font above the keyboard a small screen is shorter than
      // the dialog.
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextFormField(
            key: EditDialog.amountFieldKey,
            controller: amountEditingController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: CustomTextInputFormatter.doubleOnly(),
            onChanged: (_) {
              if (_showsError) setState(() => _showsError = false);
            },
            decoration: InputDecoration(
              labelText: S.of(context).quantityLabel,
              suffixText: _units.length == 1 ? _labelOf(_unit) : null,
              errorText: _showsError
                  ? S.of(context).bulkAddRowQuantityTooSmall
                  : null,
              errorMaxLines: 3,
            ),
          ),
          if (_units.length > 1) ...[
            const SizedBox(height: Dimens.spacing16),
            Semantics(
              identifier: 'edit-item-unit',
              child: DropdownButtonFormField<String>(
                isExpanded: true,
                itemHeight: null,
                isDense: false,
                initialValue: _unit,
                decoration: InputDecoration(labelText: S.of(context).unitLabel),
                items: [
                  for (final unit in _units)
                    DropdownMenuItem(
                      value: unit,
                      child: Text(
                        _labelOf(unit),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: _onUnitChanged,
              ),
            ),
          ],
          if (widget.intakeEntity.amount > 0) ...[
            const SizedBox(height: Dimens.spacing16),
            Semantics(
              identifier: 'edit-item-leftover',
              child: TextField(
                key: EditDialog.leftoverFieldKey,
                controller: leftoverEditingController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: CustomTextInputFormatter.doubleOnly(),
                onChanged: _onLeftoverChanged,
                decoration: InputDecoration(
                  labelText: S.of(context).leftoverLabel,
                ),
              ),
            ),
            const SizedBox(height: Dimens.spacing8),
            Wrap(
              spacing: Dimens.spacing8,
              children: [
                for (final MapEntry(key: label, value: fraction)
                    in EditDialog.leftoverFractions.entries)
                  ActionChip(
                    label: Text(label),
                    onPressed: () => _onLeftoverFraction(fraction),
                  ),
              ],
            ),
          ],
          const SizedBox(height: Dimens.spacing16),
          // The energy and macros of the amount being typed (#1330).
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: amountEditingController,
            builder: (context, _, _) => _buildNutrition(context),
          ),
          const SizedBox(height: Dimens.spacing16),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: IntakeDateTimeField(
              value: _dateTime,
              onChanged: (value) => setState(() => _dateTime = value),
              identifierPrefix: 'edit-intake',
            ),
          ),
        ],
      ),
      // Delete on its own on the left, so deleting needs no long-press or
      // drag; Cancel and the confirming OK together on the right.
      actionsAlignment: MainAxisAlignment.spaceBetween,
      actions: [
        Semantics(
          identifier: 'edit-item-delete',
          child: TextButton(
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.of(context).pop(EditDialog.deleteResult),
            child: Text(S.of(context).dialogDeleteLabel),
          ),
        ),
        // Stacks at a large font on a narrow phone, where a Row overflows.
        OverflowBar(
          overflowAlignment: OverflowBarAlignment.end,
          children: [
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
              },
              child: Text(S.of(context).dialogCancelLabel),
            ),
            TextButton(
              onPressed: _confirm,
              child: Text(S.of(context).dialogOKLabel),
            ),
          ],
        ),
      ],
    );
  }

  String _labelOf(String unit) => loggedUnitLabel(
    S.of(context),
    unit,
    widget.intakeEntity.meal,
    usesImperialUnits: widget.usesImperialUnits,
  );

  /// The typed amount as it is stored, or null when the field holds none
  /// (empty, not a number, too large). Unlike [_enteredAmount] it takes 0.
  double? _previewAmount() {
    final text = amountEditingController.text;
    if (text == _shownText) return _amount;
    final typed = double.tryParse(text.replaceAll(',', '.'));
    if (typed == null || !typed.isFinite || typed < 0) return null;
    final amount = storedAmount(typed, _unit, widget.intakeEntity.meal);
    return amount.isFinite ? amount : null;
  }

  /// [perUnit] scaled to [amount], the way [IntakeEntity.totalKcal] and its
  /// siblings do it. Null, shown as unknown, when the food lacks the value
  /// or there is no amount: a missing value must not read as 0 (#1474).
  double? _total(double? amount, double? perUnit) {
    if (amount == null || perUnit == null) return null;
    final total = amount * perUnit;
    return total.isFinite ? total : null;
  }

  Widget _buildNutrition(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final nutriments = widget.intakeEntity.meal.nutriments;
    final amount = _previewAmount();
    final kcal = _total(amount, nutriments.energyPerUnit);
    final shown = shownNutrients(context);

    final macros = [
      if (shown.carbs)
        MealDetailMacroNutrients(
          typeString: S.of(context).carbsLabel,
          value: _total(amount, nutriments.carbohydratesPerUnit),
          color: palette.carbs,
        ),
      if (shown.fat)
        MealDetailMacroNutrients(
          typeString: S.of(context).fatLabel,
          value: _total(amount, nutriments.fatPerUnit),
          color: palette.fat,
        ),
      if (shown.protein)
        MealDetailMacroNutrients(
          typeString: S.of(context).proteinLabel,
          value: _total(amount, nutriments.proteinsPerUnit),
          color: palette.protein,
        ),
    ];
    // Side by side the three share a narrow dialog; at a large font they
    // stack, as the home macro rings do. Either way a label too long for
    // its space ("Kohlenhydrate") shrinks rather than overflows.
    final stack =
        MediaQuery.textScalerOf(context).scale(10) / 10 >
        EditDialog.stackAboveTextScale;
    Widget fit(Widget macro) => FittedBox(fit: BoxFit.scaleDown, child: macro);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (shown.energy) ...[
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              kcal == null
                  ? missingNutrientPlaceholder
                  : EnergyDisplay.formatWithUnit(context, kcal),
              maxLines: 1,
              style: Theme.of(
                context,
              ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(height: Dimens.spacing16),
        ],
        if (stack)
          for (final (i, macro) in macros.indexed) ...[
            if (i > 0) const SizedBox(height: Dimens.spacing12),
            fit(macro),
          ]
        else
          Row(
            children: [for (final macro in macros) Expanded(child: fit(macro))],
          ),
      ],
    );
  }
}

/// What to tell the user after an edit: "Item updated", or the day the
/// entry went to when the edit changed its date — it has just left the list
/// they were looking at. [movedTo] is what `updateIntakeItem` returned.
String intakeEditedMessage(BuildContext context, DateTime? movedTo) {
  final s = S.of(context);
  if (movedTo == null) return s.itemUpdatedSnackbar;
  // "Sat, Dec 12" within the year, "Dec 12, 2025" outside it.
  final material = MaterialLocalizations.of(context);
  final date = movedTo.year == DateTime.now().year
      ? material.formatMediumDate(movedTo)
      : material.formatShortDate(movedTo);
  return s.intakeMovedSnackbar(date);
}
