import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_weight_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/delete_weight_log_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_weight_log_usecase.dart';
import 'package:opennutritracker/core/utils/bounds/validator.dart';
import 'package:opennutritracker/core/presentation/widgets/error_dialog.dart';
import 'package:opennutritracker/core/utils/calc/calendar_day_calc.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/reload_diary_and_trends.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/utils/profile_display_format.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/body_weight_input.dart';
import 'package:opennutritracker/features/profile/presentation/widgets/weight_trend_chart.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

/// Screen for browsing and adding weight log entries.
///
/// Renders a 30-day trend chart above the date-sorted list of readings.
/// The list remains the source of truth — the chart is a complementary
/// visualisation. When the user has logged fewer than two days the chart
/// area gives way to a gentle nudge to log more data, because a single
/// point doesn't yet describe a trend. When the readings are there but the
/// selected range is too short for them, it says so instead.
///
/// Dependencies are resolved from the locator by default; the optional
/// constructor parameters exist so widget tests can inject fakes without
/// standing up the whole DI graph.
class WeightHistoryScreen extends StatefulWidget {
  final GetWeightLogUsecase? getUsecase;
  final AddWeightLogUsecase? addUsecase;
  final DeleteWeightLogUsecase? deleteUsecase;
  final ConfigRepository? configRepository;
  final GetUserUsecase? getUserUsecase;

  const WeightHistoryScreen({
    super.key,
    this.getUsecase,
    this.addUsecase,
    this.deleteUsecase,
    this.configRepository,
    this.getUserUsecase,
  });

  @override
  State<WeightHistoryScreen> createState() => _WeightHistoryScreenState();
}

class _WeightHistoryScreenState extends State<WeightHistoryScreen> {
  static final _log = Logger('WeightHistoryScreen');

  late final GetWeightLogUsecase _getUsecase =
      widget.getUsecase ?? locator<GetWeightLogUsecase>();
  late final AddWeightLogUsecase _addUsecase =
      widget.addUsecase ?? locator<AddWeightLogUsecase>();
  late final DeleteWeightLogUsecase _deleteUsecase =
      widget.deleteUsecase ?? locator<DeleteWeightLogUsecase>();
  late final ConfigRepository _configRepository =
      widget.configRepository ?? locator<ConfigRepository>();
  // Optional in tests so the harness doesn't need to register the
  // user usecase in the locator just to render the chart.
  late final GetUserUsecase? _getUserUsecase =
      widget.getUserUsecase ??
      (locator.isRegistered<GetUserUsecase>()
          ? locator<GetUserUsecase>()
          : null);

