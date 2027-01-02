import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/kcal_schedule_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/low_kcal_warning_card.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/bounds/ranges_const.dart';
import 'package:opennutritracker/core/utils/calc/calorie_goal_calc.dart';
import 'package:opennutritracker/core/utils/energy_display.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/reload_diary_and_trends.dart';
import 'package:opennutritracker/core/utils/weekday_name.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

/// Calorie targets of chosen weekdays and single dates (#749).
///
/// One field per weekday and per added date; an empty one means the normal
/// goal. A target below the recommended daily minimum is not accepted, and
/// trying one shows the low-calorie warning. A switch pauses the targets
/// without clearing them. Everything is stored with Save.
class WeekdayKcalTargetsScreen extends StatefulWidget {
  final SettingsBloc settingsBloc;
  final ProfileBloc profileBloc;
  final HomeBloc homeBloc;

  const WeekdayKcalTargetsScreen({
    super.key,
    required this.settingsBloc,
    required this.profileBloc,
    required this.homeBloc,
  });

  @override
  State<WeekdayKcalTargetsScreen> createState() =>
      _WeekdayKcalTargetsScreenState();
}

class _WeekdayKcalTargetsScreenState extends State<WeekdayKcalTargetsScreen> {
  static final _log = Logger('WeekdayKcalTargetsScreen');

  static const _weekdays = [1, 2, 3, 4, 5, 6, 7];

  /// Keyed by ISO weekday, or by `yyyy-MM-dd` for a single date. So are the
  /// collections below.
  final _controllers = <Object, TextEditingController>{
    for (final day in _weekdays) day: TextEditingController(),
  };

  /// Those of removed dates. Their fields still use them until the next frame.
  final _removedControllers = <TextEditingController>[];

  /// The single dates as stored. Those before [_today] are not listed, and
  /// are saved as they are here, as the days they were set for are kept too.
  Map<String, int?> _storedDates = {};

  /// Can change while the screen is open, see [_refreshToday].
  late DateTime _today;

  /// What the untouched fields stand for. Their text can be a rounded kJ
  /// or Wh figure, so it is never read back (#1371).
  Map<Object, int> _targets = {};
  bool _paused = false;
  final _editedDays = <Object>{};
  final _invalidDays = <Object>{};

  double _minKcal = Ranges.minRecommendedDailyKcalFemale;
  final _belowMinimumDays = <Object>{};
  bool _loaded = false;
  bool _saving = false;

  EnergyUnit get _energyUnit =>
      Provider.of<EnergyUnitProvider>(context, listen: false).energyUnit;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    for (final controller in _removedControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final stored = await widget.settingsBloc.getKcalSchedule();
    final user = await widget.profileBloc.getUser();
    final today = await widget.settingsBloc.getCurrentLogicalDay();
    if (!mounted) return;
    setState(() {
      _today = DateTime(today.year, today.month, today.day);
      _minKcal = CalorieGoalCalc.recommendedDailyKcalFloor(
        gender: user.gender,
        caloriesProfile: user.caloriesProfile,
      );
      _paused = stored.paused;
      _storedDates = stored.dateTargets;
      for (final date in _storedDates.keys) {
        if (!_isPast(date)) _controllers[date] = TextEditingController();
      }
      // The figures in effect: a stored target can lie below the minimum
      // after a profile change or a restore.
      _targets = {
        for (final MapEntry(key: day, value: kcal) in <Object, int?>{
          ...stored.weekdayTargets,
          ...stored.dateTargets,
        }.entries)
          if (kcal != null && _controllers.containsKey(day))
            day: CalorieGoalCalc.effectiveScheduledKcalTarget(
              kcal,
              gender: user.gender,
              caloriesProfile: user.caloriesProfile,
            ).round(),
      };
      for (final MapEntry(key: day, value: kcal) in _targets.entries) {
        _controllers[day]!.text = _display(kcal.toDouble()).round().toString();
      }
      _loaded = true;
    });
  }

  double _display(double kcal) => _energyUnit.fromKcal(kcal);

  /// The listed dates, earliest first.
  List<String> get _dates =>
      _controllers.keys.whereType<String>().toList()..sort();

  bool _isPast(String date) => date.compareTo(_today.toParsedDay()) < 0;

