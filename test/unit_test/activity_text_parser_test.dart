import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/add_activity/util/activity_text_parser.dart';

void main() {
  ParsedActivityItem one(
    String input, {
    List<String> minutes = const [],
    List<String> hours = const [],
  }) =>
      parseActivityText(input, minuteLabels: minutes, hourLabels: hours).single;

  group('times', () {
    const cases = {
      'run 45 min': 45.0,
      '45 min run': 45.0,
      '45min run': 45.0,
      'run45min': 45.0,
      'run 45 MIN.': 45.0,
      'run (45 min)': 45.0,
      'run 2 h': 120.0,
      'run 1.5 h': 90.0,
      'run 1,5 h': 90.0,
      '22,5 min run': 22.5,
      'run 1:30': 90.0,
      'run 0:45 h': 45.0,
      'run 1:30:30': 90.5,
      'run 1 h 30 min': 90.0,
      '1h30min run': 90.0,
      '1h30 run': 90.0,
      'run 1h30m': 90.0,
      'run 2h15m 20 km': 135.0,
      'run 1:30.': 90.0,
      'run 1h30.': 90.0,
      'run 18:30 h': 1110.0,
      'run 01:30:00': 90.0,
      '5 km in 30 min run': 30.0,
      '5k run 30 min': 30.0,
      'walk 30 min 5 km/h': 30.0,
      // Out of range, but shown as typed so the row can say what is wrong.
      'run 0 min': 0.0,
      'run 30 h': 1800.0,
    };
    cases.forEach((input, expected) {
      test('"$input" is $expected min', () {
        final item = one(input);
        expect(item.minutes, expected);
        expect(item.timeIssue, isNull);
      });
    });

    test('only a bare clock reading is marked for a check', () {
      expect(one('run 1:30').readAsClock, isTrue);
      expect(one('run 1:30 h').readAsClock, isFalse);
      expect(one('run 90 min').readAsClock, isFalse);
    });
  });

  group('left open', () {
    const cases = {
      'run': ActivityTimeIssue.missing,
      'easy yoga': ActivityTimeIssue.missing,
      'run 5 km': ActivityTimeIssue.distance,
      '5km run': ActivityTimeIssue.distance,
      '3,5 mi run': ActivityTimeIssue.distance,
      'run 400 m': ActivityTimeIssue.distance,
      'run 45': ActivityTimeIssue.unclear,
      'run 45 xyz': ActivityTimeIssue.unclear,
      'run -5 min': ActivityTimeIssue.unclear,
      'run 30-45 min': ActivityTimeIssue.unclear,
      'run 30 - 45 min': ActivityTimeIssue.unclear,
      'run .5 h': ActivityTimeIssue.unclear,
      'run 1½ h': ActivityTimeIssue.unclear,
      'run 1,000 min': ActivityTimeIssue.unclear,
      'run 1:75': ActivityTimeIssue.unclear,
      'run 1:30 min': ActivityTimeIssue.unclear,
      'run 1 h 75 min': ActivityTimeIssue.unclear,
      // Minutes or metres: never an hour with the rest dropped.
      'run 1 h 5m': ActivityTimeIssue.unclear,
      'run 1,5 h 30 m': ActivityTimeIssue.unclear,
      'swim 1 h 400 m': ActivityTimeIssue.unclear,
      'run 1h75m': ActivityTimeIssue.unclear,
      // A time of day, or minutes and seconds.
      'run at 18:30': ActivityTimeIssue.unclear,
      'run 45:00': ActivityTimeIssue.unclear,
      // English words are no symbols (#600).
      'run 45 mins': ActivityTimeIssue.unclear,
      'run 1 hr': ActivityTimeIssue.unclear,
      'run 1:30:75': ActivityTimeIssue.unclear,
      'run 3 x 10 min': ActivityTimeIssue.unclear,
      'run 45 min and yoga 20 min': ActivityTimeIssue.unclear,
    };
    cases.forEach((input, issue) {
      test('"$input" is $issue', () {
        final item = one(input);
        expect(item.minutes, isNull);
        expect(item.timeIssue, issue);
      });
    });

    test('an hour next to a distance is still an hour', () {
      expect(one('run 1 h 30 km').minutes, 60);
    });

    test('a number too long to print', () {
      final item = one('run ${'9' * 400} min');
      expect(item.timeIssue, ActivityTimeIssue.unclear);
    });
  });

  group('splitting follows the meal parser', () {
    test('two activities', () {
      final items = parseActivityText('45 min easy run, then 20 min yoga');
      expect(items.map((i) => i.query), ['easy run', 'then yoga']);
      expect(items.map((i) => i.minutes), [45, 20]);
      expect(items.map((i) => i.source), [
        '45 min easy run',
        'then 20 min yoga',
      ]);
    });

    test('decimal commas do not split, every separator does', () {
      final items = parseActivityText(
        '1,5 h run;20 min yoga\n1 h swim+10 min walk、5 min row,',
      );
      expect(items.map((i) => i.query), ['run', 'yoga', 'swim', 'walk', 'row']);
      expect(items.map((i) => i.minutes), [90, 20, 60, 10, 5]);
    });

    test('nothing typed gives no rows', () {
      for (final input in ['', '   ', ', ;\n']) {
        expect(parseActivityText(input), isEmpty);
      }
    });

    test('a time alone has an empty query', () {
      final item = one('45 min');
      expect(item.query, '');
      expect(item.minutes, 45);
    });

    test('very long input', () {
      final items = parseActivityText(
        List.filled(2000, '45 min run').join(','),
      );
      expect(items, hasLength(2000));
      final word = one('${'a1 ' * 20000}5 min');
      expect(word.timeIssue, ActivityTimeIssue.unclear);
      final marks = 'a${'!' * 100000}b';
      expect(one(marks).query, marks);
    }, timeout: const Timeout(Duration(seconds: 20)));
  });

  group('unit names of the app language', () {
    test('German', () {
      ParsedActivityItem de(String s) =>
          one(s, minutes: ['min', 'Minuten'], hours: ['h', 'Stunden']);
      expect(de('45 Minuten Laufen').minutes, 45);
      expect(de('1 Stunde Laufen').minutes, 60);
      expect(de('1,5 Stunden Laufen').minutes, 90);
      expect(de('1 Stunde 30 Minuten Laufen').minutes, 90);
    });

    test('Russian', () {
      ParsedActivityItem ru(String s) =>
          one(s, minutes: ['мин', 'Минуты'], hours: ['Ч', 'часы']);
      expect(ru('бег 45 мин').minutes, 45);
      expect(ru('45 минут бег').minutes, 45);
      expect(ru('1,5 ч бег').minutes, 90);
      expect(ru('бег 1ч30м').minutes, 90);
      expect(ru('бег 1 ч 30 м').timeIssue, ActivityTimeIssue.unclear);
      expect(ru('бег 5 км').timeIssue, ActivityTimeIssue.distance);
    });

    test('Chinese, without spaces', () {
      ParsedActivityItem zh(String s) => one(s, minutes: ['分钟'], hours: ['小时']);
      expect(zh('跑步45分钟').minutes, 45);
      expect(zh('45分钟跑步').query, '跑步');
      expect(zh('1小时30分钟跑步').minutes, 90);
      expect(zh('跑步5公里').timeIssue, ActivityTimeIssue.distance);
    });

    test('empty labels do not turn every number into a time', () {
      expect(
        one('run 45', minutes: ['', ' '], hours: ['']).timeIssue,
        ActivityTimeIssue.unclear,
      );
    });
  });
}
