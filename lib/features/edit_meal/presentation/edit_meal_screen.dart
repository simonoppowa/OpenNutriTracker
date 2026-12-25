import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:image_picker/image_picker.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/usecase/update_logged_meal_usecase.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/presentation/widgets/user_image.dart';
import 'package:opennutritracker/core/presentation/widgets/user_image_picker_tile.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/barcode_validator.dart';
import 'package:opennutritracker/core/utils/user_image_storage.dart';
import 'package:opennutritracker/core/utils/calc/unit_calc.dart';
import 'package:opennutritracker/core/utils/custom_text_input_formatter.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/food_name_validator.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/navigation_predicates.dart';
import 'package:opennutritracker/core/utils/reload_diary_and_trends.dart';
import 'package:opennutritracker/features/add_meal/presentation/log_tray.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/edit_meal/presentation/bloc/edit_meal_bloc.dart';
import 'package:opennutritracker/features/edit_meal/presentation/widgets/default_meal_image.dart';
import 'package:opennutritracker/features/edit_meal/util/simple_form.dart';
import 'package:opennutritracker/features/home/presentation/bloc/home_bloc.dart';
import 'package:opennutritracker/features/meal_detail/meal_detail_screen.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

class EditMealScreen extends StatefulWidget {
  const EditMealScreen({super.key});

  @override
  State<EditMealScreen> createState() => _EditMealScreenState();
}

class _EditMealScreenState extends State<EditMealScreen> {
  final log = Logger('EditMealScreen');
  late MealEntity _mealEntity;
  late DateTime _day;
  late IntakeTypeEntity _intakeTypeEntity;
  late bool _usesImperialUnits;
  LogTray? _logTray;
  LogTrayItem? _editingTrayItem;

  late bool _editOnly;

  late EditMealBloc _editMealBloc;

  /// Tracks the active form view (#232). Hydrated from ConfigDBO once the
  /// bloc finishes loading, and persisted back whenever the user toggles.
  CustomMealFormMode _formMode = CustomMealFormMode.simple;
  bool _formModeHydrated = false;

  final _nameTextController = TextEditingController();
  final _brandsTextController = TextEditingController();
  final _barcodeTextController = TextEditingController();
  final _mealQuantityTextController = TextEditingController();
  final _servingQuantityTextController = TextEditingController();
  final _baseQuantityTextController = TextEditingController();
  final _kcalTextController = TextEditingController();
  final _carbsTextController = TextEditingController();
  final _fatTextController = TextEditingController();
  final _proteinTextController = TextEditingController();
  // Advanced-mode micronutrient controllers (#232 follow-up: all 10 panel nutrients)
  final _fiberTextController = TextEditingController();
  final _saturatedFatTextController = TextEditingController();
  final _sugarsTextController = TextEditingController();
  final _sodiumTextController = TextEditingController();
  final _calciumTextController = TextEditingController();
  final _ironTextController = TextEditingController();
  final _potassiumTextController = TextEditingController();
  final _magnesiumTextController = TextEditingController();
  final _vitaminDTextController = TextEditingController();
  final _vitaminB12TextController = TextEditingController();

  final _units = ['g', 'ml', 'g/ml'];
  String? selectedUnit;
  bool _isTotal = false;
  // Default on so behaviour matches what existing users are used to — the
  // meal is saved to their custom list unless they actively untick the box.
  // #249 adds the *option* to skip the save; it does not change the default.
  bool _saveForLater = true;

  late List<ButtonSegment<String>> _mealUnitButtonSegment;

  // didChangeDependencies is called on every dependency change, including
  // ones triggered by Navigator pops returning from sub-pages (the barcode
  // scanner among them). Without this guard the controllers would get
  // re-seeded from _mealEntity.code on every return, wiping a value the
  // user just scanned into the field.
  bool _initialised = false;

  String baseQuantity = "100";

  /// Tracks the unit the energy field was last rendered in, so that when
  /// the user flips between kcal and kJ in Settings mid-edit we can
  /// re-display the same underlying energy in the new unit. `null` until
  /// the first build seeds the field.
  bool? _lastRenderedUsesKj;

  // #64 follow-up: user-attached photo for a custom meal. Mirrors
  // _mealEntity.localImagePath but is held separately so the picker
  // can update the on-screen preview before the parent entity is
  // rebuilt at save time.
  String? _localImagePath;
  bool _localImageCleared = false;

  /// The text the energy and size fields were filled with when the editor
  /// opened (#1466). They show a rounded value (energy to one decimal,
  /// imperial sizes to two), so a field the user leaves as it was saves the
  /// stored value at full precision rather than reading back the rounded
  /// text. The other nutrients are shown at full precision, so their text
  /// is already the stored value.
  final Map<TextEditingController, String> _seededText = {};

  /// The unit selector's value when the editor opened. An imperial size is
  /// shown converted from it, so after a unit change the shown number is
  /// read in the new unit and the stored size no longer applies.
  String? _seededUnit;

  void _seed(TextEditingController controller, String text) {
    controller.text = text;
    _seededText[controller] = text;
  }

  bool _isUntouched(TextEditingController controller) =>
      controller.text == _seededText[controller];

  /// The energy the user means, in kcal, or null for a blank field. An
  /// untouched field gives the stored value; a typed one is read in the
  /// active energy unit, with kJ folded to kcal at one decimal as before.
  double? _enteredKcal(bool usesKj) {
    final stored = _mealEntity.nutriments.energyKcal100;
    if (_isUntouched(_kcalTextController) && stored != null) return stored;
    final raw = double.tryParse(_kcalTextController.text);
    if (raw == null) return null;
    return usesKj
        ? double.parse(UnitCalc.kjToKcal(raw).toStringAsFixed(1))
        : raw;
  }

  /// The size a quantity field saves, as metric text. An untouched field
  /// gives [stored] as it was. A typed one, or any after an imperial unit
  /// change, is read from the field and converted back from imperial.
  String _quantityTextToSave(
    TextEditingController controller,
    String stored,
    bool usesImperialUnits,
    String unitForConversion,
  ) {
    final unitUnchanged = !usesImperialUnits || selectedUnit == _seededUnit;
    if (_isUntouched(controller) && unitUnchanged) return stored;
    // Blank is "not set", which the conversion below would turn into 0.
    if (controller.text.trim().isEmpty) return '';
    return usesImperialUnits
        ? _convertToMetric(controller.text, unitForConversion)
        : controller.text;
  }

