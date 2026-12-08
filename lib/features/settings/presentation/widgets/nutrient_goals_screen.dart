import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/presentation/adaptive/fold_split.dart';
import 'package:opennutritracker/core/presentation/widgets/adaptive_app_bar.dart';
import 'package:opennutritracker/core/utils/custom_text_input_formatter.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/calendar_day_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/bloc/diary_bloc.dart';
import 'package:opennutritracker/features/diary/presentation/widgets/daily_nutrient_panel.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:opennutritracker/features/settings/presentation/bloc/settings_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// #173 + follow-up: full screen rather than a dialog because the ten
/// nutrient sliders are tall enough to need real scroll room on a
/// phone. Each row is a label + direct text input + description +
/// slider, persisted to today's TrackedDayDBO row so the diary panel
/// can read it back as a reference value.
///
/// Iron and magnesium open at gender-aware defaults — 8 / 18 / 14 mg
/// and 400 / 310 / 355 mg for male / female / non-binary — matching
/// the panel's own reference choices so the dialog and panel agree.
class NutrientGoalsScreen extends StatefulWidget {
  final SettingsBloc settingsBloc;
  final ProfileBloc profileBloc;
  final DiaryBloc diaryBloc;
  final CalendarDayBloc calendarDayBloc;
  final HomeBloc homeBloc;

  const NutrientGoalsScreen({
    super.key,
    required this.settingsBloc,
    required this.profileBloc,
    required this.diaryBloc,
    required this.calendarDayBloc,
    required this.homeBloc,
  });

  @override
  State<NutrientGoalsScreen> createState() => _NutrientGoalsScreenState();
}

class _NutrientGoalsScreenState extends State<NutrientGoalsScreen> {
  static const double _fibreMin = 0;
  static const double _fibreMax = 80;
  static const int _fibreDivisions = 80;
  static const double _satFatMin = 0;
  static const double _satFatMax = 60;
  static const int _satFatDivisions = 60;
  static const double _sugarsMin = 0;
  static const double _sugarsMax = 150;
  static const int _sugarsDivisions = 150;
  static const double _sodiumMin = 0;
  static const double _sodiumMax = 3000;
  static const int _sodiumDivisions = 60;
  static const double _calciumMin = 0;
  static const double _calciumMax = 1500;
  static const int _calciumDivisions = 60;
  static const double _ironMin = 0;
  static const double _ironMax = 30;
  static const int _ironDivisions = 60;
  static const double _potassiumMin = 0;
  static const double _potassiumMax = 5000;
  static const int _potassiumDivisions = 100;
  static const double _magnesiumMin = 0;
  static const double _magnesiumMax = 600;
  static const int _magnesiumDivisions = 60;
  static const double _vitaminDMin = 0;
  static const double _vitaminDMax = 50;
  static const int _vitaminDDivisions = 100;
  static const double _vitaminB12Min = 0;
  static const double _vitaminB12Max = 10;
  static const int _vitaminB12Divisions = 100;

  double? _fibre;
  double? _satFat;
  double? _sugars;
  double? _sodium;
  double? _calcium;
  double? _iron;
  double? _potassium;
  double? _magnesium;
  double? _vitaminD;
  double? _vitaminB12;
  UserEntity? _user;
  bool _loaded = false;

  late final TextEditingController _fibreController;
  late final TextEditingController _satFatController;
  late final TextEditingController _sugarsController;
  late final TextEditingController _sodiumController;
  late final TextEditingController _calciumController;
  late final TextEditingController _ironController;
  late final TextEditingController _potassiumController;
  late final TextEditingController _magnesiumController;
  late final TextEditingController _vitaminDController;
  late final TextEditingController _vitaminB12Controller;

  /// Fields the user has typed into since they were last filled in. Only
  /// these are applied: an untouched field shows a rounded value, or a
  /// static default for a null goal, and re-parsing it would overwrite
  /// the goal (#1371).
  final Set<TextEditingController> _editedControllers = {};

  @override
  void initState() {
    super.initState();
    _fibreController = TextEditingController();
    _satFatController = TextEditingController();
    _sugarsController = TextEditingController();
    _sodiumController = TextEditingController();
    _calciumController = TextEditingController();
    _ironController = TextEditingController();
    _potassiumController = TextEditingController();
    _magnesiumController = TextEditingController();
    _vitaminDController = TextEditingController();
    _vitaminB12Controller = TextEditingController();
    _load();
  }

