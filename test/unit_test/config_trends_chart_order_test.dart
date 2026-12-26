import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/domain/entity/trends_chart.dart';

import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

// #531: the user's order of the Trends charts.
void main() {
  group('TrendsChart.resolveOrder', () {
    const cases = <String, (List<String>?, List<TrendsChart>)>{
      'nothing stored': (null, TrendsChart.values),
      'an empty list': ([], TrendsChart.values),
      'only unreadable names': (
        ['', ' ', 'Weight', '3', 'sleep'],
        TrendsChart.values,
      ),
      'a full order': (
        ['weight', 'water', 'macros', 'calories'],
        [
          TrendsChart.weight,
          TrendsChart.water,
          TrendsChart.macros,
          TrendsChart.calories,
        ],
      ),
      // What an order saved before a chart existed looks like: the new chart
      // still shows, after the ones the user placed.
      'charts missing from the list': (
        ['weight', 'calories'],
        [
          TrendsChart.weight,
          TrendsChart.calories,
          TrendsChart.macros,
          TrendsChart.water,
        ],
      ),
      'an unknown name between known ones': (
        ['weight', 'sleep', 'calories', 'macros', 'water'],
        [
          TrendsChart.weight,
          TrendsChart.calories,
          TrendsChart.macros,
          TrendsChart.water,
        ],
      ),
      'a repeated name': (
        ['weight', 'calories', 'weight', 'macros', 'water'],
        [
          TrendsChart.weight,
          TrendsChart.calories,
          TrendsChart.macros,
          TrendsChart.water,
        ],
      ),
    };
    cases.forEach((name, c) {
      test(name, () => expect(TrendsChart.resolveOrder(c.$1), c.$2));
    });

    test('the default order is the one the page always had', () {
      expect(TrendsChart.values.map((c) => c.name), [
        'calories',
        'macros',
        'water',
        'weight',
      ]);
    });
  });

  group('the stored order', () {
    const moved = [
      TrendsChart.weight,
      TrendsChart.calories,
      TrendsChart.macros,
      TrendsChart.water,
    ];
    late Directory dir;

    Future<Box<ConfigDBO>> open(String name) =>
        Hive.openBox<ConfigDBO>(name, path: dir.path);

    setUpAll(registerHiveAdaptersOnce);

    setUp(() => dir = Directory.systemTemp.createTempSync('ont531'));

    tearDown(() async {
      await Hive.close();
      dir.deleteSync(recursive: true);
    });

    test('is still there after a restart', () async {
      var box = await open('config');
      var repo = ConfigRepository(
        ConfigDataSource(FakeHiveDBProvider(configBox: box)),
      );
      expect((await repo.getConfig()).trendsChartOrder, TrendsChart.values);
      await repo.setConfigTrendsChartOrder(moved);

      // Closed and opened again, so the value comes off the disk.
      await box.close();
      box = await open('config');
      repo = ConfigRepository(
        ConfigDataSource(FakeHiveDBProvider(configBox: box)),
      );
      expect((await repo.getConfig()).trendsChartOrder, moved);
    });

    test('is shared by every profile of the device', () async {
      final app = await open('app');
      final first = await open('first');
      final second = await open('second');
      await ConfigRepository(
        ConfigDataSource(
          FakeHiveDBProvider(appConfigBox: app, configBox: first),
        ),
      ).setConfigTrendsChartOrder(moved);

      final other = ConfigRepository(
        ConfigDataSource(
          FakeHiveDBProvider(appConfigBox: app, configBox: second),
        ),
      );
      expect((await other.getConfig()).trendsChartOrder, moved);
    });

    test('entries that are not text cost neither the order nor the rest of '
        'the config', () async {
      var box = await open('config');
      await box.put(
        'ConfigKey',
        ConfigDBO.empty()
          ..showMealMacros = false
          ..trendsChartOrder = ['weight', 3, null],
      );
      await box.close();
      box = await open('config');

      final config = await ConfigRepository(
        ConfigDataSource(FakeHiveDBProvider(configBox: box)),
      ).getConfig();
      expect(config.trendsChartOrder, moved);
      expect(config.showMealMacros, isFalse);
    });

    test('survives a save of another setting', () async {
      final source = ConfigDataSource(
        FakeHiveDBProvider(configBox: await open('config')),
      );
      await source.setConfigTrendsChartOrder(['weight', 'sleep']);
      await source.setConfigShowMealMacros(false);
      expect((await ConfigRepository(source).getConfig()).trendsChartOrder, [
        TrendsChart.weight,
        TrendsChart.calories,
        TrendsChart.macros,
        TrendsChart.water,
      ]);
    });
  });
}