  @override
  void initState() {
    super.initState();
    // Initialize once, not during build.
    _editMealBloc = locator<EditMealBloc>();
    _editMealBloc.add(InitializeEditMealEvent());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialised) return;
    _initialised = true;

    final args =
        ModalRoute.of(context)?.settings.arguments as EditMealScreenArguments;
    _mealEntity = args.mealEntity;
    _day = args.day;
    _intakeTypeEntity = args.intakeTypeEntity;
    _usesImperialUnits = args.usesImperialUnits;
    _editOnly = args.editOnly;
    _logTray = args.logTray;
    _editingTrayItem = args.editingTrayItem;

    _nameTextController.text = _mealEntity.name ?? "";
    _brandsTextController.text = _mealEntity.brands ?? "";
    // MealEntity.code is dual-purpose: it carries a real product barcode for
    // OFF / FDC scans, but for custom meals MealEntity.empty() seeds it with
    // an internal UUID that the user should never see in the Barcode input.
    // Only show codes that actually look like a retail barcode (8–14 digits);
    // anything else means there isn't a user-visible barcode yet.
    final existingCode = _mealEntity.code;
    _barcodeTextController.text =
        (existingCode != null && isBarcodeFormatValid(existingCode))
            ? existingCode
            : "";
    _mealQuantityTextController.text =
        _mealEntity.mealQuantity?.withDotDecimal() ?? "";
    _servingQuantityTextController.text =
        _mealEntity.servingQuantity.toStringOrEmpty();
    // Seed the energy field in the user's currently-selected unit (#177
    // follow-up). Storage stays kcal — we only translate at the edges.
    final usesKjOnLoad =
        Provider.of<EnergyUnitProvider>(context, listen: false).usesKilojoules;
    _seed(
      _kcalTextController,
      _formatStoredKcalForDisplay(
        _mealEntity.nutriments.energyKcal100,
        usesKjOnLoad,
      ),
    );
    _lastRenderedUsesKj = usesKjOnLoad;
    _carbsTextController.text =
        _mealEntity.nutriments.carbohydrates100.toStringOrEmpty();
    _fatTextController.text = _mealEntity.nutriments.fat100.toStringOrEmpty();
    _proteinTextController.text =
        _mealEntity.nutriments.proteins100.toStringOrEmpty();
    _fiberTextController.text =
        _mealEntity.nutriments.fiber100.toStringOrEmpty();
    _saturatedFatTextController.text =
        _mealEntity.nutriments.saturatedFat100.toStringOrEmpty();
    _sugarsTextController.text =
        _mealEntity.nutriments.sugars100.toStringOrEmpty();
    _sodiumTextController.text =
        _mealEntity.nutriments.sodium100.toStringOrEmpty();
    _calciumTextController.text =
        _mealEntity.nutriments.calcium100.toStringOrEmpty();
    _ironTextController.text =
        _mealEntity.nutriments.iron100.toStringOrEmpty();
    _potassiumTextController.text =
        _mealEntity.nutriments.potassium100.toStringOrEmpty();
    _magnesiumTextController.text =
        _mealEntity.nutriments.magnesium100.toStringOrEmpty();
    _vitaminDTextController.text =
        _mealEntity.nutriments.vitaminD100.toStringOrEmpty();
    _vitaminB12TextController.text =
        _mealEntity.nutriments.vitaminB12100.toStringOrEmpty();
    _localImagePath = _mealEntity.localImagePath;
    selectedUnit = _switchButtonUnit(_mealEntity.mealUnit);
    _seededUnit = selectedUnit;

    // Convert meal size to imperial units if necessary
    if (_usesImperialUnits) {
      _mealQuantityTextController.text = _convertToImperial(
        _mealQuantityTextController.text,
        _mealEntity.mealUnit ?? "0",
      );
      _servingQuantityTextController.text = _convertToImperial(
        _servingQuantityTextController.text,
        _mealEntity.mealUnit ?? "0",
      );
    }
    _seed(_mealQuantityTextController, _mealQuantityTextController.text);
    _seed(_servingQuantityTextController, _servingQuantityTextController.text);