  @override
  void dispose() {
    _fibreController.dispose();
    _satFatController.dispose();
    _sugarsController.dispose();
    _sodiumController.dispose();
    _calciumController.dispose();
    _ironController.dispose();
    _potassiumController.dispose();
    _magnesiumController.dispose();
    _vitaminDController.dispose();
    _vitaminB12Controller.dispose();
    super.dispose();
  }

  /// The fibre reference the Diary panel uses when no goal is set: the
  /// IOM value for the user's age and gender, 30 g without a profile.
  double _fibreDefaultForUser() => DailyNutrientPanel.defaultReferenceFor(
        NutrientPanelKeys.fiber,
        _user,
        DailyNutrientPanel.defaultFibreRefG,
      );

  /// Iron RDA splits female 18 / male 8 (mg). 14 mg is the
  /// gender-neutral midpoint we pick for non-binary / unknown,
  /// matching the panel's existing fallback.
  double _ironDefaultForGender() {
    switch (_user?.gender) {
      case UserGenderEntity.female:
        return 18.0;
      case UserGenderEntity.male:
        return 8.0;
      case UserGenderEntity.nonBinary:
      case null:
        return 14.0;
    }
  }

  /// Magnesium DRI: 400 mg adult male, 310 mg adult female; 355 mg
  /// for non-binary / unknown so neither extreme is misled.
  double _magnesiumDefaultForGender() {
    switch (_user?.gender) {
      case UserGenderEntity.female:
        return 310.0;
      case UserGenderEntity.male:
        return 400.0;
      case UserGenderEntity.nonBinary:
      case null:
        return 355.0;
    }
  }

  /// Shows a whole number when the value is one, otherwise one decimal.
  ///
  /// Keeps a user-typed fraction intact (`12.5` reopens as `12.5`, #1444),
  /// avoids a cosmetic `.0` on round defaults, and never disagrees with
  /// the slider on a reference that is itself fractional, such as the
  /// averaged non-binary fibre reference (31.5 g / 25.5 g).
  static String _formatGoal(double value) =>
      value == value.roundToDouble()
          ? value.round().toString()
          : value.toStringAsFixed(1);

  Future<void> _load() async {
    final user = await widget.profileBloc.getUser();
    final today = await widget.settingsBloc.getTodayTrackedDay(
      await widget.settingsBloc.getCurrentLogicalDay(),
    );
    if (!mounted) return;
    setState(() {
      _user = user;
      _fibre = today?.fibreGoal;
      _satFat = today?.satFatGoal;
      _sugars = today?.sugarsGoal;
      _sodium = today?.sodiumGoal;
      _calcium = today?.calciumGoal;
      _iron = today?.ironGoal;
      _potassium = today?.potassiumGoal;
      _magnesium = today?.magnesiumGoal;
      _vitaminD = today?.vitaminDGoal;
      _vitaminB12 = today?.vitaminB12Goal;
      _loaded = true;
    });
    _syncControllers();
  }

  void _syncControllers() {
    _editedControllers.clear();
    _fibreController.text =
        _formatGoal(_fibre ?? _fibreDefaultForUser());
    _satFatController.text =
        (_satFat ?? DailyNutrientPanel.defaultSaturatedFatRefG)
            .round()
            .toString();
    _sugarsController.text =
        (_sugars ?? DailyNutrientPanel.defaultSugarRefG).round().toString();
    _sodiumController.text =
        (_sodium ?? DailyNutrientPanel.defaultSodiumRefMg).round().toString();
    _calciumController.text =
        (_calcium ?? DailyNutrientPanel.defaultCalciumRefMg)
            .round()
            .toString();
    _ironController.text =
        _formatGoal(_iron ?? _ironDefaultForGender());
    _potassiumController.text =
        (_potassium ?? DailyNutrientPanel.defaultPotassiumRefMg)
            .round()
            .toString();
    _magnesiumController.text =
        _formatGoal(_magnesium ?? _magnesiumDefaultForGender());
    _vitaminDController.text =
        _formatGoal(_vitaminD ?? DailyNutrientPanel.defaultVitaminDRefUg);
    _vitaminB12Controller.text = _formatGoal(
      _vitaminB12 ?? DailyNutrientPanel.defaultVitaminB12RefUg,
    );
  }

