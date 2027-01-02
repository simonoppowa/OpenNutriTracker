import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/utils/extra_meal_name.dart';

/// Why a name cannot be given to an extra meal.
enum ExtraMealNameProblem {
  empty,

  /// Another meal on the list has it.
  taken,

  /// The diary has entries in a meal of that name which is off the list.
  /// Renaming to it would mix the two for good.
  inDiary,
}

/// The meals of the day while the user edits them in Settings (#1562).
/// Nothing is stored until [meals] and [renames] are.
class MealListDraft {
  List<IntakeTypeEntity> _meals;

  /// What the entries of a stored meal are called now, by the key of the name
  /// they are stored with. Holds the meals the list started with and those
  /// the diary has entries in. No two of them get the same name.
  final Map<String, String> _nameNow;
  final Map<String, String> _namesBefore;
  final Set<String> _inDiary;

  /// [namesInDiary] are the extra meals with entries on any day, or with a
  /// barcode kept to log later.
  MealListDraft(List<IntakeTypeEntity> meals, Iterable<String> namesInDiary)
    : this._(
        meals,
        {
          for (final name in [
            ...namesInDiary,
            for (final meal in meals) ?meal.extraMeal,
          ])
            ExtraMealName.keyOf(name): name,
        },
        {for (final name in namesInDiary) ExtraMealName.keyOf(name)},
      );

  MealListDraft._(this._meals, Map<String, String> names, this._inDiary)
    : _nameNow = {...names},
      _namesBefore = names;

  List<IntakeTypeEntity> get meals => List.unmodifiable(_meals);

  bool get hasExtraMeals => _meals.any((meal) => meal.isExtra);

  /// The new name of each renamed meal, by the key of the old one. A meal
  /// renamed and then removed is in here too: its entries take the new name.
  Map<String, String> get renames => {
    for (final MapEntry(:key, :value) in _nameNow.entries)
      if (value != _namesBefore[key]) key: value,
  };

  /// Adds a meal after the others. [usualNames] is what the four usual meals
  /// are called on screen.
  ExtraMealNameProblem? add(String typed, List<String> usualNames) {
    final name = ExtraMealName.clean(typed);
    if (name == null) return ExtraMealNameProblem.empty;
    if (_isTaken(name, usualNames)) return ExtraMealNameProblem.taken;
    _meals = [..._meals, IntakeTypeEntity.extra(name)];
    return null;
  }

  /// Gives [meal] the name [typed] and leaves it where it is.
  ExtraMealNameProblem? rename(
    IntakeTypeEntity meal,
    String typed,
    List<String> usualNames,
  ) {
    final name = ExtraMealName.clean(typed);
    if (name == null) return ExtraMealNameProblem.empty;
    if (_isTaken(name, usualNames, except: meal)) {
      return ExtraMealNameProblem.taken;
    }
    final stored = _storedKeyOf(meal);
    final other = _storedKeyOf(IntakeTypeEntity.extra(name));
    if (other != null && other != stored) return ExtraMealNameProblem.inDiary;
    if (stored != null) _nameNow[stored] = name;
    _meals = [
      for (final other in _meals)
        other == meal ? IntakeTypeEntity.extra(name) : other,
    ];
    return null;
  }

  /// Takes [meal] off the list. Its entries stay in it.
  void remove(IntakeTypeEntity meal) {
    _meals = [
      for (final other in _meals)
        if (other != meal) other,
    ];
    final stored = _storedKeyOf(meal);
    // Without entries nothing is left of it, and the name is free again.
    if (stored != null && !_inDiary.contains(stored)) _nameNow.remove(stored);
  }

  bool canMove(IntakeTypeEntity meal, {required bool up}) =>
      up ? _meals.first != meal : _meals.last != meal;

  /// Swaps [meal] with the one above or below it.
  void move(IntakeTypeEntity meal, {required bool up}) {
    if (!canMove(meal, up: up)) return;
    final from = _meals.indexOf(meal);
    final to = up ? from - 1 : from + 1;
    _meals = [..._meals]
      ..[from] = _meals[to]
      ..[to] = meal;
  }

  bool _isTaken(
    String name,
    List<String> usualNames, {
    IntakeTypeEntity? except,
  }) => [
    ...usualNames,
    for (final meal in _meals)
      if (meal != except) ?meal.extraMeal,
  ].map(ExtraMealName.keyOf).contains(ExtraMealName.keyOf(name));

  String? _storedKeyOf(IntakeTypeEntity meal) => _nameNow.entries
      .where((entry) => IntakeTypeEntity.extra(entry.value) == meal)
      .firstOrNull
      ?.key;
}
