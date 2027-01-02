import 'package:flutter/material.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/energy_equation_entity.dart';
import 'package:opennutritracker/core/presentation/sources_screen.dart';
import 'package:opennutritracker/core/utils/bounds/validator.dart';
import 'package:opennutritracker/core/utils/calc/calorie_goal_calc.dart';
import 'package:opennutritracker/core/utils/reload_diary_and_trends.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Picks the equation the calorie goal is calculated with (#1311), with the
/// citation of each.
///
/// Saving works like the other goal settings: today's stored goal is worked
/// out again, past days keep the goal they were logged with.
class EnergyEquationDialog extends StatefulWidget {
  final EnergyEquationEntity initialEquation;
  final SettingsBloc settingsBloc;
  final ProfileBloc profileBloc;
  final HomeBloc homeBloc;

  const EnergyEquationDialog({
    super.key,
    required this.initialEquation,
    required this.settingsBloc,
    required this.profileBloc,
    required this.homeBloc,
  });

  @override
  State<EnergyEquationDialog> createState() => _EnergyEquationDialogState();
}

class _EnergyEquationDialogState extends State<EnergyEquationDialog> {
  final _log = Logger('EnergyEquationDialog');

  late EnergyEquationEntity _selected = widget.initialEquation;
  bool _saving = false;

  /// Whether a save got as far as writing the setting. If the step after it
  /// failed, the initial choice is no longer what is stored, so picking it
  /// again has to be written too.
  bool _written = false;

  /// The last save failed. Said in the dialog: the setting may already be
  /// stored while today's goal still comes from the other equation.
  bool _saveFailed = false;
  final _saveFailedKey = GlobalKey();

  /// Both equations are published for adults, so the notice from onboarding
  /// holds whichever is picked.
  bool _showAdultNotice = false;

  /// Whether the profile lacks the body data that both equations need
  /// (#1754). The choice is stored all the same, for when it is there.
  bool _missesBodyData = false;

  @override
  void initState() {
    super.initState();
    _loadUser();
  }

  Future<void> _loadUser() async {
    try {
      final user = await widget.profileBloc.getUser();
      if (!mounted) return;
      final birthday = user.birthday;
      setState(() {
        _showAdultNotice =
            birthday != null && ValueValidator.isUnderAdultAge(birthday);
        _missesBodyData = !CalorieGoalCalc.canCalculateGoal(user);
      });
    } catch (error, stackTrace) {
      // Only the notice depends on the profile; the choice works without it.
      _log.warning('Could not read the profile', error, stackTrace);
    }
  }

  Future<void> _save() async {
    if (_selected == widget.initialEquation && !_written) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _saving = true;
      _saveFailed = false;
    });
    try {
      await widget.settingsBloc.setEnergyEquation(_selected);
      _written = true;
      widget.settingsBloc.add(LoadSettingsEvent());
      widget.homeBloc.add(const LoadItemsEvent());
      await widget.settingsBloc.updateTrackedDay(
        await widget.settingsBloc.getCurrentLogicalDay(),
      );
      reloadDiaryAndTrends();
      // Cancel or Back during the save has closed the dialog already, and it
      // stays mounted while it fades out: another pop would close Settings.
      if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;
      Navigator.of(context).pop();
    } catch (error, stackTrace) {
      // Stay open, so the choice is not taken for saved and can be retried.
      _log.severe('Could not save the energy equation', error, stackTrace);
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveFailed = true;
      });
      // The citations make the dialog scroll, so bring the message into view.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final message = _saveFailedKey.currentContext;
        if (message != null) Scrollable.ensureVisible(message);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final textTheme = Theme.of(context).textTheme;
    return AlertDialog(
      title: Text(s.calculationsTDEELabel),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_missesBodyData)
              Semantics(
                identifier: 'energy-equation-needs-body-data',
                child: Text(
                  s.kcalGoalNeedsBodyDataLabel(s.youLabel),
                  style: textTheme.bodyMedium,
                ),
              )
            else
              Text(s.energyEquationDialogIntro, style: textTheme.bodyMedium),
            const SizedBox(height: 8),
            for (final equation in EnergyEquationEntity.values)
              Semantics(
                identifier: 'energy-equation-${equation.identifier}',
                // Per-tile groupValue/onChanged, not a RadioGroup, for the
                // reason given in [CaloriesProfileInfoDialog].
                // ignore: deprecated_member_use
                child: RadioListTile<EnergyEquationEntity>(
                  value: equation,
                  // ignore: deprecated_member_use
                  groupValue: _selected,
                  // ignore: deprecated_member_use
                  onChanged: _saving
                      ? null
                      : (value) {
                          if (value != null) setState(() => _selected = value);
                        },
                  contentPadding: EdgeInsets.zero,
                  title: Text(equation.getName(context)),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(equation.getDescription(context)),
                      for (final citation in equation.citations)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            citation,
                            style: textTheme.bodySmall?.copyWith(
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            if (_showAdultNotice) ...[
              const SizedBox(height: 8),
              Text(s.onboardingAdultEquationNotice, style: textTheme.bodySmall),
            ],
            Semantics(
              identifier: 'energy-equation-sources',
              child: TextButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const SourcesScreen(),
                  ),
                ),
                icon: const Icon(Icons.menu_book_rounded, size: 18),
                label: Text(s.settingsSourcesLabel),
              ),
            ),
            if (_saveFailed)
              Semantics(
                key: _saveFailedKey,
                liveRegion: true,
                child: Text(
                  s.energyEquationSaveFailedLabel,
                  style: textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.error,
                  ),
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
        Semantics(
          identifier: 'energy-equation-save',
          child: TextButton(
            onPressed: _saving ? null : _save,
            child: Text(s.dialogOKLabel),
          ),
        ),
      ],
    );
  }
}
