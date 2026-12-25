import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/add_meal/data/dto/sp/sp_const.dart';

void main() {
  test('every named source has a short name and a website', () {
    final named = SPConst.foodSourceDisplayNames.keys.toSet();

    expect(SPConst.foodSourceShortNames.keys.toSet(), named);
    expect(SPConst.foodSourceWebsites.keys.toSet(), named);
  });

  test('TFDA is named but not offered in the settings', () {
    expect(SPConst.foodSourceDisplayNames, contains('tfda'));
    expect(SPConst.settingsSelectableFoodSources, isNot(contains('tfda')));
  });

  test('a selectable source is never left out of the search list', () {
    // Otherwise its switch in the settings would do nothing.
    expect(
      SPConst.foodSourcesNotRequested.intersection(
        SPConst.settingsSelectableFoodSources.toSet(),
      ),
      isEmpty,
    );
  });

  test('the TFDA statement is the text its licence asks for', () {
    // "Exhibit - Attribution", https://data.gov.tw/license: provider, year,
    // name and version, then two fixed sentences.
    expect(
      SPConst.foodSourceAttributions['tfda'],
      'Taiwan Food and Drug Administration, Ministry of Health and Welfare '
      '(衛生福利部食品藥物管理署) 2026 食品營養成分資料集 '
      '(food nutrient composition dataset), data.gov.tw no. 8543, version of '
      '2026-10-05. The Open Data is made available to the public under the '
      'Open Government Data License, User can make use of it when complying '
      'to the condition and obligation of its terms. Open Government Data '
      'License: https://data.gov.tw/license',
    );
  });
}