    _mealUnitButtonSegment = [
      ButtonSegment(
        value: _units[0],
        label: Text(
          _usesImperialUnits ? S.of(context).ozUnit : S.of(context).gramUnit,
        ),
      ),
      ButtonSegment(
        value: _units[1],
        label: Text(
          _usesImperialUnits
              ? S.of(context).flOzUnit
              : S.of(context).milliliterUnit,
        ),
      ),
      ButtonSegment(
        value: _units[2],
        label: Text(S.of(context).gramMilliliterUnit),
      ),
    ];
  }

  @override
  void dispose() {
    _nameTextController.dispose();
    _brandsTextController.dispose();
    _barcodeTextController.dispose();
    _mealQuantityTextController.dispose();
    _servingQuantityTextController.dispose();
    _baseQuantityTextController.dispose();
    _kcalTextController.dispose();
    _carbsTextController.dispose();
    _fatTextController.dispose();
    _proteinTextController.dispose();
    // Do not close _editMealBloc here if provided as a singleton by locator.
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Watch the energy-unit provider so the form reacts when the user
    // flips between kcal and kJ in Settings while this screen is open.
    final usesKj = context.watch<EnergyUnitProvider>().usesKilojoules;
    _maybeReinterpretKcalField(usesKj);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    return SafeArea(
      child: Scaffold(
        backgroundColor: palette.canvas,
        appBar: AppBar(
          backgroundColor: palette.canvas,
          surfaceTintColor: Colors.transparent,
          toolbarHeight: MediaQuery.textScalerOf(context).scale(kToolbarHeight),
          title: Text(
            S.of(context).editMealLabel,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Dimens.spacing16, 0, Dimens.spacing16, 0),
              child: Semantics(
                identifier: 'edit-meal-save',
                child: FilledButton(
                  onPressed: () => _onSavePressed(_usesImperialUnits),
                  style: FilledButton.styleFrom(
                    shape: const RoundedRectangleBorder(borderRadius: Dimens.borderRadiusM),
                  ),
                  child: Text(S.of(context).buttonSaveLabel),
                ),
              ),
            ),
          ],
        ),
        body: BlocBuilder<EditMealBloc, EditMealState>(
          bloc: _editMealBloc,
          builder: (BuildContext context, EditMealState state) {
            if (state is EditMealLoadingState) {
              return _getLoadingContent();
            } else if (state is EditMealLoadedState) {
              if (!_formModeHydrated) {
                // Only a custom food shows the Simple / Advanced toggle,
                // and the simple form would reset any other serving to
                // 100 on save; everything else opens the advanced form.
                _formMode = _mealEntity.source == MealSourceEntity.custom &&
                        simpleFormKeeps(_mealEntity)
                    ? state.formMode
                    : CustomMealFormMode.advanced;
                _formModeHydrated = true;
              }
              return _getLoadedContent(state.usesImperialUnits, usesKj);
            }
            return const SizedBox.shrink();
          },
        ),
      ),
    );
  }

  /// Re-interpret whatever the user has typed in the energy field when
  /// the active energy unit changes mid-edit. The current text is
  /// interpreted as the previously-rendered unit, converted to the new
  /// unit, and written back so the displayed quantity matches the new
  /// unit suffix. We round to one decimal place to keep the field tidy.
  void _maybeReinterpretKcalField(bool usesKj) {
    if (_lastRenderedUsesKj == null || _lastRenderedUsesKj == usesKj) {
      _lastRenderedUsesKj = usesKj;
      return;
    }
    // An untouched field is shown again from the stored kcal, so it stays
    // untouched and still saves the stored value (#1466).
    if (_isUntouched(_kcalTextController)) {
      _seed(
        _kcalTextController,
        _formatStoredKcalForDisplay(
          _mealEntity.nutriments.energyKcal100,
          usesKj,
        ),
      );
      _lastRenderedUsesKj = usesKj;
      return;
    }
    // An edited field stays edited: its text in the new unit can equal the
    // one it was filled with in the old unit (23.9 kcal and a stored
    // 100 kcal both read 100.0).
    _seededText.remove(_kcalTextController);
    final current = double.tryParse(_kcalTextController.text);
    if (current != null) {
      final converted = usesKj
          ? UnitCalc.kcalToKj(current)
          : UnitCalc.kjToKcal(current);
      _kcalTextController.text =
          double.parse(converted.toStringAsFixed(1)).toStringOrEmpty();
    }
    _lastRenderedUsesKj = usesKj;
  }

  /// Convert a stored kcal value into the string the user should see in
  /// the energy field, given the active unit. One decimal place is
  /// plenty for an input field; saving rounds back to kcal anyway.
  String _formatStoredKcalForDisplay(double? storedKcal, bool usesKj) {
    if (storedKcal == null) return "";
    final display = usesKj ? UnitCalc.kcalToKj(storedKcal) : storedKcal;
    return double.parse(display.toStringAsFixed(1)).toStringOrEmpty();
  }

  Widget _getLoadingContent() {
    return const Center(child: CircularProgressIndicator());
  }

  Widget _getLoadedContent(bool usesImperialUnits, bool usesKj) {
    final isSimple = _formMode == CustomMealFormMode.simple;
    final energyUnitSuffix =
        usesKj ? S.of(context).kjLabel : S.of(context).kcalLabel;
    // The mass unit every Advanced field is read in, following the unit
    // selector (now the first Advanced field) so the labels and the per-100
    // helper all track the user's choice (#495).
    final unitSuffix = _massUnitSuffix(context);
    // Only the sizes are converted from imperial. The amount the nutrition
    // is per is read as g or ml, so it is labelled that way too.
    final baseUnitSuffix = _massUnitSuffix(context, metric: true);
    final String advancedHelper = _isTotal
        ? S.of(context).mealNutrientsTotalLabel
        : S.of(context).mealNutrientsPerQtyLabel(_getDisplayQuantity(), baseUnitSuffix);
    final String energyHelper = isSimple
        ? S.of(context).customMealFormSimpleFieldHelper(energyUnitSuffix)
        : advancedHelper;
    final String macroHelper = isSimple
        ? S.of(context).customMealFormSimpleFieldHelper('g')
        : advancedHelper;
    // perQtyHelper is the advanced-mode helper, passed to the micronutrient fields.
    final String? perQtyHelper = isSimple ? null : advancedHelper;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Custom meals get the same picker tile recipes use — a single
        // tappable circle with an overlay camera icon, "Add a photo"
        // text beneath, and a bottom-sheet for the action choice.
        // OFF / FDC entries keep the existing remote-image avatar:
        // they cannot have a user-attached photo, so showing the
        // picker affordance would be misleading.
        if (_mealEntity.source == MealSourceEntity.custom)
          Center(
            child: UserImagePickerTile(
              kind: UserImageKind.meal,
              imagePath: _localImagePath,
              onPickFromGallery: () => _onPickMealImage(ImageSource.gallery),
              onTakePhoto: () => _onPickMealImage(ImageSource.camera),
              onRemove: _onRemoveMealImage,
            ),
          )
        else
          Center(child: _buildRemoteMealImage()),
        const SizedBox(height: 24),
        // Simple / Advanced toggle (#232). The reporter wanted to log a
        // homemade meal as "name + per-serving macros" without the per-100g
        // scaffolding; the advanced view keeps the precise path for users
        // who care about base quantities and serving math.
        if (_mealEntity.source == MealSourceEntity.custom) ...[
          Text(
            S.of(context).customMealFormModeLabel,
            style: Theme.of(context).textTheme.labelMedium,
          ),
          const SizedBox(height: 8),
          Semantics(
            identifier: 'edit-meal-mode-toggle',
            child: SegmentedButton<CustomMealFormMode>(
              segments: [
                ButtonSegment(
                  value: CustomMealFormMode.simple,
                  label: Text(S.of(context).customMealFormSimple),
                ),
                ButtonSegment(
                  value: CustomMealFormMode.advanced,
                  label: Text(S.of(context).customMealFormAdvanced),
                ),
              ],
              selected: {_formMode},
              onSelectionChanged: (Set<CustomMealFormMode> selection) {
                final newMode = selection.first;
                setState(() {
                  _formMode = newMode;
                });
                _editMealBloc.setFormMode(newMode);
              },
            ),
          ),
          const SizedBox(height: 8),
          Text(
            isSimple
                ? S.of(context).customMealFormSimpleHelp
                : S.of(context).customMealFormAdvancedHelp,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
        ],
        TextFormField(
          controller: _nameTextController,
          decoration: InputDecoration(
            labelText: S.of(context).mealNameLabel,
            border: const OutlineInputBorder(borderRadius: Dimens.borderRadiusM),
          ),
          keyboardType: TextInputType.text,
        ),
        const SizedBox(height: 16),
        TextFormField(
          controller: _brandsTextController,
          decoration: InputDecoration(
            labelText: S.of(context).mealBrandsLabel,
            border: const OutlineInputBorder(borderRadius: Dimens.borderRadiusM),
          ),
          keyboardType: TextInputType.text,
        ),
        const SizedBox(height: 16),
        // Optional barcode (#167). Lets the user attach a code to a custom
        // meal so a future scan recalls the saved version directly without
        // round-tripping through Open Food Facts.
        Semantics(
          identifier: 'edit-meal-barcode-input',
          child: TextFormField(
            controller: _barcodeTextController,
            decoration: InputDecoration(
              labelText: S.of(context).customMealBarcodeLabel,
              hintText: S.of(context).customMealBarcodeHint,
              border: const OutlineInputBorder(borderRadius: Dimens.borderRadiusM),
              suffixIcon: Semantics(
                identifier: 'edit-meal-barcode-scan',
                child: IconButton(
                  tooltip: S.of(context).customMealBarcodeScanButton,
                  icon: const Icon(Icons.barcode_reader),
                  onPressed: _scanBarcodeIntoField,
                ),
              ),
            ),
            keyboardType: TextInputType.number,
          ),
        ),
        // Advanced mode: quantity, unit, base-qty, and per/total toggle.
        // Simple mode omits these — the user types totals for one serving
        // and the scaffolding is hidden to reduce cognitive load (#232).
        if (!isSimple) ...[
          const SizedBox(height: 32),
          // Unit first: every quantity and nutrition value below is entered
          // in this unit, so choosing it up front keeps the form consistent
          // and lets the labels and per-100 helper reflect it (#495).
          Semantics(
            identifier: 'edit-meal-unit-selector',
            child: SegmentedButton<String>(
              segments: _mealUnitButtonSegment,
              selected: {selectedUnit ?? _units[2]},
              onSelectionChanged: (Set<String> newSelection) {
                setState(() {
                  selectedUnit = newSelection.first;
                });
              },
            ),
          ),
          const SizedBox(height: 24),
          TextFormField(
            controller: _mealQuantityTextController,
            inputFormatters: CustomTextInputFormatter.doubleOnly(),
            decoration: InputDecoration(
              labelText: '${S.of(context).mealSizeLabel} ($unitSuffix)',
              border: const OutlineInputBorder(borderRadius: Dimens.borderRadiusM),
            ),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _servingQuantityTextController,
            inputFormatters: CustomTextInputFormatter.doubleOnly(),
            decoration: InputDecoration(
              labelText: '${S.of(context).servingSizeLabelMetric} ($unitSuffix)',
              border: const OutlineInputBorder(borderRadius: Dimens.borderRadiusM),
            ),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _baseQuantityTextController,
            inputFormatters: CustomTextInputFormatter.doubleOnly(),
            decoration: InputDecoration(
                labelText: '${S.of(context).baseQuantityLabel} ($baseUnitSuffix)',
                // The values are stored per 100, so a new base reads every
                // value below per that amount and rescales the ones left as
                // they were. Kept, and said here (#1466).
                helperText: S.of(context).baseQuantityRescaleHelper,
                helperMaxLines: 3,
                border: const OutlineInputBorder(borderRadius: Dimens.borderRadiusM)),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
          ),
          const SizedBox(height: 48),
          Semantics(
            identifier: 'edit-meal-nutrients-mode',
            child: SegmentedButton<bool>(
              segments: [
                ButtonSegment(
                  value: false,
                  label: Text(S.of(context).mealNutrientsPerQtyLabel(
                      _getDisplayQuantity(), baseUnitSuffix)),
                ),
                ButtonSegment(
                  value: true,
                  label: Text(S.of(context).mealNutrientsTotalLabel),
                ),
              ],
              selected: {_isTotal},
              onSelectionChanged: (Set<bool> newSelection) {
                setState(() {
                  _isTotal = newSelection.first;
                });
              },
            ),
          ),
        ],
        const SizedBox(height: 16),
        TextFormField(
          controller: _kcalTextController,
          inputFormatters: CustomTextInputFormatter.doubleOnly(),
          decoration: InputDecoration(
              labelText:
                  '${S.of(context).mealEnergyLabel} ($energyUnitSuffix)',
              helperText: energyHelper,
              border: const OutlineInputBorder(borderRadius: Dimens.borderRadiusM)),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
        ),
        const SizedBox(height: 16),
        TextFormField(
          controller: _carbsTextController,
          inputFormatters: CustomTextInputFormatter.doubleOnly(),
          decoration: InputDecoration(
              labelText: S.of(context).mealCarbsLabel,
              helperText: macroHelper,
              border: const OutlineInputBorder(borderRadius: Dimens.borderRadiusM)),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
        ),
        const SizedBox(height: 16),
        TextFormField(
          controller: _fatTextController,
          inputFormatters: CustomTextInputFormatter.doubleOnly(),
          decoration: InputDecoration(
              labelText: S.of(context).mealFatLabel,
              helperText: macroHelper,
              border: const OutlineInputBorder(borderRadius: Dimens.borderRadiusM)),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
        ),
        const SizedBox(height: 16),
        TextFormField(
          controller: _proteinTextController,
          inputFormatters: CustomTextInputFormatter.doubleOnly(),
          decoration: InputDecoration(
              labelText: S.of(context).mealProteinLabel,
              helperText: macroHelper,
              border: const OutlineInputBorder(borderRadius: Dimens.borderRadiusM)),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
        ),
        if (!isSimple) ...[
          const SizedBox(height: 32),
          Text(
            S.of(context).micronutrientsLabel,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          _buildMicroField(_fiberTextController, S.of(context).fiberLabel, 'g', perQtyHelper),
          const SizedBox(height: 16),
          _buildMicroField(_saturatedFatTextController, S.of(context).saturatedFatLabel, 'g', perQtyHelper),
          const SizedBox(height: 16),
          _buildMicroField(_sugarsTextController, S.of(context).sugarLabel, 'g', perQtyHelper),
          const SizedBox(height: 16),
          _buildMicroField(_sodiumTextController, S.of(context).sodiumLabel, 'mg', perQtyHelper),
          const SizedBox(height: 16),
          _buildMicroField(_calciumTextController, S.of(context).calciumLabel, 'mg', perQtyHelper),
          const SizedBox(height: 16),
          _buildMicroField(_ironTextController, S.of(context).ironLabel, 'mg', perQtyHelper),
          const SizedBox(height: 16),
          _buildMicroField(_potassiumTextController, S.of(context).potassiumLabel, 'mg', perQtyHelper),
          const SizedBox(height: 16),
          _buildMicroField(_magnesiumTextController, S.of(context).magnesiumLabel, 'mg', perQtyHelper),
          const SizedBox(height: 16),
          _buildMicroField(_vitaminDTextController, S.of(context).vitaminDLabel, 'µg', perQtyHelper),
          const SizedBox(height: 16),
          _buildMicroField(_vitaminB12TextController, S.of(context).vitaminB12Label, 'µg', perQtyHelper),
        ],
        if (!_editOnly) ...[
          const SizedBox(height: 24),
          _SaveForLaterField(
            value: _saveForLater,
            onChanged: (newValue) {
              setState(() {
                _saveForLater = newValue;
              });
            },
          ),
        ],
      ],
    );
  }

  Widget _buildMicroField(
    TextEditingController controller,
    String label,
    String unit,
    String? helperText,
  ) {
    return TextFormField(
      controller: controller,
      inputFormatters: CustomTextInputFormatter.doubleOnly(),
      decoration: InputDecoration(
        labelText: label,
        suffixText: unit,
        helperText: helperText,
        border: const OutlineInputBorder(borderRadius: Dimens.borderRadiusM),
      ),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
    );
  }

  /// Returns "0" for empty / whitespace-only text, otherwise the original
  /// string. Used on the Simple-mode save path so a blank macro field is
  /// stored as an explicit 0 — see the surrounding comment at the call
  /// site for why "empty means zero" is the right default in Simple mode.
  String _simpleFieldOrZero(String text) {
    return text.trim().isEmpty ? '0' : text;
  }

  String _getDisplayQuantity() {
    final text = _baseQuantityTextController.text;
    return text.isEmpty ? baseQuantity : text;
  }

  /// The unit shown in the Advanced-mode field labels and the per-100
  /// helper. It follows the unit selector (the first Advanced field) and the
  /// user's metric/imperial setting, built from the existing localized unit
  /// tokens so locales like uk/zh keep their own notation (#495).
  /// [metric] ignores the imperial setting, for the base quantity.
  String _massUnitSuffix(BuildContext context, {bool metric = false}) {
    final s = S.of(context);
    final unit = selectedUnit ?? _units[2];
    if (_usesImperialUnits && !metric) {
      switch (unit) {
        case 'g':
          return s.ozUnit;
        case 'ml':
          return s.flOzUnit;
        default:
          return '${s.ozUnit}/${s.flOzUnit}';
      }
    }
    switch (unit) {
      case 'g':
        return s.gramUnit;
      case 'ml':
        return s.milliliterUnit;
      default:
        return s.gramMilliliterUnit;
    }
  }

  /// Set while a save runs, so a second tap on Save before the first one has
  /// navigated away does nothing. A second run would build the meal again
  /// from the same pre-edit [_mealEntity]: after a barcode clear that is a
  /// fresh internal id matching no entry, and the library got a copy.
  bool _saving = false;

  Future<void> _onSavePressed(bool usesImperialUnits) async {
    if (_saving) return;
    _saving = true;
    try {
      await _save(usesImperialUnits);
    } finally {
      _saving = false;
    }
  }

  Future<void> _save(bool usesImperialUnits) async {
    try {
      // Validate meal name: non-empty and contains at least one letter (#211, #214)
      if (!FoodNameValidator.isValid(_nameTextController.text)) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(S.of(context).mealNameValidationError)));
        return;
      }

      // Validate barcode shape if the user typed or scanned one (#167).
      // Empty is fine — the field is optional. 8-14 digits required;
      // EAN-13 check digit must verify for codes of that exact length.
      final rawBarcode = _barcodeTextController.text.trim();
      if (rawBarcode.isNotEmpty) {
        if (!isBarcodeFormatValid(rawBarcode)) {
          ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(S.of(context).customMealBarcodeInvalid)));
          return;
        }
        if (!isEan13CheckDigitValid(rawBarcode)) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(S.of(context).barcodeInvalidEan13CheckDigit)));
          return;
        }
      }

      final MealEntity newMealEntity;
      if (_formMode == CustomMealFormMode.simple) {
        // Simple mode (#232): the user typed totals for one serving. Convert
        // kJ → kcal if needed, then store using baseQuantity="100" so the
        // entered values land in the per-100g fields without scaling.
        // The earlier "1" here meant factorTo100g resolved to 100, which
        // silently multiplied every typed value by 100 on save — 100 kcal
        // round-tripped to 10000 kcal once the meal was reloaded.
        final usesKjOnSave =
            Provider.of<EnergyUnitProvider>(context, listen: false)
                .usesKilojoules;
        final enteredEnergyRaw = double.tryParse(_kcalTextController.text);
        final storedKcal = _mealEntity.nutriments.energyKcal100;
        final kcalTextForSimple =
            (_isUntouched(_kcalTextController) && storedKcal != null)
            ? storedKcal.toString()
            : (enteredEnergyRaw != null && usesKjOnSave)
            ? UnitCalc.kjToKcal(enteredEnergyRaw).toStringAsFixed(1)
            : _kcalTextController.text;
        // Treat empty Simple-mode macro fields as an explicit zero rather
        // than null. A user filling out a custom meal in Simple mode is the
        // source of truth for that food — many real foods genuinely have
        // zero of one macro (oil, plain meat, egg whites) and leaving the
        // field blank should mean "this food has none", not "I don't know".
        // The previous behaviour persisted null on the per-100g slot, which
        // the meal-detail sheet's _hasRequiredProductInfoMissing() then
        // blocked at log time with a "Product missing required kcal or
        // macronutrients information" message that contradicted the on-
        // screen 0.0 display.
        newMealEntity = _editMealBloc.createNewMealEntity(
          _mealEntity,
          _nameTextController.text,
          _brandsTextController.text,
          "100",
          "100",
          "100",
          _units[2], // g/ml
          _simpleFieldOrZero(kcalTextForSimple),
          _simpleFieldOrZero(_carbsTextController.text),
          _simpleFieldOrZero(_fatTextController.text),
          _simpleFieldOrZero(_proteinTextController.text),
          barcodeOverride: rawBarcode,
          localImagePathOverride: _localImagePath,
          clearLocalImagePath: _localImageCleared && _localImagePath == null,
        );
      } else {
        // Advanced mode: validate nutritional consistency (#213).
        final baseQty =
            double.tryParse(_baseQuantityTextController.text) ?? 100.0;
        // The energy field is rendered in the user's active unit (#177
        // follow-up). Parse it as that unit and immediately fold it back
        // to kcal — every downstream check, every persisted value, and
        // every comparison expects kcal.
        final usesKjOnSave =
            Provider.of<EnergyUnitProvider>(context, listen: false)
                .usesKilojoules;
        final enteredKcal = _enteredKcal(usesKjOnSave);
        final enteredCarbs = double.tryParse(_carbsTextController.text);
        final enteredFat = double.tryParse(_fatTextController.text);
        final enteredProtein = double.tryParse(_proteinTextController.text);

        for (final entry in {
          'Carbs': enteredCarbs,
          'Fat': enteredFat,
          'Protein': enteredProtein,
        }.entries) {
          // The slack is for the scaling to per 100, which can store 11 g of
          // fat per 11 g as 100.00000000000001.
          if (entry.value != null && entry.value! > baseQty + 1e-6) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                content: Text(
                    '${entry.key} cannot exceed base quantity (${baseQty}g/ml)')));
            return;
          }
        }

        if (enteredCarbs != null &&
            enteredFat != null &&
            enteredProtein != null) {
          final totalMacros = enteredCarbs + enteredFat + enteredProtein;
          if (totalMacros > baseQty * 1.05) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                content: Text(
                    'Total macros (${totalMacros.toStringAsFixed(1)}g) exceed base quantity (${baseQty.toStringAsFixed(0)}g)')));
            return;
          }
        }

        // An untouched field gives back the stored value, which the scaling
        // to per 100 can leave just above the limit (900.0000000000001 for
        // a pure fat). The slack is half the one decimal the field shows,
        // per 100: a meal it lets through must pass again once reopened.
        if (enteredKcal != null && enteredKcal > baseQty * 9.0005) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(
                  'Kcal value seems too high for ${baseQty.toStringAsFixed(0)}g/ml')));
          return;
        }

        // Atwater consistency check (#213): warn if entered kcal disagrees
        // with 4·carbs + 4·protein + 9·fat by more than 5%. Non-blocking.
        if (enteredKcal != null &&
            enteredCarbs != null &&
            enteredFat != null &&
            enteredProtein != null) {
          final expectedKcal =
              4 * enteredCarbs + 4 * enteredProtein + 9 * enteredFat;
          final delta = (enteredKcal - expectedKcal).abs();
          final ceiling = math.max(enteredKcal.abs(), expectedKcal.abs());
          if (ceiling > 0 && delta > 0.05 * ceiling) {
            final shouldSaveAnyway = await _showAtwaterWarningDialog();
            if (!mounted) return;
            if (shouldSaveAnyway != true) {
              return;
            }
          }
        }

        // Convert meal size back to metric units if necessary
        final mealUnitForConversion =
            selectedUnit ?? _mealEntity.mealUnit ?? '0';
        final mealQuantity = _quantityTextToSave(
          _mealQuantityTextController,
          // Still with a period for a comma, as the form loads it (9ce962fe).
          _mealEntity.mealQuantity?.withDotDecimal() ?? "",
          usesImperialUnits,
          mealUnitForConversion,
        );
        // The serving quantity is loaded and edited in imperial too (see the
        // initial _convertToImperial above), so it has to fold back to metric
        // on save the same way the meal size does — otherwise an imperial
        // serving value is stored raw into a metric field and drifts further
        // on every reopen (#495).
        final servingQuantity = _quantityTextToSave(
          _servingQuantityTextController,
          _mealEntity.servingQuantity.toStringOrEmpty(),
          usesImperialUnits,
          mealUnitForConversion,
        );

        // Convert total → per-base-qty if in total input mode. kcalText
        // uses the already-kcal-folded value so kJ entries are persisted
        // in kcal regardless of the display unit.
        String kcalText = enteredKcal == null
            ? _kcalTextController.text
            : enteredKcal.toStringOrEmpty();
        String carbsText = _carbsTextController.text;
        String fatText = _fatTextController.text;
        String proteinText = _proteinTextController.text;
        String fiberText = _fiberTextController.text;
        String saturatedFatText = _saturatedFatTextController.text;
        String sugarsText = _sugarsTextController.text;
        String sodiumText = _sodiumTextController.text;
        String calciumText = _calciumTextController.text;
        String ironText = _ironTextController.text;
        String potassiumText = _potassiumTextController.text;
        String magnesiumText = _magnesiumTextController.text;
        String vitaminDText = _vitaminDTextController.text;
        String vitaminB12Text = _vitaminB12TextController.text;
        if (_isTotal) {
          final mealQty = double.tryParse(mealQuantity) ?? 0.0;
          final baseQtyForConversion =
              double.tryParse(_baseQuantityTextController.text) ?? 100.0;
          if (mealQty > 0) {
            String convertTotal(String text) {
              final v = double.tryParse(text);
              if (v == null) return text;
              return ((v / mealQty) * baseQtyForConversion).toString();
            }

            kcalText = convertTotal(kcalText);
            carbsText = convertTotal(carbsText);
            fatText = convertTotal(fatText);
            proteinText = convertTotal(proteinText);
            fiberText = convertTotal(fiberText);
            saturatedFatText = convertTotal(saturatedFatText);
            sugarsText = convertTotal(sugarsText);
            sodiumText = convertTotal(sodiumText);
            calciumText = convertTotal(calciumText);
            ironText = convertTotal(ironText);
            potassiumText = convertTotal(potassiumText);
            magnesiumText = convertTotal(magnesiumText);
            vitaminDText = convertTotal(vitaminDText);
            vitaminB12Text = convertTotal(vitaminB12Text);
          }
        }

        newMealEntity = _editMealBloc.createNewMealEntity(
          _mealEntity,
          _nameTextController.text,
          _brandsTextController.text,
          mealQuantity,
          servingQuantity,
          _baseQuantityTextController.text,
          selectedUnit,
          kcalText,
          carbsText,
          fatText,
          proteinText,
          fiberText: fiberText,
          saturatedFatText: saturatedFatText,
          sugarsText: sugarsText,
          sodiumText: sodiumText,
          calciumText: calciumText,
          ironText: ironText,
          potassiumText: potassiumText,
          magnesiumText: magnesiumText,
          vitaminDText: vitaminDText,
          vitaminB12Text: vitaminB12Text,
          barcodeOverride: rawBarcode,
          localImagePathOverride: _localImagePath,
          clearLocalImagePath: _localImageCleared && _localImagePath == null,
        );
      }

      // Persist custom meal template (#267). Skipped for one-off entries
      // (#249) when the user has turned off "Save for next time" — the
      // intake itself is still logged below, but no template is kept.
      final shouldPersistTemplate = _editOnly || _saveForLater;
      if (newMealEntity.source == MealSourceEntity.custom &&
          shouldPersistTemplate) {
        await _editMealBloc.saveCustomMeal(
          newMealEntity,
          previous: _mealEntity,
        );
        if (!mounted) return;
        await _offerLoggedEntriesUpdate(newMealEntity);
      }

      if (!mounted) return;
      if (_editOnly) {
        Navigator.of(context).pop();
      } else {
        Navigator.of(context).pushNamedAndRemoveUntil(
          NavigationOptions.mealDetailRoute,
          namedRouteOrFirst(NavigationOptions.addMealRoute),
          arguments: MealDetailScreenArguments(
            newMealEntity,
            _intakeTypeEntity,
            _day,
            usesImperialUnits,
            logTray: _logTray,
            editingTrayItem: _editingTrayItem,
          ),
        );
      }
    } catch (exception, stacktrace) {
      log.warning("Error while creating new meal entity");
      Sentry.captureException(exception, stackTrace: stacktrace);

      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(S.of(context).errorMealSave)));
    }
  }

  /// Push a lightweight `MobileScanner` page that returns the first product
  /// barcode it sees, then drop the value into the barcode TextField. The
  /// scan-time validator on the field handles bad codes (8–14 digits,
  /// EAN-13 check digit) — we don't double-validate here so the user can
  /// see and edit the raw scanned value before saving.
  Future<void> _scanBarcodeIntoField() async {
    log.fine('Opening edit-meal barcode scanner');
    final navigator = Navigator.of(context);
    final result = await navigator.push<String?>(
      MaterialPageRoute(builder: (_) => const _EditMealBarcodeScanPage()),
    );
    log.fine('Edit-meal barcode scanner returned: $result');
    if (result == null) return;
    if (!mounted) return;
    setState(() {
      _barcodeTextController.text = result;
    });
    log.fine('Barcode text controller after set: ${_barcodeTextController.text}');
  }

  Widget _buildRemoteMealImage() {
    // A recipe opened here keeps its own photo, read-only (#675).
    final localImagePath = _mealEntity.localImagePath;
    if (localImagePath != null) {
      return ClipOval(
        child: UserImage(
          storedPath: localImagePath,
          width: 120,
          height: 120,
          fallback: const DefaultMealImage(),
        ),
      );
    }
    return ClipOval(
      child: CachedNetworkImage(
        cacheManager: locator<CacheManager>(),
        width: 120,
        height: 120,
        placeholder: (context, string) => const DefaultMealImage(),
        errorWidget: (context, exception, stacktrace) =>
            const DefaultMealImage(),
        fit: BoxFit.cover,
        imageUrl: _mealEntity.mainImageUrl ?? "",
      ),
    );
  }

  Future<void> _onPickMealImage(ImageSource source) async {
    // For custom meals the entity's `code` is a stable UUID seeded at
    // MealEntity.empty() time; we use it as the photo's filename so a
    // re-edit of the same meal lands at the same on-disk slug. If the
    // user has typed a real barcode into the code field, fall back to
    // the entity's original code rather than the in-progress text — the
    // photo identity is the meal, not the barcode.
    final ownerId = _mealEntity.code;
    if (ownerId == null) return;
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(source: source);
      if (picked == null) return;
      final relative = await UserImageStorage.importFrom(
        kind: UserImageKind.meal,
        ownerId: ownerId,
        sourcePath: picked.path,
      );
      await UserImage.photoChanged(relative);
      if (!mounted) return;
      setState(() {
        _localImagePath = relative;
        _localImageCleared = false;
      });
    } catch (e, st) {
      // Pick / encode failure is rare; surfacing a SnackBar from inside
      // the picker flow felt noisier than the failure deserves. The user
      // can simply tap the picker again.
      log.warning('Failed to pick meal image', e, st);
    }
  }

  Future<void> _onRemoveMealImage() async {
    final current = _localImagePath;
    if (current == null) return;
    await UserImageStorage.delete(current);
    await UserImage.photoChanged(current);
    if (!mounted) return;
    setState(() {
      _localImagePath = null;
      _localImageCleared = true;
    });
  }

  Future<bool?> _showAtwaterWarningDialog() {
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(S.of(dialogContext).inconsistentNutritionWarningTitle),
          content: Text(S.of(dialogContext).inconsistentNutritionWarningBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(S.of(dialogContext).inconsistentNutritionWarningEdit),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(
                S.of(dialogContext).inconsistentNutritionWarningSaveAnyway,
              ),
            ),
          ],
        );
      },
    );
  }

  /// Asks whether the diary entries already logged with [saved] take its new
  /// values too, and updates them on a yes (#1467). Anything else, a tap
  /// beside the dialog included, leaves them as logged.
  ///
  /// The meal is saved by now, so a failure here must not read as a failed
  /// save, nor keep the editor open.
  Future<void> _offerLoggedEntriesUpdate(MealEntity saved) async {
    final LoggedMealUpdate? found;
    try {
      found = await _editMealBloc.findLoggedEntries(saved);
    } catch (exception, stacktrace) {
      log.warning('Could not look up the entries logged with a meal');
      Sentry.captureException(exception, stackTrace: stacktrace);
      return;
    }
    if (found == null || !mounted) return;
    if (await _showUpdateEntriesDialog(found) != true) return;

    var updated = false;
    try {
      updated = await _editMealBloc.updateLoggedEntries(saved, found);
    } catch (exception, stacktrace) {
      log.warning('Could not update the entries logged with a meal');
      Sentry.captureException(exception, stackTrace: stacktrace);
    }
    if (updated) {
      locator<HomeBloc>().add(const LoadItemsEvent());
      reloadDiaryAndTrends();
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(S.of(context).editMealUpdateEntriesFailed)),
      );
    }
  }

  Future<bool?> _showUpdateEntriesDialog(LoggedMealUpdate found) {
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final s = S.of(dialogContext);
        return AlertDialog(
          title: Text(s.editMealUpdateEntriesTitle),
          content: SingleChildScrollView(
            child: Text(
              [
                s.editMealUpdateEntriesContent(found.count),
                if (found.servingChanged) s.editMealUpdateEntriesServingNote,
                if (found.otherUnitCount > 0)
                  s.editMealUpdateEntriesOtherUnitNote(found.otherUnitCount),
                if (found.hasOtherProfiles)
                  s.editMealUpdateEntriesOtherProfilesNote,
              ].join('\n\n'),
            ),
          ),
          actions: [
            Semantics(
              identifier: 'edit-meal-entries-keep',
              child: TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: Text(s.editMealUpdateEntriesKeep),
              ),
            ),
            Semantics(
              identifier: 'edit-meal-entries-update',
              child: TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: Text(s.editMealUpdateEntriesAction),
              ),
            ),
          ],
        );
      },
    );
  }

  String? _switchButtonUnit(String? unit) {
    if (!_units.contains(unit)) {
      return _units[2]; // Default to g/ml
    }
    return unit;
  }

  String _convertToImperial(String value, String unit) {
    // A size that is not set shows blank, not 0.00.
    if (value.isEmpty) return value;
    final double quantityValue = double.tryParse(value) ?? 0.0;
    switch (unit) {
      case 'g':
        return (UnitCalc.gToOz(quantityValue)).toStringAsFixed(2);
      case 'ml':
        return (UnitCalc.mlToFlOz(quantityValue)).toStringAsFixed(2);
      default:
        return value;
    }
  }

  String _convertToMetric(String value, String unit) {
    final double quantityValue = double.tryParse(value) ?? 0.0;
    switch (unit) {
      case 'g':
        return (UnitCalc.ozToG(quantityValue)).toStringAsFixed(2);
      case 'ml':
        return (UnitCalc.flOzToMl(quantityValue)).toStringAsFixed(2);
      default:
        return value;
    }
  }
}

