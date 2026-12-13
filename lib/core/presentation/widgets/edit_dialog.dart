import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/intake_date_time_field.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/calc/unit_calc.dart';
import 'package:opennutritracker/core/utils/custom_text_input_formatter.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// What [EditDialog] hands back when it is confirmed: the entry's amount in
/// its stored metric unit, and the day and time it was eaten.
class IntakeEdit {
  final double amount;
  final DateTime dateTime;

  const IntakeEdit({required this.amount, required this.dateTime});

  /// The edit as the `fields` map the blocs' `updateIntakeItem` takes. The
  /// date is left out when it is still [intake]'s, so an edit of the amount
  /// alone writes what it always wrote.
  Map<String, dynamic> fieldsFor(IntakeEntity intake) => {
    'amount': amount,
    if (dateTime != intake.dateTime) 'dateTime': dateTime,
  };
}

/// Edits a logged entry: how much of it, and when it was eaten. Pops with
/// an [IntakeEdit], or with nothing when cancelled.
class EditDialog extends StatefulWidget {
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
  late DateTime _dateTime = widget.intakeEntity.dateTime;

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
      title: Text(S.of(context).editItemDialogTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextFormField(
            controller: amountEditingController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: CustomTextInputFormatter.doubleOnly(),
            decoration: InputDecoration(
              labelText: S.of(context).quantityLabel,
              suffixText: _convertUnit(widget.intakeEntity.meal.mealUnit ?? ''),
            ),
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
      actions: [
        TextButton(
          onPressed: () {
            final newAmount = double.tryParse(
              amountEditingController.text.replaceAll(',', '.'),
            );
            if (newAmount == null) return;
            Navigator.of(context).pop(
              IntakeEdit(
                amount: _convertBackToMetricValue(
                  newAmount,
                  widget.intakeEntity.meal.mealUnit,
                ),
                dateTime: _dateTime,
              ),
            );
          },
          child: Text(S.of(context).dialogOKLabel),
        ),
        TextButton(
          onPressed: () {
            Navigator.of(context).pop();
          },
          child: Text(S.of(context).dialogCancelLabel),
        ),
      ],
    );
  }

  double _convertValue(double value, String? unit) {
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
