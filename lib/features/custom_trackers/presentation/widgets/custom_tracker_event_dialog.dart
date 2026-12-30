import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/custom_tracker_day_entity.dart';
import 'package:opennutritracker/generated/l10n.dart';

enum CustomTrackerEventChange { moved, deleted }

/// Corrects the date and time of [event], or deletes it. Closes with what was
/// done once it is stored.
///
/// The date is offered beside the time because a day can start later than
/// midnight: 01:30 alone does not say which of two Diary days is meant.
class CustomTrackerEventDialog extends StatefulWidget {
  final String trackerName;
  final CustomTrackerEventEntity event;

  /// Completes with false when the time has not come yet.
  final Future<bool> Function(DateTime clock) onMove;
  final Future<void> Function() onDelete;

  const CustomTrackerEventDialog({
    super.key,
    required this.trackerName,
    required this.event,
    required this.onMove,
    required this.onDelete,
  });

  @override
  State<CustomTrackerEventDialog> createState() =>
      _CustomTrackerEventDialogState();
}

class _CustomTrackerEventDialogState extends State<CustomTrackerEventDialog> {
  static final _log = Logger('CustomTrackerEventDialog');

  late DateTime _date = DateUtils.dateOnly(widget.event.loggedAt);
  late TimeOfDay _time = TimeOfDay.fromDateTime(widget.event.loggedAt);
  String? _error;
  bool _saving = false;

  bool get _unchanged =>
      DateUtils.isSameDay(_date, widget.event.loggedAt) &&
      _time == TimeOfDay.fromDateTime(widget.event.loggedAt);

  Future<void> _pickDate() async {
    // The picker refuses an initial date outside its range, and an event can
    // be outside it: one from a backup, or logged ahead of this zone's date.
    final today = DateUtils.dateOnly(DateTime.now());
    final earliest = DateTime(2000);
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: _date.isBefore(earliest) ? _date : earliest,
      lastDate: _date.isAfter(today) ? _date : today,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _date = picked;
      _error = null;
    });
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(context: context, initialTime: _time);
    if (picked == null || !mounted) return;
    setState(() {
      _time = picked;
      _error = null;
    });
  }

  Future<void> _save() async {
    // Storing it again would drop its seconds, and with them its place among
    // the events of that minute.
    if (_unchanged) return Navigator.of(context).pop();
    final future = S.of(context).customTrackerEntryFutureLabel;
    await _run(CustomTrackerEventChange.moved, () async {
      final clock = _date.copyWith(hour: _time.hour, minute: _time.minute);
      return await widget.onMove(clock) ? null : future;
    });
  }

  Future<void> _delete() => _run(CustomTrackerEventChange.deleted, () async {
    await widget.onDelete();
    return null;
  });

  /// Runs [action], which completes with what to tell the user when it did
  /// nothing, and closes with [change] when it did.
  Future<void> _run(
    CustomTrackerEventChange change,
    Future<String?> Function() action,
  ) async {
    if (_saving) return;
    _saving = true;
    final failed = S.of(context).customTrackerSaveErrorLabel;
    String? error;
    try {
      error = await action();
    } catch (e, stackTrace) {
      _log.severe('Could not change a custom tracker entry', e, stackTrace);
      error = failed;
    }
    _saving = false;
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop(change);
    } else {
      setState(() => _error = error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final error = _error;
    return AlertDialog(
      title: Text(
        widget.trackerName,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              identifier: 'custom-tracker-entry-date',
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event_outlined),
                title: Text(s.weightHistoryDateLabel),
                subtitle: Text(
                  DateFormat.yMMMd(
                    Localizations.localeOf(context).toLanguageTag(),
                  ).format(_date),
                ),
                onTap: _pickDate,
              ),
            ),
            Semantics(
              identifier: 'custom-tracker-entry-time',
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.schedule_rounded),
                title: Text(s.customTrackerEntryTimeLabel),
                subtitle: Text(_time.format(context)),
                onTap: _pickTime,
              ),
            ),
            if (error != null)
              Semantics(
                liveRegion: true,
                child: Text(
                  error,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _delete, child: Text(s.dialogDeleteLabel)),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.dialogCancelLabel),
        ),
        TextButton(onPressed: _save, child: Text(s.dialogOKLabel)),
      ],
    );
  }
}