  bool _loading = true;
  bool _loadFailed = false;
  BodyWeightUnit _bodyWeightUnit = BodyWeightUnit.kg;
  List<WeightLogEntity> _entries = const [];
  // Loaded once at mount time so the chart can draw a dashed reference
  // line for the user's #119 target weight. Null when unset.
  double? _targetWeightKg;
  // The profile's current weight, which Add entry starts from (#1367).
  double? _profileWeightKg;
  _ChartRange _selectedRange = _ChartRange.days30;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final config = await _configRepository.getConfig();
      final unit = config.bodyWeightUnit;
      final entries = await _getUsecase.getAllEntries();
      // Newest first so the most recent reading sits at the top.
      entries.sort((a, b) => b.date.compareTo(a.date));
      final user = await _getUserUsecase?.getUserData();
      if (!mounted) return;
      setState(() {
        _bodyWeightUnit = unit;
        _entries = entries;
        _targetWeightKg = user?.targetWeightKg;
        _profileWeightKg = user?.weightKG;
        _loading = false;
        _loadFailed = false;
      });
    } catch (e, st) {
      _log.severe('Loading the weight history failed', e, st);
      Sentry.captureException(e, stackTrace: st);
      if (!mounted) return;
      // Also after a reload: the rows on show may be out of date.
      setState(() {
        _loading = false;
        _loadFailed = true;
      });
    }
  }

  void _retryLoad() {
    setState(() {
      _loading = true;
      _loadFailed = false;
    });
    _load();
  }

  int _calculateWindowDays() {
    switch (_selectedRange) {
      case _ChartRange.days30:
        return 30;
      case _ChartRange.days60:
        return 60;
      case _ChartRange.days180:
        return 180;
      case _ChartRange.days365:
        return 365;
      case _ChartRange.all:
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        final nonFutureEntries = _entries
            .where((e) => !e.date.isAfter(today))
            .toList();
        if (nonFutureEntries.isEmpty) {
          return 30;
        }
        final oldestDate = nonFutureEntries
            .map((e) => e.date)
            .reduce((a, b) => a.isBefore(b) ? a : b);
        // Calendar days, not elapsed 24-hour spans: across a spring-forward
        // `difference().inDays` comes out one short and the chart window
        // would start the day after the oldest entry (#1207).
        final diffDays = CalendarDayCalc.daysBetween(oldestDate, today) + 1;
        return diffDays < 30 ? 30 : diffDays;
    }
  }

  Widget _buildRangeSelector() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Center(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Semantics(
            identifier: 'weight-history-range-selector',
            child: SegmentedButton<_ChartRange>(
              showSelectedIcon: false,
              style: const ButtonStyle(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              segments: [
                const ButtonSegment(
                  value: _ChartRange.days30,
                  label: Text('30d'),
                ),
                const ButtonSegment(
                  value: _ChartRange.days60,
                  label: Text('60d'),
                ),
                const ButtonSegment(
                  value: _ChartRange.days180,
                  label: Text('180d'),
                ),
                const ButtonSegment(
                  value: _ChartRange.days365,
                  label: Text('365d'),
                ),
                ButtonSegment(
                  value: _ChartRange.all,
                  label: Text(S.of(context).allItemsLabel),
                ),
              ],
              selected: {_selectedRange},
              onSelectionChanged: (set) {
                setState(() {
                  _selectedRange = set.first;
                });
              },
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(S.of(context).profileWeightHistoryTitle)),
      // Add entry starts from the profile's weight and unit, so it waits until
      // they are known.
      floatingActionButton: _loading || _loadFailed
          ? null
          : Semantics(
              identifier: 'weight-history-add',
              child: FloatingActionButton.extended(
                onPressed: _onAddEntry,
                icon: const Icon(Icons.add),
                label: Text(S.of(context).weightHistoryAddEntry),
              ),
            ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadFailed
          ? SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Center(
                child: ErrorDialog(
                  errorText: S.of(context).errorLoadingData,
                  onRefreshPressed: _retryLoad,
                  retryIdentifier: 'weight-history-retry',
                ),
              ),
            )
          : _entries.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24.0),
                child: Text(
                  S.of(context).weightHistoryNoEntries,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.only(top: 8, bottom: 96),
              itemCount: _entries.length + 1,
              separatorBuilder: (context, index) {
                // No divider between the chart card and the first list tile.
                if (index == 0) return const SizedBox.shrink();
                return const Divider(height: 1);
              },
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _buildRangeSelector(),
                      WeightTrendChart(
                        entries: _entries,
                        bodyWeightUnit: _bodyWeightUnit,
                        targetWeightKg: _targetWeightKg,
                        windowDays: _calculateWindowDays(),
                        onShowAll: () =>
                            setState(() => _selectedRange = _ChartRange.all),
                      ),
                    ],
                  );
                }
                return _buildEntryTile(_entries[index - 1]);
              },
            ),
    );
  }

  Widget _buildEntryTile(WeightLogEntity entry) {
    final displayStr = formatBodyWeight(
      entry.weightKg,
      _bodyWeightUnit,
      kgLabel: S.of(context).kgLabel,
      lbLabel: S.of(context).lbsLabel,
      stLabel: S.of(context).stLabel,
    );
    final dateLabel = DateFormat.yMMMd(
      Localizations.localeOf(context).toLanguageTag(),
    ).format(entry.date);

    return ListTile(
      title: Text(displayStr),
      subtitle: Text(
        entry.note?.isNotEmpty == true
            ? '$dateLabel  •  ${entry.note}'
            : dateLabel,
      ),
      trailing: IconButton(
        tooltip: '${S.of(context).dialogDeleteLabel}: $displayStr, $dateLabel',
        icon: const Icon(Icons.delete_outline),
        onPressed: () => _onDelete(entry),
      ),
    );
  }

  Future<void> _onAddEntry() async {
    // The profile weight is the current one: a reading for today updates
    // it, and so does editing it on the profile. A fixed 70 kg here
    // contradicted the profile on every log that had no entries (#1367).
    // Without either the field starts empty (#1754).
    final initialWeightKg =
        _profileWeightKg ?? _entries.firstOrNull?.weightKg;
    final result = await showDialog<_NewWeightEntry>(
      context: context,
      builder: (context) => _AddWeightEntryDialog(
        initialDate: DateTime.now(),
        initialWeightKg: initialWeightKg,
        bodyWeightUnit: _bodyWeightUnit,
        onSave: _saveEntry,
      ),
    );
    if (result == null) return;

    await _load();
    await _refreshAfterWrite(result.date);
  }

  Future<void> _saveEntry(_NewWeightEntry entry) async {
    try {
      await _addUsecase.addEntry(
        WeightLogEntity(
          date: DateTime(entry.date.year, entry.date.month, entry.date.day),
          weightKg: entry.weightKg,
          note: entry.note,
        ),
      );
    } catch (_) {
      // The use case stores the reading before the current weight, so it can
      // be in the log although this failed. Show what is there.
      await _load();
      rethrow;
    }
  }

  /// A reading for today also becomes the user's current weight (see
  /// [AddWeightLogUsecase]), which Home shows and the kcal goal depends on.
  /// Route that through [ProfileBloc.updateUser] like the Home and Profile
  /// weight dialogs do, so Home, Diary and Trends all refresh (#1635).
  Future<void> _refreshAfterWrite(DateTime date) async {
    final now = DateTime.now();
    final isToday =
        date.year == now.year && date.month == now.month && date.day == now.day;
    final getUser = _getUserUsecase;
    if (isToday && getUser != null && locator.isRegistered<ProfileBloc>()) {
      final user = await getUser.getUserData();
      await locator<ProfileBloc>().updateUser(user);
      return;
    }
    reloadDiaryAndTrends();
  }

  Future<void> _onDelete(WeightLogEntity entry) async {
    final weightBefore = _profileWeightKg;
    final messenger = ScaffoldMessenger.of(context);
    final failedText = S.of(context).customMealsChangeFailedSnackbar;
    try {
      await _deleteUsecase.deleteEntry(entry);
    } catch (e, st) {
      _log.severe('Deleting a weight entry failed', e, st);
      Sentry.captureException(e, stackTrace: st);
      messenger
        ..removeCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(failedText)));
      // No return: the current weight may have been set back already.
    }
    await _load();
    final user = await _getUserUsecase?.getUserData();
    if (user != null && user.weightKG != weightBefore) {
      // Deleting today's reading set the current weight back. As after a
      // weight edit on Home, updateUser recalculates today's goal and
      // reloads Profile and Home too. Profile must not keep the old user:
      // its next edit would save the deleted weight again.
      await locator<ProfileBloc>().updateUser(user);
      return;
    }
    reloadDiaryAndTrends();
  }
}

