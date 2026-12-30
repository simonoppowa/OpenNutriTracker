import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/data/data_source/physical_activity_data_source.dart';
import 'package:opennutritracker/core/domain/entity/physical_activity_entity.dart';
import 'package:opennutritracker/features/add_activity/domain/activity_tool.dart';
import 'package:opennutritracker/features/add_activity/util/activity_text_parser.dart';
import 'package:opennutritracker/features/add_activity/util/interpreted_activity_check.dart';
import 'package:opennutritracker/features/add_meal/domain/meal_interpreter_exception.dart';

const _running = '12150';
const _yoga = '02160';

final _activities = PhysicalActivityDataSource()
    .getPhysicalActivityList()
    .map(PhysicalActivityEntity.fromPhysicalActivityDBO)
    .toList();

List<CheckedActivity> _check(String input, List<InterpretedActivity> items) =>
    checkInterpretedActivities(
      items,
      input: input,
      activities: _activities,
      minuteLabels: const ['min', 'minutes'],
      hourLabels: const ['h', 'hours'],
    );

CheckedActivity _one(String input, InterpretedActivity item) =>
    _check(input, [item]).single;

void main() {
  test('a time in words is taken from the model and marked', () {
    final item = _one(
      'Went for a run for half an hour',
      const InterpretedActivity(
        text: 'run for half an hour',
        code: _running,
        minutes: 30,
        durationText: 'half an hour',
      ),
    );
    expect(item.activity?.code, _running);
    expect(item.minutes, 30);
    expect(item.isTimeFromAi, isTrue);
    expect(item.timeIssue, isNull);
  });

  test(
    'a time the app can read is its own reading, whatever the model says',
    () {
      for (final (minutes, durationText) in [
        (4.5, '45 min'),
        (450.0, null),
        (null, null),
      ]) {
        final item = _one(
          'ran 45 min',
          InterpretedActivity(
            text: 'ran 45 min',
            code: _running,
            minutes: minutes,
            durationText: durationText,
          ),
        );
        expect(item.minutes, 45);
        expect(item.isTimeFromAi, isFalse);
      }
      expect(
        _one(
          'ran 1:30',
          const InterpretedActivity(
            text: 'ran 1:30',
            minutes: 1.5,
            durationText: '1:30',
          ),
        ),
        isA<CheckedActivity>()
            .having((a) => a.minutes, 'minutes', 90)
            .having((a) => a.readAsClock, 'readAsClock', isTrue),
      );
    },
  );

  test('a time needs words the user typed', () {
    for (final durationText in [null, 'half an hour', '30 min', '...']) {
      final item = _one(
        'ran in the park',
        InterpretedActivity(
          text: 'ran in the park',
          code: _running,
          minutes: 30,
          durationText: durationText,
        ),
      );
      expect(item.minutes, isNull, reason: durationText);
      expect(item.timeIssue, ActivityTimeIssue.missing);
    }
  });

  test('a quote that starts or ends inside a number is none', () {
    for (final (input, durationText) in [
      ('ran 15 min', '5 min'),
      ('ran 1.5 h', '5 h'),
      ('ran 90 min', '9'),
    ]) {
      final item = _one(
        input,
        InterpretedActivity(
          text: input,
          code: _running,
          minutes: 5,
          durationText: durationText,
        ),
      );
      expect(
        item.minutes,
        _one(input, InterpretedActivity(text: input)).minutes,
      );
      expect(item.isTimeFromAi, isFalse);
    }
    expect(
      _check('ran 15 min', const [InterpretedActivity(text: '5 min')]),
      isEmpty,
    );
    // The next place where it does stand is found.
    final second = _one(
      'ran 15 min, yoga 5 min',
      const InterpretedActivity(text: '5 min'),
    );
    expect(second.minutes, 5);
    expect(second.span.start, 17);
  });

  test('part of a time is not the time', () {
    for (final (input, durationText, minutes, fromAi) in [
      // The app reads the whole time itself.
      ('ran 1 h 30 min', '30 min', 90.0, false),
      // It cannot, so the number is the model's and is marked.
      ('run 3 x 10 min', '10 min', 30.0, true),
      ('run\n10 min out\n20 min back', '10 min', 30.0, true),
      ('run\nfor 30 min', '30 min', 30.0, false),
    ]) {
      final item = _one(
        input,
        InterpretedActivity(
          text: input,
          code: _running,
          minutes: 30,
          durationText: durationText,
        ),
      );
      expect(item.minutes, minutes, reason: input);
      expect(item.isTimeFromAi, fromAi, reason: input);
    }
    // A range the model rightly gives no number for stays open.
    final range = _one(
      'run 30-45 min',
      const InterpretedActivity(text: 'run 30-45 min', durationText: '45 min'),
    );
    expect(range.minutes, isNull);
    expect(range.timeIssue, ActivityTimeIssue.unclear);
  });

  test('a quote from the middle of a word is none', () {
    for (final (input, quote) in [
      ('narrow path walk', 'row'),
      ('did 1 hike', '1 h'),
      ('played golf', 'go'),
      ('١٥ دقيقة', '٥ دقيقة'),
    ]) {
      expect(
        _check(input, [InterpretedActivity(text: quote)]),
        isEmpty,
        reason: '$quote in $input',
      );
    }
    // A missing ending is completed, and scripts that join words are left
    // alone.
    for (final (input, quote, source) in [
      ('jogging 20 minutes', 'jogging 20 min', 'jogging 20 minutes'),
      ('요가를 20분', '요가', '요가'),
      ('今天瑜伽很好', '瑜伽', '瑜伽'),
    ]) {
      expect(_one(input, InterpretedActivity(text: quote)).source, source);
    }
  });

  test('an activity named twice for the same words counts once', () {
    const run = InterpretedActivity(text: 'run 10 min', code: _running);
    expect(_check('run 10 min', const [run, run]), hasLength(1));
    expect(
      _check('run 10 min', const [
        run,
        InterpretedActivity(text: 'run', code: _running),
      ]),
      hasLength(1),
    );
    // Two activities may share their words.
    expect(
      _check('run and yoga 10 min each', const [
        InterpretedActivity(text: 'run and yoga 10 min each', code: _running),
        InterpretedActivity(text: 'run and yoga 10 min each', code: _yoga),
      ]),
      hasLength(2),
    );
  });

  test('a distance is never a time', () {
    for (final (distance, durationText) in [
      ('5 km', null),
      ('5 km', '5 km'),
      (null, '5 km'),
      // "miles" is no unit the app knows; the model saying so is enough.
      ('ten miles', 'ten miles'),
    ]) {
      final words = distance ?? durationText!;
      final item = _one(
        'ran $words',
        InterpretedActivity(
          text: 'ran $words',
          code: _running,
          minutes: 30,
          durationText: durationText,
          distance: distance,
        ),
      );
      expect(item.minutes, isNull, reason: '$distance / $durationText');
      expect(item.timeIssue, ActivityTimeIssue.distance);
    }
  });

  test('impossible times stay open, or are shown to be corrected', () {
    for (final minutes in [0.0, -30.0, 1e308, null]) {
      final item = _one(
        'ran for ages',
        InterpretedActivity(
          text: 'ran for ages',
          minutes: minutes,
          durationText: 'for ages',
        ),
      );
      expect(item.minutes, isNull, reason: '$minutes');
      expect(item.timeIssue, ActivityTimeIssue.unclear);
    }
    // The row says that it is above a day.
    expect(
      _one(
        'ran for two days',
        const InterpretedActivity(
          text: 'ran for two days',
          minutes: 2880,
          durationText: 'two days',
        ),
      ).minutes,
      2880,
    );
  });

  test('a time beside the words of the activity counts, and is marked', () {
    final items = _check('yoga and running, 20 min each', const [
      InterpretedActivity(
        text: 'yoga',
        code: _yoga,
        minutes: 20,
        durationText: '20 min each',
      ),
      InterpretedActivity(
        text: 'running',
        code: _running,
        minutes: 20,
        durationText: '20 min',
      ),
    ]);
    expect(items.map((i) => i.minutes), [20, 20]);
    expect(items.map((i) => i.isTimeFromAi), everyElement(isTrue));
  });

  test('only codes from the list name an activity', () {
    for (final code in [null, '', '99999', 'running', '12150 ']) {
      expect(
        _one(
          'quidditch 20 min',
          InterpretedActivity(text: 'quidditch 20 min', code: code),
        ).activity,
        isNull,
        reason: code,
      );
    }
  });

  test('an entry the user did not type is dropped', () {
    final items = _check('ran 20 min', const [
      InterpretedActivity(text: 'swimming 60 min', code: '18350', minutes: 60),
      InterpretedActivity(text: '!!!', code: _yoga),
      InterpretedActivity(text: 'ran 20 min', code: _running),
    ]);
    expect(items.map((i) => i.source), ['ran 20 min']);
  });

  test('quotes are found in spite of spaces, capitals and punctuation, and '
      'the row shows what was typed', () {
    for (final (input, quote, source) in [
      ('  Ran,  20min!', 'ran 20 min', 'Ran,  20min'),
      ('今天跑步30分钟。', '跑步 30 分钟', '跑步30分钟'),
      ('İstanbul koşusu 20 min', 'koşusu 20 min', 'koşusu 20 min'),
      ('🏃🏽 ran 20 min', 'ran 20 min', 'ran 20 min'),
    ]) {
      expect(_one(input, InterpretedActivity(text: quote)).source, source);
    }
  });

  test('the same words twice are two places', () {
    const run = InterpretedActivity(text: 'run 10 min', code: _running);
    final items = _check('run 10 min, yoga 5 min, run 10 min', const [
      run,
      InterpretedActivity(text: 'yoga 5 min', code: _yoga),
      run,
    ]);
    expect(items.map((i) => i.span.start), [0, 12, 24]);
  });

  test('distance and intensity are kept as typed, if they were typed', () {
    expect(
      _one(
        'Easy 5 KM run in 30 min',
        const InterpretedActivity(
          text: 'easy 5 km run in 30 min',
          distance: '5 km',
          intensity: 'easy',
        ),
      ).stated,
      '5 KM, Easy',
    );
    expect(
      _one(
        'run 30 min',
        const InterpretedActivity(
          text: 'run 30 min',
          distance: '7 km',
          intensity: 'very hard',
        ),
      ).stated,
      isNull,
    );
  });

  group('reading the reply', () {
    test('keeps what is usable and ignores what is not', () {
      final items = interpretedActivitiesFromJson([
        {
          'text': ' ran ',
          'activity': 12150,
          'minutes': '1,200',
          'calories': 900,
        },
        {'text': 5},
        'ran',
        null,
      ]);
      expect(items.single.text, 'ran');
      expect(items.single.code, isNull);
      expect(items.single.minutes, isNull);
    });

    test('an empty list is an answer, anything else unusable raises', () {
      expect(interpretedActivitiesFromJson(const []), isEmpty);
      for (final raw in [
        null,
        'none',
        const {'text': 'ran'},
        const [
          {'activity': _running},
        ],
      ]) {
        expect(
          () => interpretedActivitiesFromJson(raw),
          throwsA(isA<MealInterpreterException>()),
          reason: '$raw',
        );
      }
    });
  });

  test('the schema has no place for calories', () {
    final items = (activitiesTool.schema['properties']! as Map)['items'] as Map;
    expect(((items['items'] as Map)['properties'] as Map).keys, [
      'text',
      'activity',
      'minutes',
      'duration_text',
      'distance',
      'intensity',
    ]);
  });
}
