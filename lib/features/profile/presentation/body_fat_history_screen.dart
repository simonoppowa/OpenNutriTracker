import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/body_fat_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_body_fat_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_body_fat_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_body_fat_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/utils/calc/calendar_day_calc.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_display_format.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/body_fat_entry_dialog.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/body_fat_target_dialog.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/body_fat_target_summary.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/body_fat_trend_chart.dart';
import 'package:opennutritracker/features/trends/presentation/bloc/trends_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The optional body fat log (#1287): a chart above the readings, newest
/// first. A tap on a reading edits it. The user can add a target of their own,
/// which is only shown. No rating and no effect on the calorie goal.
class BodyFatHistoryScreen extends StatefulWidget {
  const BodyFatHistoryScreen({super.key});

  @override
  State<BodyFatHistoryScreen> createState() => _BodyFatHistoryScreenState();
}

class _BodyFatHistoryScreenState extends State<BodyFatHistoryScreen> {
  static final _log = Logger('BodyFatHistoryScreen');

  /// The range that shows the whole history.
  static const _allRange = 0;

  /// This screen's own messenger. The app-wide one would keep Undo on screen
  /// after leaving, where a profile switch would make it write the reading
  /// into the other profile.
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();

  /// Newest first. Null until loaded.
  List<BodyFatLogEntity>? _entries;

  /// The user's own target in percent, or null for none.
  double? _target;

