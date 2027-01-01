import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/shown_nutrients.dart';

/// #1312: how the stored choice of shown nutrients is read. The rule that
/// matters most: whoever switched calories and macros off before the choice
/// existed must not see more after the update.
void main() {
  ShownNutrients read(List<dynamic>? stored, {bool switchOn = true}) =>
      ShownNutrients.read(stored, showEnergyAndMacros: switchOn);

  test('without a stored choice everything looks as before', () {
    final shown = read(null);
    expect(shown, const ShownNutrients());
    expect(shown.toKeys(), ['energy', 'carbs', 'fat', 'protein']);
    expect(shown.highlights, isEmpty);
  });

  test('the old switch at off leaves the protein and adds nothing', () {
    final shown = read(null, switchOn: false);
    expect(shown.energy, isFalse);
    expect(shown.carbs, isFalse);
    expect(shown.fat, isFalse);
    expect(shown.protein, isTrue);
    expect(shown.highlights, isEmpty);
    expect(shown.toKeys(), ['protein']);
  });

  test('a stored choice wins over the old switch', () {
    final shown = read(['energy', 'protein'], switchOn: false);
    expect(shown.energy, isTrue);
    expect(shown.protein, isTrue);
    expect(shown.carbs, isFalse);
    expect(shown.fat, isFalse);
  });

  test('an empty choice shows nothing, not everything', () {
    final shown = read([]);
    expect(shown.toKeys(), isEmpty);
    expect(shown.showsAnyMacro, isFalse);
  });

  test('damaged entries are skipped and never show more', () {
    final shown = read([null, 7, 'protein', true]);
    expect(shown.toKeys(), ['protein']);
    expect(read([null, 7]).toKeys(), isEmpty);
  });

  test('a nutrient of a newer version is kept when storing again', () {
    final shown = read(['protein', 'from_the_future']);
    expect(
      shown.withKey('fiber', shown: true).toKeys(),
      unorderedEquals(['protein', 'from_the_future', 'fiber']),
    );
  });

  test('switching a key changes only that key', () {
    const all = ShownNutrients();
    for (final key in ShownNutrients.macroKeys) {
      final without = all.withKey(key, shown: false);
      expect(without.shows(key), isFalse);
      expect(
        without.toKeys(),
        ShownNutrients.macroKeys.where((other) => other != key),
      );
      expect(without.withKey(key, shown: true), all);
    }
    final fiber = all.withKey('fiber', shown: true);
    expect(fiber.shows('fiber'), isTrue);
    expect(fiber.highlights, {'fiber'});
    expect(fiber.withKey('fiber', shown: false), all);
  });

  test('the old switch is on only when nothing of it is hidden', () {
    const all = ShownNutrients();
    expect(all.showsEnergyAndMacros, isTrue);
    for (final key in ['energy', 'carbs', 'fat']) {
      expect(all.withKey(key, shown: false).showsEnergyAndMacros, isFalse);
    }
    expect(all.withKey('protein', shown: false).showsEnergyAndMacros, isTrue);
  });
}
