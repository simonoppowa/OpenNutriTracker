import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/sheet_bottom_inset.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/generated/l10n.dart';

const _maxAmount = 10000;

class IngredientQuantitySelection {
  final double amount;
  final String unit;
  const IngredientQuantitySelection({required this.amount, required this.unit});
}

/// Modal bottom sheet that asks for the amount + unit of an ingredient.
/// Returns an [IngredientQuantitySelection] or null if cancelled.
Future<IngredientQuantitySelection?> showIngredientQuantityDialog(
  BuildContext context, {
  required MealEntity meal,
  double? initialAmount,
  String? initialUnit,
}) {
  return showModalBottomSheet<IngredientQuantitySelection>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => _IngredientQuantitySheet(
      meal: meal,
      initialAmount: initialAmount,
      initialUnit: initialUnit,
    ),
  );
}

class _IngredientQuantitySheet extends StatefulWidget {
  final MealEntity meal;
  final double? initialAmount;
  final String? initialUnit;

  const _IngredientQuantitySheet({
    required this.meal,
    this.initialAmount,
    this.initialUnit,
  });

  @override
  State<_IngredientQuantitySheet> createState() =>
      _IngredientQuantitySheetState();
}

class _IngredientQuantitySheetState extends State<_IngredientQuantitySheet> {
  late TextEditingController _amountController;
  late String _unit;

  /// Why the amount was refused, until it is changed.
  String? _amountError;

  @override
  void initState() {
    super.initState();
    _amountController = TextEditingController(
      text: widget.initialAmount != null
          ? widget.initialAmount!.toString()
          : '',
    );
    _unit = widget.initialUnit ?? _defaultUnit(widget.meal);
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  String _defaultUnit(MealEntity meal) {
    if (meal.hasServingValues) return 'serving';
    if (meal.isLiquid) return 'ml';
    return 'g';
  }

  /// The units of the food, and the ingredient's own when that is not one of
  /// them: imported recipes can carry any, and the dropdown needs its value.
  List<DropdownMenuItem<String>> _unitItems(BuildContext context) {
    final items = _mealUnitItems();
    final initialUnit = widget.initialUnit;
    if (initialUnit != null && !items.any((i) => i.value == initialUnit)) {
      items.add(_unitItem(initialUnit));
    }
    return items;
  }

  List<DropdownMenuItem<String>> _mealUnitItems() {
    final items = <DropdownMenuItem<String>>[];
    if (widget.meal.hasServingValues) {
      items.add(_unitItem('serving'));
    }
    // No weight to measure against (#1751).
    if (widget.meal.isCountedInServings) return items;
    if (widget.meal.isSolid ||
        (!widget.meal.isLiquid && !widget.meal.isSolid)) {
      items.add(_unitItem('g'));
      items.add(_unitItem('kg'));
      items.add(_unitItem('oz'));
    }
    if (widget.meal.isLiquid ||
        (!widget.meal.isLiquid && !widget.meal.isSolid)) {
      items.add(_unitItem('ml'));
      items.add(_unitItem('l'));
      items.add(_unitItem('fl.oz'));
    }
    return items;
  }

  DropdownMenuItem<String> _unitItem(String unit) {
    return DropdownMenuItem(
      value: unit,
      child: Text(unit, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final fieldBorder = OutlineInputBorder(
      borderRadius: Dimens.borderRadiusS,
      borderSide: BorderSide(color: palette.border, width: Dimens.hairline),
    );
    return Padding(
      padding: EdgeInsets.only(bottom: sheetBottomInset(context)),
      child: Container(
        padding: const EdgeInsets.fromLTRB(Dimens.spacing24, Dimens.spacing24, Dimens.spacing24, Dimens.spacing16),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(Dimens.radiusXL),
            topRight: Radius.circular(Dimens.radiusXL),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: palette.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: Dimens.spacing20),
            Text(
              widget.meal.name ?? '?',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: Dimens.spacing16),
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TextFormField(
                    controller: _amountController,
                    autofocus: true,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(
                        RegExp(r'^\d+([.,]\d{0,2})?$'),
                      ),
                    ],
                    decoration: InputDecoration(
                      labelText: S.of(context).recipeIngredientAmountLabel,
                      border: fieldBorder,
                      enabledBorder: fieldBorder,
                    ),
                    onChanged: (_) {
                      if (_amountError != null) {
                        setState(() => _amountError = null);
                      }
                    },
                  ),
                ),
                const SizedBox(width: Dimens.spacing12),
                Expanded(
                  flex: 2,
                  child: DropdownButtonFormField<String>(
                    isExpanded: true,
                    itemHeight: null,
                    initialValue: _unit,
                    borderRadius: Dimens.borderRadiusM,
                    decoration: InputDecoration(
                      labelText: S.of(context).recipeIngredientUnitLabel,
                      border: fieldBorder,
                      enabledBorder: fieldBorder,
                    ),
                    items: _unitItems(context),
                    onChanged: (value) {
                      if (value != null) {
                        setState(() => _unit = value);
                      }
                    },
                  ),
                ),
              ],
            ),
            // Here and not in a snackbar, which this sheet would cover. The
            // whole width, since the field is too narrow for the sentence.
            if (_amountError case final error?)
              Padding(
                padding: const EdgeInsets.only(top: Dimens.spacing4),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    error,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ),
            const SizedBox(height: Dimens.spacing24),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: Dimens.spacing16),
                  shape: Dimens.shapeM,
                ),
                onPressed: _onConfirm,
                child: Text(S.of(context).addLabel),
              ),
            ),
            const SizedBox(height: Dimens.spacing8),
          ],
        ),
      ),
    );
  }

  void _onConfirm() {
    final raw = _amountController.text.replaceAll(',', '.');
    final amount = double.tryParse(raw);
    final error = _errorFor(amount);
    if (amount == null || error != null) {
      setState(() => _amountError = error);
      return;
    }
    Navigator.of(context).pop(
      IngredientQuantitySelection(amount: amount, unit: _unit),
    );
  }

  /// The limits of the food page. An ingredient that is in the recipe already
  /// can be outside them (shares used to store 0 for a small amount), and is
  /// confirmed as it was.
  String? _errorFor(double? amount) {
    final isUnchanged =
        amount != null &&
        amount == widget.initialAmount &&
        _unit == widget.initialUnit;
    if (isUnchanged) return null;
    if (amount == null || amount <= 0) {
      return S.of(context).bulkAddRowQuantityTooSmall;
    }
    if (amount > _maxAmount) {
      return S.of(context).bulkAddRowQuantityTooLarge(_maxAmount);
    }
    return null;
  }
}
