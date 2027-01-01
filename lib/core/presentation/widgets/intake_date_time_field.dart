import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The day and time a food was eaten, as two chips that open the date and
/// the time picker — or, [compact], as two text buttons small enough to
/// sit under an app bar title.
///
/// For logging something after the fact: a snack entered past midnight
/// belongs to the day it was eaten on, not the day it is typed in on.
///
/// [value] is an entry's `dateTime`, in either of the two shapes the app
/// stores: a moment, or a bare midnight naming a day without a time of day
/// ([DayBoundaryCalc.isDayLabel]), which is what adding from the Diary
/// writes. The date chip shows the day the Diary lists the entry under,
/// which with a "Day starts at" boundary is not always the calendar date
/// of the moment; picking either keeps the other.
class IntakeDateTimeField extends StatefulWidget {
  final DateTime value;
  final ValueChanged<DateTime> onChanged;

  /// Prefix of the chips' semantics identifiers, `<prefix>-date` and
  /// `<prefix>-time`.
  final String identifierPrefix;

  /// False greys the chips out, while the entry is being saved.
  final bool enabled;

  /// Text buttons on one line instead of chips, for where a row of chips
  /// has no room: the add-food screen rations its height (#165).
  final bool compact;

  const IntakeDateTimeField({
    super.key,
    required this.value,
    required this.onChanged,
    required this.identifierPrefix,
    this.enabled = true,
    this.compact = false,
  });

  /// How far back and ahead the date picker reaches — the Diary calendar's
  /// own range, so any day that can be opened there can be picked here.
  static const pickerRange = Duration(days: 365 * 5);

  @override
  State<IntakeDateTimeField> createState() => _IntakeDateTimeFieldState();
}

class _IntakeDateTimeFieldState extends State<IntakeDateTimeField> {
  /// The "Day starts at" boundary in minutes. Midnight until the config has
  /// been read; the pickers wait for [_offsetLoaded] before they use it.
  int _offsetMinutes = 0;
  late final Future<void> _offsetLoaded;

  @override
  void initState() {
    super.initState();
    _offsetLoaded = _loadOffset();
  }

  Future<void> _loadOffset() async {
    // Absent in widget tests that register no config: the day then starts
    // at midnight, as it does for anyone who never moved the boundary.
    if (!locator.isRegistered<GetConfigUsecase>()) return;
    final config = await locator<GetConfigUsecase>().getConfig();
    final offset = config.dayStartOffsetTotalMinutes;
    if (offset == _offsetMinutes) return;
    _offsetMinutes = offset;
    if (mounted) setState(() {});
  }

  /// The day the Diary lists the entry under.
  DateTime get _day => DayBoundaryCalc.dayLabelOf(widget.value, _offsetMinutes);

  bool get _hasTime => !DayBoundaryCalc.isDayLabel(widget.value);

  DateTime get _today =>
      DayBoundaryCalc.currentLogicalDayMinutes(_offsetMinutes);

  Future<void> _pickDate() async {
    await _offsetLoaded;
    if (!mounted) return;
    final day = DateUtils.dateOnly(_day);
    final today = _today;
    final first = today.subtract(IntakeDateTimeField.pickerRange);
    final last = today.add(IntakeDateTimeField.pickerRange);
    final picked = await showDatePicker(
      context: context,
      initialDate: day,
      // An entry outside the range still opens on its own day; the picker
      // asserts on an initial date it cannot show.
      firstDate: day.isBefore(first) ? day : first,
      lastDate: day.isAfter(last) ? day : last,
    );
    // The field can have gone while the picker was open.
    if (!mounted || picked == null || DateUtils.isSameDay(picked, day)) return;
    final value = widget.value;
    widget.onChanged(
      _hasTime
          ? DayBoundaryCalc.momentInLogicalDay(
              picked,
              value.hour,
              value.minute,
              _offsetMinutes,
            )
          : DateUtils.dateOnly(picked),
    );
  }

  Future<void> _pickTime() async {
    await _offsetLoaded;
    if (!mounted) return;
    final picked = await showTimePicker(
      context: context,
      initialTime: _hasTime
          ? TimeOfDay.fromDateTime(widget.value)
          : TimeOfDay.now(),
    );
    if (!mounted || picked == null) return;
    widget.onChanged(
      DayBoundaryCalc.momentInLogicalDay(
        _day,
        picked.hour,
        picked.minute,
        _offsetMinutes,
      ),
    );
  }

  String _dateLabel(BuildContext context) {
    final s = S.of(context);
    final day = _day;
    final today = _today;
    if (DateUtils.isSameDay(day, today)) return s.intakeDateTodayLabel;
    if (DateUtils.isSameDay(day, DateUtils.addDaysToDate(today, -1))) {
      return s.intakeDateYesterdayLabel;
    }
    // "Sat, Dec 12" within the year, "Dec 12, 2025" outside it.
    final material = MaterialLocalizations.of(context);
    return day.year == today.year
        ? material.formatMediumDate(day)
        : material.formatShortDate(day);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final timeLabel = _hasTime
        ? TimeOfDay.fromDateTime(widget.value).format(context)
        : s.intakeTimeNotSetLabel;
    if (widget.compact) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _CompactButton(
            identifier: '${widget.identifierPrefix}-date',
            label: _dateLabel(context),
            tooltip: s.intakeDateTooltip,
            onTap: widget.enabled ? _pickDate : null,
          ),
          _CompactButton(
            identifier: '${widget.identifierPrefix}-time',
            label: timeLabel,
            tooltip: s.intakeTimeTooltip,
            onTap: widget.enabled ? _pickTime : null,
          ),
        ],
      );
    }
    return Wrap(
      spacing: Dimens.spacing8,
      children: [
        Semantics(
          identifier: '${widget.identifierPrefix}-date',
          child: ActionChip(
            avatar: const Icon(Icons.calendar_today_rounded),
            label: Text(_dateLabel(context)),
            tooltip: s.intakeDateTooltip,
            onPressed: widget.enabled ? _pickDate : null,
          ),
        ),
        Semantics(
          identifier: '${widget.identifierPrefix}-time',
          child: ActionChip(
            avatar: const Icon(Icons.schedule_rounded),
            label: Text(timeLabel),
            tooltip: s.intakeTimeTooltip,
            onPressed: widget.enabled ? _pickTime : null,
          ),
        ),
      ],
    );
  }
}

/// One of the two targets of the compact field: its value and a drop-down
/// arrow, as a text button.
class _CompactButton extends StatelessWidget {
  final String identifier;
  final String label;
  final String tooltip;
  final VoidCallback? onTap;

  const _CompactButton({
    required this.identifier,
    required this.label,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = onTap == null
        ? theme.disabledColor
        : theme.colorScheme.onSurfaceVariant;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        identifier: identifier,
        // An InkWell is tappable but announces no role of its own.
        button: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: Dimens.borderRadiusM,
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              Dimens.spacing4,
              Dimens.spacing4,
              0,
              Dimens.spacing4,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  style: theme.textTheme.labelLarge?.copyWith(color: color),
                ),
                Icon(Icons.arrow_drop_down_rounded, size: 18, color: color),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
