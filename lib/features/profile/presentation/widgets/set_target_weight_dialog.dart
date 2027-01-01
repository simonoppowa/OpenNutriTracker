import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/utils/calc/unit_calc.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_picker_bounds.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/body_weight_input.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/horizontal_picker.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Outcome of [SetTargetWeightDialog]. The dialog has three exits:
///
///   * Cancel — returns `null` from `showDialog`.
///   * OK with a value — returns a [TargetWeightDialogResult] with [value]
///     set (in kg) and [clear] false. Caller persists the new target.
///   * Clear (only offered when a target is already set) — returns a result
///     with [clear] true and [value] null. Caller writes `null` back to the
///     user record.
///
/// Keeping clear separate from "OK with value" means a user who never wanted
/// a target in the first place isn't forced to commit to an arbitrary number
/// just to back out of the dialog.
class TargetWeightDialogResult {
  /// Weight in kilograms, or null when [clear] is true.
  final double? value;
  final bool clear;

  const TargetWeightDialogResult.value(this.value) : clear = false;
  const TargetWeightDialogResult.cleared() : value = null, clear = true;
}

class SetTargetWeightDialog extends StatefulWidget {
  /// Initial weight to centre the picker on, in kilograms. When the user has
  /// no existing target the caller typically seeds this from current weight.
  /// Null when there is neither (#1754): the target is then typed into an
  /// empty field, see `SetWeightDialog.initialKg`.
  final double? initialKg;

  /// Whether the user already has a target set. Controls whether the
  /// "Clear target" action is offered alongside the OK / Cancel buttons.
  final bool hasExistingTarget;

  final BodyWeightUnit unit;

  const SetTargetWeightDialog({
    super.key,
    required this.initialKg,
    required this.hasExistingTarget,
    required this.unit,
  });

  @override
  State<SetTargetWeightDialog> createState() => _SetTargetWeightDialogState();
}

class _SetTargetWeightDialogState extends State<SetTargetWeightDialog> {
  // Picker display value for kg / lb paths.
  late double _pickerDisplayWeight;

  // Typed path: kg from BodyWeightInput, null if invalid/empty. Always used
  // when [_isTyped]; beside a ruler only when [_typedLast] is set.
  double? _typedKg;

  // For kg / lb a typed field sits under the ruler, as a target far off takes
  // many flings. It follows the ruler; whichever was moved last is the value
  // saved.
  bool _typedLast = false;

  // An empty field that was never typed into is no error.
  bool _hasTyped = false;

  /// Stones have no ruler, and neither has a first weight.
  bool get _isTyped =>
      widget.unit == BodyWeightUnit.st || widget.initialKg == null;

  @override
  void initState() {
    super.initState();
    // Not used without an initial weight.
    _pickerDisplayWeight = _toDisplay(widget.initialKg ?? 0);
    _typedKg = widget.initialKg;
  }

  double _toDisplay(double kg) {
    switch (widget.unit) {
      case BodyWeightUnit.kg:
        return kg;
      case BodyWeightUnit.lb:
        return UnitCalc.kgToLbs(kg);
      case BodyWeightUnit.st:
        return 0; // placeholder — st uses BodyWeightInput
    }
  }

  double _pickerWeightToKg(double display) {
    switch (widget.unit) {
      case BodyWeightUnit.kg:
        return display;
      case BodyWeightUnit.lb:
        return UnitCalc.lbsToKg(display);
      case BodyWeightUnit.st:
        return display; // unreachable
    }
  }

  void _submitValue() {
    final double kg;
    if (_isTyped || _typedLast) {
      final valid = _typedKg;
      if (valid == null) {
        Navigator.of(context).pop();
        return;
      }
      kg = valid;
    } else {
      final isImperial = widget.unit == BodyWeightUnit.lb;
      final display = clampWeightSelection(
        _pickerDisplayWeight,
        minSelectableWeight(_pickerDisplayWeight, isImperial),
      );
      kg = _pickerWeightToKg(display);
    }
    Navigator.of(context).pop(TargetWeightDialogResult.value(kg));
  }

  @override
  Widget build(BuildContext context) {
    final isImperial = widget.unit == BodyWeightUnit.lb;
    final minWeight = minSelectableWeight(_pickerDisplayWeight, isImperial);
    final maxWeight = maxSelectableWeight(_pickerDisplayWeight, isImperial);

    final invalid = (_isTyped || _typedLast) && _typedKg == null;
    final error = invalid && (widget.initialKg != null || _hasTyped)
        ? S.of(context).onboardingWrongWeightLabel
        : null;

    return AlertDialog(
      title: Text(S.of(context).profileTargetWeightLabel),
      content: Wrap(
        children: [
          Column(
            children: [
              if (_isTyped)
                BodyWeightInput(
                  initialKg: widget.initialKg,
                  unit: widget.unit,
                  identifierPrefix: 'set-target-weight-dialog',
                  autofocus: true,
                  errorText: error,
                  onInputPresenceChanged: (hasText) => _hasTyped = hasText,
                  onChangedKg: (kg) => setState(() => _typedKg = kg),
                )
              else
                // Dimmed while the typed weight below is the one saved.
                Opacity(
                  opacity: _typedLast ? 0.38 : 1,
                  child: Semantics(
                    identifier: 'set-target-weight-dialog-picker',
                    child: HorizontalPicker(
                      label: S.of(context).profileTargetWeightLabel,
                      value: _pickerDisplayWeight,
                      height: 100,
                      minValue: minWeight,
                      maxValue: maxWeight,
                      divisions: weightDivisions(
                        _pickerDisplayWeight,
                        isImperial,
                      ),
                      suffix: isImperial
                          ? S.of(context).lbsLabel
                          : S.of(context).kgLabel,
                      onChanged: (value) {
                        setState(() {
                          _pickerDisplayWeight = value;
                          _typedLast = false;
                        });
                      },
                    ),
                  ),
                ),
              if (!_isTyped)
                BodyWeightInput(
                  // Reseeded each time the ruler moves.
                  key: ValueKey(_pickerDisplayWeight.toStringAsFixed(1)),
                  initialKg: _pickerWeightToKg(
                    double.parse(_pickerDisplayWeight.toStringAsFixed(1)),
                  ),
                  unit: widget.unit,
                  identifierPrefix: 'set-target-weight-dialog',
                  errorText: error,
                  onChangedKg: (kg) => setState(() {
                    _typedKg = kg;
                    _typedLast = true;
                  }),
                ),
            ],
          ),
        ],
      ),
      actions: <Widget>[
        if (widget.hasExistingTarget)
          TextButton(
            onPressed: () => Navigator.of(
              context,
            ).pop(const TargetWeightDialogResult.cleared()),
            child: Text(S.of(context).profileTargetWeightClearAction),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(S.of(context).dialogCancelLabel),
        ),
        TextButton(
          onPressed: invalid ? null : _submitValue,
          child: Text(S.of(context).dialogOKLabel),
        ),
      ],
    );
  }
}
