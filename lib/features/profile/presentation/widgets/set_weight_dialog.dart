import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/utils/calc/unit_calc.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_picker_bounds.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/body_weight_input.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/horizontal_picker.dart';
import 'package:opennutritracker/generated/l10n.dart';

class SetWeightDialog extends StatefulWidget {
  /// The user's current weight in kilograms. All display and input are handled
  /// internally per [unit]; callers always work in kg.
  ///
  /// Null when there is none yet (#1754). The weight is then typed into an
  /// empty field: a ruler always stands on some value, and OK would store it
  /// as if the user had entered it.
  final double? initialKg;
  final BodyWeightUnit unit;

  /// When true, the dialog shows a date selector so a reading can be logged
  /// against a past day (backfilling history from the Trends view), and it
  /// pops `(weight: ..., date: ...)` where weight is kg. When false — the
  /// default, used by the home chip — it logs against today and pops just the
  /// kg double, so existing callers are unaffected.
  final bool allowDateSelection;

  const SetWeightDialog({
    super.key,
    required this.initialKg,
    required this.unit,
    this.allowDateSelection = false,
  });

  @override
  State<SetWeightDialog> createState() => _SetWeightDialogState();
}

class _SetWeightDialogState extends State<SetWeightDialog> {
  // Picker-based selection in display units (kg or lb). Null when using the
  // BodyWeightInput path for stones, which owns the kg directly.
  late double _pickerDisplayWeight;

  // Typed path: kg reported by BodyWeightInput, null if invalid/empty. Always
  // used when [_isTyped]; beside a ruler only when [_typedLast] is set.
  double? _typedKg;

  // For kg / lb a typed field sits under the ruler. It follows the ruler;
  // whichever was moved last is the value saved.
  bool _typedLast = false;

  // An empty field that was never typed into is no error.
  bool _hasTyped = false;

  /// Stones have no ruler, and neither has a first weight.
  bool get _isTyped =>
      widget.unit == BodyWeightUnit.st || widget.initialKg == null;

  // Date-only (midnight) so it never sits after the date-only lastDate bound.
  late DateTime _selectedDate;

  @override
  void initState() {
    super.initState();
    // Not used without an initial weight.
    _pickerDisplayWeight = _toDisplay(widget.initialKg ?? 0);
    _typedKg = widget.initialKg;
    final now = DateTime.now();
    _selectedDate = DateTime(now.year, now.month, now.day);
  }

  double _toDisplay(double kg) {
    switch (widget.unit) {
      case BodyWeightUnit.kg:
        return kg;
      case BodyWeightUnit.lb:
        return UnitCalc.kgToLbs(kg);
      case BodyWeightUnit.st:
        // Picker not used for st; return 0 as a placeholder.
        return 0;
    }
  }

  double _pickerWeightToKg(double display) {
    switch (widget.unit) {
      case BodyWeightUnit.kg:
        return display;
      case BodyWeightUnit.lb:
        return UnitCalc.lbsToKg(display);
      case BodyWeightUnit.st:
        return display; // unreachable — st uses BodyWeightInput
    }
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year, now.month, now.day),
    );
    if (picked != null) {
      setState(() => _selectedDate = picked);
    }
  }

  void _submit() {
    final double kg;
    if (_isTyped || _typedLast) {
      final valid = _typedKg;
      if (valid == null) {
        Navigator.of(context).pop();
        return;
      }
      kg = valid;
    } else {
      final display = clampWeightSelection(
        _pickerDisplayWeight,
        minSelectableWeight(
          _pickerDisplayWeight,
          widget.unit == BodyWeightUnit.lb,
        ),
      );
      kg = _pickerWeightToKg(display);
    }

    if (widget.allowDateSelection) {
      Navigator.pop(context, (weight: kg, date: _selectedDate));
    } else {
      Navigator.pop(context, kg);
    }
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
      title: Text(S.of(context).selectWeightDialogLabel),
      content: Wrap(
        children: [
          Column(
            children: [
              if (_isTyped)
                BodyWeightInput(
                  initialKg: widget.initialKg,
                  unit: widget.unit,
                  identifierPrefix: 'set-weight-dialog',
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
                    identifier: 'set-weight-dialog-picker',
                    child: HorizontalPicker(
                      label: S.of(context).weightLabel,
                      value: _pickerDisplayWeight,
                      height: 100,
                      minValue: minWeight,
                      maxValue: maxWeight,
                      // Supports decimal values (#244)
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
                  identifierPrefix: 'set-weight-dialog',
                  errorText: error,
                  onChangedKg: (kg) => setState(() {
                    _typedKg = kg;
                    _typedLast = true;
                  }),
                ),
              if (widget.allowDateSelection) ...[
                const SizedBox(height: 8),
                Semantics(
                  identifier: 'weight-date-picker',
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.calendar_today_rounded, size: 18),
                    label: Text(
                      MaterialLocalizations.of(
                        context,
                      ).formatMediumDate(_selectedDate),
                    ),
                    onPressed: _pickDate,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () {
            Navigator.of(context).pop();
          },
          child: Text(S.of(context).dialogCancelLabel),
        ),
        TextButton(
          onPressed: invalid ? null : _submit,
          child: Text(S.of(context).dialogOKLabel),
        ),
      ],
    );
  }
}
