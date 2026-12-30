import 'package:flutter/material.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Asks whether to create a custom meal item. Yes closes the dialog, then
/// calls [onConfirm]; Cancel only closes it. Shared by the add-food screen
/// and the scanner's not-found state.
Future<void> showCreateCustomFoodDialog(
  BuildContext context, {
  required VoidCallback onConfirm,
}) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) {
      return AlertDialog(
        title: Text(S.of(dialogContext).createCustomDialogTitle),
        content: Text(S.of(dialogContext).createCustomDialogContent),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(S.of(dialogContext).dialogCancelLabel),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              onConfirm();
            },
            child: Text(S.of(dialogContext).buttonYesLabel),
          ),
        ],
      );
    },
  );
}
