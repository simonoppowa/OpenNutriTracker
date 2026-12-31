import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/core/utils/calc/unit_calc.dart';
import 'package:opennutritracker/core/utils/custom_text_input_formatter.dart';
import 'package:opennutritracker/core/utils/energy_macros_visibility.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

/// Asks for a new amount of a logged activity: its minutes, or the energy of
/// a Custom one.
///
/// Closes with the new amount, energy in kcal. Closes with null when there is
/// nothing to store: on Cancel, and on OK with the amount it opened with.
class EditActivityDialog extends StatefulWidget {
  /// What the dialog returns when the user taps Delete. OK never returns
  /// it: an amount of 0 or less is refused.
  static const deleteResult = -1.0;

  final UserActivityEntity activityEntity;

  const EditActivityDialog({super.key, required this.activityEntity});

  @override
  State<EditActivityDialog> createState() => _EditActivityDialogState();
}

class _EditActivityDialogState extends State<EditActivityDialog> {
  late TextEditingController _quantityController;
  bool _didSeed = false;

  /// The amount the field opened with, rounded as it is shown there.
  double? _seeded;

  /// Why OK did not close the dialog, until the amount is changed.
  String? _error;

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

  double? get _typed => _quantityController.text.toLenientDoubleOrNull();

  void _submit({required bool usesKj}) {
    final typed = _typed;
    // Before the checks: a stored amount can be so small that it shows as 0.
    if (typed == _seeded) {
      Navigator.of(context).pop();
      return;
    }
    if (typed == null || typed <= 0) {
      setState(
        () => _error = typed == null
            ? S.of(context).bulkAddRowQuantityInvalid
            : S.of(context).bulkAddRowQuantityTooSmall,
      );
      return;
    }
    Navigator.of(
      context,
    ).pop(_isCustom && usesKj ? UnitCalc.kjToKcal(typed) : typed);
  }

  @override
  Widget build(BuildContext context) {
    final usesKj = context.watch<EnergyUnitProvider>().usesKilojoules;
    // A Custom activity stores nothing but its energy. While that is hidden
    // the field starts empty: a new value can be typed, and OK without one
    // changes nothing (#1312).
    final hidesStoredValue = _isCustom && !showsEnergyAndMacros(context);
    // For Custom activities the dialog respects the user's Energy unit
    // setting (#177): the displayed value, suffix, and the parsed
    // result handed back to the caller all stay in the unit the user
    // is reading. The caller continues to receive a kcal figure
    // (everything on disk is kcal), so the conversion is local here.
    if (!_didSeed) {
      _didSeed = true;
      final storedKcal = _isCustom
          ? (widget.activityEntity.userKcal ?? widget.activityEntity.burnedKcal)
          : widget.activityEntity.duration;
      final displayValue = (_isCustom && usesKj)
          ? UnitCalc.kcalToKj(storedKcal)
          : storedKcal;
      if (!hidesStoredValue) {
        _quantityController.text = displayValue.toQuantityText();
      }
      _seeded = _typed;
    }

    final suffix = _isCustom
        ? (usesKj ? S.of(context).kjLabel : S.of(context).kcalLabel)
        : S.of(context).minuteShortLabel;

    return AlertDialog(
      title: Text(S.of(context).editItemDialogTitle),
      // As in EditDialog: with the error and a large font it can be taller
      // than what a small screen leaves above the keyboard.
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            identifier: 'edit-activity-quantity-input',
            child: TextFormField(
              controller: _quantityController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: CustomTextInputFormatter.doubleOnly(),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              decoration: InputDecoration(
                labelText: _isCustom
                    ? (usesKj
                        ? S.of(context).mealEnergyLabel
                        : S.of(context).customActivityKcalLabel)
                    : S.of(context).quantityLabel,
                suffixText: suffix,
                errorText: _error,
                errorMaxLines: 5,
              ),
            ),
          ),
        ],
      ),
      actions: [
        // As in EditDialog: a way to delete that needs no long-press or drag.
        Semantics(
          identifier: 'edit-activity-delete',
          child: TextButton(
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () =>
                Navigator.of(context).pop(EditActivityDialog.deleteResult),
            child: Text(S.of(context).dialogDeleteLabel),
          ),
        ),
        TextButton(
          onPressed: () => _submit(usesKj: usesKj),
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
