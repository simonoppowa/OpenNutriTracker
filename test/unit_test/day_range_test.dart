import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/day_range.dart';
import 'package:opennutritracker/core/utils/extensions.dart';

void main() {
  test('takes its ends in either order and ignores the time of day', () {
    final range = DayRange(
      DateTime(2026, 3, 5, 23, 59),
      DateTime.utc(2026, 3, 3),
    );

    expect(range.startKey, '2026-03-03');
    expect(range.endKey, '2026-03-05');
    expect(range, DayRange(DateTime(2026, 3, 3), DateTime(2026, 3, 5)));
  });

  test('can be a single day', () {
    final day = DateTime(2026, 3, 3);
    final range = DayRange(day, day);

    expect(range.length, 1);
    expect(range.days.map((d) => d.toParsedDay()), ['2026-03-03']);
    expect(range, DayRange.endingOn(day, 1));
  });

  test('has every day once across both clock changes and a leap day', () {
    final range = DayRange(DateTime(2028, 1, 1), DateTime(2028, 12, 31));
    final keys = range.days.map((d) => d.toParsedDay()).toList();

    expect(range.length, 366);
    expect(keys.toSet(), hasLength(366));
    expect(keys, contains('2028-02-29'));
    expect(keys.first, '2028-01-01');
    expect(keys.last, '2028-12-31');
  });

  test('ends on the given day', () {
    final range = DayRange.endingOn(DateTime(2026, 1, 2), 7);

    expect(range.startKey, '2025-12-27');
    expect(range.endKey, '2026-01-02');
  });

  test('contains both of its ends and nothing beyond them', () {
    final range = DayRange(DateTime(2025, 12, 31), DateTime(2026, 1, 2));

    expect(range.containsKey('2025-12-30'), isFalse);
    expect(range.containsKey('2025-12-31'), isTrue);
    expect(range.containsKey('2026-01-02'), isTrue);
    expect(range.containsKey('2026-01-03'), isFalse);
  });
}