  /// Reads the logical day again, as a new one can have started since, and
  /// takes the dates that have passed off the list, with what was entered for
  /// them. Never goes back to an earlier day, whose dates are not listed.
  Future<void> _refreshToday() async {
    final now = await widget.settingsBloc.getCurrentLogicalDay();
    final today = DateTime(now.year, now.month, now.day);
    if (!mounted || !today.isAfter(_today)) return;
    setState(() {
      _today = today;
      _dates.where(_isPast).forEach(_dropDate);
    });
  }

  Future<void> _addDate() async {
    await _refreshToday();
    if (!mounted) return;
    // Read once: the picker still asks about the picked date while it closes,
    // when that date is on the list already.
    final taken = _dates.toSet();
    bool isFree(DateTime day) => !taken.contains(day.toParsedDay());
    // The picker refuses an initial date that cannot be chosen.
    var initial = _today;
    while (!isFree(initial)) {
      initial = DateTime(initial.year, initial.month, initial.day + 1);
    }
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: _today,
      lastDate: DateTime(initial.year + 2, 12, 31),
      selectableDayPredicate: isFree,
    );
    if (picked == null) return;
    // The day can have ended while the picker was open.
    await _refreshToday();
    final date = picked.toParsedDay();
    if (!mounted || _isPast(date)) return;
    setState(() => _controllers[date] = TextEditingController());
  }

  /// Called inside [setState].
  void _dropDate(String date) {
    _removedControllers.add(_controllers.remove(date)!);
    _targets.remove(date);
    _editedDays.remove(date);
    _invalidDays.remove(date);
    _belowMinimumDays.remove(date);
  }

  void _clearAll() {
    setState(() {
      _dates.forEach(_dropDate);
      _storedDates = {};
      for (final controller in _controllers.values) {
        controller.clear();
      }
      _targets = {};
      _paused = false;
      _editedDays.clear();
      _invalidDays.clear();
      _belowMinimumDays.clear();
    });
  }

  /// The schedule as entered, or null when a field cannot be accepted; the
  /// fields concerned are then marked.
  KcalScheduleEntity? _readSchedule() {
    final targets = <Object, int>{};
    final invalid = <Object>{};
    final belowMinimum = <Object>{};
    for (final MapEntry(key: day, value: controller) in _controllers.entries) {
      if (!_editedDays.contains(day)) {
        final kept = _targets[day];
        if (kept != null) targets[day] = kept;
        continue;
      }
      final text = controller.text.trim();
      if (text.isEmpty) continue;
      final entered = int.tryParse(text)?.toDouble();
      final kcal = entered == null
          ? null
          : _energyUnit.toKcal(entered).round();
      if (kcal == null ||
          kcal < _minKcal ||
          kcal > Ranges.maxWeekdayKcalTarget) {
        invalid.add(day);
        if (kcal != null && kcal < _minKcal) belowMinimum.add(day);
      } else {
        targets[day] = kcal;
      }
    }
    setState(() {
      _invalidDays
        ..clear()
        ..addAll(invalid);
      _belowMinimumDays
        ..clear()
        ..addAll(belowMinimum);
    });
    if (invalid.isNotEmpty) return null;
    return KcalScheduleEntity(
      weekdayTargets: {for (final day in _weekdays) day: ?targets[day]},
      dateTargets: {
        for (final MapEntry(key: date, value: kcal) in _storedDates.entries)
          if (_isPast(date)) date: kcal,
        for (final date in _dates) date: targets[date],
      },
      paused: _paused,
    );
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await _refreshToday();
      if (!mounted) return;
      final schedule = _readSchedule();
      if (schedule == null) {
        setState(() => _saving = false);
        return;
      }
      await widget.settingsBloc.setKcalSchedule(schedule);
      widget.homeBloc.add(const LoadItemsEvent());
      reloadDiaryAndTrends();
      // Back during the save has closed this screen already, and it stays
      // mounted while it slides out: another pop would close Settings.
      if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;
      Navigator.of(context).pop();
    } catch (e, stackTrace) {
      _log.severe('Saving the weekday targets failed', e, stackTrace);
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(S.of(context).weekdayKcalTargetsSaveFailedLabel),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          s.settingsWeekdayKcalTargetsLabel,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          Semantics(
            identifier: 'weekday-kcal-targets-reset',
            child: TextButton(
              onPressed: _loaded && !_saving ? _clearAll : null,
              child: Text(s.buttonResetLabel),
            ),
          ),
        ],
      ),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          // Not a lazy list: every field keeps its place in the tree, so
          // an error on one scrolled away is still there.
          : SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(Dimens.spacing16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      s.weekdayKcalTargetsDescription,
                      style: textTheme.bodyMedium,
                    ),
                    const SizedBox(height: Dimens.spacing8),
                    Text(
                      s.weekdayKcalTargetsScopeNote,
                      style: textTheme.bodySmall,
                    ),
                    const SizedBox(height: Dimens.spacing8),
                    Semantics(
                      identifier: 'weekday-kcal-targets-pause',
                      child: SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(s.weekdayKcalTargetsPauseLabel),
                        subtitle: Text(s.weekdayKcalTargetsPauseDescription),
                        value: _paused,
                        onChanged: _saving
                            ? null
                            : (paused) => setState(() => _paused = paused),
                      ),
                    ),
                    const SizedBox(height: Dimens.spacing16),
                    for (final day in _weekdays)
                      _dayField(context, day, label: weekdayName(context, day)),
                    ..._dateSection(context),
                    if (_belowMinimumDays.isNotEmpty)
                      LowKcalWarningCard(
                        thresholdKcal: _minKcal,
                        margin: const EdgeInsets.only(bottom: Dimens.spacing16),
                      ),
                    Semantics(
                      identifier: 'weekday-kcal-targets-save',
                      child: FilledButton(
                        onPressed: _saving ? null : _save,
                        child: Text(s.buttonSaveLabel),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  List<Widget> _dateSection(BuildContext context) {
    final s = S.of(context);
    final textTheme = Theme.of(context).textTheme;
    final format = DateFormat.yMMMEd(
      Localizations.localeOf(context).toLanguageTag(),
    );
    return [
      Text(s.dateKcalTargetsLabel, style: textTheme.titleMedium),
      const SizedBox(height: Dimens.spacing8),
      Text(s.dateKcalTargetsDescription, style: textTheme.bodyMedium),
      const SizedBox(height: Dimens.spacing16),
      for (final date in _dates)
        _dateRow(context, date, label: format.format(DateTime.parse(date))),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: Semantics(
          identifier: 'date-kcal-target-add',
          child: TextButton.icon(
            onPressed: _saving ? null : _addDate,
            icon: const Icon(Icons.add_rounded),
            label: Text(s.dateKcalTargetsAddLabel),
          ),
        ),
      ),
      const SizedBox(height: Dimens.spacing16),
    ];
  }

  Widget _dateRow(BuildContext context, String date, {required String label}) =>
      Row(
        // Without a key a field would take over the state of a removed one.
        key: ValueKey(date),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: _dayField(context, date, label: label)),
          Semantics(
            identifier: 'date-kcal-target-remove-$date',
            child: IconButton(
              onPressed: _saving ? null : () => setState(() => _dropDate(date)),
              tooltip: S.of(context).settingsExtraMealsRemoveLabel(label),
              icon: const Icon(Icons.delete_outline_rounded),
            ),
          ),
        ],
      );

  /// The field of a weekday, or of a single date.
  Widget _dayField(BuildContext context, Object day, {required String label}) {
    final s = S.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Dimens.spacing16),
      child: Semantics(
        identifier: day is int
            ? 'weekday-kcal-target-$day'
            : 'date-kcal-target-$day',
        child: TextField(
          controller: _controllers[day],
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(6),
          ],
          decoration: InputDecoration(
            labelText: label,
            // Keeps the hint visible while the field is empty.
            floatingLabelBehavior: FloatingLabelBehavior.always,
            hintText: s.weekdayKcalTargetNormalGoalHint,
            suffixText: EnergyDisplay.unitLabel(context),
            errorText: _invalidDays.contains(day)
                ? s.weekdayKcalTargetRangeError(
                    _display(_minKcal).ceil().toString(),
                    _display(
                      Ranges.maxWeekdayKcalTarget.toDouble(),
                    ).floor().toString(),
                    EnergyDisplay.unitLabel(context),
                  )
                : null,
            errorMaxLines: 3,
          ),
          onChanged: (_) {
            _editedDays.add(day);
            if (_invalidDays.contains(day)) {
              setState(() {
                _invalidDays.remove(day);
                _belowMinimumDays.remove(day);
              });
            }
          },
        ),
      ),
    );
  }
}
