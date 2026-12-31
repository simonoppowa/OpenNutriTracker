import 'package:flutter/material.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_picker_bounds.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/feet_inches_input.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/horizontal_picker.dart';
import 'package:opennutritracker/generated/l10n.dart';

class SetHeightDialog extends StatefulWidget {
  /// The user's current height in centimetres. All display and input are
  /// handled internally; callers always work in cm.
  final double userHeightCm;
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
  // Feet + inches path reports cm directly; null when invalid/empty.
  double? _imperialCm;

  @override
  void initState() {
    super.initState();
    _pickerCm = widget.userHeightCm;
    _imperialCm = widget.userHeightCm;
  }

  void _submit() {
    if (widget.usesImperialUnits) {
      final cm = _imperialCm;
      if (cm == null) return;
      Navigator.pop(context, cm);
    } else {
      final minHeight = minSelectableHeight(widget.userHeightCm, false);
      final hardMax = absoluteMaxHeight(false);
      Navigator.pop(context, _pickerCm.clamp(minHeight, hardMax));
    }
  }

  @override
  Widget build(BuildContext context) {
    final minHeight = minSelectableHeight(widget.userHeightCm, false);
    final maxHeight = maxSelectableHeight(widget.userHeightCm, false);
    final invalid = widget.usesImperialUnits && _imperialCm == null;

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
                errorText: invalid
                    ? S.of(context).onboardingWrongHeightLabel
                    : null,
                onChangedCm: (cm) => setState(() => _imperialCm = cm),
              )
            else
              Semantics(
                identifier: 'set-height-dialog-picker',
                child: HorizontalPicker(
                  label: S.of(context).heightLabel,
                  value: _pickerCm,
                  height: 100,
                  minValue: minHeight,
                  maxValue: maxHeight,
                  divisions: heightDivisions(widget.userHeightCm, false),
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
