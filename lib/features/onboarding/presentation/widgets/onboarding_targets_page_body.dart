import 'package:flutter/material.dart';
import 'package:opennutritracker/core/presentation/widgets/low_kcal_warning_card.dart';
import 'package:opennutritracker/core/utils/bounds/ranges_const.dart';
import 'package:opennutritracker/core/utils/calc/calorie_goal_calc.dart';
import 'package:opennutritracker/core/utils/calc/macro_calc.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/goal_input_parser.dart';
import 'package:opennutritracker/core/utils/number_with_unit_formatter.dart';
import 'package:opennutritracker/features/onboarding/domain/entity/onboarding_targets_entity.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

/// What the fields of [OnboardingTargetsPageBody] hold, as typed.
typedef OnboardingTargetsInput = ({
  String kcal,
  String carbs,
  String protein,
  String fat,
});

/// Asks for the daily calories and, optionally, the macros of someone who
/// knows them already (#1754). Nothing about their body is asked, and nothing
/// is assumed about it.
class OnboardingTargetsPageBody extends StatefulWidget {
  /// Called with null while the targets can't be used as they are.
  final ValueChanged<OnboardingTargetsEntity?> setPageContent;

  /// Called with every change, also while the targets can't be used yet.
  final ValueChanged<OnboardingTargetsInput>? onInputChanged;

  final OnboardingTargetsEntity? initialTargets;

  /// What was typed on an earlier visit, which may not amount to targets.
  final OnboardingTargetsInput? initialInput;

  /// Ticks when the blocked button is tapped, to point at what is missing.
  final Listenable? showErrorsSignal;

  const OnboardingTargetsPageBody({
    super.key,
    required this.setPageContent,
    this.onInputChanged,
    this.initialTargets,
    this.initialInput,
    this.showErrorsSignal,
  });

  @override
  State<OnboardingTargetsPageBody> createState() =>
      _OnboardingTargetsPageBodyState();
}

class _OnboardingTargetsPageBodyState extends State<OnboardingTargetsPageBody> {
  final _kcalController = TextEditingController();
  final _carbsController = TextEditingController();
  final _proteinController = TextEditingController();
  final _fatController = TextEditingController();
  final _kcalFocusNode = FocusNode();
  final _macrosFocusNode = FocusNode(skipTraversal: true);

  /// The goal in kcal, null while the field holds none in range. Kept apart
  /// from the text, which is rounded in kJ and Wh.
  double? _kcal;
  bool _showErrors = false;
  late final EnergyUnit _energyUnit;

  List<TextEditingController> get _macroControllers => [
    _carbsController,
    _proteinController,
    _fatController,
  ];

  @override
  void initState() {
    super.initState();
    _energyUnit = context.read<EnergyUnitProvider>().energyUnit;
    final targets = widget.initialTargets;
    if (targets != null) {
      _kcal = targets.kcal;
      _kcalController.text = _shownEnergy(targets.kcal);
      final macros = targets.macros;
      if (macros != null) {
        _carbsController.text = macros.carbs.round().toString();
        _proteinController.text = macros.protein.round().toString();
        _fatController.text = macros.fat.round().toString();
      }
    }
    final input = widget.initialInput;
    if (input != null) {
      _kcalController.text = input.kcal;
      _carbsController.text = input.carbs;
      _proteinController.text = input.protein;
      _fatController.text = input.fat;
      _kcal ??= _parseKcal(input.kcal);
    }
    _kcalFocusNode.addListener(_rebuild);
    _macrosFocusNode.addListener(_rebuild);
    widget.showErrorsSignal?.addListener(_revealErrors);
  }