  /// Opens on everything: body fat is measured more rarely than weight, and
  /// a 30-day chart would often be empty.
  int _rangeDays = _allRange;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final entries = await locator<GetBodyFatLogUsecase>().getAllEntries();
    entries.sort((a, b) => b.day.compareTo(a.day));
    final config = await locator<GetConfigUsecase>().getConfig();
    if (!mounted) return;
    setState(() {
      _entries = entries;
      _target = config.bodyFatTargetPercent;
    });
  }

  /// Runs [write] and reloads. Shows [failure], or that the history could
  /// not be updated, and returns false when it fails.
  Future<bool> _change(Future<void> Function() write, {String? failure}) async {
    try {
      await write();
    } catch (error, stackTrace) {
      _log.warning('Body fat log not changed', error, stackTrace);
      if (mounted) {
        _showSnackBar(
          SnackBar(content: Text(failure ?? S.of(context).bodyFatSaveError)),
        );
      }
      return false;
    }
    locator<TrendsBloc>().add(const RefreshTrendsEvent());
    await _load();
    return true;
  }

  Future<void> _save(BodyFatLogEntity entry) =>
      _change(() => locator<AddBodyFatLogUsecase>().addEntry(entry));

  void _showSnackBar(SnackBar snackBar) => _messengerKey.currentState
    ?..clearSnackBars()
    ..showSnackBar(snackBar);

  Future<void> _openDialog([BodyFatLogEntity? existing]) async {
    // An older Undo must not overwrite what is entered now.
    _messengerKey.currentState?.clearSnackBars();
    final entry = await showDialog<BodyFatLogEntity>(
      context: context,
      builder: (_) => BodyFatEntryDialog(existing: existing),
    );
    if (entry != null) await _save(entry);
  }

  Future<void> _editTarget() async {
    final failure = S.of(context).infoEntryNotChangedLabel;
    final result = await showDialog<({double? percent})>(
      context: context,
      builder: (_) => BodyFatTargetDialog(current: _target),
    );
    if (result == null) return;
    await _change(
      () => locator<AddConfigUsecase>().setConfigBodyFatTargetPercent(
        result.percent,
      ),
      failure: failure,
    );
  }

  Future<void> _delete(BodyFatLogEntity entry) async {
    final deleted = await _change(
      () => locator<DeleteBodyFatLogUsecase>().deleteEntry(entry),
    );
    if (!deleted || !mounted) return;
    _showSnackBar(
      SnackBar(
        persist: false,
        content: Text(S.of(context).itemDeletedSnackbar),
        action: SnackBarAction(
          label: S.of(context).undoLabel,
          onPressed: () => _save(entry),
        ),
      ),
    );
  }

  int _windowDays(List<BodyFatLogEntity> entries) {
    if (_rangeDays != _allRange) return _rangeDays;
    final daysToOldest = CalendarDayCalc.daysBetween(
      entries.last.day,
      DateUtils.dateOnly(DateTime.now()),
    );
    return daysToOldest < 29 ? 30 : daysToOldest + 1;
  }

  @override
  Widget build(BuildContext context) {
    final entries = _entries;
    return ScaffoldMessenger(
      key: _messengerKey,
      child: Scaffold(
        appBar: AppBar(
          title: Text(S.of(context).bodyFatHistoryTitle),
          actions: [
            Semantics(
              identifier: 'body-fat-target',
              container: true,
              child: IconButton(
                tooltip: S.of(context).bodyFatTargetLabel,
                icon: const Icon(Icons.flag_outlined),
                onPressed: entries == null ? null : _editTarget,
              ),
            ),
          ],
        ),
        floatingActionButton: Semantics(
          identifier: 'body-fat-history-add',
          child: FloatingActionButton.extended(
            onPressed: _openDialog,
            icon: const Icon(Icons.add),
            label: Text(S.of(context).weightHistoryAddEntry),
          ),
        ),
        body: entries == null
            ? const Center(child: CircularProgressIndicator())
            : entries.isEmpty
            ? Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 24, 24, 96),
                  child: Column(
                    children: [
                      Text(
                        S.of(context).bodyFatNoEntries,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                      if (_target case final target?)
                        BodyFatTargetSummary(entries: entries, target: target),
                    ],
                  ),
                ),
              )
            : _buildHistory(entries),
      ),
    );
  }

  Widget _buildHistory(List<BodyFatLogEntity> entries) => Semantics(
    identifier: 'body-fat-history-list',
    child: ListView.separated(
      padding: const EdgeInsets.only(top: 8, bottom: 96),
      itemCount: entries.length + 1,
      separatorBuilder: (_, index) =>
          index == 0 ? const SizedBox.shrink() : const Divider(height: 1),
      itemBuilder: (_, index) => index == 0
          ? Column(
              children: [
                _buildRangeSelector(),
                BodyFatTrendChart(
                  entries: entries,
                  windowDays: _windowDays(entries),
                  target: _target,
                ),
                if (_target case final target?)
                  BodyFatTargetSummary(entries: entries, target: target),
              ],
            )
          : _buildTile(entries[index - 1]),
    ),
  );

  Widget _buildRangeSelector() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    child: Semantics(
      identifier: 'body-fat-history-range-selector',
      child: SegmentedButton<int>(
        showSelectedIcon: false,
        style: const ButtonStyle(visualDensity: VisualDensity.compact),
        segments: [
          for (final days in const [30, 60, 180, 365])
            ButtonSegment(value: days, label: Text('${days}d')),
          ButtonSegment(
            value: _allRange,
            label: Text(S.of(context).allItemsLabel),
          ),
        ],
        selected: {_rangeDays},
        onSelectionChanged: (selected) =>
            setState(() => _rangeDays = selected.first),
      ),
    ),
  );

  Widget _buildTile(BodyFatLogEntity entry) {
    final localeTag = Localizations.localeOf(context).toLanguageTag();
    return ListTile(
      title: Text(formatBodyFatPercent(entry.percent, localeTag)),
      subtitle: Text(DateFormat.yMMMd(localeTag).format(entry.day)),
      onTap: () => _openDialog(entry),
      trailing: IconButton(
        icon: const Icon(Icons.delete_outline),
        tooltip: MaterialLocalizations.of(context).deleteButtonTooltip,
        onPressed: () => _delete(entry),
      ),
    );
  }
}
