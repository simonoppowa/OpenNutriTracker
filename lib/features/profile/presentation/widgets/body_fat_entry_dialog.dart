import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:opennutritracker/core/domain/entity/body_fat_log_entity.dart';
import 'package:opennutritracker/core/utils/bounds/ranges_const.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_display_format.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Asks for a body fat percentage and pops it as a [BodyFatLogEntity], or
/// null when dismissed. With an [existing] reading it edits that day's value
/// and the day stays as it is; otherwise the day is today or a past one.
class BodyFatEntryDialog extends StatefulWidget {
  final BodyFatLogEntity? existing;

  const BodyFatEntryDialog({super.key, this.existing});

  @override
  State<BodyFatEntryDialog> createState() => _BodyFatEntryDialogState();
}

class _BodyFatEntryDialogState extends State<BodyFatEntryDialog> {
  /// Up to three digits and one decimal, with either decimal mark.
  static final _input = RegExp(r'^\d{0,3}([.,]\d?)?$');

  final _controller = TextEditingController();
  late DateTime _day;
  bool _showError = false;

  @override
  void initState() {
    super.initState();
    _day = widget.existing?.day ?? DateUtils.dateOnly(DateTime.now());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final existing = widget.existing;
    if (existing != null && _controller.text.isEmpty) {
      final text = formatBodyFatNumber(existing.percent, _localeTag);
      // Selected, so typing replaces the old value.
      _controller.value = TextEditingValue(
        text: text,
        selection: TextSelection(baseOffset: 0, extentOffset: text.length),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String get _localeTag => Localizations.localeOf(context).toLanguageTag();

  Future<void> _pickDay() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime(1900),
      lastDate: DateTime.now(),
    );
    if (picked != null && mounted) setState(() => _day = picked);
  }

  void _submit() {
    final percent = _controller.text.toLenientDoubleOrNull();
    if (percent == null || !Ranges.isValidBodyFatPercent(percent)) {
      setState(() => _showError = true);
      return;
    }
    Navigator.of(context).pop(BodyFatLogEntity(day: _day, percent: percent));
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final isEdit = widget.existing != null;
    return AlertDialog(
      title: Text(isEdit ? s.editItemDialogTitle : s.weightHistoryAddEntry),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              identifier: 'body-fat-date',
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event_outlined),
                title: Text(
                  s.weightHistoryDateLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(DateFormat.yMMMd(_localeTag).format(_day)),
                onTap: isEdit ? null : _pickDay,
              ),
            ),
            Semantics(
              identifier: 'body-fat-input',
              child: TextField(
                controller: _controller,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  // Refuses the keystroke that does not fit.
                  // `FilteringTextInputFormatter` would empty the field.
                  TextInputFormatter.withFunction(
                    (oldValue, newValue) =>
                        _input.hasMatch(newValue.text) ? newValue : oldValue,
                  ),
                ],
                decoration: InputDecoration(
                  labelText: s.bodyFatLabel,
                  suffixText: '%',
                  errorMaxLines: 3,
                  errorText: _showError
                      ? s.bodyFatRangeError(
                          Ranges.minBodyFatPercent.toInt(),
                          Ranges.maxBodyFatPercent.toInt(),
                        )
                      : null,
                ),
                onChanged: (_) {
                  if (_showError) setState(() => _showError = false);
                },
                onSubmitted: (_) => _submit(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.dialogCancelLabel),
        ),
        TextButton(onPressed: _submit, child: Text(s.dialogOKLabel)),
      ],
    );
  }
}
