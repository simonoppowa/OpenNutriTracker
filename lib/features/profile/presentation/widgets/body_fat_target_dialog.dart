import 'package:flutter/material.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/body_fat_percent_field.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Asks for the user's own body fat target (#1287). Pops a record with the
/// typed percentage, one holding null to remove the [current] target, or
/// null when dismissed. Starts empty without a target: the app suggests none.
class BodyFatTargetDialog extends StatefulWidget {
  final double? current;

  const BodyFatTargetDialog({super.key, this.current});

  @override
  State<BodyFatTargetDialog> createState() => _BodyFatTargetDialogState();
}

class _BodyFatTargetDialogState extends State<BodyFatTargetDialog> {
  final _controller = TextEditingController();
  bool _prefilled = false;
  bool _showError = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final current = widget.current;
    if (_prefilled || current == null) return;
    _prefilled = true;
    _controller.value = BodyFatPercentField.prefilled(
      current,
      Localizations.localeOf(context).toLanguageTag(),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _pop(double? percent) =>
      Navigator.of(context).pop<({double? percent})>((percent: percent));

  void _submit() {
    final percent = BodyFatPercentField.parse(_controller.text);
    if (percent == null) {
      setState(() => _showError = true);
      return;
    }
    _pop(percent);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return AlertDialog(
      title: Text(s.bodyFatTargetLabel),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(s.bodyFatTargetDescription),
            const SizedBox(height: 8),
            BodyFatPercentField(
              identifier: 'body-fat-target-input',
              controller: _controller,
              showError: _showError,
              onChanged: () {
                if (_showError) setState(() => _showError = false);
              },
              onSubmitted: _submit,
            ),
          ],
        ),
      ),
      actions: [
        if (widget.current != null)
          Semantics(
            identifier: 'body-fat-target-clear',
            child: TextButton(
              onPressed: () => _pop(null),
              child: Text(s.profileTargetWeightClearAction),
            ),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.dialogCancelLabel),
        ),
        TextButton(onPressed: _submit, child: Text(s.dialogOKLabel)),
      ],
    );
  }
}