  void _resetAll() {
    setState(() {
      _fibre = null;
      _satFat = null;
      _sugars = null;
      _sodium = null;
      _calcium = null;
      _iron = null;
      _potassium = null;
      _magnesium = null;
      _vitaminD = null;
      _vitaminB12 = null;
    });
    _syncControllers();
  }

  /// Applies whatever is still sitting in each edited text field before
  /// saving. Without this, typing a value and tapping Save (without
  /// pressing the keyboard's Done key first) silently dropped the
  /// typed value. Same fix as the macro split dialog (#525).
  void _applyPendingTextInputs() {
    _applyText(_fibreController, _fibreMin, _fibreMax, (v) => _fibre = v);
    _applyText(_satFatController, _satFatMin, _satFatMax, (v) => _satFat = v);
    _applyText(_sugarsController, _sugarsMin, _sugarsMax, (v) => _sugars = v);
    _applyText(_sodiumController, _sodiumMin, _sodiumMax, (v) => _sodium = v);
    _applyText(
        _calciumController, _calciumMin, _calciumMax, (v) => _calcium = v);
    _applyText(_ironController, _ironMin, _ironMax, (v) => _iron = v,
        decimalStep: true);
    _applyText(_potassiumController, _potassiumMin, _potassiumMax,
        (v) => _potassium = v);
    _applyText(_magnesiumController, _magnesiumMin, _magnesiumMax,
        (v) => _magnesium = v);
    _applyText(_vitaminDController, _vitaminDMin, _vitaminDMax,
        (v) => _vitaminD = v,
        decimalStep: true);
    _applyText(_vitaminB12Controller, _vitaminB12Min, _vitaminB12Max,
        (v) => _vitaminB12 = v,
        decimalStep: true);
  }

