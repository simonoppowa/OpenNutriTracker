import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/data_source/physical_activity_data_source.dart';

void main() {
  // https://pacompendium.com/adult-compendium/
  // Seven rows keep an app code that the 2024 edition uses for something else
  // or not at all. The comment names the code the value comes from.
  const compendium2024 = {
    '01015': 7.0, // 01014 bicycling, general
    '02010': 6.8, // 01200 bicycling, stationary, general
    '02068': 11.0,
    '02080': 5.0, // 02071 rowing, stationary ergometer, moderate effort
    '02095': 9.3, // 02065 stair treadmill ergometer, general
    '02160': 2.3, // 02150 yoga, Hatha
    '02165': 2.8, // 02105 Pilates, general
    '12020': 7.5,
    '12150': 8.0,
    '15055': 7.5,
    '15100': 12.3,
    '15110': 5.8,
    '15255': 4.5,
    '15670': 3.3,
    '15675': 6.8,
    '15700': 6.3,
    '18225': 6.5, // 18224 stand up paddle boarding, general
  };

  test('MET values match the 2024 Adult Compendium', () {
    final mets = {
      for (final activity
          in PhysicalActivityDataSource().getPhysicalActivityList())
        activity.code: activity.mets,
    };
    final actual = {for (final code in compendium2024.keys) code: mets[code]};
    expect(actual, compendium2024);
  });
}
