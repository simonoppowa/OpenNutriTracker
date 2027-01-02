import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/domain/entity/prepared_food_entity.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/core/utils/custom_text_input_formatter.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/presentation/add_meal_type.dart';
import 'package:opennutritracker/features/recipes/util/portion_amount.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// The unit a portion of [meal] is shown in; `portionUnit` is the stored one.
/// [size] is the size shown with it.
String portionUnitLabel(S s, MealEntity meal, {double size = 1}) =>
    meal.isCountedInServings
    ? s.measureUnitServing(size)
    : meal.isLiquid
    ? s.milliliterUnit
    : meal.isSolid
    ? s.gramUnit
    : s.gramMilliliterUnit;

/// What 1 of the unit a portion of [meal] is shown in takes in its base unit.
/// A food counted in servings has no weight to show or ask for (#1751).
double portionSizeFactor(MealEntity meal) =>
    meal.isCountedInServings ? MealEntity.countedServing : 1;

/// Asks how many portions of [meal] were cooked and how large one is.
///
/// A recipe with a number of servings starts on that many portions of one
/// serving. Without one, the portions share the whole amount until the user
/// types a size.
class PrepareFoodDialog extends StatefulWidget {
  final MealEntity meal;

  /// How many servings the recipe [meal] stands for makes, if it says so.
  final int? recipeServings;

  const PrepareFoodDialog({super.key, required this.meal, this.recipeServings});

  @override
  State<PrepareFoodDialog> createState() => _PrepareFoodDialogState();
}

class _PrepareFoodDialogState extends State<PrepareFoodDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _portions;
  late final TextEditingController _size;

  /// The whole amount the portions are shares of, or null once the size is
  /// fixed by the food's serving or by the user.
  double? _sharedTotal;

  @override
  void initState() {
    super.initState();
    final meal = widget.meal;
    var total = parsePortionAmount(meal.mealQuantity ?? '');
    var serving = meal.scalableServingQuantity;
    if (meal.isCountedInServings) {
      serving = 1;
      if (meal.source == MealSourceEntity.recipe) {
        // Without a number of servings the whole recipe is one.
        final servings = widget.recipeServings ?? 0;
        total = servings > 0 ? servings.toDouble() : 1;
        if (servings <= 0) serving = null;
      }
    }
    var portions = 1.0;
    double? size;
    if (serving != null && serving > 0) {
      size = serving;
      if (meal.source == MealSourceEntity.recipe && total != null) {
        portions = total / serving;
      }
    } else {
      size = total;
      _sharedTotal = total;
    }
    _portions = TextEditingController(text: formatPortionAmount(portions));
    _size = TextEditingController(
      text: size == null ? '' : formatPortionAmount(size),
    );
  }

  @override
  void dispose() {
    _portions.dispose();
    _size.dispose();
    super.dispose();
  }

  void _onPortionsChanged(String text) {
    final total = _sharedTotal;
    final portions = parsePortionAmount(text);
    if (total == null || portions == null) return;
    _size.text = formatPortionAmount(total / portions);
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final portions = parsePortionAmount(_portions.text)!;
    // A share of a serving is too coarse with two decimals: 0.33 of 3.
    final shared = widget.meal.isCountedInServings ? _sharedTotal : null;
    final size = shared != null
        ? shared / portions
        : parsePortionAmount(_size.text)!;
    Navigator.of(context).pop((
      portions: portions,
      portionSize: size * portionSizeFactor(widget.meal),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return AlertDialog(
      scrollable: true,
      title: Text(s.preparedFoodKeepLabel),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              identifier: 'prepared-food-portions',
              child: _AmountField(
                controller: _portions,
                label: s.preparedFoodPortionsLabel,
                onChanged: _onPortionsChanged,
              ),
            ),
            const SizedBox(height: Dimens.spacing16),
            Semantics(
              identifier: 'prepared-food-portion-size',
              child: _AmountField(
                controller: _size,
                label: s.preparedFoodPortionSizeLabel(
                  portionUnitLabel(s, widget.meal),
                ),
                onChanged: (_) => _sharedTotal = null,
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
          identifier: 'prepared-food-save',
          child: FilledButton(
            onPressed: _submit,
            child: Text(s.buttonSaveLabel),
          ),
        ),
      ],
    );
  }
}

/// Asks how much of [food] to eat and as which meal.
class EatPreparedFoodDialog extends StatefulWidget {
  final PreparedFoodEntity food;
  final IntakeTypeEntity initialType;

  /// The meals to choose from, in the user's order (#1562).
  final List<IntakeTypeEntity> meals;

  const EatPreparedFoodDialog({
    super.key,
    required this.food,
    required this.initialType,
    required this.meals,
  });

  @override
  State<EatPreparedFoodDialog> createState() => _EatPreparedFoodDialogState();
}

class _EatPreparedFoodDialogState extends State<EatPreparedFoodDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _portions;
  late AddMealType _type;

  @override
  void initState() {
    super.initState();
    final left = widget.food.portionsLeft;
    _portions = TextEditingController(
      text: formatPortionAmount(left < 1 ? left : 1),
    );
    _type = AddMealExtension.fromIntakeTypeEntity(widget.initialType);
  }

  @override
  void dispose() {
    _portions.dispose();
    super.dispose();
  }

  /// The rest is shown rounded, so typing it means all of it: 0.33 eats the
  /// whole last third.
  double _toEat(double typed) {
    final left = widget.food.portionsLeft;
    return (typed - left).abs() <= PreparedFoodEntity.portionTolerance
        ? left
        : typed;
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.of(context).pop((
      portions: _toEat(parsePortionAmount(_portions.text)!),
      type: _type.getIntakeType(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final left = widget.food.portionsLeft;
    return AlertDialog(
      scrollable: true,
      title: Text(
        widget.food.meal.name ?? '',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              identifier: 'prepared-food-eat-portions',
              child: _AmountField(
                controller: _portions,
                label: s.preparedFoodPortionsLabel,
                helper: s.preparedFoodPortionsLeftLabel(
                  left,
                  formatPortionAmount(left),
                ),
                max: left,
              ),
            ),
            const SizedBox(height: Dimens.spacing16),
            Semantics(
              identifier: 'prepared-food-eat-meal',
              child: DropdownButtonFormField<AddMealType>(
                isExpanded: true,
                itemHeight: null,
                initialValue: _type,
                items: [
                  for (final type in widget.meals.map(AddMealType.new))
                    DropdownMenuItem(
                      value: type,
                      child: Text(
                        type.getTypeName(context),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (type) => _type = type ?? _type,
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
          identifier: 'prepared-food-eat-submit',
          child: FilledButton(
            onPressed: _submit,
            child: Text(s.preparedFoodEatLabel),
          ),
        ),
      ],
    );
  }
}

class _AmountField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String? helper;
  final double? max;
  final ValueChanged<String>? onChanged;

  const _AmountField({
    required this.controller,
    required this.label,
    this.helper,
    this.max,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return TextFormField(
      controller: controller,
      onChanged: onChanged,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: CustomTextInputFormatter.doubleOnly(),
      decoration: InputDecoration(
        labelText: label,
        helperText: helper,
        errorMaxLines: 3,
      ),
      validator: (text) {
        final value = parsePortionAmount(text ?? '');
        if (value == null) return s.bulkAddRowQuantityTooSmall;
        final max = this.max;
        if (max != null && value > max + PreparedFoodEntity.portionTolerance) {
          return s.preparedFoodPortionsLeftLabel(max, formatPortionAmount(max));
        }
        return null;
      },
    );
  }
}