  Future<void> _save() async {
    _applyPendingTextInputs();
    // Make sure today's tracked-day row exists before we write per-
    // nutrient values onto it. updateTrackedDay creates the row from
    // current macro goals if missing, or refreshes the macro columns
    // on the existing one. Both go to the logical day, resolved once
    // (#1360).
    final day = await widget.settingsBloc.getCurrentLogicalDay();
    await widget.settingsBloc.updateTrackedDay(day);
    await widget.settingsBloc.setTodayNutrientGoals(
      day,
      fibreGoal: _fibre,
      satFatGoal: _satFat,
      sugarsGoal: _sugars,
      sodiumGoal: _sodium,
      calciumGoal: _calcium,
      ironGoal: _iron,
      potassiumGoal: _potassium,
      magnesiumGoal: _magnesium,
      vitaminDGoal: _vitaminD,
      vitaminB12Goal: _vitaminB12,
      // This screen always holds a complete snapshot of every field
      // (loaded from disk, then patched by edits/Reset), never a
      // partial delta — so every value here, including a null left
      // by Reset, should be written as-is. See the data-source doc
      // comment on updateDayNutrientGoals for why this needs to
      // bypass the default null-means-untouched contract (#1349).
      clearAll: true,
    );
    widget.settingsBloc.add(LoadSettingsEvent());
    widget.homeBloc.add(const LoadItemsEvent());
    widget.diaryBloc.add(const LoadDiaryYearEvent());
    widget.calendarDayBloc.add(RefreshCalendarDayEvent());
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final reset = Semantics(
      identifier: 'nutrient-goals-reset',
      child: TextButton(
        onPressed: _loaded ? _resetAll : null,
        child: Text(s.buttonResetLabel),
      ),
    );
    final save = Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 16, 0),
      child: Semantics(
        identifier: 'nutrient-goals-save',
        child: FilledButton(
          onPressed: _loaded ? _save : null,
          child: Text(s.buttonSaveLabel),
        ),
      ),
    );
    final resetSymbol = Semantics(
      identifier: 'nutrient-goals-reset',
      child: IconButton(
        icon: const Icon(Icons.restart_alt_rounded),
        tooltip: s.buttonResetLabel,
        onPressed: _loaded ? _resetAll : null,
      ),
    );
    final saveSymbol = Semantics(
      identifier: 'nutrient-goals-save',
      child: IconButton(
        icon: const Icon(Icons.check_rounded),
        tooltip: s.buttonSaveLabel,
        onPressed: _loaded ? _save : null,
      ),
    );
    return Scaffold(
      appBar: AdaptiveAppBar(
        // Grow the bar with the text scale so the title can wrap to two lines
        // beside the actions rather than clipping at large font sizes.
        toolbarHeight: MediaQuery.textScalerOf(context).scale(kToolbarHeight),
        title: Text(
          s.settingsNutrientGoalsLabel,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        // In iPhone Duo's strip, Save comes first under Back.
        actions: [
          StripAction(stripChild: resetSymbol, child: reset),
          StripAction(prominent: true, stripChild: saveSymbol, child: save),
        ],
      ),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          // Open like a book on iPhone Duo: the hint and the first five
          // goals on the leading side of the fold, the other five on the
          // trailing side.
          : FoldSplit(
              // The list draws under the navigation bar (edge-to-edge), so
              // its end clears the bar for the last field to be reachable.
              padding: EdgeInsets.fromLTRB(
                16,
                16,
                16,
                16 + MediaQuery.paddingOf(context).bottom,
              ),
              leading: [
                Text(
                  s.settingsNutrientGoalsHint,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                _NutrientRow(
                  label: s.settingsFibreGoalLabel,
                  description: s.settingsFibreGoalDescription,
                  value: _fibre ?? _fibreDefaultForUser(),
                  min: _fibreMin,
                  max: _fibreMax,
                  divisions: _fibreDivisions,
                  onTextEdited: _editedControllers.add,
                  controller: _fibreController,
                  identifier: 'nutrient-fibre-slider',
                  // Whole steps, but the non-binary default is fractional.
                  decimalInput: true,
                  onSliderChanged: (v) => setState(() => _fibre = v),
                  onTextSubmitted: () => _applyText(
                      _fibreController, _fibreMin, _fibreMax, (v) => _fibre = v),
                ),
                _NutrientRow(
                  label: s.settingsSaturatedFatGoalLabel,
                  description: s.settingsSaturatedFatGoalDescription,
                  value:
                      _satFat ?? DailyNutrientPanel.defaultSaturatedFatRefG,
                  min: _satFatMin,
                  max: _satFatMax,
                  divisions: _satFatDivisions,
                  onTextEdited: _editedControllers.add,
                  controller: _satFatController,
                  identifier: 'nutrient-sat-fat-slider',
                  onSliderChanged: (v) => setState(() => _satFat = v),
                  onTextSubmitted: () => _applyText(_satFatController,
                      _satFatMin, _satFatMax, (v) => _satFat = v),
                ),
                _NutrientRow(
                  label: s.settingsSugarsGoalLabel,
                  description: s.settingsSugarsGoalDescription,
                  value: _sugars ?? DailyNutrientPanel.defaultSugarRefG,
                  min: _sugarsMin,
                  max: _sugarsMax,
                  divisions: _sugarsDivisions,
                  onTextEdited: _editedControllers.add,
                  controller: _sugarsController,
                  identifier: 'nutrient-sugars-slider',
                  onSliderChanged: (v) => setState(() => _sugars = v),
                  onTextSubmitted: () => _applyText(_sugarsController,
                      _sugarsMin, _sugarsMax, (v) => _sugars = v),
                ),
                _NutrientRow(
                  label: s.settingsSodiumGoalLabel,
                  description: s.settingsSodiumGoalDescription,
                  value: _sodium ?? DailyNutrientPanel.defaultSodiumRefMg,
                  min: _sodiumMin,
                  max: _sodiumMax,
                  divisions: _sodiumDivisions,
                  onTextEdited: _editedControllers.add,
                  controller: _sodiumController,
                  unit: 'mg',
                  identifier: 'nutrient-sodium-slider',
                  onSliderChanged: (v) => setState(() => _sodium = v),
                  onTextSubmitted: () => _applyText(_sodiumController,
                      _sodiumMin, _sodiumMax, (v) => _sodium = v),
                ),
                _NutrientRow(
                  label: s.settingsCalciumGoalLabel,
                  description: s.settingsCalciumGoalDescription,
                  value: _calcium ?? DailyNutrientPanel.defaultCalciumRefMg,
                  min: _calciumMin,
                  max: _calciumMax,
                  divisions: _calciumDivisions,
                  onTextEdited: _editedControllers.add,
                  controller: _calciumController,
                  unit: 'mg',
                  identifier: 'nutrient-calcium-slider',
                  onSliderChanged: (v) => setState(() => _calcium = v),
                  onTextSubmitted: () => _applyText(_calciumController,
                      _calciumMin, _calciumMax, (v) => _calcium = v),
                ),
              ],
              trailing: [
                _NutrientRow(
                  label: s.settingsIronGoalLabel,
                  description: s.settingsIronGoalDescription,
                  value: _iron ?? _ironDefaultForGender(),
                  min: _ironMin,
                  max: _ironMax,
                  divisions: _ironDivisions,
                  onTextEdited: _editedControllers.add,
                  controller: _ironController,
                  unit: 'mg',
                  decimalStep: true,
                  identifier: 'nutrient-iron-slider',
                  onSliderChanged: (v) => setState(() => _iron = v),
                  onTextSubmitted: () => _applyText(
                    _ironController,
                    _ironMin,
                    _ironMax,
                    (v) => _iron = v,
                    decimalStep: true,
                  ),
                ),
                _NutrientRow(
                  label: s.settingsPotassiumGoalLabel,
                  description: s.settingsPotassiumGoalDescription,
                  value:
                      _potassium ?? DailyNutrientPanel.defaultPotassiumRefMg,
                  min: _potassiumMin,
                  max: _potassiumMax,
                  divisions: _potassiumDivisions,
                  onTextEdited: _editedControllers.add,
                  controller: _potassiumController,
                  unit: 'mg',
                  identifier: 'nutrient-potassium-slider',
                  onSliderChanged: (v) => setState(() => _potassium = v),
                  onTextSubmitted: () => _applyText(_potassiumController,
                      _potassiumMin, _potassiumMax, (v) => _potassium = v),
                ),
                _NutrientRow(
                  label: s.settingsMagnesiumGoalLabel,
                  description: s.settingsMagnesiumGoalDescription,
                  value: _magnesium ?? _magnesiumDefaultForGender(),
                  min: _magnesiumMin,
                  max: _magnesiumMax,
                  divisions: _magnesiumDivisions,
                  onTextEdited: _editedControllers.add,
                  controller: _magnesiumController,
                  unit: 'mg',
                  identifier: 'nutrient-magnesium-slider',
                  onSliderChanged: (v) => setState(() => _magnesium = v),
                  onTextSubmitted: () => _applyText(_magnesiumController,
                      _magnesiumMin, _magnesiumMax, (v) => _magnesium = v),
                ),
                _NutrientRow(
                  label: s.settingsVitaminDGoalLabel,
                  description: s.settingsVitaminDGoalDescription,
                  value: _vitaminD ?? DailyNutrientPanel.defaultVitaminDRefUg,
                  min: _vitaminDMin,
                  max: _vitaminDMax,
                  divisions: _vitaminDDivisions,
                  onTextEdited: _editedControllers.add,
                  controller: _vitaminDController,
                  unit: 'µg',
                  decimalStep: true,
                  identifier: 'nutrient-vitamin-d-slider',
                  onSliderChanged: (v) => setState(() => _vitaminD = v),
                  onTextSubmitted: () => _applyText(
                    _vitaminDController,
                    _vitaminDMin,
                    _vitaminDMax,
                    (v) => _vitaminD = v,
                    decimalStep: true,
                  ),
                ),
                _NutrientRow(
                  label: s.settingsVitaminB12GoalLabel,
                  description: s.settingsVitaminB12GoalDescription,
                  value:
                      _vitaminB12 ?? DailyNutrientPanel.defaultVitaminB12RefUg,
                  min: _vitaminB12Min,
                  max: _vitaminB12Max,
                  divisions: _vitaminB12Divisions,
                  onTextEdited: _editedControllers.add,
                  controller: _vitaminB12Controller,
                  unit: 'µg',
                  decimalStep: true,
                  identifier: 'nutrient-vitamin-b12-slider',
                  onSliderChanged: (v) => setState(() => _vitaminB12 = v),
                  onTextSubmitted: () => _applyText(
                    _vitaminB12Controller,
                    _vitaminB12Min,
                    _vitaminB12Max,
                    (v) => _vitaminB12 = v,
                    decimalStep: true,
                  ),
                ),
                const SizedBox(height: 32),
              ],
            ),
    );
  }

  /// Direct text-input clamp: malformed parses ignore the input and
  /// leave the slider where it was; valid ones snap into the row's
  /// declared min/max range. A field the user has not edited is left
  /// alone, so its goal keeps its stored value, null included.
  void _applyText(
    TextEditingController controller,
    double min,
    double max,
    void Function(double) setter, {
    bool decimalStep = false,
  }) {
    if (!_editedControllers.remove(controller)) return;
    final parsed = double.tryParse(controller.text);
    if (parsed == null) return;
    final clamped = parsed.clamp(min, max).toDouble();
    final text =
        decimalStep ? clamped.toStringAsFixed(1) : _formatGoal(clamped);
    // Keep the goal at what the field shows, so 31.52 is held as 31.5.
    // This now runs once per edit, so no second pass re-parses the text.
    setState(() => setter(double.parse(text)));
    controller.text = text;
  }
}

