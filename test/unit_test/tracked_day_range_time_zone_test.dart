import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/utils/extensions.dart';

import '../helpers/fake_hive_db_provider.dart';
import '../helpers/hive_test_setup.dart';

/// A row first created from a Diary calendar cell holds its day as a UTC
/// midnight, one created from Home as a local midnight. West of UTC the first
/// is the evening before, so a range compared by instants dropped its first
/// day and took in the day after its last.
///
/// The zone comes from `TZ`: in UTC, where CI runs `just test`, both midnights
/// are one instant and the week tests cannot fail. `just test_dst` runs this
/// file on either side of UTC.
void main() {
  late Directory dir;
  late Box<TrackedDayDBO> box;
  late Box<ConfigDBO> configBox;
  late TrackedDayDataSource rows;

  setUpAll(registerHiveAdaptersOnce);

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('tracked_day_range_');
    Hive.init(dir.path);
    configBox = await Hive.openBox<ConfigDBO>('config');
    box = await Hive.openBox<TrackedDayDBO>('days');
    rows = TrackedDayDataSource(
      FakeHiveDBProvider(trackedDayBox: box, configBox: configBox),
    );
  });

  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  /// Saves a row for each of 1 to 21 September 2026 and reads them back from
  /// disk, as the app does after a restart.
  Future<void> store(DateTime Function(int day) dayOf) async {
    for (var day = 1; day <= 21; day++) {
      await rows.saveTrackedDayIfAbsent(
        TrackedDayDBO(day: dayOf(day), calorieGoal: 2000, caloriesTracked: 0),
      );
    }
    await box.close();
    box = await Hive.openBox<TrackedDayDBO>('days');
    rows = TrackedDayDataSource(
      FakeHiveDBProvider(trackedDayBox: box, configBox: configBox),
    );
  }

  Future<List<String>> daysIn(DateTime start, DateTime end) async =>
      (await rows.getTrackedDaysInRange(
        start,
        end,
      )).map((row) => row.calendarDay.toParsedDay()).toList()..sort();

  List<String> september(int first, int last) => [
    for (var day = first; day <= last; day++)
      DateTime.utc(2026, 9, day).toParsedDay(),
  ];

  final spellings = <String, DateTime Function(int day)>{
    'from the Diary (UTC midnight)': (day) => DateTime.utc(2026, 9, day),
    'from Home (local midnight)': (day) => DateTime(2026, 9, day),
    'from both in turn': (day) =>
        day.isEven ? DateTime.utc(2026, 9, day) : DateTime(2026, 9, day),
  };

  for (final MapEntry(key: name, value: dayOf) in spellings.entries) {
    group('rows created $name', () {
      setUp(() => store(dayOf));

      test("Trends' two weeks hold their own seven days each", () async {
        // The windows TrendsBloc asks for on 14 September.
        expect(
          await daysIn(DateTime(2026, 9, 8), DateTime(2026, 9, 14, 23, 59, 59)),
          september(8, 14),
        );
        expect(
          await daysIn(DateTime(2026, 9), DateTime(2026, 9, 7, 23, 59, 59)),
          september(1, 7),
        );
      });

      test('only the dates of the bounds count', () async {
        for (final (start, end) in [
          (DateTime(2026, 9, 8), DateTime(2026, 9, 14)),
          (DateTime.utc(2026, 9, 8), DateTime.utc(2026, 9, 14)),
          (DateTime(2026, 9, 8, 18), DateTime(2026, 9, 14, 3)),
        ]) {
          expect(
            await daysIn(start, end),
            september(8, 14),
            reason: '$start to $end',
          );
        }
      });

      test('a single day is a range of one', () async {
        expect(
          await daysIn(DateTime(2026, 9, 8), DateTime(2026, 9, 8)),
          september(8, 8),
        );
      });

      test('a range that ends before it starts is empty', () async {
        expect(
          await daysIn(DateTime(2026, 9, 9), DateTime(2026, 9, 8)),
          isEmpty,
        );
      });
    });
  }
}
