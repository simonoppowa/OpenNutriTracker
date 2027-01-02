import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/utils/calc/calendar_day_calc.dart';
import 'package:opennutritracker/core/utils/calc/unit_calc.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_display_format.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/circumference_entry_dialog.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/measurement_trend_chart.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The history of a body circumference, used by the waist and the hip log
/// (#1629): a chart above the measurements, newest first. A tap on a
/// measurement edits it. A record only, with no goal, no rating and no effect
/// on the calorie goal.
class CircumferenceHistoryScreen extends StatefulWidget {
  /// Starts the accessibility identifiers, such as "waist" in
  /// `waist-history-add`.
  final String identifier;

  final String title;

  /// Shown while there is no measurement.
  final String emptyText;

  /// A line above the measurements and under [emptyText], if any.
  final String? note;

  final String fieldLabel;

  /// The smallest and largest circumference that can be entered.
  final double minCm;
  final double maxCm;

  /// Every measurement, the newest day first.
  final Future<List<Circumference>> Function() load;

  /// Stores a measurement, replacing the one of that day.
  final Future<void> Function(Circumference measurement) save;
  final Future<void> Function(Circumference measurement) delete;

  const CircumferenceHistoryScreen({
    super.key,
    required this.identifier,
    required this.title,
    required this.emptyText,
    this.note,
    required this.fieldLabel,
    required this.minCm,
    required this.maxCm,
    required this.load,
    required this.save,
    required this.delete,
  });

  @override
  State<CircumferenceHistoryScreen> createState() =>
      _CircumferenceHistoryScreenState();
}

class _CircumferenceHistoryScreenState
    extends State<CircumferenceHistoryScreen> {
  static final _log = Logger('CircumferenceHistoryScreen');

  /// The range that shows the whole history.
  static const _allRange = 0;

  /// This screen's own messenger. The app-wide one would keep Undo on screen
  /// after leaving, where a profile switch would make it write the
  /// measurement into the other profile.
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();

  /// Newest first. Null until loaded.
  List<Circumference>? _entries;

  /// Inches or cm, from the height unit setting: the app's one setting for
  /// body lengths.
  bool _usesImperialUnits = false;

  /// Opens on everything: this is measured more rarely than weight, and a
  /// 30-day chart would often be empty.
  int _rangeDays = _allRange;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final config = await locator<GetConfigUsecase>().getConfig();
    final entries = await widget.load();
    if (!mounted) return;
    setState(() {
      _usesImperialUnits = config.usesImperialHeightUnits;
      _entries = entries;
    });
  }

  /// Runs [write] and reloads. Says so and returns false when it fails.
  Future<bool> _change(Future<void> Function() write) async {
    try {
      await write();
    } catch (error, stackTrace) {
      _log.warning('${widget.identifier} log not changed', error, stackTrace);
      if (mounted) {
        _showSnackBar(SnackBar(content: Text(S.of(context).waistSaveError)));
      }
      return false;
    }
    // The profile shows ratios worked out from the log.
    locator<ProfileBloc>().add(LoadProfileEvent());
    await _load();
    return true;
  }

  Future<void> _save(Circumference entry) => _change(() => widget.save(entry));

  void _showSnackBar(SnackBar snackBar) => _messengerKey.currentState
    ?..clearSnackBars()
    ..showSnackBar(snackBar);

  Future<void> _openDialog([Circumference? existing]) async {
    // An older Undo must not overwrite what is entered now.
    _messengerKey.currentState?.clearSnackBars();
    final entry = await showDialog<Circumference>(
      context: context,
      builder: (_) => CircumferenceEntryDialog(
        identifier: widget.identifier,
        fieldLabel: widget.fieldLabel,
        minCm: widget.minCm,
        maxCm: widget.maxCm,
        existing: existing,
        usesImperialUnits: _usesImperialUnits,
      ),
    );
    if (entry != null) await _save(entry);
  }

  Future<void> _delete(Circumference entry) async {
    final deleted = await _change(() => widget.delete(entry));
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

  int _windowDays(List<Circumference> entries) {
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
        appBar: AppBar(title: Text(widget.title)),
        floatingActionButton: Semantics(
          identifier: '${widget.identifier}-history-add',
          child: FloatingActionButton.extended(
            // Not before the unit is known.
            onPressed: entries == null ? null : _openDialog,
            icon: const Icon(Icons.add),
            label: Text(S.of(context).weightHistoryAddEntry),
          ),
        ),
        body: entries == null
            ? const Center(child: CircularProgressIndicator())
            : entries.isEmpty
            ? Center(
                child: SingleChildScrollView(
                  // Scrolled to its end, it clears the add button.
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 96,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.emptyText,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                      ?_buildNote(),
                    ],
                  ),
                ),
              )
            : _buildHistory(entries),
      ),
    );
  }

  Widget _buildHistory(List<Circumference> entries) => Semantics(
    identifier: '${widget.identifier}-history-list',
    child: ListView.separated(
      padding: const EdgeInsets.only(top: 8, bottom: 96),
      itemCount: entries.length + 1,
      separatorBuilder: (_, index) =>
          index == 0 ? const SizedBox.shrink() : const Divider(height: 1),
      itemBuilder: (_, index) => index == 0
          ? Column(
              children: [
                _buildRangeSelector(),
                _buildChart(entries),
                ?_buildNote(),
              ],
            )
          : _buildTile(entries[index - 1]),
    ),
  );

  Widget? _buildNote() {
    final note = widget.note;
    if (note == null) return null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Text(
        note,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodySmall,
      ),
    );
  }

  Widget _buildChart(List<Circumference> entries) {
    final localeTag = Localizations.localeOf(context).toLanguageTag();
    final number = NumberFormat('0.#', localeTag);
    return MeasurementTrendChart(
      points: [
        for (final entry in entries)
          (
            entry.day,
            _usesImperialUnits ? UnitCalc.cmToInches(entry.cm) : entry.cm,
          ),
      ],
      windowDays: _windowDays(entries),
      formatAxis: number.format,
      formatTooltip: (value) => '${number.format(value)} ${_unit()}',
      semanticLabel: widget.title,
    );
  }

  Widget _buildRangeSelector() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    child: Semantics(
      identifier: '${widget.identifier}-history-range-selector',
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

  String _unit() =>
      _usesImperialUnits ? S.of(context).inLabel : S.of(context).cmLabel;

  Widget _buildTile(Circumference entry) {
    final localeTag = Localizations.localeOf(context).toLanguageTag();
    final value = formatCircumferenceNumber(
      entry.cm,
      _usesImperialUnits,
      localeTag,
    );
    return ListTile(
      title: Text('$value ${_unit()}'),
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
