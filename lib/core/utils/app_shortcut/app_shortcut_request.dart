import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';

/// What an Apple Shortcuts or Siri action asks the app to open (#1414).
///
/// The values come from outside the app: a shortcut can fill them from a web
/// page, a file or dictation. [parse] keeps what a form can hold and leaves
/// the rest out. Nothing here is ever stored without the user confirming it.
sealed class AppShortcutRequest {
  /// The meal the shortcut names, or null to suggest one by time of day.
  final IntakeTypeEntity? meal;

  /// The keys of the values that were given but left out or cut, so the form
  /// can name them.
  final Set<String> unusedValues;

  const AppShortcutRequest({this.meal, this.unusedValues = const {}});

  bool get hasUnusedValues => unusedValues.isNotEmpty;

  static const maxNameLength = 200;
  static const maxDescriptionLength = 1000;

  /// The form cannot log an entry without energy.
  static const minEnergyKcal = 1.0;
  static const maxEnergyKcal = 20000.0;

  /// The same limit in carbohydrates: 5000 g are 20000 kcal.
  static const maxMacroGrams = 5000.0;

  /// The request in [raw], as `AppShortcuts.swift` sends it. Null when it is
  /// not one this version knows.
  static AppShortcutRequest? parse(Object? raw) {
    if (raw is! Map) return null;
    final values = _Values(raw);
    return switch (raw['action']) {
      'quickAdd' => QuickAddShortcutRequest._(values),
      'describeMeal' => DescribeMealShortcutRequest._(values),
      _ => null,
    };
  }
}

class QuickAddShortcutRequest extends AppShortcutRequest {
  final String name;
  final double? energyKcal;
  final double? carbs;
  final double? fat;
  final double? protein;

  const QuickAddShortcutRequest({
    this.name = '',
    this.energyKcal,
    this.carbs,
    this.fat,
    this.protein,
    super.meal,
    super.unusedValues,
  });

  factory QuickAddShortcutRequest._(_Values values) => QuickAddShortcutRequest(
    name: values.text(
      'name',
      maxLength: AppShortcutRequest.maxNameLength,
      multiline: false,
    ),
    energyKcal: values.number(
      'energyKcal',
      min: AppShortcutRequest.minEnergyKcal,
      max: AppShortcutRequest.maxEnergyKcal,
    ),
    carbs: values.number('carbs', max: AppShortcutRequest.maxMacroGrams),
    fat: values.number('fat', max: AppShortcutRequest.maxMacroGrams),
    protein: values.number('protein', max: AppShortcutRequest.maxMacroGrams),
    meal: values.meal('meal'),
    // Last: the calls above are what fills it.
    unusedValues: values.unused,
  );
}

class DescribeMealShortcutRequest extends AppShortcutRequest {
  final String text;

  const DescribeMealShortcutRequest({
    this.text = '',
    super.meal,
    super.unusedValues,
  });

  factory DescribeMealShortcutRequest._(_Values values) =>
      DescribeMealShortcutRequest(
        text: values.text(
          'text',
          maxLength: AppShortcutRequest.maxDescriptionLength,
          multiline: true,
        ),
        meal: values.meal('meal'),
        unusedValues: values.unused,
      );
}

/// Reads single values and remembers which ones could not be used. A value
/// that is missing is not a mistake and does not count.
class _Values {
  final Map<Object?, Object?> _raw;
  final unused = <String>{};

  _Values(this._raw);

  static final _controls = RegExp(r'[^\P{Cc}\n]', unicode: true);
  static final _controlsAndBreaks = RegExp(r'[\p{Cc}\s]+', unicode: true);

  String text(String key, {required int maxLength, required bool multiline}) {
    final value = _raw[key];
    if (value == null) return '';
    if (value is! String) {
      unused.add(key);
      return '';
    }
    // Trimmed and cut before the clean-up, which then has little to go
    // through however long the text is.
    final trimmed = value.trim();
    final cut = trimmed.length <= maxLength
        ? trimmed
        : String.fromCharCodes(trimmed.runes.take(maxLength));
    if (cut.length < trimmed.length) unused.add(key);
    return cut
        .replaceAll(multiline ? _controls : _controlsAndBreaks, ' ')
        .trim();
  }

  double? number(String key, {double min = 0, required double max}) {
    final value = _raw[key];
    if (value == null) return null;
    // NaN fails both comparisons.
    if (value is num && value >= min && value <= max) return value.toDouble();
    unused.add(key);
    return null;
  }

  IntakeTypeEntity? meal(String key) {
    final value = _raw[key];
    if (value == null) return null;
    final meal = IntakeTypeEntity.values
        .where((meal) => meal.key == value)
        .firstOrNull;
    if (meal == null) unused.add(key);
    return meal;
  }
}
