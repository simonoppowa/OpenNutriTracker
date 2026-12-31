import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_entity.dart';
import 'package:opennutritracker/features/add_meal/domain/entity/meal_nutriments_entity.dart';
import 'package:opennutritracker/features/add_meal/util/meal_search_match.dart';

/// Which of the user's own foods a typed text finds (#1752).
void main() {
  bool matches(String? name, String query, {String? brands}) =>
      mealMatchesSearch(_meal(name, brands), query);

  test('every word, in any order', () {
    expect(matches('Nudeln mit Tomate', 'Nudeln Tomate'), isTrue);
    expect(matches('Nudeln mit Tomate', 'tomate nudeln'), isTrue);
    expect(matches('Nudeln mit Tomate', 'nudeln, tomate'), isTrue);
    expect(matches('Nudeln mit Tomate', 'Nudeln Pesto'), isFalse);
  });

  test('a word still being typed, and one inside a longer word', () {
    expect(matches('Nudeln mit Tomate', 'tomate nud'), isTrue);
    expect(matches('Nudeln in Tomatensoße', 'soße nudeln'), isTrue);
  });

  test('umlauts and case', () {
    expect(matches('Käsespätzle mit Röstzwiebeln', 'RÖST KÄSE'), isTrue);
    expect(matches('Öl und Essig', 'essig öl'), isTrue);
    // Without the umlaut too, on either side (#576).
    expect(matches('Kasespatzle', 'käse'), isTrue);
    // The umlaut stored as a letter plus a combining mark, on both sides.
    expect(matches('Ka\u0308se mit Brot', 'brot ka\u0308se'), isTrue);
  });

  test('extra spaces, in the text typed and in the name', () {
    expect(matches('Käse Brot', '  käse   brot '), isTrue);
    expect(matches('Käse  Brot', 'käse brot'), isTrue);
  });

  test('a word of one or two letters has to start a word', () {
    expect(matches('Brot mit Ei', 'ei brot'), isTrue);
    expect(matches('Milchreis', 'milch ei'), isFalse);
    // Alone it is one piece, which matches anywhere as it always did.
    expect(matches('Milchreis', 'ei'), isTrue);
  });

  test('a script written without spaces matches anywhere', () {
    expect(matches('番茄炒鸡蛋', '鸡蛋 番茄'), isTrue);
    expect(matches('番茄炒鸡蛋', '牛肉 番茄'), isFalse);
  });

  test('the brand, alone and together with the name', () {
    expect(matches('Nudeln', 'barilla', brands: 'Barilla'), isTrue);
    expect(matches('Nudeln', 'barilla nudeln', brands: 'Barilla'), isTrue);
    expect(matches(null, 'barilla', brands: 'Barilla'), isTrue);
  });

  test('a word with another ending, alone or among others', () {
    expect(matches('Pancake', 'pancakes'), isTrue);
    expect(matches('Mixed berry bowl', 'berries'), isTrue);
    expect(matches('Überbackene Kartoffel', 'kartoffeln überbackene'), isTrue);
    expect(matches('Grey peas', 'green peas'), isFalse);
    // Nor may one find a different dish in a script without word ends.
    expect(matches('牛肉面', '牛肉面包'), isFalse);
  });

  test('a word with another ending is listed after the others', () {
    final meals = [_meal('Pancake', null), _meal('Banana pancakes', null)];
    expect(mealsMatchingSearch(meals, 'pancakes').map((meal) => meal.name), [
      'Banana pancakes',
      'Pancake',
    ]);
  });

  test('nothing to search for, or in', () {
    expect(matches('Nudeln', ''), isFalse);
    expect(matches('Nudeln', '   '), isFalse);
    expect(matches('Nudeln', ' , - '), isFalse);
    expect(matches(null, 'nudeln'), isFalse);
    expect(matches('', 'nudeln'), isFalse);
  });

  test('one piece is told apart from words only', () {
    final meal = _meal('Nudeln mit Tomate', null);
    expect(mealHasPhrase(meal, 'mit  Tom'), isTrue);
    expect(mealHasPhrase(meal, 'Nudeln Tomate'), isFalse);
    expect(mealHasPhrase(meal, ' '), isFalse);
  });
}

MealEntity _meal(String? name, String? brands) => MealEntity(
  code: 'uuid-1',
  name: name,
  brands: brands,
  url: null,
  mealQuantity: null,
  mealUnit: 'g',
  servingQuantity: null,
  servingUnit: 'g',
  servingSize: null,
  nutriments: MealNutrimentsEntity.empty(),
  source: MealSourceEntity.custom,
);
