import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/custom_tracker_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/custom_tracker_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/custom_trackers/presentation/bloc/custom_tracker_day_bloc.dart';
import 'package:opennutritracker/features/custom_trackers/presentation/widgets/custom_tracker_event_dialog.dart';
import 'package:opennutritracker/features/custom_trackers/presentation/widgets/custom_tracker_icon_display.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The Diary's custom trackers on [day]: each with its count and the times it
/// was tapped (#1304).
///
/// It shows what was logged and nothing worked out from it (#1081).
class CustomTrackerDaySection extends StatefulWidget {
  final DateTime day;

  /// A tap logs the current time, so only today has the button for it.
  final bool isToday;

  const CustomTrackerDaySection({
    super.key,
    required this.day,
    required this.isToday,
  });

  @override
  State<CustomTrackerDaySection> createState() =>
      _CustomTrackerDaySectionState();
}

class _CustomTrackerDaySectionState extends State<CustomTrackerDaySection> {
  static final _log = Logger('CustomTrackerDaySection');

  late final CustomTrackerDayBloc _bloc = locator<CustomTrackerDayBloc>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// The Diary rebuilds this whenever it reloads the day: after an import, a
  /// changed day boundary, or another day picked. Any of them can change what
  /// is listed here.
  @override
  void didUpdateWidget(covariant CustomTrackerDaySection oldWidget) {
    super.didUpdateWidget(oldWidget);
    _load();
  }

  @override
  void dispose() {
    _bloc.close();
    super.dispose();
  }

  void _load() => _bloc.add(LoadCustomTrackerDayEvent(widget.day));

  /// For the calendar's mark, and for Trends, which follows the Diary.
  void _refreshDiary() =>
      locator<DiaryBloc>().add(const RefreshDiaryTrackersEvent());

  Future<void> _logNow(CustomTrackerEntity tracker) async {
    final messenger = ScaffoldMessenger.of(context);
    final failed = S.of(context).customTrackerSaveErrorLabel;
    try {
      final day = await _bloc.log(tracker);
      // The day can have ended while the Diary was open. It then still shows
      // the old one as today, and the entry would seem not to have counted.
      if (mounted && !DateUtils.isSameDay(day, widget.day)) {
        locator<DiaryBloc>().add(const LoadDiaryYearEvent());
      } else {
        _refreshDiary();
      }
    } catch (error, stackTrace) {
      _log.severe('Could not log a custom tracker entry', error, stackTrace);
      messenger.showSnackBar(SnackBar(content: Text(failed)));
    }
  }

  Future<void> _edit(
    CustomTrackerEntity tracker,
    CustomTrackerEventEntity event,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final s = S.of(context);
    final change = await showDialog<CustomTrackerEventChange>(
      context: context,
      builder: (_) => CustomTrackerEventDialog(
        trackerName: tracker.name,
        event: event,
        // Here, not once the dialog has closed: it can be dismissed while the
        // write is still running.
        onMove: (clock) async {
          final moved = await _bloc.move(event, clock);
          _refreshDiary();
          return moved;
        },
        onDelete: () async {
          await _bloc.delete(event);
          _refreshDiary();
        },
      ),
    );
    if (change == null) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(switch (change) {
          CustomTrackerEventChange.moved => s.itemUpdatedSnackbar,
          CustomTrackerEventChange.deleted => s.itemDeletedSnackbar,
        }),
      ),
    );
  }

  Future<void> _manage() async {
    await Navigator.of(
      context,
    ).pushNamed(NavigationOptions.manageCustomTrackersRoute);
    if (mounted) _load();
    _refreshDiary();
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<CustomTrackerDayBloc, CustomTrackerDayState>(
      bloc: _bloc,
      builder: (context, state) {
        if (state is! CustomTrackerDayLoaded) return const SizedBox();
        return Semantics(
          identifier: 'diary-custom-trackers',
          container: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _header(context),
              if (state.trackers.isEmpty)
                _emptyHint(context)
              else
                for (final tracker in state.trackers) _row(context, tracker),
            ],
          ),
        );
      },
    );
  }

  Widget _header(BuildContext context) {
    final s = S.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Dimens.spacing16,
        Dimens.spacing16,
        Dimens.spacing16,
        Dimens.spacing8,
      ),
      child: Row(
        children: [
          const Icon(Icons.add_task_rounded, size: 24),
          const SizedBox(width: Dimens.spacing8),
          Expanded(
            child: AutoSizeText(
              s.customTrackersLabel,
              maxLines: 1,
              minFontSize: 14,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          const SizedBox(width: Dimens.spacing8),
          Semantics(
            identifier: 'diary-custom-trackers-manage',
            child: IconButton(
              icon: const Icon(Icons.tune_rounded),
              tooltip: s.manageCustomTrackersLabel,
              onPressed: _manage,
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyHint(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: Dimens.spacing16),
    child: Text(
      S.of(context).customTrackersEmptyLabel,
      style: Theme.of(context).textTheme.bodyMedium,
    ),
  );

  Widget _row(BuildContext context, CustomTrackerDayEntity entry) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final tracker = entry.tracker;
    final count = entry.events.length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Dimens.spacing16,
        0,
        Dimens.spacing16,
        Dimens.spacing8,
      ),
      child: AppCard(
        padding: const EdgeInsets.symmetric(
          horizontal: Dimens.spacing16,
          vertical: Dimens.spacing8,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(
                children: [
                  Icon(tracker.icon.iconData, color: theme.colorScheme.primary),
                  const SizedBox(width: Dimens.spacing12),
                  Expanded(
                    child: AutoSizeText(
                      tracker.name,
                      maxLines: 1,
                      minFontSize: 12,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(width: Dimens.spacing12),
                  Text(
                    '$count',
                    semanticsLabel: s.customTrackerEntryCountLabel(count),
                    style: theme.textTheme.titleMedium,
                  ),
                  if (widget.isToday) ...[
                    const SizedBox(width: Dimens.spacing8),
                    IconButton.filledTonal(
                      icon: const Icon(Icons.add_rounded),
                      tooltip: s.customTrackerLogLabel(tracker.name),
                      onPressed: () => _logNow(tracker),
                    ),
                  ],
                ],
              ),
            ),
            if (entry.events.isNotEmpty)
              Wrap(
                spacing: Dimens.spacing8,
                children: [
                  for (final event in entry.events)
                    ActionChip(
                      label: Text(
                        TimeOfDay.fromDateTime(event.loggedAt).format(context),
                      ),
                      tooltip: s.customTrackerEditEntryLabel,
                      onPressed: () => _edit(tracker, event),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
