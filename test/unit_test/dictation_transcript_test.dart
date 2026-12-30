import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/add_meal/domain/voice/dictation_transcript.dart';

void main() {
  test('partials replace each other and a final commits the segment', () {
    final t = DictationTranscript()
      ..update('dos', isFinal: false)
      ..update('dos huevos', isFinal: false);
    expect(t.text, 'dos huevos');

    t.update('dos huevos', isFinal: true);
    t.update('y una', isFinal: false);
    expect(t.text, 'dos huevos y una');

    t.update('y una tostada', isFinal: true);
    expect(t.text, 'dos huevos y una tostada');
  });

  test('appends to what was already typed', () {
    final t = DictationTranscript(prefix: ' black coffee ')
      ..update('two eggs', isFinal: true);
    expect(t.text, 'black coffee two eggs');
    expect(t.spoken, 'two eggs');
  });

  test('a dangling partial survives commitPartial', () {
    final t = DictationTranscript()
      ..update('one apple', isFinal: true)
      ..update('and a banana', isFinal: false)
      ..commitPartial()
      ..commitPartial();
    expect(t.text, 'one apple and a banana');
  });

  test('silence is not speech', () {
    final t = DictationTranscript(prefix: 'toast')..update('  ', isFinal: true);
    expect(t.hasSpeech, isFalse);
    expect(t.text, 'toast');
  });

  group('a line break the user typed', () {
    String dictate(String typed, [String words = '150 g chicken']) =>
        (DictationTranscript(prefix: typed)..update(words, isFinal: true)).text;

    test('stays before what is dictated', () {
      expect(dictate('200 g rice\n'), '200 g rice\n150 g chicken');
      expect(dictate('200 g rice \n '), '200 g rice\n150 g chicken');
      expect(dictate('200 g rice\r\n'), '200 g rice\n150 g chicken');
      expect(dictate('200 g rice\n\n'), '200 g rice\n\n150 g chicken');
    });

    test('inside the text stays, and dictation goes to the end', () {
      expect(dictate('200 g rice\n2 eggs'), '200 g rice\n2 eggs 150 g chicken');
    });

    test('alone in the field adds nothing', () {
      expect(dictate('\n'), '150 g chicken');
    });

    test('stays while the recognizer corrects itself', () {
      final t = DictationTranscript(prefix: '200 g rice\n');
      expect(t.text, '200 g rice\n');
      t.update('150 g kitchen', isFinal: false);
      expect(t.text, '200 g rice\n150 g kitchen');
      t.update('150 g chicken', isFinal: false);
      expect(t.text, '200 g rice\n150 g chicken');
      t.commitPartial();
      expect(t.text, '200 g rice\n150 g chicken');
      expect(t.spoken, '150 g chicken');
    });

    test('stays when nothing is said', () {
      final t = DictationTranscript(prefix: '200 g rice\n')
        ..update('  ', isFinal: true);
      expect(t.hasSpeech, isFalse);
      expect(t.text, '200 g rice\n');
    });
  });
}
