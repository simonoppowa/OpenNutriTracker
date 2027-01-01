import 'package:flutter/material.dart';
import 'package:opennutritracker/core/presentation/widgets/ai_estimate_label.dart';
import 'package:opennutritracker/core/utils/custom_text_input_formatter.dart';
import 'package:opennutritracker/core/utils/energy_unit.dart';
import 'package:opennutritracker/core/utils/energy_unit_provider.dart';
import 'package:opennutritracker/core/utils/extensions.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_estimate.dart';
import 'package:opennutritracker/generated/l10n.dart';
import 'package:provider/provider.dart';

/// Opens the four numbers of [estimate] for editing. Returns the values to
/// use, or null when the user backs out.
Future<MealEstimate?> showEditEstimateDialog(
  BuildContext context, {
  required MealEstimate estimate,
  required String amountLabel,
}) => showDialog<MealEstimate>(
  context: context,
  builder: (_) =>
      _EditEstimateDialog(estimate: estimate, amountLabel: amountLabel),
);

class _EditEstimateDialog extends StatefulWidget {
  final MealEstimate estimate;

  /// The amount the numbers are totals for, as the row states it.
  final String amountLabel;

  const _EditEstimateDialog({
    required this.estimate,
    required this.amountLabel,
  });

  @override
  State<_EditEstimateDialog> createState() => _EditEstimateDialogState();
}

class _EditEstimateDialogState extends State<_EditEstimateDialog> {
  /// More than any single entry holds, and enough to stop a slipped digit
  /// from reaching the diary. Grams, or kcal whatever unit is on screen.
  static const _maxValue = 10000.0;

  late final EnergyUnit _energyUnit;
  late final String _initialEnergy;
  late final TextEditingController _energy;
  late final TextEditingController _carbs;
  late final TextEditingController _fat;
  late final TextEditingController _protein;

  @override
  void initState() {
    super.initState();
    _energyUnit = context.read<EnergyUnitProvider>().energyUnit;
    final estimate = widget.estimate;
    _initialEnergy = _energyUnit.fromKcal(estimate.kcal).round().toString();
    _energy = TextEditingController(text: _initialEnergy);
    _carbs = TextEditingController(text: _text(estimate.carbs));
    _fat = TextEditingController(text: _text(estimate.fat));
    _protein = TextEditingController(text: _text(estimate.protein));
  }

  @override
  void dispose() {
    _energy.dispose();
    _carbs.dispose();
    _fat.dispose();
    _protein.dispose();
    super.dispose();
  }

  static String _text(double value) => value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toString();

  static double? _read(
    TextEditingController controller, [
    double max = _maxValue,
  ]) {
    final value = controller.text.toLenientDoubleOrNull();
    return value != null && value >= 0 && value <= max ? value : null;
  }

  /// Null while a field is empty or out of range. A macro may be 0; energy
  /// may not, and an empty field is never read as 0.
  MealEstimate? get _values {
    final energy = _read(_energy, _energyUnit.fromKcal(_maxValue));
    final carbs = _read(_carbs);
    final fat = _read(_fat);
    final protein = _read(_protein);
    if (energy == null || carbs == null || fat == null || protein == null) {
      return null;
    }
    if (energy == 0) return null;
    // Untouched energy keeps its exact value: through the rounded figure
    // on screen and back it would drift.
    final kcal = _energy.text == _initialEnergy
        ? widget.estimate.kcal
        : _energyUnit.toKcal(energy);
    return MealEstimate(kcal: kcal, carbs: carbs, fat: fat, protein: protein);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final values = _values;
    return AlertDialog(
      title: Text(s.aiEstimateEditLabel),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const AiEstimateLabel(),
          const SizedBox(height: 4),
          Text(widget.amountLabel),
          const SizedBox(height: 16),
          _field(
            _energy,
            'edit-estimate-energy',
            switch (_energyUnit) {
              EnergyUnit.kcal => s.quickAddEnergyLabelKcal,
              EnergyUnit.kJ => s.quickAddEnergyLabelKj,
              EnergyUnit.wh => s.quickAddEnergyLabelWh,
            },
          ),
          _field(_carbs, 'edit-estimate-carbs', s.carbsLabel, s.gramUnit),
          _field(_fat, 'edit-estimate-fat', s.fatLabel, s.gramUnit),
          _field(_protein, 'edit-estimate-protein', s.proteinLabel, s.gramUnit),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.dialogCancelLabel),
        ),
        Semantics(
          identifier: 'edit-estimate-use',
          child: TextButton(
            onPressed: values == null
                ? null
                : () => Navigator.of(context).pop(values),
            child: Text(s.aiEstimateUseLabel),
          ),
        ),
      ],
    );
  }

  Widget _field(
    TextEditingController controller,
    String identifier,
    String label, [
    String? unit,
  ]) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Semantics(
      identifier: identifier,
      child: TextField(
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: CustomTextInputFormatter.doubleOnly(),
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: label,
          suffixText: unit,
          border: const OutlineInputBorder(),
        ),
      ),
    ),
  );
}
