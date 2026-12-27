import 'package:flutter/material.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/custom_tracker_entity.dart';
import 'package:opennutritracker/core/domain/usecase/save_custom_tracker_usecase.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/features/custom_trackers/presentation/widgets/custom_tracker_icon_display.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Asks for the name and icon of a new tracker, or of [existing]. Closes once
/// [onSave] has stored them; until then it says why it has not.
class CustomTrackerDialog extends StatefulWidget {
  final CustomTrackerEntity? existing;
  final Future<SaveCustomTrackerResult> Function(
    String name,
    CustomTrackerIcon icon,
  )
  onSave;

  const CustomTrackerDialog({super.key, this.existing, required this.onSave});

  @override
  State<CustomTrackerDialog> createState() => _CustomTrackerDialogState();
}

class _CustomTrackerDialogState extends State<CustomTrackerDialog> {
  static final _log = Logger('CustomTrackerDialog');

  late final _name = TextEditingController(text: widget.existing?.name);
  late var _icon = widget.existing?.icon ?? CustomTrackerIcon.star;
  String? _error;

  /// A second tap on OK while the first is stored would find the name taken
  /// by the tracker the first one created.
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    _saving = true;
    final s = S.of(context);
    String? error;
    try {
      error = switch (await widget.onSave(_name.text, _icon)) {
        SaveCustomTrackerResult.saved => null,
        SaveCustomTrackerResult.nameMissing => s.customTrackerNameRequiredLabel,
        SaveCustomTrackerResult.nameTaken => s.customTrackerNameTakenLabel,
      };
    } catch (e, stackTrace) {
      _log.severe('Could not save a custom tracker', e, stackTrace);
      error = s.customTrackerSaveErrorLabel;
    }
    _saving = false;
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop();
    } else {
      setState(() => _error = error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return AlertDialog(
      title: Text(
        widget.existing == null
            ? s.customTrackerAddLabel
            : s.customTrackerEditTitle,
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              identifier: 'custom-tracker-name',
              child: TextField(
                controller: _name,
                autofocus: widget.existing == null,
                maxLength: CustomTrackerEntity.maxNameLength,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  labelText: s.profileNameLabel,
                  errorText: _error,
                  errorMaxLines: 3,
                ),
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
                onSubmitted: (_) => _save(),
              ),
            ),
            const SizedBox(height: Dimens.spacing8),
            Text(
              s.customTrackerIconLabel,
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: Dimens.spacing8),
            Wrap(
              spacing: Dimens.spacing8,
              runSpacing: Dimens.spacing4,
              children: [
                for (final icon in CustomTrackerIcon.values)
                  Semantics(
                    identifier: 'custom-tracker-icon-${icon.name}',
                    child: ChoiceChip(
                      label: Icon(
                        icon.iconData,
                        size: 22,
                        semanticLabel: icon.label(s),
                      ),
                      showCheckmark: false,
                      selected: icon == _icon,
                      onSelected: (_) => setState(() => _icon = icon),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.dialogCancelLabel),
        ),
        TextButton(onPressed: _save, child: Text(s.dialogOKLabel)),
      ],
    );
  }
}
