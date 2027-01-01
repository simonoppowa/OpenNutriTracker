import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:opennutritracker/core/utils/calc/unit_calc.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_display_format.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// A body circumference measured on [day], in cm whatever the app shows.
typedef Circumference = ({DateTime day, double cm});

/// Asks for a circumference of [minCm] to [maxCm] and pops it, or null when
/// dismissed. With an [existing] measurement it edits that day's value
/// and the day stays as it is; otherwise the day is today or a past one.
class CircumferenceEntryDialog extends StatefulWidget {
  /// Starts the accessibility identifiers, such as "waist" in `waist-input`.
  final String identifier;
  final String fieldLabel;
  final double minCm;
  final double maxCm;
  final Circumference? existing;

  /// Whether the value is typed in inches rather than cm.
  final bool usesImperialUnits;

  const CircumferenceEntryDialog({
    super.key,
    required this.identifier,
    required this.fieldLabel,
    required this.minCm,
    required this.maxCm,
    this.existing,
    required this.usesImperialUnits,
  });

  @override
  State<CircumferenceEntryDialog> createState() =>
      _CircumferenceEntryDialogState();
}

class _CircumferenceEntryDialogState extends State<CircumferenceEntryDialog> {
  /// Up to three digits and one decimal, with either decimal mark.
  static final _input = RegExp(r'^\d{0,3}([.,]\d?)?$');

  final _controller = TextEditingController();
  late DateTime _day;

  /// The text an edit starts from. Null until filled in, and for a new entry.
  String? _prefilled;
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
    if (existing != null && _prefilled == null) {
      final text = formatCircumferenceNumber(
        existing.cm,
        widget.usesImperialUnits,
        _localeTag,
      );
      _prefilled = text;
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

  /// The typed value in cm, or null when it is no number.
  double? _typedCm() {
    // Left as it was, an inch value must not come back as its rounded text.
    if (_controller.text == _prefilled) return widget.existing!.cm;
    final value = _controller.text.toLenientDoubleOrNull();
    if (value == null || !widget.usesImperialUnits) return value;
    return UnitCalc.inchesToCm(value).roundToPrecision(2);
  }

  void _submit() {
    final cm = _typedCm();
    if (cm == null || cm < widget.minCm || cm > widget.maxCm) {
      setState(() => _showError = true);
      return;
    }
    Navigator.of(context).pop((day: _day, cm: cm));
  }

  String _rangeError(S s) {
    // Rounded inwards, so both numbers shown are accepted.
    final (min, max) = widget.usesImperialUnits
        ? (
            UnitCalc.cmToInches(widget.minCm).ceil(),
            UnitCalc.cmToInches(widget.maxCm).floor(),
          )
        : (widget.minCm.toInt(), widget.maxCm.toInt());
    return s.waistRangeError(min, max, _unit(s));
  }

  String _unit(S s) => widget.usesImperialUnits ? s.inLabel : s.cmLabel;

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
              identifier: '${widget.identifier}-date',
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
              identifier: '${widget.identifier}-input',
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
                  labelText: widget.fieldLabel,
                  suffixText: _unit(s),
                  errorMaxLines: 3,
                  errorText: _showError ? _rangeError(s) : null,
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