class _NewWeightEntry {
  final DateTime date;
  final double weightKg;
  final String? note;

  _NewWeightEntry({required this.date, required this.weightKg, this.note});
}

class _AddWeightEntryDialog extends StatefulWidget {
  final DateTime initialDate;
  final double? initialWeightKg;
  final BodyWeightUnit bodyWeightUnit;

  /// Stores the entry. The dialog closes once this is done, and stays open
  /// with everything typed when it throws.
  final Future<void> Function(_NewWeightEntry entry) onSave;

  const _AddWeightEntryDialog({
    required this.initialDate,
    required this.initialWeightKg,
    required this.bodyWeightUnit,
    required this.onSave,
  });

  @override
  State<_AddWeightEntryDialog> createState() => _AddWeightEntryDialogState();
}

class _AddWeightEntryDialogState extends State<_AddWeightEntryDialog> {
  static final _log = Logger('AddWeightEntryDialog');

  late DateTime _date;
  late TextEditingController _noteController;

  // The kg value from BodyWeightInput; null means invalid / empty.
  double? _weightKg;

  /// An empty field is no mistake before anything was typed into it.
  late bool _showInvalid = widget.initialWeightKg != null;

  bool _saving = false;
  bool _saveFailed = false;

  @override
  void initState() {
    super.initState();
    _date = widget.initialDate;
    _weightKg = ValueValidator.parseWeightInKg(widget.initialWeightKg);
    _noteController = TextEditingController();
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(1900),
      lastDate: DateTime.now(),
    );
    if (picked != null) {
      setState(() => _date = picked);
    }
  }

  Future<void> _submit() async {
    final kg = _weightKg;
    if (kg == null || _saving) return;
    final note = _noteController.text.trim();
    final entry = _NewWeightEntry(
      date: _date,
      weightKg: kg,
      note: note.isEmpty ? null : note,
    );
    setState(() {
      _saving = true;
      _saveFailed = false;
    });
    try {
      await widget.onSave(entry);
    } catch (e, st) {
      _log.severe('Saving a weight entry failed', e, st);
      Sentry.captureException(e, stackTrace: st);
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveFailed = true;
      });
      return;
    }
    if (mounted) Navigator.of(context).pop(entry);
  }

  @override
  Widget build(BuildContext context) {
    final dateLabel = DateFormat.yMMMd(
      Localizations.localeOf(context).toLanguageTag(),
    ).format(_date);
    final invalid = _weightKg == null;

    final dialog = AlertDialog(
      title: Text(S.of(context).weightHistoryAddEntry),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event_outlined),
              title: Text(S.of(context).weightHistoryDateLabel),
              subtitle: Text(dateLabel),
              onTap: _saving ? null : _pickDate,
            ),
            BodyWeightInput(
              initialKg: widget.initialWeightKg,
              unit: widget.bodyWeightUnit,
              identifierPrefix: 'weight-history',
              autofocus: true,
              errorText: invalid && _showInvalid
                  ? S.of(context).onboardingWrongWeightLabel
                  : null,
              onChangedKg: (kg) => setState(() {
                _weightKg = kg;
                _showInvalid = true;
              }),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _noteController,
              decoration: InputDecoration(
                labelText: S.of(context).weightHistoryNoteLabel,
              ),
            ),
            if (_saveFailed) ...[
              const SizedBox(height: 8),
              Semantics(
                liveRegion: true,
                child: Text(
                  S.of(context).infoIntakeNotSavedLabel,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: Text(S.of(context).dialogCancelLabel),
        ),
        TextButton(
          onPressed: invalid || _saving ? null : _submit,
          child: Text(S.of(context).dialogOKLabel),
        ),
      ],
    );
    // Closing it while the write runs would hide whether it worked.
    return PopScope(canPop: !_saving, child: dialog);
  }
}

enum _ChartRange { days30, days60, days180, days365, all }
