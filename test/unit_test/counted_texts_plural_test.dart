import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/l10n/shipped_locales.dart';
import 'package:opennutritracker/generated/l10n.dart';

import '../helpers/test_l10n.dart';

/// Texts with a count need a plural in the English source. Without one the
/// translators cannot add the forms their language has (Russian "21 год",
/// "22 года", "25 лет").
void main() {
  test('English: the age', () {
    expect(l10nEn.yearsLabel(0), '0 years');
    expect(l10nEn.yearsLabel(1), '1 year');
    expect(l10nEn.yearsLabel(2), '2 years');
    expect(l10nEn.yearsLabel(21), '21 years');
  });

  test('English: the titles of the two import dialogs', () {
    expect(l10nEn.importMealConfirmTitle(0), 'Import 0 items?');
    expect(l10nEn.importMealConfirmTitle(1), 'Import 1 item?');
    expect(l10nEn.importMealConfirmTitle(2), 'Import 2 items?');
    expect(l10nEn.importActivityConfirmTitle(1), 'Import 1 activity?');
    expect(l10nEn.importActivityConfirmTitle(2), 'Import 2 activities?');
  });

  test('English: the message after a bulk delete that failed in part', () {
    const rest = 'What is left is still selected. Please try again.';
    expect(
      l10nEn.customMealsPartlyDeletedSnackbar(0, 1),
      'Deleted 0 of 1 custom meal. $rest',
    );
    expect(
      l10nEn.customMealsPartlyDeletedSnackbar(1, 2),
      'Deleted 1 of 2 custom meals. $rest',
    );
  });

  // Holds for a translation without a plural and for one with any set of
  // forms. 21 and 22 catch a form that has "1" or "2" written out: Russian
  // and Ukrainian use the form of 1 for 21 too.
  for (final locale in shippedLocales.keys) {
    test('$locale: every form of the age shows the number', () {
      final l10n = lookupS(Locale(locale));
      for (final age in [0, 1, 2, 5, 21, 22, 25, 101]) {
        final shown = l10n.yearsLabel(age);
        final numbers = RegExp(r'\d+').allMatches(shown).map((m) => m[0]);
        expect(numbers, ['$age'], reason: '"$shown"');
      }
    });
  }
}