class _NutrientRow extends StatelessWidget {
  final String label;
  final String description;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final TextEditingController controller;
  final String identifier;
  final String unit;
  final bool decimalStep;

  /// Accept a decimal point in the field on a whole-step row.
  final bool decimalInput;
  final ValueChanged<double> onSliderChanged;
  final VoidCallback onTextSubmitted;
  final ValueChanged<TextEditingController> onTextEdited;

  const _NutrientRow({
    required this.label,
    required this.description,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.controller,
    required this.identifier,
    required this.onSliderChanged,
    required this.onTextSubmitted,
    required this.onTextEdited,
    this.unit = 'g',
    this.decimalStep = false,
    this.decimalInput = false,
  });

  @override
  Widget build(BuildContext context) {
    final clamped = value.clamp(min, max).toDouble();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(label)),
              SizedBox(
                // Scale with the user's text setting so the value and unit
                // suffix stay readable at large font scales.
                width: MediaQuery.textScalerOf(context).scale(124),
                // Leaving the field applies a typed value, so the slider
                // follows it once the keyboard closes: the iOS number pad
                // has no return key, so a submit never comes (#1324).
                // Untouched fields are skipped by the screen's _applyText.
                child: Focus(
                  canRequestFocus: false,
                  skipTraversal: true,
                  onFocusChange: (hasFocus) {
                    if (!hasFocus) onTextSubmitted();
                  },
                  child: TextField(
                    controller: controller,
                    keyboardType: TextInputType.numberWithOptions(
                      decimal: decimalStep || decimalInput,
                    ),
                    inputFormatters: decimalStep || decimalInput
                        ? [
                            // Accept a comma from comma-decimal keyboards and
                            // normalise it to a period, so the field always
                            // holds what double.tryParse reads (#1387).
                            ...CustomTextInputFormatter.doubleOnly(
                              maxDecimals: 1,
                            ),
                            FilteringTextInputFormatter.allow(
                              RegExp(r'^\d*\.?\d*'),
                            ),
                          ]
                        : [FilteringTextInputFormatter.digitsOnly],
                    textAlign: TextAlign.right,
                    decoration: InputDecoration(
                      suffixText: unit,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 12,
                      ),
                    ),
                    onChanged: (_) => onTextEdited(controller),
                    onSubmitted: (_) => onTextSubmitted(),
                    onEditingComplete: onTextSubmitted,
                  ),
                ),
              ),
            ],
          ),
          if (description.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2.0),
              child: Text(
                description,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context)
                          .colorScheme
                          .onSurface
                          .withValues(alpha: 0.7),
                    ),
              ),
            ),
          Semantics(
            identifier: identifier,
            child: Slider(
              min: min,
              max: max,
              value: clamped,
              divisions: divisions,
              onChanged: (v) {
                final step = (max - min) / divisions;
                final snapped = ((v - min) / step).round() * step + min;
                controller.text = decimalStep
                    ? snapped.toStringAsFixed(1)
                    : snapped.round().toString();
                onSliderChanged(snapped);
              },
            ),
          ),
        ],
      ),
    );
  }
}
