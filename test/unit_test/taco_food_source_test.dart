import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/add_meal/data/dto/sp/sp_const.dart';

void main() {
  test('every named source has a short name and a website', () {
    final named = SPConst.foodSourceDisplayNames.keys.toSet();

    expect(SPConst.foodSourceShortNames.keys.toSet(), named);
    expect(SPConst.foodSourceWebsites.keys.toSet(), named);
  });

  test('TACO is told apart from TBCA, the other Brazilian table', () {
    expect(SPConst.foodSourceShortNames['taco'], 'TACO');
    expect(
      SPConst.foodSourceDisplayNames['taco'],
      isNot(SPConst.foodSourceDisplayNames['tbca']),
    );
  });

  test('TACO is named but not offered in the settings', () {
    // It has no data yet. When it becomes selectable it has to leave
    // foodSourcesNotRequested, or its switch would do nothing.
    expect(SPConst.settingsSelectableFoodSources, isNot(contains('taco')));
    expect(SPConst.foodSourcesNotRequested, contains('taco'));
  });

  test('the citation names the work, edition, publisher and year', () {
    // The licence: reproduction is permitted provided the source is cited.
    expect(
      SPConst.foodSourceAttributions['taco'],
      'Tabela Brasileira de Composição de Alimentos – TACO. 4ª edição '
      'revisada e ampliada. Campinas: NEPA/UNICAMP, 2011.',
    );
  });
}
