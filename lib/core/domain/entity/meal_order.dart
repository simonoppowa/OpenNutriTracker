import 'package:opennutritracker/core/domain/entity/intake_type_entity.dart';
import 'package:opennutritracker/core/utils/extra_meal_name.dart';

/// The order of the meals of the day: the four usual ones and the extra ones
/// between or after them (#1562).
///
/// It is stored as a list of [IntakeTypeEntity.key], apart from the names of
/// the extra meals. Such a list can be out of date: written by a build that
/// knows fewer or more meals, restored from a backup, or edited by hand. So
/// it only sorts the meals there are. It never adds one or leaves one out.
abstract final class MealOrder {
  static const _usual = IntakeTypeEntity.values;

  /// The four usual meals and [extraMeals], each once, as [stored] lists
  /// them.
  ///
  /// A usual meal [stored] does not name goes in front of the next usual one,
  /// an extra meal to the end. Without [stored], that is the four and then
  /// the extra ones.
  static List<IntakeTypeEntity> resolve(
    List<String>? stored,
    Iterable<String> extraMeals,
  ) {
    final extras = ExtraMealName.cleanAll(
      extraMeals,
    ).map(IntakeTypeEntity.extra);
    final byKey = {
      for (final meal in [..._usual, ...extras]) meal.key: meal,
    };
    final placed = {
      for (final key in stored ?? const <String>[]) ?byKey[_normalized(key)],
    }.toList();
    return {..._withMissing(placed, _usual), ...extras}.toList();
  }

  /// What to store for [meals], or null when they are in the order [resolve]
  /// gives without a stored one.
  static List<String>? toStored(List<IntakeTypeEntity> meals) {
    final keys = [for (final meal in meals) meal.key];
    final plain = [for (final meal in resolve(null, namesOf(meals))) meal.key];
    var same = keys.length == plain.length;
    for (var i = 0; same && i < keys.length; i++) {
      same = keys[i] == plain[i];
    }
    return same ? null : keys;
  }

  /// The names of the extra meals among [meals].
  static List<String> namesOf(Iterable<IntakeTypeEntity> meals) => [
    for (final meal in meals) ?meal.extraMeal,
  ];

  /// [own] with the meals of a restored backup that are not in it yet. Each
  /// goes in front of the meal it precedes in [restored]. The meals of [own]
  /// keep their order.
  static List<IntakeTypeEntity> merge(
    List<IntakeTypeEntity> own,
    List<IntakeTypeEntity> restored,
  ) => _withMissing(own, restored);

  static List<IntakeTypeEntity> _withMissing(
    List<IntakeTypeEntity> meals,
    List<IntakeTypeEntity> source,
  ) {
    final result = [...meals];
    for (final (index, meal) in source.indexed) {
      if (meals.contains(meal)) continue;
      final next = source.skip(index + 1).where(meals.contains).firstOrNull;
      result.insert(next == null ? result.length : result.indexOf(next), meal);
    }
    return result;
  }

  /// [key] as [IntakeTypeEntity.key] writes it.
  static String _normalized(String key) {
    const prefix = IntakeTypeEntity.extraKeyPrefix;
    if (!key.startsWith(prefix)) return key;
    return '$prefix${ExtraMealName.keyOf(key.substring(prefix.length))}';
  }
}
