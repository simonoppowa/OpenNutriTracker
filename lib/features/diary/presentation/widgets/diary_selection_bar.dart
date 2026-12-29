import 'package:flutter/material.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// How many of the day's entries are selected, and what to do with them
/// (#546). Looks and works like the selection bar on the Recipes page.
class DiarySelectionBar extends StatelessWidget {
  final int count;
  final VoidCallback onCancel;
  final VoidCallback onSelectAll;

  /// Null while there is nothing to delete.
  final VoidCallback? onDelete;

  const DiarySelectionBar({
    super.key,
    required this.count,
    required this.onCancel,
    required this.onSelectAll,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = S.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    return Container(
      margin: const EdgeInsets.symmetric(
        horizontal: Dimens.spacing16,
        vertical: Dimens.spacing4,
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: Dimens.spacing8,
        vertical: Dimens.spacing4,
      ),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.12),
        borderRadius: Dimens.borderRadiusM,
      ),
      child: Row(
        children: [
          Semantics(
            identifier: 'diary-selection-cancel',
            child: IconButton(
              tooltip: l10n.dialogCancelLabel,
              icon: const Icon(Icons.close_rounded),
              color: accent,
              onPressed: onCancel,
            ),
          ),
          Expanded(
            child: Text(
              l10n.selectionCountLabel(count),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: accent,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Semantics(
            identifier: 'diary-selection-all',
            child: IconButton(
              tooltip: MaterialLocalizations.of(context).selectAllButtonLabel,
              icon: const Icon(Icons.select_all_rounded),
              color: accent,
              onPressed: onSelectAll,
            ),
          ),
          Semantics(
            identifier: 'diary-selection-delete',
            child: IconButton(
              tooltip: l10n.dialogDeleteLabel,
              icon: const Icon(Icons.delete_outline_rounded),
              color: accent,
              onPressed: onDelete,
            ),
          ),
        ],
      ),
    );
  }
}

/// Asks once before [count] entries are deleted. Pops true to delete.
class DeleteSelectedEntriesDialog extends StatelessWidget {
  final int count;

  const DeleteSelectedEntriesDialog({super.key, required this.count});

  @override
  Widget build(BuildContext context) {
    final l10n = S.of(context);
    return AlertDialog(
      title: Text(l10n.deleteSelectedEntriesConfirmTitle(count)),
      content: Text(l10n.deleteSelectedEntriesConfirmContent),
      actions: [
        Semantics(
          identifier: 'diary-selection-delete-cancel',
          child: TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.dialogCancelLabel),
          ),
        ),
        Semantics(
          identifier: 'diary-selection-delete-confirm',
          child: FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.dialogDeleteLabel),
          ),
        ),
      ],
    );
  }
}