  @override
  void didUpdateWidget(OnboardingTargetsPageBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.showErrorsSignal != widget.showErrorsSignal) {
      oldWidget.showErrorsSignal?.removeListener(_revealErrors);
      widget.showErrorsSignal?.addListener(_revealErrors);
    }
  }

  @override
  void dispose() {
    widget.showErrorsSignal?.removeListener(_revealErrors);
    _kcalFocusNode.dispose();
    _macrosFocusNode.dispose();
    _kcalController.dispose();
    for (final controller in _macroControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  void _rebuild() => setState(() {});

  void _revealErrors() => setState(() => _showErrors = true);

  String _shownEnergy(double kcal) =>
      _energyUnit.fromKcal(kcal).round().toString();

  bool get _macrosEmpty =>
      _macroControllers.every((controller) => controller.text.isEmpty);

  /// The three macro goals, or null unless all of them can be used.
  MacroGrams? get _macros => MacroGramGoals.effective(
    inGrams: true,
    carbs: parseGramGoalInput(_carbsController.text),
    protein: parseGramGoalInput(_proteinController.text),
    fat: parseGramGoalInput(_fatController.text),
  );

  double? _parseKcal(String text) {
    final parsed = parseEnergyGoalInput(text);
    if (parsed == null) return null;
    // The error names the limits rounded, and 581 Wh is just under 500 kcal.
    for (final limit in [
      Ranges.minFixedDailyKcalGoal,
      Ranges.maxFixedDailyKcalGoal,
    ]) {
      if (parsed == _energyUnit.fromKcal(limit).round()) return limit;
    }
    return CalorieGoalCalc.validFixedKcalGoal(_energyUnit.toKcal(parsed));
  }

  void _onKcalChanged(String text) {
    _kcal = _parseKcal(text);
    _onChanged();
  }

  void _onChanged() {
    setState(() {});
    widget.onInputChanged?.call((
      kcal: _kcalController.text,
      carbs: _carbsController.text,
      protein: _proteinController.text,
      fat: _fatController.text,
    ));
    final kcal = _kcal;
    final macros = _macros;
    widget.setPageContent(
      kcal == null || (macros == null && !_macrosEmpty)
          ? null
          : OnboardingTargetsEntity(kcal: kcal, macros: macros),
    );
  }

  /// Why the macros can't be used as they are. Quiet while they are being
  /// typed: they come one after another.
  String? _macrosError(S s) {
    if (_macrosEmpty || _macros != null) return null;
    if (!_showErrors && _macrosFocusNode.hasFocus) return null;
    final zeros = _macroControllers.every(
      (controller) => parseGramGoalInput(controller.text) == 0,
    );
    return zeros
        ? s.macroGoalGramsAllZero
        : s.onboardingTargetsMacrosError(MacroGramGoals.maxGrams.round());
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final energyUnit = _energyUnit.label(s);
    final kcal = _kcal;
    final macros = _macros;
    final macrosError = _macrosError(s);
    final showKcalError =
        kcal == null &&
        (_showErrors ||
            (_kcalController.text.isNotEmpty && !_kcalFocusNode.hasFocus));
    final floor = CalorieGoalCalc.recommendedDailyKcalFloor(gender: null);

    return SizedBox(
      width: double.infinity,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(s.onboardingTargetsTitle, style: theme.textTheme.headlineSmall),
          Text(
            s.onboardingTargetsSubtitle(s.youLabel),
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 16.0),
          Semantics(
            identifier: 'onboarding-targets-kcal',
            child: TextField(
              controller: _kcalController,
              focusNode: _kcalFocusNode,
              keyboardType: TextInputType.number,
              inputFormatters: [
                NumberWithUnitFormatter([energyUnit, _energyUnit.name]),
              ],
              decoration:
                  _decoration(
                    label: switch (_energyUnit) {
                      EnergyUnit.kcal => s.settingsKcalGoalLabel,
                      EnergyUnit.kJ => s.settingsKjGoalLabel,
                      EnergyUnit.wh => s.settingsWhGoalLabel,
                    },
                    unit: energyUnit,
                  ).copyWith(
                    errorText: showKcalError
                        ? s.onboardingTargetsKcalError(
                            _shownEnergy(Ranges.minFixedDailyKcalGoal),
                            _shownEnergy(Ranges.maxFixedDailyKcalGoal),
                            energyUnit,
                          )
                        : null,
                    errorMaxLines: 3,
                  ),
              onChanged: _onKcalChanged,
            ),
          ),
          if (kcal != null &&
              CalorieGoalCalc.isBelowRecommendedDailyKcalFloor(
                goalKcal: kcal,
                gender: null,
              ))
            LowKcalWarningCard(
              thresholdKcal: floor,
              margin: const EdgeInsets.only(top: 12),
            ),
          const SizedBox(height: 32.0),
          Text(s.settingsMacroSplitLabel, style: theme.textTheme.headlineSmall),
          Text(
            s.onboardingTargetsMacrosHint,
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 16.0),
          Focus(
            focusNode: _macrosFocusNode,
            canRequestFocus: false,
            child: Column(
              children: [
                _gramField(_carbsController, s.carbsLabel, 'carbs'),
                const SizedBox(height: 12.0),
                _gramField(_proteinController, s.proteinLabel, 'protein'),
                const SizedBox(height: 12.0),
                _gramField(_fatController, s.fatLabel, 'fat'),
              ],
            ),
          ),
          if (macrosError != null)
            Padding(
              padding: const EdgeInsets.only(top: 12.0),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  macrosError,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
            ),
          if (kcal != null && macros != null)
            Padding(
              padding: const EdgeInsets.only(top: 12.0),
              child: Text(
                s.macroGoalGramsEnergySum(
                  _shownEnergy(MacroGramGoals.kcalOf(macros)),
                  _shownEnergy(kcal),
                  energyUnit,
                ),
                style: theme.textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );
  }

  InputDecoration _decoration({required String label, required String unit}) =>
      InputDecoration(
        labelText: label,
        suffixText: unit,
        filled: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      );

  Widget _gramField(
    TextEditingController controller,
    String label,
    String identifier,
  ) {
    final s = S.of(context);
    return Semantics(
      identifier: 'onboarding-targets-$identifier',
      child: TextField(
        controller: controller,
        keyboardType: TextInputType.number,
        inputFormatters: [
          NumberWithUnitFormatter([s.gramUnit, 'g']),
        ],
        decoration: _decoration(label: label, unit: s.gramUnit),
        onChanged: (_) => _onChanged(),
      ),
    );
  }
}
