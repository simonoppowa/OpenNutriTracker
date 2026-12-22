import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/utils/calc/unit_calc.dart';
import 'package:opennutritracker/core/utils/energy_display.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

class EditActivityDialog extends StatefulWidget {
  final UserActivityEntity activityEntity;

  const EditActivityDialog({super.key, required this.activityEntity});

  @override
  State<EditActivityDialog> createState() => _EditActivityDialogState();
}

class _EditActivityDialogState extends State<EditActivityDialog> {
  late TextEditingController _quantityController;
  bool _didSeed = false;

  bool get _isCustom => widget.activityEntity.physicalActivityEntity.isCustom;

  @override
  void initState() {
    super.initState();
    _quantityController = TextEditingController();
  }

  @override
  void dispose() {
    _quantityController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final energyUnit = context.watch<EnergyUnitProvider>().energyUnit;
    // Custom activity energy is displayed in the user's selected unit.
    // Stored energy values remain in kcal, so the input is converted
    // back to kcal before returning the result to the caller.
    if (!_didSeed) {
      _didSeed = true;

      final storedKcal = _isCustom
          ? (widget.activityEntity.userKcal ?? widget.activityEntity.burnedKcal)
          : widget.activityEntity.duration;

      final displayValue = _isCustom
          ? EnergyDisplay.convert(context, storedKcal)
          : storedKcal;

      _quantityController.text = displayValue.toInt().toString();
    }

    final suffix = _isCustom
        ? EnergyDisplay.unitLabel(context)
        : S.of(context).minuteShortLabel;

    return AlertDialog(
      title: Text(S.of(context).editItemDialogTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            identifier: 'edit-activity-quantity-input',
            child: TextFormField(
              controller: _quantityController,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: _isCustom
                    ? (energyUnit == EnergyUnit.kcal
                          ? S.of(context).customActivityKcalLabel
                          : S.of(context).mealEnergyLabel)
                    : S.of(context).quantityLabel,
                suffixText: suffix,
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () {
            final parsed = double.tryParse(_quantityController.text);
            if (parsed != null && parsed > 0) {
              final result = !_isCustom
                  ? parsed
                  : switch (energyUnit) {
                      EnergyUnit.kcal => parsed,
                      EnergyUnit.kJ => UnitCalc.kjToKcal(parsed),
                      EnergyUnit.wh => UnitCalc.whToKcal(parsed),
                    };
              Navigator.of(context).pop(result);
            }
          },
          child: Text(S.of(context).dialogOKLabel),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(S.of(context).dialogCancelLabel),
        ),
      ],
    );
  }
}
