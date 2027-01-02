import 'package:flutter/material.dart';
import 'package:opennutritracker/core/utils/bounds/validator.dart';
import 'package:opennutritracker/core/utils/custom_text_input_formatter.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_picker_bounds.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/feet_inches_input.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/horizontal_picker.dart';
import 'package:opennutritracker/generated/l10n.dart';

class SetHeightDialog extends StatefulWidget {
  /// The user's current height in centimetres. All display and input are
  /// handled internally; callers always work in cm.
  ///
  /// Null when there is none yet (#1754): the height is then typed into an
  /// empty field, see `SetWeightDialog.initialKg`.
  final double? userHeightCm;
  final bool usesImperialUnits;

  const SetHeightDialog({
    super.key,
    required this.userHeightCm,
    required this.usesImperialUnits,
  });

  @override
  State<SetHeightDialog> createState() => _SetHeightDialogState();
}

class _SetHeightDialogState extends State<SetHeightDialog> {
  // Centimetre picker selection (metric path).
  late double _pickerCm;
  // Typed cm, from feet + inches or a first height; null when invalid/empty.
  double? _typedCm;
  bool _hasTyped = false;

  bool get _isTyped => widget.usesImperialUnits || widget.userHeightCm == null;

  void _onTyped(double? cm) => setState(() {
    _typedCm = cm;
    _hasTyped = true;
  });

  @override
  void initState() {
    super.initState();
    // Not used without a height.
    _pickerCm = widget.userHeightCm ?? 0;
    _typedCm = widget.userHeightCm;
  }

  void _submit() {
    final height = widget.userHeightCm;
    if (_isTyped || height == null) {
      final cm = _typedCm;
      if (cm == null) return;
      Navigator.pop(context, cm);
    } else {
      final minHeight = minSelectableHeight(height, false);
      final hardMax = absoluteMaxHeight(false);
      Navigator.pop(context, _pickerCm.clamp(minHeight, hardMax));
    }
  }

  @override
  Widget build(BuildContext context) {
    final height = widget.userHeightCm;
    final invalid = _isTyped && _typedCm == null;
    // An empty field is no mistake before anything was typed into it.
    final errorText = invalid && (height != null || _hasTyped)
        ? S.of(context).onboardingWrongHeightLabel
        : null;

    return AlertDialog(
      title: Text(S.of(context).selectHeightDialogLabel),
      // Above the keyboard on a small phone there is no room for the error.
      content: SingleChildScrollView(
        child: Column(
          children: [
            if (widget.usesImperialUnits)
              FeetInchesInput(
                initialCm: widget.userHeightCm,
                identifierPrefix: 'set-height-dialog',
                autofocus: true,
                errorText: errorText,
                onChangedCm: _onTyped,
              )
            else if (height == null)
              Semantics(
                identifier: 'set-height-dialog-input',
                child: TextField(
                  autofocus: true,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: CustomTextInputFormatter.doubleAsTyped(
                    maxDecimals: 1,
                  ),
                  decoration: InputDecoration(
                    labelText: S.of(context).cmLabel,
                    errorText: errorText,
                  ),
                  onChanged: (text) => _onTyped(
                    ValueValidator.parseHeightInCm(
                      double.tryParse(text.replaceAll(',', '.')),
                    ),
                  ),
                ),
              )
            else
              Semantics(
                identifier: 'set-height-dialog-picker',
                child: HorizontalPicker(
                  label: S.of(context).heightLabel,
                  value: _pickerCm,
                  height: 100,
                  minValue: minSelectableHeight(height, false),
                  maxValue: maxSelectableHeight(height, false),
                  divisions: heightDivisions(height, false),
                  suffix: S.of(context).cmLabel,
                  onChanged: (value) {
                    setState(() {
                      _pickerCm = value;
                    });
                  },
                ),
              ),
          ],
        ),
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
