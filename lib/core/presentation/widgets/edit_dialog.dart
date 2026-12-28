import 'package:flutter/material.dart';
import 'package:opennutritracker/core/presentation/widgets/logged_food_nutrients_sheet.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/utils/calc/unit_calc.dart';
import 'package:opennutritracker/core/utils/custom_text_input_formatter.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/generated/l10n.dart';

class EditDialog extends StatefulWidget {
  /// What the dialog returns when the user taps Delete. OK never returns
  /// it: an amount of 0 or less is refused.
  static const deleteResult = -1.0;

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
  late TextEditingController amountEditingController;

  /// Edited in servings, the only amount a food without a weight has (#1751).
  bool get _countsServings => widget.intakeEntity.meal.isCountedInServings;

  @override
  void initState() {
    super.initState();
    double initialAmount = _convertValue(
      widget.intakeEntity.amount,
      widget.intakeEntity.meal.mealUnit,
    );
    amountEditingController = TextEditingController(
      text: initialAmount.toStringAsFixed(2),
    );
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
            controller: amountEditingController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: CustomTextInputFormatter.doubleOnly(),
            decoration: InputDecoration(
              labelText: S.of(context).quantityLabel,
              suffixText: _countsServings
                  ? S.of(context).servingLabel
                  : _convertUnit(widget.intakeEntity.meal.mealUnit ?? ''),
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
              onPressed: () {
                final newAmount = double.tryParse(
                  amountEditingController.text.replaceAll(',', '.'),
                );
                if (newAmount == null || newAmount <= 0) return;
                Navigator.of(context).pop(
                  _convertBackToMetricValue(
                    newAmount,
                    widget.intakeEntity.meal.mealUnit,
                  ),
                );
              },
              child: Text(S.of(context).dialogOKLabel),
            ),
          ],
        ),
      ],
    );
  }

  double _convertValue(double value, String? unit) {
    if (_countsServings) return value / MealEntity.countedServing;
    switch (unit) {
      case 'g':
        return widget.usesImperialUnits ? UnitCalc.gToOz(value) : value;
      case 'ml':
        return widget.usesImperialUnits ? UnitCalc.mlToFlOz(value) : value;
      default:
        return value;
    }
  }

  double _convertBackToMetricValue(double value, String? unit) {
    if (_countsServings) return value * MealEntity.countedServing;
    switch (unit) {
      case 'g':
        return widget.usesImperialUnits ? UnitCalc.ozToG(value) : value;
      case 'ml':
        return widget.usesImperialUnits ? UnitCalc.flOzToMl(value) : value;
      default:
        return value;
    }
  }

  String _convertUnit(String unit) {
    switch (unit) {
      case 'g':
        return widget.usesImperialUnits ? 'oz' : 'g';
      case 'ml':
        return widget.usesImperialUnits ? 'fl.oz' : 'ml';
      default:
        return unit;
    }
  }
}
