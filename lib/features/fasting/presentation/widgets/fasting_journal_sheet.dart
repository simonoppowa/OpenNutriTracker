import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/material.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/features/fasting/presentation/widgets/fasting_stage_helpers.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Inline mood/energy check-in card for active and completed fasting sessions.
class FastingMoodCard extends StatelessWidget {
  final String? selectedMood;
  final String? note;
  final ValueChanged<String?> onMoodChanged;
  final VoidCallback onEditNote;

  const FastingMoodCard({
    super.key,
    required this.selectedMood,
    required this.note,
    required this.onMoodChanged,
    required this.onEditNote,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = S.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    final textTheme = Theme.of(context).textTheme;

    return AppCard(
      padding: const EdgeInsets.all(Dimens.spacing20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: AutoSizeText(
                  l10n.fastingJournalTitle,
                  maxLines: 1,
                  minFontSize: 12,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: palette.textStrong,
                  ),
                ),
              ),
              const SizedBox(width: Dimens.spacing8),
              Semantics(
                identifier: 'fasting-journal-note-button',
                child: TextButton.icon(
                  onPressed: onEditNote,
                  icon: const Icon(Icons.edit_note_rounded, size: 18),
                  label: Text(
                    (note != null && note!.isNotEmpty)
                        ? l10n.fastingJournalEditNote
                        : l10n.fastingJournalAddNote,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: Dimens.spacing12),
          Wrap(
            spacing: Dimens.spacing8,
            runSpacing: Dimens.spacing8,
            children: [
              for (final mood in FastingUiHelpers.moodKeys)
                Semantics(
                  identifier: 'fasting-mood-$mood',
                  child: ChoiceChip(
                    avatar: Icon(FastingUiHelpers.moodIcon(mood), size: 16),
                    label: Text(FastingUiHelpers.moodLabel(l10n, mood)),
                    selected: selectedMood == mood,
                    onSelected: (selected) =>
                        onMoodChanged(selected ? mood : null),
                  ),
                ),
            ],
          ),
          if (note != null && note!.isNotEmpty) ...[
            const SizedBox(height: Dimens.spacing12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(Dimens.spacing12),
              decoration: BoxDecoration(
                color: palette.surfaceMuted,
                borderRadius: Dimens.borderRadiusS,
              ),
              child: Text(
                note!,
                style: textTheme.bodyMedium?.copyWith(
                  color: palette.textStrong,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Dialog for editing a session's mood and journal note.
Future<({String? mood, String? note})?> showFastingJournalDialog(
  BuildContext context, {
  String? initialMood,
  String? initialNote,
}) {
  return showDialog<({String? mood, String? note})>(
    context: context,
    builder: (ctx) => _FastingJournalDialog(
      initialMood: initialMood,
      initialNote: initialNote,
    ),
  );
}

class _FastingJournalDialog extends StatefulWidget {
  final String? initialMood;
  final String? initialNote;

  const _FastingJournalDialog({this.initialMood, this.initialNote});

  @override
  State<_FastingJournalDialog> createState() => _FastingJournalDialogState();
}

class _FastingJournalDialogState extends State<_FastingJournalDialog> {
  late String? _mood = widget.initialMood;
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialNote ?? '',
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = S.of(context);
    return AlertDialog(
      shape: Dimens.shapeL,
      title: Text(l10n.fastingJournalTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: Dimens.spacing8,
              runSpacing: Dimens.spacing8,
              children: [
                for (final mood in FastingUiHelpers.moodKeys)
                  Semantics(
                    identifier: 'fasting-dialog-mood-$mood',
                    child: ChoiceChip(
                      avatar: Icon(FastingUiHelpers.moodIcon(mood), size: 16),
                      label: Text(FastingUiHelpers.moodLabel(l10n, mood)),
                      selected: _mood == mood,
                      onSelected: (selected) {
                        setState(() {
                          _mood = selected ? mood : null;
                        });
                      },
                    ),
                  ),
              ],
            ),
            const SizedBox(height: Dimens.spacing16),
            Semantics(
              identifier: 'fasting-journal-note-input',
              child: TextField(
                controller: _controller,
                maxLines: 3,
                decoration: InputDecoration(
                  hintText: l10n.fastingJournalNoteHint,
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.dialogCancelLabel),
        ),
        FilledButton(
          onPressed: () {
            final text = _controller.text.trim();
            Navigator.of(
              context,
            ).pop((mood: _mood, note: text.isEmpty ? null : text));
          },
          child: Text(l10n.fastingJournalSave),
        ),
      ],
    );
  }
}
