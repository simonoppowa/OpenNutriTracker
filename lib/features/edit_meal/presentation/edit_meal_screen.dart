import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/kept_barcode_entity.dart';
import 'package:opennutritracker/core/domain/usecase/update_logged_meal_usecase.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:opennutritracker/core/presentation/widgets/ai_estimate_label.dart';
import 'package:opennutritracker/core/presentation/widgets/app_card.dart';
import 'package:opennutritracker/core/presentation/user_image_edit.dart';
import 'package:opennutritracker/core/presentation/widgets/user_image.dart';
import 'package:opennutritracker/core/presentation/widgets/user_image_picker_tile.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/barcode_validator.dart';
import 'package:opennutritracker/core/utils/try_camera.dart';
import 'package:opennutritracker/core/utils/user_image_storage.dart';
import 'package:opennutritracker/core/utils/calc/unit_calc.dart';
import 'package:opennutritracker/core/utils/custom_text_input_formatter.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/core/utils/food_name_validator.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/core/utils/navigation_predicates.dart';
import 'package:opennutritracker/core/utils/reload_diary_and_trends.dart';
import 'package:opennutritracker/features/add_meal/presentation/log_time.dart';
import 'package:opennutritracker/features/add_meal/presentation/log_tray.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/edit_meal/util/extra_nutrient.dart';
import 'package:opennutritracker/features/edit_meal/domain/usecase/read_nutrition_label_usecase.dart';
import 'package:opennutritracker/features/edit_meal/presentation/bloc/edit_meal_bloc.dart';
import 'package:opennutritracker/features/edit_meal/presentation/widgets/default_meal_image.dart';
import 'package:opennutritracker/features/edit_meal/presentation/widgets/label_scan_button.dart';
import 'package:opennutritracker/features/edit_meal/presentation/widgets/salt_field.dart';
import 'package:opennutritracker/features/edit_meal/util/nutrient_field_scaler.dart';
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
  /// A gap this small between the typed energy and the macros is rounding on
  /// the label, however large it is in percent: a diet drink says 1 kcal and
  /// 0 g of everything. Scaled down where the values are for less than 100.
  static const double _labelRoundingKcal = 5;

  final log = Logger('EditMealScreen');
  late MealEntity _mealEntity;
  late DateTime _day;
  LogTime? _logTime;
  late IntakeTypeEntity _intakeTypeEntity;
  late bool _usesImperialUnits;
  LogTray? _logTray;
  LogTrayItem? _editingTrayItem;
  KeptBarcodeEntity? _keptBarcode;

  late bool _editOnly;
  late bool _replacesDetail;

  /// The meal as this form last put it into the library. The form stays open
  /// under the detail screen, so it can be saved again: the next save has to
  /// replace this one, even when it changes the barcode (#2002).
  MealEntity? _savedMeal;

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

  /// Simple mode's "Weight of one serving" (#1751), in g or ml, or in oz or
  /// fl oz. Simple shows the nutrients of one serving and Advanced those of
  /// its base quantity, so the fields are rescaled between the two.
  final _servingWeightTextController = TextEditingController();
  final _nutrientScaler = NutrientFieldScaler();

  /// True while Advanced holds the totals of a serving without a weight.
  bool _servingHasNoWeight = false;

  late final _nutrientControllers = [
    _kcalTextController,
    _carbsTextController,
    _fatTextController,
    _proteinTextController,
    _fiberTextController,
    _saturatedFatTextController,
    _sugarsTextController,
    _sodiumTextController,
    _calciumTextController,
    _ironTextController,
    _potassiumTextController,
    _magnesiumTextController,
    _vitaminDTextController,
    _vitaminB12TextController,
  ];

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
  /// the user switches the energy unit in Settings mid-edit we can
  /// re-display the same underlying energy in the new unit. `null` until
  /// the first build seeds the field.
  EnergyUnit? _lastRenderedEnergyUnit;

  // #64 follow-up: user-attached photo for a custom meal. Starts as
  // _mealEntity.localImagePath but is held separately so the picker
  // can update the on-screen preview before the parent entity is
  // rebuilt at save time.
  late final UserImageEdit _image;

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
    _logTime = args.logTime;
    _intakeTypeEntity = args.intakeTypeEntity;
    _usesImperialUnits = args.usesImperialUnits;
    _editOnly = args.editOnly;
    _replacesDetail = args.replacesDetail;
    _logTray = args.logTray;
    _editingTrayItem = args.editingTrayItem;
    _keptBarcode = args.keptBarcode;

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
        _mealEntity.isCountedInServings
            ? ""
            : _mealEntity.servingQuantity.toStringOrEmpty();
    _servingHasNoWeight = _mealEntity.isCountedInServings;
    // Seed the energy field in the user's currently-selected unit (#177
    // follow-up). Storage stays kcal — we only translate at the edges.
    final energyUnitOnLoad =
        Provider.of<EnergyUnitProvider>(context, listen: false).energyUnit;
    _showKcal(_mealEntity.nutriments.energyKcal100, energyUnitOnLoad);
    _lastRenderedEnergyUnit = energyUnitOnLoad;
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
    // For custom meals the entity's `code` is a stable UUID seeded at
    // MealEntity.empty() time; we use it as the photo's filename so a
    // re-edit of the same meal lands at the same on-disk slug. If the
    // user has typed a real barcode into the code field, fall back to
    // the entity's original code rather than the in-progress text — the
    // photo identity is the meal, not the barcode. Without a code nothing
    // can be picked.
    _image = UserImageEdit(
      kind: UserImageKind.meal,
      ownerId: _mealEntity.code ?? '',
      stored: _mealEntity.localImagePath,
    );
    selectedUnit = _switchButtonUnit(_mealEntity.mealUnit);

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
    _image.close();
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
    _servingWeightTextController.dispose();
    // Do not close _editMealBloc here if provided as a singleton by locator.
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Watch the energy-unit provider so the form reacts when the user
    // picks another one in Settings while this screen is open.
    final energyUnit = context.watch<EnergyUnitProvider>().energyUnit;
    _maybeReinterpretKcalField(energyUnit);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    // The Scaffold fills the screen so its canvas colour paints behind the
    // status bar and the home indicator. A SafeArea around it left those
    // insets unpainted, and they showed black (#819). The AppBar clears the
    // status bar, and the SafeArea on the body keeps the form clear of the
    // home indicator.
    return Scaffold(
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
          // Only a custom meal's values are the user's to type, so only there
          // is a label read into them.
          if (_mealEntity.source == MealSourceEntity.custom)
            LabelScanButton(onRead: _fillFromLabel),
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
      body: SafeArea(
        top: false,
        child: BlocBuilder<EditMealBloc, EditMealState>(
          bloc: _editMealBloc,
          builder: (BuildContext context, EditMealState state) {
            if (state is EditMealLoadingState) {
              return _getLoadingContent();
            } else if (state is EditMealLoadedState) {
              if (!_formModeHydrated) {
                // Only a custom food shows the Simple / Advanced toggle;
                // everything else opens the advanced form.
                _formMode = _mealEntity.source == MealSourceEntity.custom
                    ? state.formMode
                    : CustomMealFormMode.advanced;
                _formModeHydrated = true;
                if (_formMode == CustomMealFormMode.simple) _enterSimpleMode();
              }
              return _getLoadedContent(state.usesImperialUnits, energyUnit);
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
  void _maybeReinterpretKcalField(EnergyUnit energyUnit) {
    final lastRendered = _lastRenderedEnergyUnit;
    if (lastRendered == null || lastRendered == energyUnit) {
      _lastRenderedEnergyUnit = energyUnit;
      return;
    }
    final current = _enteredKcal(lastRendered);
    if (current != null) {
      _showKcal(current, energyUnit);
    } else {
      // Cleared: what it showed before was in the other unit, so the same
      // digits typed now are another energy.
      _nutrientScaler.hold(_kcalTextController, null);
    }
    _lastRenderedEnergyUnit = energyUnit;
  }

  /// Show a kcal value in the energy field, in the active unit. One decimal
  /// place is plenty for an input field; the exact value is kept behind it,
  /// or saving a food untouched would change its energy.
  void _showKcal(double? kcal, EnergyUnit energyUnit) {
    _kcalTextController.text = "";
    if (kcal == null) return;
    final display = energyUnit.fromKcal(kcal);
    _kcalTextController.text =
        double.parse(display.toStringAsFixed(1)).toStringOrEmpty();
    _nutrientScaler.hold(_kcalTextController, display);
  }

  /// The energy field in kcal: exact while untouched, else as typed, where
  /// kJ and Wh round to one decimal of a kcal. Null for a blank field.
  double? _enteredKcal(EnergyUnit energyUnit) {
    final text = _nutrientScaler.textOf(_kcalTextController);
    final entered = double.tryParse(text);
    if (entered == null || energyUnit == EnergyUnit.kcal) return entered;
    final edited = _nutrientScaler.isEdited(_kcalTextController);
    // The stored energy itself, which another unit and back can leave a
    // rounding error off (#1466).
    final stored = _mealEntity.nutriments.energyKcal100;
    if (!edited && stored != null && entered == energyUnit.fromKcal(stored)) {
      return stored;
    }
    final kcal = energyUnit.toKcal(entered);
    return double.parse(
      edited ? kcal.toStringAsFixed(1) : kcal.toStringAsPrecision(12),
    );
  }

  /// The amount Advanced's nutrient fields are for, as text to save. Totals
  /// of a serving without a weight are for whatever size is then filled in.
  String get _advancedBaseText {
    final base = _baseQuantityTextController.text;
    if (base.isNotEmpty || !_servingHasNoWeight) return base;
    return [
      _metricSizeText(_servingQuantityTextController),
      _metricSizeText(_mealQuantityTextController),
    ].firstWhere((size) => _positive(size) != null, orElse: () => '');
  }

  /// Whether Advanced still holds the totals of a serving without a weight,
  /// with no size filled in that would give them one.
  bool get _advancedCountsServings =>
      _servingHasNoWeight &&
      _baseQuantityTextController.text.isEmpty &&
      _advancedBaseText.isEmpty;

  /// A size field in metric. An imperial one is rounded for display, so while
  /// it still shows the stored size, that size is used (#1466). After a unit
  /// change the shown number is read in the new unit. Blank is "not set",
  /// which the conversion would turn into 0.
  String _metricSizeText(TextEditingController controller) {
    final text = controller.text;
    if (text.trim().isEmpty) return '';
    if (!_usesImperialUnits) return text;
    final stored = controller == _mealQuantityTextController
        ? _mealEntity.mealQuantity?.withDotDecimal() ?? ''
        : _mealEntity.servingQuantity.toStringOrEmpty();
    if (selectedUnit == _switchButtonUnit(_mealEntity.mealUnit) &&
        text == _convertToImperial(stored, _mealEntity.mealUnit ?? '0')) {
      return stored;
    }
    return _convertToMetric(text, selectedUnit ?? _units[2]);
  }

  /// The pack size in metric, which "Total amount" values are for. Null when
  /// it is blank, 0 or no number.
  double? get _packSize =>
      _positive(_metricSizeText(_mealQuantityTextController));

  bool get _totalHasNoPack => _isTotal && _packSize == null;

  static double? _positive(String text) {
    final value = text.toDoubleOrNull();
    return value != null && value > 0 ? value : null;
  }

  /// A whole number without the ".0" that toString gives it.
  static String _plain(double value) =>
      value.toString().replaceFirst(RegExp(r'\.0$'), '');

  /// The unit a weight typed in Simple mode is stored in.
  String get _servingWeightUnit => selectedUnit == 'ml' ? 'ml' : 'g';

  bool get _servingWeightEdited =>
      _nutrientScaler.isEdited(_servingWeightTextController);

  /// The weight of one serving in g or ml, or null when it is blank or not a
  /// weight; [_servingWeightInvalid] tells those apart.
  double? get _servingWeight {
    if (!_servingWeightEdited) {
      return _nutrientScaler.exactOf(_servingWeightTextController);
    }
    final text = _servingWeightTextController.text;
    if (_positive(text) == null) return null;
    return _positive(
      _usesImperialUnits ? _convertToMetric(text, _servingWeightUnit) : text,
    );
  }

  bool get _servingWeightInvalid =>
      _servingWeightTextController.text.trim().isNotEmpty &&
      _servingWeight == null;

  /// The weight in a serving size that is only text, such as "1 slice (30 g)".
  double? get _servingWeightInText {
    final weight = _mealEntity.servingQuantity == null
        ? _mealEntity.scalableServingQuantity
        : null;
    return weight != null && weight > 0 ? weight : null;
  }

  /// Fills Simple mode's fields from Advanced's: the weight of a serving, and
  /// the nutrients of that serving. A food without a serving size shows the
  /// amount its values are for, which is what they stay true for.
  void _enterSimpleMode() {
    final hasNutrients = _nutrientControllers.any((c) => c.text.isNotEmpty);
    final total = _isTotal ? _packSize : null;
    final base = total ?? _positive(_advancedBaseText) ?? 100;
    final weight = _advancedCountsServings
        ? null
        : _positive(_metricSizeText(_servingQuantityTextController)) ??
              _servingWeightInText ??
              (hasNutrients ? base : null);
    _servingWeightTextController.text = weight == null
        ? ''
        : _usesImperialUnits
        ? _convertToImperial(weight.toString(), _servingWeightUnit)
        : _plain(weight);
    _nutrientScaler.hold(_servingWeightTextController, weight);
    if (weight != null) {
      _nutrientScaler.scale(_nutrientControllers, weight / base);
    }
  }

  /// The way back: the nutrients per 100, and the weight as the serving size.
  void _enterAdvancedMode() {
    final weight = _servingWeight;
    _servingHasNoWeight =
        weight == null &&
        (_mealEntity.isCountedInServings ||
            _nutrientControllers.any((c) => c.text.isNotEmpty));
    if (weight != null) {
      _nutrientScaler.scale(_nutrientControllers, 100 / weight);
    }
    _writeServingWeightToSizes();
    _baseQuantityTextController.clear();
    _isTotal = false;
  }

  /// Puts an edited weight into the size fields. The meal size follows unless
  /// it was a size of its own, such as a package of several servings.
  void _writeServingWeightToSizes() {
    if (!_servingWeightEdited) return;
    final weight = _servingWeight;
    final weightText = weight == null ? '' : _plain(weight);
    final mealSize = _metricSizeText(_mealQuantityTextController);
    final keepsMealSize =
        weight != null &&
        _positive(mealSize) != null &&
        _positive(mealSize) !=
            _positive(_metricSizeText(_servingQuantityTextController));
    selectedUnit = weight == null ? _units[2] : _servingWeightUnit;
    String shown(String metric) => _usesImperialUnits && metric.isNotEmpty
        ? _convertToImperial(metric, selectedUnit!)
        : metric;
    _servingQuantityTextController.text = shown(weightText);
    _mealQuantityTextController.text = shown(
      keepsMealSize ? mealSize : weightText,
    );
  }

  void _showServingWeightInvalid() => ScaffoldMessenger.of(context)
      .showSnackBar(
        SnackBar(content: Text(S.of(context).customMealServingWeightInvalid)),
      );

  /// Names the field, which can be scrolled out of view.
  void _showTotalHasNoPack() {
    final s = S.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${s.mealSizeLabel}: ${s.bulkAddRowQuantityTooSmall}'),
      ),
    );
  }

  /// Fills the form from a nutrition label: what the label printed replaces
  /// the field, and everything else stays as typed. A barcode already in the
  /// form stays too — the scanner read it, and reads it better than a model
  /// reads a photo of one.
  ///
  /// A label prints per 100 g, so values switch the form to Advanced with
  /// base quantity 100. A serving alone goes where the open form shows it.
  void _fillFromLabel(NutritionLabelReading reading) {
    final energyUnit = Provider.of<EnergyUnitProvider>(
      context,
      listen: false,
    ).energyUnit;
    var filled = 0;
    void put(TextEditingController controller, String? text) {
      if (text == null) return;
      controller.text = text;
      filled++;
    }

    setState(() {
      put(_nameTextController, reading.name);
      put(_brandsTextController, reading.brand);
      if (_barcodeTextController.text.trim().isEmpty) {
        put(_barcodeTextController, reading.barcode);
      }
      if (reading.per100.isNotEmpty) _makeFieldsPer100();
      final serving = reading.servingGrams;
      if (serving != null) {
        final simple = _usesSimpleForm;
        final unit = simple ? _servingWeightUnit : selectedUnit ?? _units[2];
        put(
          simple
              ? _servingWeightTextController
              : _servingQuantityTextController,
          _usesImperialUnits
              ? _convertToImperial(serving.toString(), unit)
              : _plain(serving),
        );
      }
      for (final MapEntry(:key, :value) in reading.per100.entries) {
        if (key == 'energyKcal') {
          _showKcal(value, energyUnit);
          filled++;
          continue;
        }
        final controller = _labelController(key);
        if (controller == null) continue;
        put(controller, _plain(value));
        _nutrientScaler.hold(controller, value);
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(S.of(context).customMealLabelScanFilled(filled))),
    );
  }

  /// Makes every nutrient field one for 100 g or ml, so a label's values can
  /// stand beside typed ones. What was typed for another base quantity is
  /// converted. Totals of a pack, or of a serving without a weight, are
  /// cleared: beside the label's values they would read as per 100.
  void _makeFieldsPer100() {
    if (_usesSimpleForm) _enterAdvancedMode();
    if (_isTotal || _advancedCountsServings) {
      for (final controller in _nutrientControllers) {
        controller.clear();
        _nutrientScaler.hold(controller, null);
      }
    } else {
      final base = _positive(_advancedBaseText) ?? 100;
      _nutrientScaler.scale(_nutrientControllers, 100 / base);
    }
    _servingHasNoWeight = false;
    _isTotal = false;
    _baseQuantityTextController.text = '100';
    _formMode = CustomMealFormMode.advanced;
  }

  /// The field a [nutritionLabelUnits] key fills, energy aside.
  TextEditingController? _labelController(String key) => switch (key) {
    'carbs' => _carbsTextController,
    'fat' => _fatTextController,
    'protein' => _proteinTextController,
    'fiber' => _fiberTextController,
    'saturatedFat' => _saturatedFatTextController,
    'sugars' => _sugarsTextController,
    'sodium' => _sodiumTextController,
    'calcium' => _calciumTextController,
    'iron' => _ironTextController,
    'potassium' => _potassiumTextController,
    'magnesium' => _magnesiumTextController,
    'vitaminD' => _vitaminDTextController,
    'vitaminB12' => _vitaminB12TextController,
    _ => null,
  };

  Widget _getLoadingContent() {
    return const Center(child: CircularProgressIndicator());
  }

  /// A counted AI estimate always gets the per-serving form: the size and
  /// unit fields would show its placeholder 100 as a weight, and their limits
  /// per 100 g would refuse an ordinary large serving (#1640).
  bool get _usesSimpleForm =>
      _formMode == CustomMealFormMode.simple || _mealEntity.isCountedEstimate;

  Widget _getLoadedContent(bool usesImperialUnits, EnergyUnit energyUnit) {
    final isSimple = _usesSimpleForm;
    final energyUnitSuffix = energyUnit.label(S.of(context));
    // The mass unit every Advanced field is read in, following the unit
    // selector (now the first Advanced field) so the labels and the per-100
    // helper all track the user's choice (#495).
    final unitSuffix = _massUnitSuffix(context);
    // Only the sizes are converted from imperial. The amount the nutrition
    // is per is read as g or ml, so it is labelled that way too.
    final baseUnitSuffix = _massUnitSuffix(context, metric: true);
    final String perQtyLabel = _advancedCountsServings
        ? S.of(context).perServingLabel
        : S.of(context).mealNutrientsPerQtyLabel(
            _getDisplayQuantity(),
            _sizeIsBase ? unitSuffix : baseUnitSuffix,
          );
    final String advancedHelper = _isTotal
        ? S.of(context).mealNutrientsTotalLabel
        : perQtyLabel;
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
              imagePath: _image.shown,
              onPickFromGallery: () => _onPickMealImage(ImageSource.gallery),
              onTakePhoto: () => _onPickMealImage(ImageSource.camera),
              onRemove: _onRemoveMealImage,
            ),
          )
        else
          Center(child: _buildRemoteMealImage()),
        if (_mealEntity.isAiEstimate) ...[
          const SizedBox(height: 16),
          const Center(child: AiEstimateLabel()),
        ],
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
                final toSimple = newMode == CustomMealFormMode.simple;
                // Without a readable weight the totals cannot be converted.
                if (!toSimple && _servingWeightInvalid) {
                  _showServingWeightInvalid();
                  return;
                }
                if (toSimple &&
                    _totalHasNoPack &&
                    _nutrientControllers.any((c) => c.text.isNotEmpty)) {
                  _showTotalHasNoPack();
                  return;
                }
                setState(() {
                  toSimple ? _enterSimpleMode() : _enterAdvancedMode();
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
        if (isSimple) ...[
          const SizedBox(height: 16),
          Semantics(
            identifier: 'edit-meal-serving-weight',
            child: TextFormField(
              controller: _servingWeightTextController,
              inputFormatters: CustomTextInputFormatter.doubleOnly(),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: S
                    .of(context)
                    .customMealServingWeightLabel(
                      _massUnitSuffix(context, unit: _servingWeightUnit),
                    ),
                helperText: S.of(context).customMealServingWeightHelper,
                helperMaxLines: 3,
                errorText: _servingWeightInvalid
                    ? S.of(context).customMealServingWeightInvalid
                    : null,
                errorMaxLines: 3,
                border: const OutlineInputBorder(
                  borderRadius: Dimens.borderRadiusM,
                ),
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
            ),
          ),
        ],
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
            onChanged: _onSizeChanged,
            inputFormatters: CustomTextInputFormatter.doubleOnly(),
            decoration: InputDecoration(
              labelText: '${S.of(context).mealSizeLabel} ($unitSuffix)',
              errorText: _totalHasNoPack
                  ? S.of(context).bulkAddRowQuantityTooSmall
                  : null,
              errorMaxLines: 3,
              border: const OutlineInputBorder(borderRadius: Dimens.borderRadiusM),
            ),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _servingQuantityTextController,
            onChanged: _onSizeChanged,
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
            onChanged: _onSizeChanged,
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
                  label: Text(perQtyLabel),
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
          for (final nutrient in ExtraNutrient.values) ...[
            if (nutrient != ExtraNutrient.values.first)
              const SizedBox(height: 16),
            Semantics(
              identifier: 'edit-meal-${nutrient.identifier}',
              child: _buildMicroField(
                _extraNutrientController(nutrient),
                nutrient.label(S.of(context)),
                nutrient.unit(S.of(context)),
                perQtyHelper,
              ),
            ),
            if (nutrient == ExtraNutrient.sodium) ...[
              const SizedBox(height: 16),
              SaltField(
                sodiumController: _sodiumTextController,
                decoration: _microDecoration(S.of(context).saltLabel, 'g', perQtyHelper),
              ),
            ],
          ],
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

  TextEditingController _extraNutrientController(ExtraNutrient nutrient) =>
      switch (nutrient) {
        ExtraNutrient.fiber => _fiberTextController,
        ExtraNutrient.saturatedFat => _saturatedFatTextController,
        ExtraNutrient.sugars => _sugarsTextController,
        ExtraNutrient.sodium => _sodiumTextController,
        ExtraNutrient.calcium => _calciumTextController,
        ExtraNutrient.iron => _ironTextController,
        ExtraNutrient.potassium => _potassiumTextController,
        ExtraNutrient.magnesium => _magnesiumTextController,
        ExtraNutrient.vitaminD => _vitaminDTextController,
        ExtraNutrient.vitaminB12 => _vitaminB12TextController,
      };

  Widget _buildMicroField(
    TextEditingController controller,
    String label,
    String unit,
    String? helperText,
  ) {
    return TextFormField(
      controller: controller,
      inputFormatters: CustomTextInputFormatter.doubleOnly(),
      decoration: _microDecoration(label, unit, helperText),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
    );
  }

  InputDecoration _microDecoration(
    String label,
    String unit,
    String? helperText,
  ) => InputDecoration(
    labelText: label,
    suffixText: unit,
    helperText: helperText,
    border: const OutlineInputBorder(borderRadius: Dimens.borderRadiusM),
  );

  /// Returns "0" for empty / whitespace-only text, otherwise the original
  /// string. Used on the Simple-mode save path so a blank macro field is
  /// stored as an explicit 0 — see the surrounding comment at the call
  /// site for why "empty means zero" is the right default in Simple mode.
  String _simpleFieldOrZero(String text) {
    return text.trim().isEmpty ? '0' : text;
  }

  /// Whether the nutrients are for one of the sizes, not a base quantity.
  bool get _sizeIsBase =>
      _baseQuantityTextController.text.isEmpty && _advancedBaseText.isNotEmpty;

  String _getDisplayQuantity() {
    var text = _baseQuantityTextController.text;
    if (_sizeIsBase) {
      // The size itself, as its field shows it.
      text = _positive(_servingQuantityTextController.text) != null
          ? _servingQuantityTextController.text
          : _mealQuantityTextController.text;
    }
    return text.isEmpty ? baseQuantity : text;
  }

  /// A size can be what the nutrients are for, and then their labels name it.
  void _onSizeChanged(String _) => setState(() {});

  /// The unit shown in the Advanced-mode field labels and the per-100
  /// helper. It follows the unit selector (the first Advanced field) and the
  /// user's metric/imperial setting, built from the existing localized unit
  /// tokens so locales like uk/zh keep their own notation (#495).
  /// [metric] ignores the imperial setting, for the base quantity.
  String _massUnitSuffix(
    BuildContext context, {
    String? unit,
    bool metric = false,
  }) {
    final s = S.of(context);
    unit ??= selectedUnit ?? _units[2];
    if (_usesImperialUnits && !metric) {
      switch (unit) {
        case 'g':
          return s.ozUnit;
        case 'ml':
          return s.flOzUnit;
        // A size in g/ml is not converted, so it stays labelled that way.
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
      // The meal built below holds the path of the picture.
      if (_image.importing case final importing?) {
        await importing;
        if (!mounted) return;
      }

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

      // Persist custom meal template (#267). Skipped for one-off entries
      // (#249) when the user has turned off "Save for next time" — the
      // intake itself is still logged below, but no template is kept. A
      // corrected database food is kept too, as a custom meal (#506); recipes
      // have a library of their own. An AI estimate is not: as a custom meal
      // it would no longer say that it is one (#1640).
      final shouldPersistTemplate =
          _mealEntity.source != MealSourceEntity.recipe &&
          !_mealEntity.isAiEstimate &&
          (_editOnly || _saveForLater);
      // Only a picture the food had when the form opened is in use elsewhere,
      // not one that an earlier save of this form stored.
      final keepStoredImage =
          !shouldPersistTemplate && _mealEntity.localImagePath != null;

      final MealEntity newMealEntity;
      if (_usesSimpleForm) {
        // Simple mode (#232): the user typed totals for one serving. Convert
        // energy to kcal if needed, then store them per 100 with the weight of
        // the serving as the base quantity. Without a weight the food is counted
        // in servings only, and no weight is made up for it (#1751).
        if (_servingWeightInvalid) {
          _showServingWeightInvalid();
          return;
        }
        final weight = _servingWeight;
        _writeServingWeightToSizes();
        final energyUnitOnSave =
            Provider.of<EnergyUnitProvider>(context, listen: false).energyUnit;
        final kcalTextForSimple =
            _enteredKcal(energyUnitOnSave)?.toString() ??
            _kcalTextController.text;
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
        //
        // A counted AI estimate keeps its own unit, which is what marks its
        // 100 as a placeholder, and a field emptied there stays unknown.
        final counted = _mealEntity.isCountedEstimate;
        String field(String text) => counted ? text : _simpleFieldOrZero(text);
        newMealEntity = _editMealBloc.createNewMealEntity(
          _mealEntity,
          _nameTextController.text,
          _brandsTextController.text,
          _metricSizeText(_mealQuantityTextController),
          _metricSizeText(_servingQuantityTextController),
          weight.toStringOrEmpty(),
          selectedUnit,
          field(kcalTextForSimple),
          field(_nutrientScaler.textOf(_carbsTextController)),
          field(_nutrientScaler.textOf(_fatTextController)),
          field(_nutrientScaler.textOf(_proteinTextController)),
          // Not shown in Simple, but for one serving like the rest.
          fiberText: _nutrientScaler.textOf(_fiberTextController),
          saturatedFatText: _nutrientScaler.textOf(_saturatedFatTextController),
          sugarsText: _nutrientScaler.textOf(_sugarsTextController),
          sodiumText: _nutrientScaler.textOf(_sodiumTextController),
          calciumText: _nutrientScaler.textOf(_calciumTextController),
          ironText: _nutrientScaler.textOf(_ironTextController),
          potassiumText: _nutrientScaler.textOf(_potassiumTextController),
          magnesiumText: _nutrientScaler.textOf(_magnesiumTextController),
          vitaminDText: _nutrientScaler.textOf(_vitaminDTextController),
          vitaminB12Text: _nutrientScaler.textOf(_vitaminB12TextController),
          countedInServings: weight == null,
          asOwnFood: shouldPersistTemplate,
          barcodeOverride: rawBarcode,
          localImagePathOverride: _image.pathToSave(
            keepStored: keepStoredImage,
          ),
          clearLocalImagePath: _image.shown == null,
        );
      } else {
        // Advanced mode: validate nutritional consistency (#213).
        if (_totalHasNoPack) {
          _showTotalHasNoPack();
          return;
        }
        final packSize = _isTotal ? _packSize : null;
        final countsServings = _advancedCountsServings;
        // Totals are converted to per 100 below, whatever the base says.
        final baseText = packSize != null ? '100' : _advancedBaseText;
        // Without a weight there is no amount to hold the values against.
        final baseQty = countsServings
            ? double.infinity
            : packSize ?? double.tryParse(baseText) ?? 100.0;
        // The energy field is rendered in the user's active unit (#177
        // follow-up). Parse it as that unit and immediately fold it back
        // to kcal — every downstream check, every persisted value, and
        // every comparison expects kcal.
        final energyUnitOnSave =
            Provider.of<EnergyUnitProvider>(context, listen: false).energyUnit;
        final enteredKcal = _enteredKcal(energyUnitOnSave);
        // The exact values where switching from Simple rescaled the fields.
        String carbsText = _nutrientScaler.textOf(_carbsTextController);
        String fatText = _nutrientScaler.textOf(_fatTextController);
        String proteinText = _nutrientScaler.textOf(_proteinTextController);
        final enteredCarbs = double.tryParse(carbsText);
        final enteredFat = double.tryParse(fatText);
        final enteredProtein = double.tryParse(proteinText);

        final s = S.of(context);
        final numbers = NumberFormat(
          '0.##',
          Localizations.localeOf(context).toString(),
        );

        for (final entry in {
          s.mealCarbsLabel: enteredCarbs,
          s.mealFatLabel: enteredFat,
          s.mealProteinLabel: enteredProtein,
        }.entries) {
          // The slack is for the scaling to per 100, which can store 11 g of
          // fat per 11 g as 100.00000000000001.
          if (entry.value != null && entry.value! > baseQty + 1e-6) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  s.mealMacroExceedsBaseQuantity(
                    entry.key,
                    numbers.format(baseQty),
                  ),
                ),
              ),
            );
            return;
          }
        }

        if (enteredCarbs != null &&
            enteredFat != null &&
            enteredProtein != null) {
          final totalMacros = enteredCarbs + enteredFat + enteredProtein;
          // The same slack as above.
          if (totalMacros > baseQty * 1.05 + 1e-6) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  s.mealTotalMacrosExceedBaseQuantity(
                    numbers.format(totalMacros),
                    numbers.format(baseQty),
                  ),
                ),
              ),
            );
            return;
          }
        }

        // An untouched field gives back the stored value, which the scaling
        // to per 100 can leave just above the limit (900.0000000000001 for
        // a pure fat). The slack is half the one decimal the field shows,
        // per 100: a meal it lets through must pass again once reopened.
        if (enteredKcal != null && enteredKcal > baseQty * 9.0005) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                s.mealEnergyTooHighForBaseQuantity(numbers.format(baseQty)),
              ),
            ),
          );
          return;
        }

        // Atwater consistency check (#213): warn if entered kcal disagrees
        // with 4·carbs + 4·protein + 9·fat by more than labels normally do
        // (#1750). Non-blocking.
        if (enteredKcal != null &&
            enteredCarbs != null &&
            enteredFat != null &&
            enteredProtein != null) {
          final expectedKcal =
              4 * enteredCarbs + 4 * enteredProtein + 9 * enteredFat;
          final delta = (enteredKcal - expectedKcal).abs();
          final tolerance = math.max(
            _labelRoundingKcal * math.min(1, baseQty / 100),
            atwaterEnergyTolerance * enteredKcal,
          );
          if (delta > tolerance) {
            final shouldSaveAnyway = await _showAtwaterWarningDialog(
              expectedKcal: expectedKcal,
              energyUnit: energyUnitOnSave,
            );
            if (!mounted) return;
            if (shouldSaveAnyway != true) {
              return;
            }
          }
        }

        // Convert meal size back to metric units if necessary. The serving
        // quantity is loaded and edited in imperial too (see the initial
        // _convertToImperial above), so it has to fold back to metric on save
        // the same way — otherwise an imperial serving value is stored raw
        // into a metric field and drifts further on every reopen (#495).
        final mealQuantity = _metricSizeText(_mealQuantityTextController);
        final servingQuantity = _metricSizeText(_servingQuantityTextController);

        // Convert total → per 100 if in total input mode. kcalText
        // uses the already-kcal-folded value so kJ entries are persisted
        // in kcal regardless of the display unit.
        String kcalText = enteredKcal == null
            ? _kcalTextController.text
            : enteredKcal.toStringOrEmpty();
        String fiberText = _nutrientScaler.textOf(_fiberTextController);
        String saturatedFatText = _nutrientScaler.textOf(
          _saturatedFatTextController,
        );
        String sugarsText = _nutrientScaler.textOf(_sugarsTextController);
        String sodiumText = _nutrientScaler.textOf(_sodiumTextController);
        String calciumText = _nutrientScaler.textOf(_calciumTextController);
        String ironText = _nutrientScaler.textOf(_ironTextController);
        String potassiumText = _nutrientScaler.textOf(_potassiumTextController);
        String magnesiumText = _nutrientScaler.textOf(_magnesiumTextController);
        String vitaminDText = _nutrientScaler.textOf(_vitaminDTextController);
        String vitaminB12Text = _nutrientScaler.textOf(
          _vitaminB12TextController,
        );
        if (packSize != null) {
          String convertTotal(String text) {
            final v = double.tryParse(text);
            if (v == null) return text;
            return ((v / packSize) * 100).toString();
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

        newMealEntity = _editMealBloc.createNewMealEntity(
          _mealEntity,
          _nameTextController.text,
          _brandsTextController.text,
          mealQuantity,
          servingQuantity,
          baseText,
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
          countedInServings: countsServings,
          asOwnFood: shouldPersistTemplate,
          barcodeOverride: rawBarcode,
          localImagePathOverride: _image.pathToSave(
            keepStored: keepStoredImage,
          ),
          clearLocalImagePath: _image.shown == null,
        );
      }

      await _image.save((_) async {
        final savedBefore = _savedMeal;
        if (shouldPersistTemplate) {
          await _editMealBloc.saveCustomMeal(
            newMealEntity,
            previous: savedBefore ?? _mealEntity,
          );
          _savedMeal = newMealEntity;
        } else if (savedBefore != null) {
          // "Save for next time" was turned off after going back.
          await _editMealBloc.withdrawCustomMeal(savedBefore, newMealEntity);
          _savedMeal = null;
        }
      }, keepStored: keepStoredImage);
      if (shouldPersistTemplate) {
        if (!mounted) return;
        await _offerLoggedEntriesUpdate(newMealEntity);
      }
      // Still mounted, but no longer current, right after Back.
      if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;
      if (_editOnly) {
        Navigator.of(context).pop();
        return;
      }
      final detailArguments = MealDetailScreenArguments(
        newMealEntity,
        _intakeTypeEntity,
        _logTime?.value ?? _day,
        usesImperialUnits,
        logTray: _logTray,
        editingTrayItem: _editingTrayItem,
        keptBarcode: _keptBarcode,
        logTime: _logTime,
        openedFromForm: !_replacesDetail,
      );
      if (_replacesDetail) {
        Navigator.of(context).pushNamedAndRemoveUntil(
          NavigationOptions.mealDetailRoute,
          bulkReviewOrNamedRoute(
            _keptBarcode == null
                ? NavigationOptions.addMealRoute
                : NavigationOptions.keptBarcodesRoute,
          ),
          arguments: detailArguments,
        );
      } else {
        // The save gave a picked picture its final path, which the form has
        // to show when the user comes back to it.
        setState(() {});
        // Not awaited: it completes only once the detail screen is left, and
        // Save has to work again by then.
        unawaited(
          Navigator.of(context).pushNamed(
            NavigationOptions.mealDetailRoute,
            arguments: detailArguments,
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
    if (_mealEntity.code == null) return;
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(source: source);
      if (picked == null || !mounted) return;
      await _image.pick(picked.path);
      if (!mounted) return;
      setState(() {});
    } catch (e, st) {
      // Pick / encode failure is rare; surfacing a SnackBar from inside
      // the picker flow felt noisier than the failure deserves. The user
      // can simply tap the picker again.
      log.warning('Failed to pick meal image', e, st);
    }
  }

  Future<void> _onRemoveMealImage() async {
    setState(_image.remove);
  }

  /// Names the typed energy and the one the macros add up to, both in the
  /// unit of the energy field, so the user can tell which side is off.
  Future<bool?> _showAtwaterWarningDialog({
    required double expectedKcal,
    required EnergyUnit energyUnit,
  }) {
    final s = S.of(context);
    final locale = Localizations.localeOf(context).toString();
    final entered = double.tryParse(_kcalTextController.text) ?? 0;
    final expected = energyUnit.fromKcal(expectedKcal);
    final body = s.inconsistentNutritionWarningBody(
      NumberFormat('0.##', locale).format(entered),
      NumberFormat('0', locale).format(expected),
      energyUnit.label(s),
    );
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(S.of(dialogContext).inconsistentNutritionWarningTitle),
          content: Text(body),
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

  /// Opened with the pencil on a detail screen: a save replaces that screen,
  /// which still has the old values. Otherwise the detail screen a save opens
  /// lies on top of the form, and Back returns to it (#2002).
  final bool replacesDetail;

  /// The add-food screen's "To log" list, handed on to the detail screen a
  /// new food opens in so that it adds there instead of logging.
  final LogTray? logTray;

  /// The row of [logTray] the detail screen was changing, handed back to
  /// the detail screen the save opens so that it still saves over that row.
  final LogTrayItem? editingTrayItem;

  /// The row of the "look up later" list the food is entered for, handed on
  /// to the detail screen the save opens.
  final KeptBarcodeEntity? keptBarcode;

  /// The add-food screen's date and time, handed on to the detail screen
  /// the save opens, where it takes the place of [day].
  final LogTime? logTime;

  EditMealScreenArguments(
    this.day,
    this.mealEntity,
    this.intakeTypeEntity,
    this.usesImperialUnits, {
    this.editOnly = false,
    this.replacesDetail = false,
    this.logTray,
    this.editingTrayItem,
    this.keptBarcode,
    this.logTime,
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
    unawaited(tryCamera(_controller.dispose, _log));
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_controller.value.hasCameraPermission) return;
    switch (state) {
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        unawaited(tryCamera(_controller.stop, _log));
      case AppLifecycleState.resumed:
        // Not a screen that is already closing, for example after a scan.
        if (ModalRoute.of(context)?.isActive != false) {
          unawaited(tryCamera(_controller.start, _log));
        }
      case AppLifecycleState.inactive:
        break;
    }
  }

  void _onDetect(BarcodeCapture capture) {
    _log.fine('onDetect: ${capture.barcodes.length} barcodes; '
        'types=${capture.barcodes.map((b) => b.type.name).toList()}; '
        'rawValues=${capture.barcodes.map((b) => b.rawValue).toList()}');
    if (_done || ModalRoute.of(context)?.isCurrent == false) return;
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
