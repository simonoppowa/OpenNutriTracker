import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show NumberFormat, toBeginningOfSentenceCase;
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/utils/app_shortcut/app_shortcut_request.dart';
import 'package:opennutritracker/core/utils/custom_text_input_formatter.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/utils/calc/unit_calc.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/id_generator.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/navigation_predicates.dart';
import 'package:opennutritracker/core/utils/reload_diary_and_trends.dart';
import 'package:opennutritracker/core/utils/sheet_bottom_inset.dart';
import 'package:opennutritracker/core/utils/tracked_day_lock.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/add_meal/presentation/log_tray.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/edit_meal/util/extra_nutrient.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

/// Opens the Quick Add form. See [QuickAddBottomSheet] for the parameters.
Future<void> showQuickAddBottomSheet(
  BuildContext context, {
  required IntakeTypeEntity intakeType,
  required DateTime day,
  LogTray? logTray,
  bool addsToListOnly = false,
  bool returnsToCaller = false,
  QuickAddShortcutRequest? prefill,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  // The sheet draws its own handle: a screen reader tap on the route's pops
  // the route without asking the form.
  showDragHandle: false,
  builder: (_) => QuickAddBottomSheet(
    intakeType: intakeType,
    day: day,
    logTray: logTray,
    addsToListOnly: addsToListOnly,
    returnsToCaller: returnsToCaller,
    prefill: prefill,
  ),
);

class QuickAddBottomSheet extends StatefulWidget {
  final IntakeTypeEntity intakeType;
  final DateTime day;

  /// The add-food screen's "To log" list. Once it has items, the entry goes
  /// on the list and the sheet closes, instead of logging and leaving for
  /// home — which would drop everything already on the list. While it is
  /// empty the entry is logged at once, as before the list existed, and a
  /// second button puts it on the list instead (#1520). A food still on its
  /// way onto the list counts as an item (see [LogTray.collects]).
  final LogTray? logTray;

  /// With a [logTray], always put the entry on it, never log it alone. For a
  /// caller with unsaved foods of its own that are not on the list yet —
  /// the review screen, whose batch joins the list only when confirmed —
  /// which logging on its own would leave and lose.
  final bool addsToListOnly;

  /// Close only this sheet after logging, instead of leaving for home.
  final bool returnsToCaller;

  /// What a shortcut filled in (#1414). The title then names the meal too,
  /// which no screen before this one has.
  final QuickAddShortcutRequest? prefill;

  const QuickAddBottomSheet({
    super.key,
    required this.intakeType,
    required this.day,
    this.logTray,
    this.addsToListOnly = false,
    this.returnsToCaller = false,
    this.prefill,
  });

  @override
  State<QuickAddBottomSheet> createState() => _QuickAddBottomSheetState();
}

class _QuickAddBottomSheetState extends State<QuickAddBottomSheet> {
  final _log = Logger('QuickAddBottomSheet');

  final _titleController = TextEditingController();
  final _energyController = TextEditingController();
  final _carbsController = TextEditingController();
  final _fatController = TextEditingController();
  final _proteinController = TextEditingController();

  /// The optional fields under "More nutrients" (#818). Held here and not in
  /// the section, so closing it keeps what was typed.
  final _extraControllers = {
    for (final nutrient in ExtraNutrient.values)
      nutrient: TextEditingController(),
  };
  bool _showsExtras = false;

  /// Every field of the form. What is typed in any of them is worth asking
  /// about before the sheet closes (#1673).
  late final _controllers = [
    _titleController,
    _energyController,
    _carbsController,
    _fatController,
    _proteinController,
    ..._extraControllers.values,
  ];

  bool _saving = false;

  /// Why the last attempt stored nothing, shown above the button.
  String? _notAddedMessage;

  /// The release speed from which Material's own sheet closes, in logical
  /// pixels per second.
  static const _flingVelocity = 700.0;

  /// How far down a slow swipe has to end to count as closing. The form does
  /// not follow the finger, so this is well short of the half sheet Material
  /// asks for.
  static const _closeDistance = 100.0;

  /// How far the finger has moved down in the current drag.
  double _dragged = 0;

  @override
  void initState() {
    super.initState();
    final prefill = widget.prefill;
    if (prefill != null) _fillIn(prefill);
    for (final controller in _controllers) {
      controller.addListener(_onFieldChanged);
    }
    // The button reads "Add" or "Add to list" from the list's state, which
    // a food arriving from a + changes while the sheet is open.
    widget.logTray?.addListener(_onTrayChanged);
  }

  @override
  void dispose() {
    widget.logTray?.removeListener(_onTrayChanged);
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  void _fillIn(QuickAddShortcutRequest prefill) {
    final usesKj = context.read<EnergyUnitProvider>().usesKilojoules;
    final kcal = prefill.energyKcal;
    _titleController.text = prefill.name;
    _energyController.text = _fieldText(
      kcal != null && usesKj ? UnitCalc.kcalToKj(kcal) : kcal,
    );
    _carbsController.text = _fieldText(prefill.carbs);
    _fatController.text = _fieldText(prefill.fat);
    _proteinController.text = _fieldText(prefill.protein);
  }

  /// With at most the two decimals the fields accept, and no trailing zeros.
  static String _fieldText(double? value) => value == null
      ? ''
      : value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

  /// Names what the shortcut gave but the form could not take as it was.
  String? _unusedValuesNotice(S s) {
    final unused = widget.prefill?.unusedValues ?? const {};
    if (unused.isEmpty) return null;
    final names = {
      'name': s.quickAddTitleHint,
      'energyKcal': s.mealEnergyLabel,
      'carbs': s.mealCarbsLabel,
      'fat': s.mealFatLabel,
      'protein': s.mealProteinLabel,
      'meal': s.shortcutMealValueLabel,
    };
    return s.shortcutUnusedValuesNotice(
      [
        for (final MapEntry(:key, value: name) in names.entries)
          if (unused.contains(key)) name,
      ].join(', '),
    );
  }

  /// Says that the energy and the macros do not fit together. Only for values
  /// from a shortcut, which nobody has read yet, and only as a hint.
  String? _macrosMismatchNotice(BuildContext context, S s, bool usesKj) {
    if (widget.prefill == null) return null;
    final entered = _parsed(_energyController);
    if (entered == null) return null;
    final macroKcal = conflictingMacroKcal(
      kcal: usesKj ? UnitCalc.kjToKcal(entered) : entered,
      carbs: _parsed(_carbsController),
      fat: _parsed(_fatController),
      protein: _parsed(_proteinController),
    );
    if (macroKcal == null) return null;
    final locale = Localizations.localeOf(context).toString();
    return s.shortcutMacrosMismatchNotice(
      NumberFormat(
        '0',
        locale,
      ).format(usesKj ? UnitCalc.kcalToKj(macroKcal) : macroKcal),
      usesKj ? s.kjLabel : s.kcalLabel,
      NumberFormat('0.##', locale).format(entered),
    );
  }

  void _onFieldChanged() => setState(() {});

  void _onTrayChanged() => setState(() {});

  bool get _hasTypedInput =>
      _controllers.any((controller) => controller.text.trim().isNotEmpty);

  Future<void> _confirmDiscard() async {
    // The entry is on its way into the diary; there is nothing to discard.
    if (_saving) return;
    final s = S.of(context);
    final discard = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(s.discardChangesTitle),
        content: Text(s.discardChangesContent),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(s.dialogCancelLabel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(s.discardChangesConfirmLabel),
          ),
        ],
      ),
    );
    if (discard != true || !mounted) return;
    Navigator.of(context).pop();
  }

  /// A swipe down on a form with content. The sheet's own drag pops the
  /// route without asking [PopScope], so while there is something to lose
  /// the form takes the drag itself and closes the way Back does.
  void _onDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    final flungDown = velocity > _flingVelocity;
    // Flicked back up, the swipe was called off, however far down it ends.
    final flungUp = velocity < -_flingVelocity;
    if (flungDown || (_dragged > _closeDistance && !flungUp)) {
      Navigator.of(context).maybePop();
    }
  }

  double? _parsed(TextEditingController c) {
    final raw = c.text.trim().replaceAll(',', '.');
    if (raw.isEmpty) return null;
    final value = double.tryParse(raw);
    if (value == null || value < 0) return null;
    return value;
  }

  /// The total typed for [nutrient], or null when it is not known: left empty,
  /// negative or not a finite number. Never 0 unless 0 was typed.
  double? _extra(ExtraNutrient nutrient) {
    final value = _parsed(_extraControllers[nutrient]!);
    return value != null && value.isFinite ? value : null;
  }

  bool get _canSubmit {
    final energy = _parsed(_energyController);
    final hasTitle = _titleController.text.trim().isNotEmpty;
    return !_saving && hasTitle && energy != null && energy > 0;
  }

  /// Whether the main button adds to the list rather than logging.
  bool get _addsToList {
    final logTray = widget.logTray;
    return logTray != null && (widget.addsToListOnly || logTray.collects);
  }

  Future<void> _onSubmit({bool toList = false}) async {
    if (!_canSubmit) return;
    setState(() {
      _saving = true;
      _notAddedMessage = null;
    });
    // Resolved now: the sheet can be closed while the save runs.
    final messenger = ScaffoldMessenger.of(context);
    final s = S.of(context);
    final mealTypeLabel = AddMealType(widget.intakeType).getTypeName(context);

    final usesKj = context.read<EnergyUnitProvider>().usesKilojoules;
    final enteredEnergy = _parsed(_energyController)!;
    final kcal = usesKj ? UnitCalc.kjToKcal(enteredEnergy) : enteredEnergy;
    final carbs = _parsed(_carbsController);
    final fat = _parsed(_fatController);
    final protein = _parsed(_proteinController);
    final title = _titleController.text.trim();

    final bool? saved;
    try {
      final intake = _buildIntake(
        kcal: kcal,
        carbs: carbs,
        fat: fat,
        protein: protein,
        title: title,
      );
      final logTray = widget.logTray;
      // Asked again, not taken from the press: a food that reached the list
      // since must not be left behind by logging on its own.
      if (logTray != null && (toList || _addsToList)) {
        logTray.add(
          LogTrayItem(
            meal: intake.meal,
            unit: intake.unit,
            amount: intake.amount,
            amountLabel: S.of(context).quickAddCardLabel,
          ),
        );
        Navigator.of(context).pop();
        return;
      }
      // The entry and its row together, so no reconciliation counts the
      // entry before the row has it (#1317).
      saved = await withTrackedDayLockOnProfile(() async {
        await _storeIntake(intake);
        return true;
      });
    } catch (e, st) {
      _log.severe('Quick Add save failed', e, st);
      Sentry.captureException(e, stackTrace: st);
      _showNotAdded(messenger, s.infoIntakeNotSavedLabel);
      return;
    }
    if (saved != true) {
      _showNotAdded(messenger, s.infoIntakeProfileChangedLabel);
      return;
    }

    // Outside the try: the food is stored, so an error from here on must not
    // read as "Not added".
    if (mounted && _isOpen) {
      if (widget.returnsToCaller) {
        closeOwnRoute(context);
      } else {
        // Back to the main screen that is there, not a new one: the Diary
        // page on it holds the day the user picked.
        Navigator.of(
          context,
          rootNavigator: true,
        ).popUntil(namedRouteOrFirst(NavigationOptions.mainRoute));
      }
    }
    messenger.showSnackBar(
      SnackBar(content: Text(s.quickAddAddedSnack(mealTypeLabel))),
    );
    // Last: if it fails, the sheet must not stay open over a stored food.
    locator<HomeBloc>().add(const LoadItemsEvent());
    reloadDiaryAndTrends();
  }

  /// False once the sheet was closed, also while it still slides out.
  bool get _isOpen => mounted && ModalRoute.of(context)?.isActive != false;

  /// Says in the sheet that nothing was added, so the user can try again. A
  /// snackbar would lie behind the sheet and the keyboard; it is for a sheet
  /// that was closed while the save was running.
  void _showNotAdded(ScaffoldMessengerState messenger, String message) {
    if (_isOpen) {
      setState(() {
        _saving = false;
        _notAddedMessage = message;
      });
      return;
    }
    messenger
      ..removeCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  IntakeEntity _buildIntake({
    required double kcal,
    required double? carbs,
    required double? fat,
    required double? protein,
    required String title,
  }) {
    // Store per-100g, intake amount = 100g, so totals math returns the
    // exact values the user typed.
    final nutriments = MealNutrimentsEntity(
      energyKcal100: kcal,
      carbohydrates100: carbs,
      fat100: fat,
      proteins100: protein,
      sugars100: _extra(ExtraNutrient.sugars),
      saturatedFat100: _extra(ExtraNutrient.saturatedFat),
      fiber100: _extra(ExtraNutrient.fiber),
      sodium100: _extra(ExtraNutrient.sodium),
      calcium100: _extra(ExtraNutrient.calcium),
      iron100: _extra(ExtraNutrient.iron),
      potassium100: _extra(ExtraNutrient.potassium),
      magnesium100: _extra(ExtraNutrient.magnesium),
      vitaminD100: _extra(ExtraNutrient.vitaminD),
      vitaminB12100: _extra(ExtraNutrient.vitaminB12),
    );
    final meal = MealEntity(
      code: IdGenerator.getUniqueID(),
      name: title,
      url: null,
      mealQuantity: '100',
      mealUnit: 'gml',
      servingQuantity: null,
      servingUnit: 'gml',
      servingSize: '',
      nutriments: nutriments,
      source: MealSourceEntity.custom,
    );
    return IntakeEntity(
      id: IdGenerator.getUniqueID(),
      unit: 'g',
      amount: 100,
      type: widget.intakeType,
      meal: meal,
      dateTime: widget.day,
    );
  }

  Future<void> _updateTrackedDay(IntakeEntity intake) async {
    final addTrackedDay = locator<AddTrackedDayUsecase>();
    final hasTrackedDay = await addTrackedDay.hasTrackedDay(widget.day);
    if (!hasTrackedDay) {
      // A day with no row has no activity: logging one creates the row.
      final kcalGoal = await locator<GetKcalGoalUsecase>().getKcalGoal(
        totalKcalActivitiesParam: 0,
        day: widget.day,
      );
      final macroGoal = locator<GetMacroGoalUsecase>();
      await addTrackedDay.addNewTrackedDayIfAbsent(
        widget.day,
        kcalGoal,
        await macroGoal.getCarbsGoal(kcalGoal),
        await macroGoal.getFatsGoal(kcalGoal),
        await macroGoal.getProteinsGoal(kcalGoal),
      );
    }
    await addTrackedDay.addDayCaloriesTracked(widget.day, intake.totalKcal);
    await addTrackedDay.addDayMacrosTracked(
      widget.day,
      carbsTracked: intake.totalCarbsGram,
      fatTracked: intake.totalFatsGram,
      proteinTracked: intake.totalProteinsGram,
    );
  }

  /// Adds [intake] to its day's totals and stores it. When this throws, the
  /// food is not stored and the totals are back where they were, so a retry
  /// does not count it twice.
  Future<void> _storeIntake(IntakeEntity intake) async {
    // Null for a day without a row, which starts from zero.
    final before = await locator<GetTrackedDayUsecase>().getTrackedDay(
      widget.day,
    );
    try {
      await _updateTrackedDay(intake);
      // Last, so that a failure never leaves a food to take back out.
      await locator<AddIntakeUsecase>().addIntake(intake);
    } catch (_) {
      await _restoreTotals(before);
      rethrow;
    }
  }

  /// Written back whole, not subtracted: a write that failed can still have
  /// changed the row in memory.
  Future<void> _restoreTotals(TrackedDayEntity? before) async {
    try {
      await locator<AddTrackedDayUsecase>().reconcileDayTracked(
        widget.day,
        before?.caloriesTracked ?? 0,
        before?.carbsTracked ?? 0,
        before?.fatTracked ?? 0,
        before?.proteinTracked ?? 0,
      );
    } catch (e, st) {
      // Not thrown on: it would hide the failure that led here.
      _log.severe('Restoring the totals of a failed save failed', e, st);
    }
  }

  @override
  Widget build(BuildContext context) {
    final usesKj = context.watch<EnergyUnitProvider>().usesKilojoules;
    final s = S.of(context);
    final hasTypedInput = _hasTypedInput;

    return PopScope(
      canPop: !hasTypedInput,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmDiscard();
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // Published, the drag is a scroll action to a screen reader, and one
        // scroll is long enough to close the form.
        excludeFromSemantics: true,
        onVerticalDragStart: hasTypedInput ? (_) => _dragged = 0 : null,
        onVerticalDragUpdate: hasTypedInput
            ? (details) => _dragged += details.primaryDelta ?? 0
            : null,
        onVerticalDragEnd: hasTypedInput ? _onDragEnd : null,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _dragHandle(context),
            Flexible(child: _form(context, s, usesKj)),
          ],
        ),
      ),
    );
  }

  /// Looks like Material's own handle and has the same screen reader action.
  Widget _dragHandle(BuildContext context) {
    return Semantics(
      identifier: 'quick-add-drag-handle',
      label: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      container: true,
      button: true,
      onTap: () => Navigator.of(context).maybePop(),
      child: SizedBox.square(
        dimension: kMinInteractiveDimension,
        child: Center(
          child: Container(
            width: 32,
            height: 4,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
      ),
    );
  }

  Widget _form(BuildContext context, S s, bool usesKj) {
    final notAddedMessage = _notAddedMessage;
    final unusedValuesNotice = _unusedValuesNotice(s);
    final macrosMismatchNotice = _macrosMismatchNotice(context, s, usesKj);
    return Padding(
      padding: EdgeInsets.only(bottom: sheetBottomInset(context)),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text(
                widget.prefill == null
                    ? s.quickAddBottomSheetTitle
                    : '${AddMealType(widget.intakeType).getTypeName(context)} · '
                          '${s.quickAddBottomSheetTitle}',
                style: Theme.of(context).textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
            ),
            if (unusedValuesNotice != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(
                  unusedValuesNotice,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
            _field(
              controller: _titleController,
              identifier: 'quick-add-title',
              label: s.quickAddTitleHint,
              isRequired: true,
              numeric: false,
              // Filled in, there is something to read before typing.
              autofocus: widget.prefill == null,
            ),
            _field(
              controller: _energyController,
              identifier: 'quick-add-energy',
              label: usesKj
                  ? s.quickAddEnergyLabelKj
                  : s.quickAddEnergyLabelKcal,
              isRequired: true,
              numeric: true,
            ),
            _field(
              controller: _carbsController,
              identifier: 'quick-add-carbs',
              label: s.quickAddCarbsHint,
              isRequired: false,
              numeric: true,
            ),
            _field(
              controller: _fatController,
              identifier: 'quick-add-fat',
              label: s.quickAddFatHint,
              isRequired: false,
              numeric: true,
            ),
            _field(
              controller: _proteinController,
              identifier: 'quick-add-protein',
              label: s.quickAddProteinHint,
              isRequired: false,
              numeric: true,
            ),
            if (macrosMismatchNotice != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  macrosMismatchNotice,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
            ..._moreNutrients(context, s),
            const SizedBox(height: 16),
            if (notAddedMessage != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    notAddedMessage,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ),
            Semantics(
              identifier: 'quick-add-submit',
              child: FilledButton(
                onPressed: _canSubmit
                    ? () => _onSubmit(toList: _addsToList)
                    : null,
                child: _saving
                    ? const SizedBox(
                        height: 18,
                        width: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(
                        _addsToList ? s.addToListLabel : s.quickAddSubmitLabel,
                      ),
              ),
            ),
            if (widget.logTray != null && !_addsToList) ...[
              const SizedBox(height: 8),
              Semantics(
                identifier: 'quick-add-add-to-list',
                child: OutlinedButton(
                  onPressed: _canSubmit ? () => _onSubmit(toList: true) : null,
                  child: Text(s.addToListLabel),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Closed until asked for, so the sheet stays the short form it was.
  ///
  /// The fields follow the tile instead of being its children, so that the
  /// identifier covers only the header. On the tile's title it would split
  /// the label from the control a screen reader opens.
  List<Widget> _moreNutrients(BuildContext context, S s) {
    final locale = Localizations.localeOf(context).toString();
    return [
      Semantics(
        identifier: 'quick-add-more-nutrients',
        child: ExpansionTile(
          shape: const Border(),
          collapsedShape: const Border(),
          tilePadding: EdgeInsets.zero,
          onExpansionChanged: (open) => setState(() => _showsExtras = open),
          title: AutoSizeText(
            s.quickAddMoreNutrientsLabel,
            maxLines: 1,
            minFontSize: 12,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodyLarge,
          ),
        ),
      ),
      if (_showsExtras) ...[
        const SizedBox(height: 8),
        for (final MapEntry(key: nutrient, value: controller)
            in _extraControllers.entries)
          _field(
            controller: controller,
            identifier: 'quick-add-${nutrient.identifier}',
            // The names are lowercase in most languages; the sheet's other
            // labels start with a capital.
            label:
                '${toBeginningOfSentenceCase(nutrient.label(s), locale)} '
                '(${nutrient.unit(s)})',
            isRequired: false,
            numeric: true,
          ),
      ],
    ];
  }

  Widget _field({
    required TextEditingController controller,
    required String identifier,
    required String label,
    required bool isRequired,
    required bool numeric,
    bool autofocus = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        identifier: identifier,
        child: TextField(
          controller: controller,
          autofocus: autofocus,
          keyboardType: numeric
              ? const TextInputType.numberWithOptions(decimal: true)
              : TextInputType.text,
          inputFormatters: numeric
              ? CustomTextInputFormatter.doubleOnly()
              : null,
          decoration: InputDecoration(
            labelText: isRequired ? '$label *' : label,
            border: const OutlineInputBorder(),
          ),
        ),
      ),
    );
  }
}
