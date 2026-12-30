import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/kcal_schedule_entity.dart';
import 'package:opennutritracker/core/presentation/widgets/low_kcal_warning_card.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/bounds/ranges_const.dart';
import 'package:opennutritracker/core/utils/calc/calorie_goal_calc.dart';
import 'package:opennutritracker/core/utils/calc/unit_calc.dart';
import 'package:opennutritracker/core/utils/energy_display.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/reload_diary_and_trends.dart';
import 'package:opennutritracker/core/utils/weekday_name.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

/// Calorie targets of chosen weekdays (#749).
///
/// One field per weekday; an empty one means the normal goal, so an empty
/// screen is no schedule. A target below the recommended daily minimum is
/// not accepted, and trying one shows the low-calorie warning. A switch
/// pauses the targets without clearing them. Everything is stored with Save.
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

  final _controllers = {
    for (var day = DateTime.monday; day <= DateTime.sunday; day++)
      day: TextEditingController(),
  };

  /// What the untouched fields stand for. Their text can be a rounded kJ
  /// figure, so it is never read back (#1371).
  Map<int, int> _targets = {};
  bool _paused = false;
  final _editedDays = <int>{};
  final _invalidDays = <int>{};

  double _minKcal = Ranges.minRecommendedDailyKcalFemale;
  final _belowMinimumDays = <int>{};
  bool _loaded = false;
  bool _saving = false;

  bool get _usesKj =>
      Provider.of<EnergyUnitProvider>(context, listen: false).usesKilojoules;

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
    super.dispose();
  }

  Future<void> _load() async {
    final stored = await widget.settingsBloc.getKcalSchedule();
    final user = await widget.profileBloc.getUser();
    if (!mounted) return;
    setState(() {
      _minKcal = CalorieGoalCalc.recommendedDailyKcalFloor(
        gender: user.gender,
        caloriesProfile: user.caloriesProfile,
      );
      // The figures in effect: a stored target can lie below the minimum
      // after a profile change or a restore.
      _paused = stored.paused;
      _targets = stored.weekdayTargets.map(
        (day, kcal) => MapEntry(
          day,
          CalorieGoalCalc.effectiveScheduledKcalTarget(
            kcal,
            gender: user.gender,
            caloriesProfile: user.caloriesProfile,
          ).round(),
        ),
      );
      for (final MapEntry(key: day, value: kcal) in _targets.entries) {
        _controllers[day]!.text = _display(kcal.toDouble()).round().toString();
      }
      _loaded = true;
    });
  }

  double _display(double kcal) => _usesKj ? UnitCalc.kcalToKj(kcal) : kcal;

  void _clearAll() {
    setState(() {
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

  /// The targets as entered, or null when a field cannot be accepted; the
  /// fields concerned are then marked.
  Map<int, int>? _readTargets() {
    final targets = <int, int>{};
    final invalid = <int>{};
    final belowMinimum = <int>{};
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
          : (_usesKj ? UnitCalc.kjToKcal(entered) : entered).round();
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
    return invalid.isEmpty ? targets : null;
  }

  Future<void> _save() async {
    final targets = _readTargets();
    if (targets == null) return;
    setState(() => _saving = true);
    try {
      await widget.settingsBloc.setKcalSchedule(
        KcalScheduleEntity(weekdayTargets: targets, paused: _paused),
      );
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
                    for (final day in _controllers.keys)
                      _dayField(context, day),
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

  Widget _dayField(BuildContext context, int day) {
    final s = S.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Dimens.spacing16),
      child: Semantics(
        identifier: 'weekday-kcal-target-$day',
        child: TextField(
          controller: _controllers[day],
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(6),
          ],
          decoration: InputDecoration(
            labelText: weekdayName(context, day),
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