class EditMealScreenArguments {
  final DateTime day;
  final MealEntity mealEntity;
  final IntakeTypeEntity intakeTypeEntity;
  final bool usesImperialUnits;
  final bool editOnly;

  /// The add-food screen's "To log" list, handed on to the detail screen a
  /// new food opens in so that it adds there instead of logging.
  final LogTray? logTray;

  /// The row of [logTray] the detail screen was changing, handed back to
  /// the detail screen the save opens so that it still saves over that row.
  final LogTrayItem? editingTrayItem;

  EditMealScreenArguments(
    this.day,
    this.mealEntity,
    this.intakeTypeEntity,
    this.usesImperialUnits, {
    this.editOnly = false,
    this.logTray,
    this.editingTrayItem,
  });
}

/// "Save for next time" toggle shown on the create-and-log path (#249).
/// Defaults to off: the intake is logged today, and the user opts in here
/// to also keep the meal as a reusable template in the custom-meal list.
/// Leaving it off is the right call for one-off entries like a friend's
/// homemade dish or a restaurant meal that won't come back round.
class _SaveForLaterField extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;

  const _SaveForLaterField({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    return AppCard(
      color: palette.surfaceMuted,
      onTap: () => onChanged(!value),
      padding: const EdgeInsets.fromLTRB(
        Dimens.spacing8,
        Dimens.spacing12,
        Dimens.spacing16,
        Dimens.spacing12,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            identifier: 'edit-meal-save-for-later',
            child: Checkbox(
              value: value,
              onChanged: (newValue) => onChanged(newValue ?? false),
            ),
          ),
          const SizedBox(width: Dimens.spacing4),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: Dimens.spacing12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.recipeSaveForLaterLabel,
                    style: Theme.of(context)
                        .textTheme
                        .bodyLarge
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: Dimens.spacing4),
                  Text(
                    s.recipeSaveForLaterDescription,
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: palette.textMuted),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Minimal camera page used by [_EditMealScreenState._scanBarcodeIntoField].
/// Pops itself with the first product barcode it detects, or returns null
/// when the user taps the back button. We keep this private to the edit-meal
/// flow rather than reusing the full ScannerScreen because that screen runs
/// its own lookup-and-route logic that wouldn't fit a "give me the raw
/// string" use case.
class _EditMealBarcodeScanPage extends StatefulWidget {
  const _EditMealBarcodeScanPage();

  @override
  State<_EditMealBarcodeScanPage> createState() =>
      _EditMealBarcodeScanPageState();
}

class _EditMealBarcodeScanPageState extends State<_EditMealBarcodeScanPage>
    with WidgetsBindingObserver {
  static final _log = Logger('EditMealBarcodeScan');
  final MobileScannerController _controller = MobileScannerController();
  bool _done = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_controller.value.hasCameraPermission) return;
    switch (state) {
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        unawaited(_controller.stop());
      case AppLifecycleState.resumed:
        unawaited(_controller.start());
      case AppLifecycleState.inactive:
        break;
    }
  }

  void _onDetect(BarcodeCapture capture) {
    _log.fine('onDetect: ${capture.barcodes.length} barcodes; '
        'types=${capture.barcodes.map((b) => b.type.name).toList()}; '
        'rawValues=${capture.barcodes.map((b) => b.rawValue).toList()}');
    if (_done) return;
    for (final b in capture.barcodes) {
      // Accept any non-null raw value. ML Kit's type classifier is reliable
      // for QR / data-matrix but sometimes labels a valid retail barcode as
      // `BarcodeType.unknown` depending on print quality and camera angle —
      // filtering strictly by `BarcodeType.product` was silently dropping
      // those. The save-time validator on the edit-meal screen does the
      // real "is this a valid barcode" check.
      final raw = b.rawValue;
      if (raw != null && raw.isNotEmpty) {
        _log.fine('Popping with rawValue=$raw (type=${b.type.name})');
        _done = true;
        Navigator.of(context).pop(raw);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(S.of(context).customMealBarcodeScanButton)),
      body: MobileScanner(controller: _controller, onDetect: _onDetect),
    );
  }
}
